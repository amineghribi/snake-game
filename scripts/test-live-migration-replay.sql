\set ON_ERROR_STOP on

do $$
declare
  v_definition text;
begin
  select pg_get_constraintdef(oid) into v_definition
  from pg_constraint
  where conrelid='public.chk_rooms'::regclass
    and conname='chk_rooms_game_type_check';

  if v_definition is null
     or v_definition not like '%chkobba%'
     or v_definition not like '%rummy%'
     or v_definition not like '%chess%'
     or v_definition not like '%domino%'
     or v_definition not like '%kharbga%' then
    raise exception 'Final live game-type constraint is incomplete: %', v_definition;
  end if;

  if to_regclass('public.chk_players') is null
     or to_regclass('public.chk_private_games') is null
     or to_regclass('private.chess_games') is null
     or to_regclass('private.domino_games') is null then
    raise exception 'A live game-state table is missing after migration replay';
  end if;

  if not (select relrowsecurity from pg_class where oid='public.chk_rooms'::regclass)
     or not (select relrowsecurity from pg_class where oid='public.chk_players'::regclass)
     or not (select relrowsecurity from pg_class where oid='public.chk_private_games'::regclass)
     or not (select relrowsecurity from pg_class where oid='private.chess_games'::regclass)
     or not (select relrowsecurity from pg_class where oid='private.domino_games'::regclass) then
    raise exception 'RLS is not enabled on every expected game-state table';
  end if;

  if not has_function_privilege('anon','public.domino_create_room(text,integer)','EXECUTE')
     or has_function_privilege('authenticated','public.domino_create_room(text,integer)','EXECUTE') then
    raise exception 'Domino anonymous-token RPC grants do not match the live final state';
  end if;

  if not has_function_privilege('anon','public.kharbga_create_room(text)','EXECUTE')
     or has_function_privilege('authenticated','public.kharbga_create_room(text)','EXECUTE') then
    raise exception 'Kharbga anonymous-token RPC grants do not match the live final state';
  end if;

  if has_function_privilege('anon','public.chess_create_room(text,text)','EXECUTE')
     or has_function_privilege('authenticated','public.chess_create_room(text,text)','EXECUTE')
     or not has_function_privilege('service_role','public.chess_create_room(text,text)','EXECUTE') then
    raise exception 'Chess service-role RPC grants do not match the live final state';
  end if;

  if not exists (
    select 1 from pg_publication_tables
    where pubname='supabase_realtime' and schemaname='public' and tablename='chk_rooms'
  ) then
    raise exception 'chk_rooms is not present in supabase_realtime publication';
  end if;
end
$$;

insert into public.chk_rooms(code,game_type) values
  ('HIST01','chkobba'),('HIST02','rummy'),('HIST03','chess'),
  ('HIST04','domino'),('HIST05','kharbga');

select 'Exact 24-version live migration replay passed.' as result;
