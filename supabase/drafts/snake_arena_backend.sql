-- DRAFT ONLY: Snake Arena backend.
-- Apply only to an isolated PostgreSQL 17/Supabase development database after migration review.
begin;

alter table public.chk_rooms drop constraint if exists chk_rooms_game_type_check;
alter table public.chk_rooms add constraint chk_rooms_game_type_check
  check (game_type = any (array['chkobba','rummy','chess','domino','kharbga','dots','memory','snake']::text[]));

create table if not exists private.snake_games (
  room_id uuid primary key references public.chk_rooms(id) on delete cascade,
  state jsonb not null,
  updated_at timestamptz not null default now()
);
alter table private.snake_games enable row level security;
revoke all on table private.snake_games from public, anon, authenticated, service_role;

create or replace function private.snake_public_state(p_state jsonb)
returns jsonb
language sql
immutable
set search_path = pg_catalog, public, private
as $snake_public$
  select jsonb_set(
    p_state,
    '{players}',
    coalesce((
      select jsonb_agg(player.value - 'pendingDirection' order by player.ordinality)
      from jsonb_array_elements(p_state->'players') with ordinality player(value,ordinality)
    ),'[]'::jsonb),
    true
  );
$snake_public$;

create or replace function private.snake_initial_state(p_players jsonb)
returns jsonb
language plpgsql
volatile
set search_path = pg_catalog, public, private
as $$
declare
  v_players jsonb := '[]'::jsonb;
  v_name text;
  v_head_x integer;
  v_head_y integer;
  v_body jsonb;
  v_direction text;
  v_food_x integer;
  v_food_y integer;
  v_food jsonb;
  v_now bigint;
  i integer;
begin
  if jsonb_typeof(p_players) <> 'array' or jsonb_array_length(p_players) not between 2 and 4 then
    raise exception 'Snake Arena requires 2, 3, or 4 players.';
  end if;

  for i in 1..jsonb_array_length(p_players) loop
    v_name := p_players->(i-1)->>'name';
    if i=1 then
      v_head_x:=3; v_head_y:=10; v_direction:='right';
      v_body:=jsonb_build_array(jsonb_build_object('x',2,'y',10),jsonb_build_object('x',1,'y',10));
    elsif i=2 then
      v_head_x:=16; v_head_y:=10; v_direction:='left';
      v_body:=jsonb_build_array(jsonb_build_object('x',17,'y',10),jsonb_build_object('x',18,'y',10));
    elsif i=3 then
      v_head_x:=10; v_head_y:=16; v_direction:='up';
      v_body:=jsonb_build_array(jsonb_build_object('x',10,'y',17),jsonb_build_object('x',10,'y',18));
    else
      v_head_x:=10; v_head_y:=3; v_direction:='down';
      v_body:=jsonb_build_array(jsonb_build_object('x',10,'y',2),jsonb_build_object('x',10,'y',1));
    end if;
    v_players:=v_players||jsonb_build_array(jsonb_build_object(
      'seat',i,'name',v_name,
      'snake',jsonb_build_array(jsonb_build_object('x',v_head_x,'y',v_head_y))||v_body,
      'direction',v_direction,'pendingDirection',null,'alive',true,'score',0
    ));
  end loop;

  loop
    v_food_x:=floor(random()*20)::integer;
    v_food_y:=floor(random()*20)::integer;
    exit when not exists (
      select 1
      from jsonb_array_elements(v_players) p
      cross join lateral jsonb_array_elements(p.value->'snake') c
      where (c.value->>'x')::integer=v_food_x and (c.value->>'y')::integer=v_food_y
    );
  end loop;
  v_food:=jsonb_build_object('x',v_food_x,'y',v_food_y);
  v_now:=floor(extract(epoch from clock_timestamp())*1000)::bigint;

  return jsonb_build_object(
    'game','snake-arena','gridSize',20,'tickMs',200,'tick',0,'version',0,
    'phase','playing','players',v_players,'food',v_food,'winnerSeats','[]'::jsonb,
    'nextTickAt',v_now+200,'lastAction','The arena is live.'
  );
end;
$$;

