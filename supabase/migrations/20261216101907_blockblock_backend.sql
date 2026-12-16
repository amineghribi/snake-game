-- Blockblock backend draft.
-- DO NOT APPLY to production until repository migrations are reconciled with the
-- live Supabase ledger (currently 24 remote entries vs fewer committed files).
-- The Edge Function is the only caller; all RPCs below are service_role-only.

alter table public.chk_rooms
  drop constraint if exists chk_rooms_game_type_check;
alter table public.chk_rooms
  add constraint chk_rooms_game_type_check
  check (game_type = any (array[
    'chkobba'::text, 'rummy'::text, 'chess'::text,
    'domino'::text, 'kharbga'::text, 'blockblock'::text
  ]));

create table if not exists private.blockblock_games (
  room_id uuid primary key references public.chk_rooms(id) on delete cascade,
  time_control_minutes integer not null check (time_control_minutes in (1,3,10)),
  state jsonb,
  version integer not null default 0 check (version >= 0),
  status text not null default 'waiting' check (status in ('waiting','playing','finished')),
  updated_at timestamptz not null default now()
);

alter table private.blockblock_games enable row level security;
revoke all on private.blockblock_games from public, anon, authenticated;
grant usage on schema private to service_role;
grant select, insert, update, delete on private.blockblock_games to service_role;

create or replace function public.blockblock_create_room(
  p_name text, p_token text, p_time_control_minutes integer
) returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog','public','private','pg_temp'
as $$
declare
  v_room_id uuid;
  v_code text;
  v_name text := btrim(coalesce(p_name,''));
begin
  if length(v_name) not between 1 and 18 then
    raise exception 'Enter a nickname (1–18 characters).';
  end if;
  if length(coalesce(p_token,'')) <> 64 then
    raise exception 'Invalid player session.';
  end if;
  if p_time_control_minutes not in (1,3,10) then
    raise exception 'Choose a 1, 3, or 10 minute clock.';
  end if;

  loop
    v_code := upper(substr(md5(random()::text || clock_timestamp()::text || pg_backend_pid()::text),1,6));
    exit when not exists(select 1 from public.chk_rooms where code=v_code);
  end loop;

  insert into public.chk_rooms(code,status,public_state,game_type,max_players)
  values (
    v_code,'waiting',
    jsonb_build_object(
      'game_type','blockblock','status','waiting','time_control_minutes',p_time_control_minutes,
      'players',jsonb_build_array(jsonb_build_object('seat',1,'name',v_name)),
      'last_action','Room created. Waiting for the second player.'
    ),
    'blockblock',2
  ) returning id into v_room_id;

  insert into public.chk_players(room_id,token,name,seat)
  values(v_room_id,p_token,v_name,1);
  insert into private.blockblock_games(room_id,time_control_minutes)
  values(v_room_id,p_time_control_minutes);

  return jsonb_build_object('code',v_code,'seat',1,'room_status','waiting');
end;
$$;

create or replace function public.blockblock_join_room(
  p_code text, p_name text, p_token text
) returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog','public','private','pg_temp'
as $$
declare
  r public.chk_rooms%rowtype;
  v_name text := btrim(coalesce(p_name,''));
  v_players jsonb;
begin
  if length(v_name) not between 1 and 18 then
    raise exception 'Enter a nickname (1–18 characters).';
  end if;
  if length(coalesce(p_token,'')) <> 64 then
    raise exception 'Invalid player session.';
  end if;

  select * into r from public.chk_rooms
  where code=upper(btrim(coalesce(p_code,''))) for update;
  if not found or r.game_type <> 'blockblock' then
    raise exception 'Blockblock room not found.';
  end if;
  if r.status <> 'waiting' then
    raise exception 'This room is no longer waiting for a player.';
  end if;
  if (select count(*) from public.chk_players where room_id=r.id) <> 1 then
    raise exception 'This room is not available to join.';
  end if;

  insert into public.chk_players(room_id,token,name,seat)
  values(r.id,p_token,v_name,2);

  select jsonb_agg(jsonb_build_object('seat',seat,'name',name) order by seat)
  into v_players from public.chk_players where room_id=r.id;

  update public.chk_rooms set status='playing',
    public_state=public_state || jsonb_build_object(
      'status','starting','players',v_players,
      'last_action','Both players joined. Starting match.'
    )
  where id=r.id;

  return jsonb_build_object('code',r.code,'seat',2,'room_status','playing','players',v_players);
end;
$$;

create or replace function public.blockblock_get_state(
  p_code text, p_token text
) returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog','public','private','pg_temp'
as $$
declare
  r public.chk_rooms%rowtype;
  pl public.chk_players%rowtype;
  g private.blockblock_games%rowtype;
  v_players jsonb;
begin
  select * into r from public.chk_rooms
  where code=upper(btrim(coalesce(p_code,'')));
  if not found or r.game_type <> 'blockblock' then
    raise exception 'Blockblock room not found.';
  end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid player session.'; end if;
  select * into g from private.blockblock_games where room_id=r.id;
  if not found then raise exception 'Blockblock state is missing.'; end if;
  select jsonb_agg(jsonb_build_object('seat',seat,'name',name) order by seat)
  into v_players from public.chk_players where room_id=r.id;

  return jsonb_build_object(
    'code',r.code,'seat',pl.seat,'room_status',r.status,
    'players',coalesce(v_players,'[]'::jsonb),
    'time_control_minutes',g.time_control_minutes,
    'state',g.state,'public_state',r.public_state
  );
