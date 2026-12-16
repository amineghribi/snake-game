\set ON_ERROR_STOP on

-- Preserve every existing game type while adding Blockblock.
do $$
declare v_definition text;
begin
  select pg_get_constraintdef(oid) into v_definition
  from pg_constraint
  where conrelid='public.chk_rooms'::regclass and conname='chk_rooms_game_type_check';
  if v_definition not like '%chkobba%' or v_definition not like '%rummy%'
     or v_definition not like '%chess%' or v_definition not like '%domino%'
     or v_definition not like '%kharbga%' or v_definition not like '%blockblock%' then
    raise exception 'Game-type constraint does not preserve all existing modes: %', v_definition;
  end if;
end $$;

-- Public/client roles cannot invoke service-role RPCs or read private state.
do $$
begin
  if has_function_privilege('anon','public.blockblock_create_room(text,text,integer)','EXECUTE')
     or has_function_privilege('authenticated','public.blockblock_create_room(text,text,integer)','EXECUTE') then
    raise exception 'Client role can execute Blockblock RPC';
  end if;
  if not has_function_privilege('service_role','public.blockblock_create_room(text,text,integer)','EXECUTE') then
    raise exception 'service_role cannot execute Blockblock RPC';
  end if;
  if has_table_privilege('anon','private.blockblock_games','SELECT')
     or has_table_privilege('authenticated','private.blockblock_games','SELECT') then
    raise exception 'Client role can read private Blockblock state';
  end if;
  if not (select relrowsecurity from pg_class where oid='private.blockblock_games'::regclass) then
    raise exception 'RLS is not enabled on private Blockblock state';
  end if;
end $$;

set role service_role;

select public.blockblock_create_room('Alice', repeat('a',64), 3) as created \gset
select (:'created'::jsonb ->> 'code') as room_code \gset
select set_config('test.blockblock_code', :'room_code', false);
select public.blockblock_join_room(:'room_code', 'Bob', repeat('b',64));

-- A third player must not be admitted.
do $$
begin
  begin
    perform public.blockblock_join_room(current_setting('test.blockblock_code'),'Charlie',repeat('c',64));
    raise exception 'expected third-player join to fail';
  exception when others then
    if sqlerrm = 'expected third-player join to fail' then raise; end if;
  end;
end $$;

-- Start a representative private game state; public state contains no hands/decks/tokens.
select public.blockblock_start_game(
  current_setting('test.blockblock_code'),
  repeat('b',64),
  jsonb_build_object(
    'game','blockblock','status','playing','version',0,'activeSeat',1,'timeControlMs',180000,
    'players',jsonb_build_array(
      jsonb_build_object('seat',1,'name','Alice'),
      jsonb_build_object('seat',2,'name','Bob')
    ),
    'hands',jsonb_build_object('1',jsonb_build_array('secret-a'),'2',jsonb_build_array('secret-b')),
    'decks',jsonb_build_object('1',jsonb_build_array(),'2',jsonb_build_array()),
    'discards',jsonb_build_object('1',jsonb_build_array(),'2',jsonb_build_array())
  ),
  jsonb_build_object(
    'game','blockblock','status','playing','version',0,
    'players',jsonb_build_array(
      jsonb_build_object('seat',1,'name','Alice'),
      jsonb_build_object('seat',2,'name','Bob')
    )
  )
);

-- Both valid tokens can retrieve their own seat metadata; a wrong token cannot.
select public.blockblock_get_state(current_setting('test.blockblock_code'),repeat('a',64));
do $$
begin
  begin
    perform public.blockblock_get_state(current_setting('test.blockblock_code'),repeat('z',64));
    raise exception 'expected invalid token to fail';
  exception when others then
    if sqlerrm = 'expected invalid token to fail' then raise; end if;
  end;
end $$;

-- A valid version-0 commit advances exactly once and transfers the turn.
select public.blockblock_commit_state(
  current_setting('test.blockblock_code'),repeat('a',64),0,'move',
  jsonb_build_object('game','blockblock','status','playing','version',1,'activeSeat',2),
  jsonb_build_object('game','blockblock','status','playing','version',1)
);
do $$
begin
  begin
    perform public.blockblock_commit_state(
      current_setting('test.blockblock_code'),repeat('a',64),0,'move',
      jsonb_build_object('game','blockblock','status','playing','version',1,'activeSeat',2),
      jsonb_build_object('game','blockblock','status','playing','version',1)
    );
    raise exception 'expected stale version to fail';
  exception when others then
    if sqlerrm = 'expected stale version to fail' then raise; end if;
  end;
  begin
    perform public.blockblock_commit_state(
      current_setting('test.blockblock_code'),repeat('a',64),1,'move',
      jsonb_build_object('game','blockblock','status','playing','version',2,'activeSeat',1),
      jsonb_build_object('game','blockblock','status','playing','version',2)
    );
    raise exception 'expected inactive-seat move to fail';
  exception when others then
    if sqlerrm = 'expected inactive-seat move to fail' then raise; end if;
  end;
end $$;

reset role;

-- Public Realtime state must never contain private card data or session tokens.
do $$
declare v_public jsonb;
begin
  select public_state into v_public from public.chk_rooms
  where code=current_setting('test.blockblock_code');
  if v_public ?| array['hands','decks','discards','hand','deck','discard','token'] then
    raise exception 'Private data leaked into public room state';
  end if;
end $$;

-- Existing game types remain insertable after the constraint update.
insert into public.chk_rooms(code,game_type) values
  ('TEST01','chkobba'),('TEST02','rummy'),('TEST03','chess'),
  ('TEST04','domino'),('TEST05','kharbga'),('TEST06','blockblock');

select 'Blockblock backend SQL integration checks passed.' as result;
