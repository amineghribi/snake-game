-- PostgreSQL integration test for dots_and_boxes_backend.sql.
-- Run with: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f test_dots_backend.sql

do $$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end;
$$;

create schema if not exists private;

create table public.chk_rooms (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  status text not null default 'waiting'
    check(status in ('waiting','playing','finished')),
  public_state jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  game_type text not null default 'chkobba'
    check(game_type in ('chkobba','rummy','chess','domino','kharbga')),
  max_players smallint not null default 2
    check(max_players between 2 and 4)
);

create table public.chk_players (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.chk_rooms(id) on delete cascade,
  token text not null unique,
  name text not null,
  seat integer not null check(seat between 1 and 4),
  created_at timestamptz not null default now(),
  unique(room_id,seat)
);

\ir dots_and_boxes_backend.sql

do $$
declare
  v_created jsonb;
  v_joined jsonb;
  v_result jsonb;
  v_code text;
  v_token1 text;
  v_token2 text;
  v_token3 text;
  v_token4 text;
  v_state jsonb;
  v_room_id uuid;
  v_seat integer;
  v_i integer;
begin
  -- Two-player room: create, join, get, turn validation, scoring, and extra turn.
  v_created := public.dots_create_room('Player One',2);
  v_code := v_created->>'code';
  v_token1 := v_created->>'token';
  v_joined := public.dots_join_room(v_code,'Player Two');
  v_token2 := v_joined->>'token';

  v_result := public.dots_get_room(v_code,v_token1);
  if (v_result->>'seat')::integer <> 1 or v_result->>'status' <> 'playing' then
    raise exception 'Two-player room did not start correctly.';
  end if;
  v_result := public.dots_get_room(v_code,v_token2);
  if (v_result->>'seat')::integer <> 2 then raise exception 'Second seat was not assigned.'; end if;

  v_result := public.dots_move(v_code,v_token1,0,'h',0,0);
  if (v_result->'public'->>'version')::integer <> 1
    or (v_result->'public'->>'turn')::integer <> 2 then
    raise exception 'First legal move did not advance the turn/version.';
  end if;

  -- Wrong-turn move must be rejected.
  begin
    perform public.dots_move(v_code,v_token1,1,'h',0,1);
    raise exception 'TEST_EXPECTED_WRONG_TURN';
  exception when others then
    if sqlerrm='TEST_EXPECTED_WRONG_TURN' then raise; end if;
    if position('not your turn' in lower(sqlerrm))=0 then raise; end if;
  end;

  perform public.dots_move(v_code,v_token2,1,'v',0,0);
  perform public.dots_move(v_code,v_token1,2,'h',1,0);
  v_result := public.dots_move(v_code,v_token2,3,'v',0,1);
  v_state := v_result->'public';
  if (v_state->'scores'->>1)::integer <> 1
    or (v_state->>'turn')::integer <> 2
    or (v_state->'boxes'->>0)::integer <> 2 then
    raise exception 'Completed box scoring or extra-turn rule failed.';
  end if;

  -- Stale state must be rejected.
  begin
    perform public.dots_move(v_code,v_token2,3,'h',0,1);
    raise exception 'TEST_EXPECTED_STALE_VERSION';
  exception when others then
    if sqlerrm='TEST_EXPECTED_STALE_VERSION' then raise; end if;
    if position('game changed' in lower(sqlerrm))=0 then raise; end if;
  end;

  -- Duplicate edge must be rejected.
  begin
    perform public.dots_move(v_code,v_token2,4,'h',0,0);
    raise exception 'TEST_EXPECTED_DUPLICATE_EDGE';
  exception when others then
    if sqlerrm='TEST_EXPECTED_DUPLICATE_EDGE' then raise; end if;
    if position('already been drawn' in lower(sqlerrm))=0 then raise; end if;
  end;

  -- Out-of-range edge must be rejected.
  begin
    perform public.dots_move(v_code,v_token2,4,'h',5,0);
    raise exception 'TEST_EXPECTED_OUT_OF_RANGE';
  exception when others then
    if sqlerrm='TEST_EXPECTED_OUT_OF_RANGE' then raise; end if;
    if position('outside the board' in lower(sqlerrm))=0 then raise; end if;
  end;

  -- Three-player room must wait until all selected seats are filled.
  v_created := public.dots_create_room('Three A',3);
  v_code := v_created->>'code';
  v_joined := public.dots_join_room(v_code,'Three B');
  if (public.dots_get_room(v_code,v_created->>'token')->>'status') <> 'waiting' then
    raise exception 'Three-player room started before all seats were filled.';
  end if;
  v_joined := public.dots_join_room(v_code,'Three C');
  v_result := public.dots_get_room(v_code,v_created->>'token');
  if v_result->>'status' <> 'playing' then raise exception 'Three-player room did not start.'; end if;
  if (public.dots_get_room(v_code,v_joined->>'token')->>'seat')::integer <> 3 then
    raise exception 'Third seat was not assigned.';
  end if;

  -- Four-player room must assign seats 1 through 4.
  v_created := public.dots_create_room('Four A',4);
  v_code := v_created->>'code';
  v_token1 := v_created->>'token';
  v_joined := public.dots_join_room(v_code,'Four B'); v_token2 := v_joined->>'token';
  v_joined := public.dots_join_room(v_code,'Four C'); v_token3 := v_joined->>'token';
  v_joined := public.dots_join_room(v_code,'Four D'); v_token4 := v_joined->>'token';
  if v_token4 is null then raise exception 'Fourth player did not receive a token.'; end if;
  for v_i in 1..4 loop
    v_seat := (public.dots_get_room(v_code,case v_i
      when 1 then v_token1 when 2 then v_token2 when 3 then v_token3 else v_token4 end)->>'seat')::integer;
    if v_seat <> v_i then raise exception 'Expected seat %, received %.',v_i,v_seat; end if;
  end loop;
  if (public.dots_get_room(v_code,v_token1)->>'status') <> 'playing' then
    raise exception 'Four-player room did not start.';
  end if;

  -- RPC execution is explicitly granted, private storage is not exposed.
  if not has_function_privilege('anon','public.dots_move(text,text,integer,text,integer,integer)','EXECUTE') then
    raise exception 'anon cannot execute the game action RPC.';
  end if;
  if has_table_privilege('anon','private.dots_games','SELECT')
    or has_schema_privilege('anon','private','USAGE') then
    raise exception 'Private game storage is exposed to anon.';
  end if;

  raise notice 'Dots and Boxes SQL integration tests passed.';
end;
$$;