end;
$$;

create or replace function public.blockblock_start_game(
  p_code text, p_token text, p_state jsonb, p_public_state jsonb
) returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog','public','private','pg_temp'
as $$
declare
  r public.chk_rooms%rowtype;
  pl public.chk_players%rowtype;
  g private.blockblock_games%rowtype;
  v_players jsonb;
begin
  select * into r from public.chk_rooms
  where code=upper(btrim(coalesce(p_code,''))) for update;
  if not found or r.game_type <> 'blockblock' then
    raise exception 'Blockblock room not found.';
  end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid player session.'; end if;
  select * into g from private.blockblock_games where room_id=r.id for update;
  if g.state is not null then return r.public_state; end if;
  if r.status <> 'playing' or (select count(*) from public.chk_players where room_id=r.id) <> 2 then
    raise exception 'Both players must join before the match starts.';
  end if;
  if p_state->>'game' <> 'blockblock' or p_state->>'status' <> 'playing'
     or (p_state->>'version')::integer <> 0
     or (p_state->>'activeSeat')::integer <> 1
     or (p_state->>'timeControlMs')::integer <> g.time_control_minutes * 60000
     or jsonb_array_length(p_state->'players') <> 2
     or p_public_state->>'status' <> 'playing'
     or (p_public_state->>'version')::integer <> 0 then
    raise exception 'Invalid initial Blockblock state.';
  end if;
  select jsonb_agg(jsonb_build_object('seat',seat,'name',name) order by seat)
  into v_players from public.chk_players where room_id=r.id;
  if p_state #>> '{players,0,name}' <> v_players->0->>'name'
     or p_state #>> '{players,1,name}' <> v_players->1->>'name' then
    raise exception 'Initial game players do not match the room.';
  end if;
  if p_public_state ?| array['hands','deck','discard'] then
    raise exception 'Private card data must never be written to the public room state.';
  end if;

  update private.blockblock_games set state=p_state,version=0,status='playing',updated_at=now()
  where room_id=r.id;
  update public.chk_rooms set status='playing',public_state=p_public_state
  where id=r.id;
  return p_public_state;
end;
$$;

create or replace function public.blockblock_commit_state(
  p_code text, p_token text, p_expected_version integer,
  p_action text, p_state jsonb, p_public_state jsonb
) returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog','public','private','pg_temp'
as $$
declare
  r public.chk_rooms%rowtype;
  pl public.chk_players%rowtype;
  g private.blockblock_games%rowtype;
  v_status text;
begin
  if p_action not in ('move','place','resign','timeout') then
    raise exception 'Unknown Blockblock action.';
  end if;
  select * into r from public.chk_rooms
  where code=upper(btrim(coalesce(p_code,''))) for update;
  if not found or r.game_type <> 'blockblock' then
    raise exception 'Blockblock room not found.';
  end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid player session.'; end if;
  select * into g from private.blockblock_games where room_id=r.id for update;
  if g.state is null or g.status <> 'playing' then
    raise exception 'The match is not in progress.';
  end if;
  if g.version <> p_expected_version then
    raise exception 'The game changed. Refresh before moving.';
  end if;
  if p_action in ('move','place')
     and (g.state->>'activeSeat')::integer <> pl.seat then
    raise exception 'It is not your turn.';
  end if;
  if (p_state->>'game') <> 'blockblock'
     or (p_state->>'version')::integer <> p_expected_version + 1 then
    raise exception 'Invalid next game state.';
  end if;
  if p_public_state ?| array['hands','deck','discard'] then
    raise exception 'Private card data must never be written to the public room state.';
  end if;
  v_status := p_state->>'status';
  if p_public_state->>'status' <> v_status
     or (p_public_state->>'version')::integer <> p_expected_version + 1 then
    raise exception 'Public snapshot does not match the committed game state.';
  end if;
  if v_status not in ('playing','finished') then
    raise exception 'Invalid game status.';
  end if;

  update private.blockblock_games set state=p_state,version=p_expected_version+1,
    status=v_status,updated_at=now() where room_id=r.id;
  update public.chk_rooms set status=case when v_status='finished' then 'finished' else 'playing' end,
    public_state=p_public_state where id=r.id;

  return jsonb_build_object('status',v_status,'version',p_expected_version+1);
end;
$$;

revoke all on function public.blockblock_create_room(text,text,integer) from public,anon,authenticated;
revoke all on function public.blockblock_join_room(text,text,text) from public,anon,authenticated;
revoke all on function public.blockblock_get_state(text,text) from public,anon,authenticated;
revoke all on function public.blockblock_start_game(text,text,jsonb,jsonb) from public,anon,authenticated;
revoke all on function public.blockblock_commit_state(text,text,integer,text,jsonb,jsonb) from public,anon,authenticated;
grant execute on function public.blockblock_create_room(text,text,integer) to service_role;
grant execute on function public.blockblock_join_room(text,text,text) to service_role;
grant execute on function public.blockblock_get_state(text,text) to service_role;
grant execute on function public.blockblock_start_game(text,text,jsonb,jsonb) to service_role;
grant execute on function public.blockblock_commit_state(text,text,integer,text,jsonb,jsonb) to service_role;