create or replace function public.snake_create_room(p_name text,p_max_players integer,p_token text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $$
declare
  v_room uuid;
  v_code text;
  v_name text:=trim(coalesce(p_name,''));
begin
  if length(v_name) not between 1 and 18 then raise exception 'Enter a nickname (1–18 characters).'; end if;
  if p_max_players is null or p_max_players not between 2 and 4 then raise exception 'Choose 2, 3, or 4 players.'; end if;
  if length(coalesce(p_token,''))<32 then raise exception 'Invalid player session.'; end if;
  loop
    v_code:=upper(substr(md5(random()::text||clock_timestamp()::text||pg_backend_pid()::text),1,6));
    exit when not exists(select 1 from public.chk_rooms r where r.code=v_code);
  end loop;
  insert into public.chk_rooms(code,status,public_state,game_type,max_players)
  values(v_code,'waiting',jsonb_build_object(
    'game','snake-arena','phase','waiting','gridSize',20,'tickMs',200,'tick',0,'version',0,
    'players',jsonb_build_array(jsonb_build_object('seat',1,'name',v_name)),
    'lastAction','Room created. Waiting for players.'
  ),'snake',p_max_players)
  returning id into v_room;
  insert into public.chk_players(room_id,token,name,seat)
  values(v_room,p_token,v_name,1);
  return jsonb_build_object('room_id',v_room,'code',v_code,'token',p_token,'seat',1,
    'game_type','snake','max_players',p_max_players,'status','waiting');
end;
$$;

create or replace function public.snake_join_room(p_code text,p_name text,p_token text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $$
declare
  r public.chk_rooms%rowtype;
  v_name text:=trim(coalesce(p_name,''));
  v_seat integer;
  v_players jsonb;
  v_state jsonb;
begin
  if length(v_name) not between 1 and 18 then raise exception 'Enter a nickname (1–18 characters).'; end if;
  if length(coalesce(p_token,''))<32 then raise exception 'Invalid player session.'; end if;
  select * into r from public.chk_rooms where code=upper(trim(p_code)) and game_type='snake' for update;
  if not found then raise exception 'Snake Arena room not found.'; end if;
  if r.status<>'waiting' then raise exception 'This Snake Arena room is full or already started.'; end if;
  select count(*)+1 into v_seat from public.chk_players where room_id=r.id;
  if v_seat>r.max_players then raise exception 'This Snake Arena room is full.'; end if;
  insert into public.chk_players(room_id,token,name,seat) values(r.id,p_token,v_name,v_seat);
  select coalesce(jsonb_agg(jsonb_build_object('seat',seat,'name',name) order by seat),'[]'::jsonb)
    into v_players from public.chk_players where room_id=r.id;
  if v_seat=r.max_players then
    v_state:=private.snake_initial_state(v_players);
    insert into private.snake_games(room_id,state) values(r.id,v_state);
    update public.chk_rooms set status='playing',public_state=private.snake_public_state(v_state) where id=r.id;
  else
    update public.chk_rooms set public_state=r.public_state||jsonb_build_object(
      'players',v_players,'lastAction',v_name||' joined. Waiting for '||(r.max_players-v_seat)||' more player(s).'
    ) where id=r.id;
  end if;
  return jsonb_build_object('room_id',r.id,'code',r.code,'token',p_token,'seat',v_seat,
    'game_type','snake','max_players',r.max_players,
    'status',case when v_seat=r.max_players then 'playing' else 'waiting' end);
end;
$$;

create or replace function public.snake_get_private_state(p_code text,p_token text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $$
declare
  r public.chk_rooms%rowtype;
  pl public.chk_players%rowtype;
  v_state jsonb;
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code)) and game_type='snake';
  if not found then raise exception 'Snake Arena room not found.'; end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid Snake Arena room session.'; end if;
  select state into v_state from private.snake_games where room_id=r.id;
  return jsonb_build_object(
    'code',r.code,'status',r.status,'game_type','snake','max_players',r.max_players,
    'seat',pl.seat,'state',v_state,
    'public',r.public_state,
    'server_now_ms',floor(extract(epoch from clock_timestamp())*1000)::bigint
  );
end;
$$;

create or replace function public.snake_commit_state(
  p_code text,p_token text,p_expected_version integer,p_next_state jsonb,p_operation text
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $$
declare
  r public.chk_rooms%rowtype;
  pl public.chk_players%rowtype;
  v_current jsonb;
  v_now bigint;
  v_status text;
begin
  if p_operation not in ('direction','tick') then raise exception 'Invalid Snake Arena operation.'; end if;
  if jsonb_typeof(p_next_state)<>'object' then raise exception 'Invalid next game state.'; end if;
  select * into r from public.chk_rooms where code=upper(trim(p_code)) and game_type='snake' for update;
  if not found then raise exception 'Snake Arena room not found.'; end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid Snake Arena room session.'; end if;
  if r.status<>'playing' then raise exception 'The Snake Arena match is not active.'; end if;
  select state into v_current from private.snake_games where room_id=r.id for update;
  if p_expected_version is distinct from (v_current->>'version')::integer then
    raise exception 'The game changed. Refresh before continuing.';
  end if;
  if (p_next_state->>'version')::integer<>p_expected_version+1 then raise exception 'Invalid next state version.'; end if;
  if p_operation='direction' then
    if (p_next_state->>'tick')::integer<>(v_current->>'tick')::integer
      or (p_next_state->>'nextTickAt')::bigint<>(v_current->>'nextTickAt')::bigint then
      raise exception 'Direction updates cannot advance the arena clock.';
    end if;
  else
    v_now:=floor(extract(epoch from clock_timestamp())*1000)::bigint;
    if (v_current->>'nextTickAt')::bigint>v_now then raise exception 'The next arena tick is not due yet.'; end if;
    if (p_next_state->>'tick')::integer<>(v_current->>'tick')::integer+1 then
      raise exception 'Invalid arena tick sequence.';
    end if;
  end if;
  v_status:=case when p_next_state->>'phase'='finished' then 'finished' else 'playing' end;
  update private.snake_games set state=p_next_state,updated_at=now() where room_id=r.id;
  update public.chk_rooms set status=v_status,public_state=private.snake_public_state(p_next_state) where id=r.id;
  return jsonb_build_object('code',r.code,'status',v_status,'game_type','snake',
    'max_players',r.max_players,'seat',pl.seat,'public',private.snake_public_state(p_next_state),'state',p_next_state);
end;
$$;

revoke all on function private.snake_public_state(jsonb) from public, anon, authenticated, service_role;
revoke all on function private.snake_initial_state(jsonb) from public, anon, authenticated, service_role;
revoke all on function public.snake_create_room(text,integer,text) from public, anon, authenticated;
revoke all on function public.snake_join_room(text,text,text) from public, anon, authenticated;
revoke all on function public.snake_get_private_state(text,text) from public, anon, authenticated;
revoke all on function public.snake_commit_state(text,text,integer,jsonb,text) from public, anon, authenticated;
grant execute on function public.snake_create_room(text,integer,text) to service_role;
grant execute on function public.snake_join_room(text,text,text) to service_role;
grant execute on function public.snake_get_private_state(text,text) to service_role;
grant execute on function public.snake_commit_state(text,text,integer,jsonb,text) to service_role;

commit;
