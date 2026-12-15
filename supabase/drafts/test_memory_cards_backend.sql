-- PostgreSQL 17 integration tests for Memory Cards backend draft.
-- Run from this directory: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f test_memory_cards_backend.sql
do $$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end;
$$;
create schema if not exists private;
create table public.chk_rooms (
 id uuid primary key default gen_random_uuid(), code text not null unique,
 status text not null default 'waiting' check(status in ('waiting','playing','finished')),
 public_state jsonb not null default '{}'::jsonb, created_at timestamptz not null default now(),
 game_type text not null default 'chkobba' check(game_type in ('chkobba','rummy','chess','domino','kharbga')),
 max_players smallint not null default 2 check(max_players between 2 and 4)
);
create table public.chk_players (
 id uuid primary key default gen_random_uuid(), room_id uuid not null references public.chk_rooms(id) on delete cascade,
 token text not null unique, name text not null, seat integer not null check(seat between 1 and 4),
 created_at timestamptz not null default now(), unique(room_id,seat)
);
\ir memory_cards_backend.sql

do $$
declare
 c jsonb; j jsonb; v jsonb; v_code text; t1 text; t2 text; room uuid; i integer; t text;
begin
 c:=public.memory_create_room('One',2,4);v_code:=c->>'code';t1:=c->>'token';
 j:=public.memory_join_room(v_code,'Two');t2:=j->>'token';
 v:=public.memory_get_room(v_code,t1);
 if v->>'status'<>'playing' or (v->>'seat')::int<>0 then raise exception 'Two-player room did not start or seat indexing is wrong.';end if;
 if exists(select 1 from jsonb_array_elements(v->'public'->'cards') x where x->>'value' is not null) then raise exception 'Hidden card identities leaked.';end if;
 select id into room from public.chk_rooms where chk_rooms.code=v_code;
 update private.memory_games set state=jsonb_set(state,'{deck}','["A","B","C","D","A","B","C","D"]'::jsonb,true) where room_id=room;
 v:=public.memory_pick_card(v_code,t1,0,0);
 if (v->'public'->>'version')::int<>1 or v->'public'->>'phase'<>'second_pick' then raise exception 'First pick failed.';end if;
 v:=public.memory_pick_card(v_code,t1,1,4);
 if (v->'public'->'scores'->>0)::int<>1 or (v->'public'->>'turn')::int<>0 or v->'public'->>'phase'<>'first_pick' then raise exception 'Match scoring or extra turn failed.';end if;
 -- Wrong seat cannot play.
 begin perform public.memory_pick_card(v_code,t2,2,1);raise exception 'TEST_EXPECTED_WRONG_TURN';
 exception when others then if sqlerrm='TEST_EXPECTED_WRONG_TURN' then raise;end if;if position('not your turn' in lower(sqlerrm))=0 then raise;end if;end;
 v:=public.memory_pick_card(v_code,t1,2,1);
 v:=public.memory_pick_card(v_code,t1,3,2);
 if v->'public'->>'phase'<>'mismatch' then raise exception 'Mismatch phase was not set.';end if;
 begin perform public.memory_resolve_mismatch(v_code,t1,4);raise exception 'TEST_EXPECTED_DELAY';
 exception when others then if sqlerrm='TEST_EXPECTED_DELAY' then raise;end if;if position('wait until' in lower(sqlerrm))=0 then raise;end if;end;
 update private.memory_games set state=jsonb_set(state,'{mismatchUntil}','0'::jsonb,true) where room_id=room;
 v:=public.memory_resolve_mismatch(v_code,t1,4);
 if (v->'public'->>'turn')::int<>1 or v->'public'->>'phase'<>'first_pick' then raise exception 'Mismatch did not pass the turn.';end if;
 -- Stale version rejected.
 begin perform public.memory_pick_card(v_code,t2,4,0);raise exception 'TEST_EXPECTED_STALE';
 exception when others then if sqlerrm='TEST_EXPECTED_STALE' then raise;end if;if position('game changed' in lower(sqlerrm))=0 then raise;end if;end;
 -- Three- and four-seat room lifecycle.
 c:=public.memory_create_room('Three A',3,4);v_code:=c->>'code';t:=c->>'token';
 j:=public.memory_join_room(v_code,'Three B');
 if (public.memory_get_room(v_code,t)->>'status')<>'waiting' or public.memory_get_room(v_code,t)->'public'->>'status'<>'waiting' then raise exception 'Three-player room started early.';end if;
 j:=public.memory_join_room(v_code,'Three C');
 if (public.memory_get_room(v_code,t)->>'status')<>'playing' or public.memory_get_room(v_code,t)->'public'->>'status'<>'playing' then raise exception 'Three-player room did not start.';end if;
 c:=public.memory_create_room('Four A',4,4);v_code:=c->>'code';t:=c->>'token';
 perform public.memory_join_room(v_code,'Four B');perform public.memory_join_room(v_code,'Four C');perform public.memory_join_room(v_code,'Four D');
 if (public.memory_get_room(v_code,t)->>'status')<>'playing' then raise exception 'Four-player room did not start.';end if;
 if not has_function_privilege('anon','public.memory_pick_card(text,text,integer,integer)','EXECUTE') then raise exception 'anon cannot execute game RPC.';end if;
 if has_table_privilege('anon','private.memory_games','SELECT') or has_schema_privilege('anon','private','USAGE') then raise exception 'Private memory state exposed.';end if;
 raise notice 'Memory Cards SQL integration tests passed.';
end;
$$;
