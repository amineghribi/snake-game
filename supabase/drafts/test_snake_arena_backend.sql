-- PostgreSQL 17 integration tests for Snake Arena backend draft.
-- Run from repository root: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/drafts/test_snake_arena_backend.sql
do $$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin; end if;
end;
$$;
create schema if not exists private;
create table public.chk_rooms (
 id uuid primary key default gen_random_uuid(), code text not null unique,
 status text not null default 'waiting' check(status in ('waiting','playing','finished')),
 public_state jsonb not null default '{}'::jsonb, created_at timestamptz not null default now(),
 game_type text not null default 'chkobba' check(game_type in ('chkobba','rummy','chess','domino','kharbga','dots','memory')),
 max_players smallint not null default 2 check(max_players between 2 and 4)
);
create table public.chk_players (
 id uuid primary key default gen_random_uuid(), room_id uuid not null references public.chk_rooms(id) on delete cascade,
 token text not null unique, name text not null, seat integer not null check(seat between 1 and 4),
 created_at timestamptz not null default now(), unique(room_id,seat)
);
\ir snake_arena_backend.sql

do $$
declare
 c jsonb; j jsonb; g jsonb; v_code text; t1 text; t2 text; v_state jsonb; v_next jsonb; v_room uuid; v_count integer;
begin
 t1:=replace(gen_random_uuid()::text||gen_random_uuid()::text,'-','');
 c:=public.snake_create_room('Two A',2,t1);v_code:=c->>'code';
 if c->>'status'<>'waiting' then raise exception 'New room should wait.';end if;
 t2:=replace(gen_random_uuid()::text||gen_random_uuid()::text,'-','');
 j:=public.snake_join_room(v_code,'Two B',t2);
 if j->>'status'<>'playing' then raise exception 'Two-player room did not start.';end if;
 g:=public.snake_get_private_state(v_code,t1);v_state:=g->'state';
 if g->>'status'<>'playing' or jsonb_array_length(v_state->'players')<>2 then raise exception 'Two-player room snapshot invalid.';end if;
 if (v_state->>'gridSize')::int<>20 or (v_state->>'tickMs')::int<>200 then raise exception 'Arena configuration invalid.';end if;
 select id into v_room from public.chk_rooms where chk_rooms.code=v_code;
 if exists(
   select 1 from jsonb_array_elements(v_state->'players') p
   cross join lateral jsonb_array_elements(p.value->'snake') s
   where s.value=v_state->'food'
 ) then raise exception 'Food spawned on a snake.';end if;
 -- Direction update is versioned and does not advance the tick.
 v_next:=jsonb_set(v_state,'{players,0,pendingDirection}','"up"'::jsonb,true);
 v_next:=jsonb_set(v_next,'{version}','1'::jsonb,true);
 perform public.snake_commit_state(v_code,t1,0,v_next,'direction');
 if (select state->'players'->0->>'pendingDirection' from private.snake_games where room_id=v_room)<>'up' then
   raise exception 'Direction update was not stored.';
 end if;
 -- Stale versions are rejected.
 begin
   perform public.snake_commit_state(v_code,t2,0,v_next,'direction');
   raise exception 'TEST_EXPECTED_STALE';
 exception when others then
   if sqlerrm='TEST_EXPECTED_STALE' then raise;end if;
   if position('game changed' in lower(sqlerrm))=0 then raise;end if;
 end;
 -- Tick requests before the deadline are rejected.
 v_next:=jsonb_set(v_next,'{tick}','1'::jsonb,true);
 v_next:=jsonb_set(v_next,'{version}','2'::jsonb,true);
 v_next:=jsonb_set(v_next,'{nextTickAt}','9999999999999'::jsonb,true);
 begin
   perform public.snake_commit_state(v_code,t1,1,v_next,'tick');
   raise exception 'TEST_EXPECTED_EARLY_TICK';
 exception when others then
   if sqlerrm='TEST_EXPECTED_EARLY_TICK' then raise;end if;
   if position('not due' in lower(sqlerrm))=0 then raise;end if;
 end;
 update private.snake_games set state=jsonb_set(state,'{nextTickAt}','0'::jsonb,true) where room_id=v_room;
 v_next:=jsonb_set(v_next,'{nextTickAt}','10000000000000'::jsonb,true);
 g:=public.snake_commit_state(v_code,t1,1,v_next,'tick');
 if (g->'public'->>'tick')::int<>1 or (g->'public'->>'version')::int<>2 then raise exception 'Tick commit failed.';end if;
 -- Three-player room stays waiting until full.
 t1:=replace(gen_random_uuid()::text||gen_random_uuid()::text,'-','');
 c:=public.snake_create_room('Three A',3,t1);v_code:=c->>'code';
 t2:=replace(gen_random_uuid()::text||gen_random_uuid()::text,'-','');
 j:=public.snake_join_room(v_code,'Three B',t2);
 if j->>'status'<>'waiting' then raise exception 'Three-player room started early.';end if;
 t2:=replace(gen_random_uuid()::text||gen_random_uuid()::text,'-','');
 j:=public.snake_join_room(v_code,'Three C',t2);
 g:=public.snake_get_private_state(v_code,t1);
 if g->>'status'<>'playing' or jsonb_array_length(g->'state'->'players')<>3 then raise exception 'Three-player room did not start.';end if;
 -- Four-player lifecycle.
 t1:=replace(gen_random_uuid()::text||gen_random_uuid()::text,'-','');
 c:=public.snake_create_room('Four A',4,t1);v_code:=c->>'code';
 for v_count in 2..4 loop
   t2:=replace(gen_random_uuid()::text||gen_random_uuid()::text,'-','');
   j:=public.snake_join_room(v_code,'Four Player '||v_count,t2);
 end loop;
 g:=public.snake_get_private_state(v_code,t1);
 if g->>'status'<>'playing' or jsonb_array_length(g->'state'->'players')<>4 then raise exception 'Four-player room did not start.';end if;
 if has_function_privilege('anon','public.snake_create_room(text,integer,text)','EXECUTE') then raise exception 'anon must not call backend RPCs directly.';end if;
 if not has_function_privilege('service_role','public.snake_create_room(text,integer,text)','EXECUTE') then raise exception 'service_role cannot call backend RPC.';end if;
 if has_table_privilege('anon','private.snake_games','SELECT') or has_schema_privilege('anon','private','USAGE') then raise exception 'Private Snake state is exposed.';end if;
 raise notice 'Snake Arena SQL integration tests passed.';
end;
$$;
