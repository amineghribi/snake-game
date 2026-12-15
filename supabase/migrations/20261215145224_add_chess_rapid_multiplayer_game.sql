
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
grant usage on schema private to service_role;
create table if not exists private.chess_games (
  room_id uuid primary key references public.chk_rooms(id) on delete cascade,
  fen text not null default 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
  active_color text not null default 'w' check (active_color in ('w','b')),
  white_time_ms integer not null default 600000 check (white_time_ms >= 0),
  black_time_ms integer not null default 600000 check (black_time_ms >= 0),
  clock_started_at timestamptz,
  version integer not null default 0,
  moves jsonb not null default '[]'::jsonb,
  draw_offer_by integer check (draw_offer_by in (1,2)),
  status text not null default 'waiting' check (status in ('waiting','playing','finished')),
  result text,
  updated_at timestamptz not null default now()
);
alter table private.chess_games enable row level security;
revoke all on private.chess_games from public, anon, authenticated;
grant select, insert, update, delete on private.chess_games to service_role;

CREATE OR REPLACE FUNCTION public.chess_commit_move(p_code text, p_token text, p_expected_version integer, p_expected_fen text, p_next_fen text, p_move jsonb, p_next_color text, p_finished boolean, p_result text, p_insufficient_material boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
declare
  r public.chk_rooms%rowtype;
  pl public.chk_players%rowtype;
  g private.chess_games%rowtype;
  elapsed_ms integer;
  remaining_ms integer;
  new_w integer;
  new_b integer;
  new_status text;
  new_result text;
  move_list jsonb;
  action_text text;
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code)) for update;
  if not found or r.game_type <> 'chess' then raise exception 'Chess room not found.'; end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid player session.'; end if;
  select * into g from private.chess_games where room_id=r.id for update;
  if g.status <> 'playing' then raise exception 'This game is not in progress.'; end if;
  if g.version <> p_expected_version or g.fen <> p_expected_fen then
    raise exception 'The board changed. Refresh before moving.';
  end if;
  if (g.active_color='w' and pl.seat<>1) or (g.active_color='b' and pl.seat<>2) then
    raise exception 'It is not your turn.';
  end if;
  if p_next_color not in ('w','b') or jsonb_typeof(p_move)<>'object' or length(coalesce(p_next_fen,''))<20 then
    raise exception 'Invalid move payload.';
  end if;
  elapsed_ms := greatest(0,floor(extract(epoch from (clock_timestamp()-g.clock_started_at))*1000)::integer);
  remaining_ms := case when g.active_color='w' then g.white_time_ms else g.black_time_ms end;
  if elapsed_ms >= remaining_ms then
    new_w := case when g.active_color='w' then 0 else g.white_time_ms end;
    new_b := case when g.active_color='b' then 0 else g.black_time_ms end;
    new_result := case when p_insufficient_material then 'draw' when g.active_color='w' then 'black' else 'white' end;
    update private.chess_games set white_time_ms=new_w,black_time_ms=new_b,status='finished',
      result=new_result,clock_started_at=null,version=version+1,updated_at=now()
      where room_id=r.id;
    update public.chk_rooms set status='finished',public_state=public_state || jsonb_build_object(
      'status','finished','result',new_result,'white_time_ms',new_w,'black_time_ms',new_b,
      'version',g.version+1,'last_action',case when new_result='draw' then 'Time expired. The game is drawn.' else initcap(new_result)||' wins on time.' end
    ) where id=r.id;
    return jsonb_build_object('status','finished','result',new_result,'reason','timeout');
  end if;
  new_w := case when g.active_color='w' then g.white_time_ms-elapsed_ms else g.white_time_ms end;
  new_b := case when g.active_color='b' then g.black_time_ms-elapsed_ms else g.black_time_ms end;
  new_status := case when p_finished then 'finished' else 'playing' end;
  new_result := case when p_finished then coalesce(nullif(p_result,''),'draw') else null end;
  move_list := g.moves || jsonb_build_array(p_move);
  update private.chess_games set fen=p_next_fen,active_color=p_next_color,
    white_time_ms=new_w,black_time_ms=new_b,clock_started_at=case when p_finished then null else clock_timestamp() end,
    version=version+1,moves=move_list,status=new_status,result=new_result,
    draw_offer_by=null,updated_at=now()
    where room_id=r.id;
  action_text := coalesce(p_move->>'san','Move played');
  update public.chk_rooms set status=case when p_finished then 'finished' else 'playing' end,
    public_state=public_state || jsonb_build_object(
      'fen',p_next_fen,'active_color',p_next_color,'white_time_ms',new_w,'black_time_ms',new_b,
      'version',g.version+1,'last_move',p_move,'draw_offer_by',null,
      'status',new_status,'result',new_result,
      'last_action',case when p_finished then coalesce(p_result,'Game finished.') else action_text end
    )
    where id=r.id;
  return jsonb_build_object('status',new_status,'result',new_result,'version',g.version+1);
end;
$function$


CREATE OR REPLACE FUNCTION public.chess_create_room(p_name text, p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
declare
  v_room_id uuid;
  v_code text;
  v_name text := trim(coalesce(p_name,''));
begin
  if length(v_name) < 1 or length(v_name) > 18 then
    raise exception 'Enter your nickname (1–18 characters).';
  end if;
  if length(coalesce(p_token,'')) < 32 then
    raise exception 'Invalid player session.';
  end if;
  loop
    v_code := upper(substr(md5(random()::text || clock_timestamp()::text || pg_backend_pid()::text),1,6));
    exit when not exists(select 1 from public.chk_rooms where code=v_code);
  end loop;
  insert into public.chk_rooms(code,status,public_state,game_type,max_players)
  values (
    v_code,'waiting',
    jsonb_build_object(
      'game_type','chess','fen','rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      'active_color','w','players',jsonb_build_array(jsonb_build_object('name',v_name,'seat',1)),
      'white_time_ms',600000,'black_time_ms',600000,'version',0,
      'last_action','Room created. Waiting for Black to join.'
    ),
    'chess',2
  ) returning id into v_room_id;
  insert into public.chk_players(room_id,token,name,seat)
  values(v_room_id,p_token,v_name,1);
  insert into private.chess_games(room_id) values(v_room_id);
  return jsonb_build_object('room_id',v_room_id,'code',v_code,'token',p_token,'seat',1,'game_type','chess');
end;
$function$


CREATE OR REPLACE FUNCTION public.chess_game_action(p_code text, p_token text, p_expected_version integer, p_action text, p_accept boolean DEFAULT false, p_claim_valid boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
declare
  r public.chk_rooms%rowtype;
  pl public.chk_players%rowtype;
  g private.chess_games%rowtype;
  new_result text;
  action_text text;
  new_status text := 'playing';
  new_offer integer;
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code)) for update;
  if not found or r.game_type <> 'chess' then raise exception 'Chess room not found.'; end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid player session.'; end if;
  select * into g from private.chess_games where room_id=r.id for update;
  if g.status <> 'playing' then raise exception 'This game is not in progress.'; end if;
  if g.version <> p_expected_version then raise exception 'The board changed. Refresh before continuing.'; end if;
  new_offer := g.draw_offer_by;
  if p_action='resign' then
    new_status := 'finished';
    new_result := case when pl.seat=1 then 'black' else 'white' end;
    action_text := pl.name || ' resigned. ' || initcap(new_result) || ' wins.';
  elsif p_action='offer_draw' then
    if g.draw_offer_by is not null then raise exception 'A draw offer is already pending.'; end if;
    if jsonb_array_length(g.moves)=0 then raise exception 'Make a move before offering a draw.'; end if;
    if (g.active_color='w' and pl.seat=1) or (g.active_color='b' and pl.seat=2) then
      raise exception 'Offer a draw after making your move.';
    end if;
    new_offer := pl.seat;
    action_text := pl.name || ' offered a draw.';
  elsif p_action='respond_draw' then
    if g.draw_offer_by is null or g.draw_offer_by=pl.seat then raise exception 'There is no opponent draw offer to answer.'; end if;
    if p_accept then
      new_status := 'finished'; new_result := 'draw'; action_text := 'Draw accepted.';
    else
      new_offer := null; action_text := pl.name || ' declined the draw.';
    end if;
  elsif p_action='claim_draw' then
    if (g.active_color='w' and pl.seat<>1) or (g.active_color='b' and pl.seat<>2) then
      raise exception 'A draw claim is only available on your turn.';
    end if;
    if not p_claim_valid then raise exception 'A draw cannot be claimed in this position.'; end if;
    new_status := 'finished'; new_result := 'draw'; action_text := pl.name || ' claimed a draw.';
  else
    raise exception 'Unknown Chess action.';
  end if;
  update private.chess_games set status=new_status,result=new_result,draw_offer_by=new_offer,
    clock_started_at=case when new_status='finished' then null else clock_started_at end,
    version=version+1,updated_at=now() where room_id=r.id;
  update public.chk_rooms set status=case when new_status='finished' then 'finished' else 'playing' end,
    public_state=public_state || jsonb_build_object(
      'status',new_status,'result',new_result,'draw_offer_by',new_offer,
      'version',g.version+1,'last_action',action_text
    ) where id=r.id;
  return jsonb_build_object('status',new_status,'result',new_result,'draw_offer_by',new_offer,'version',g.version+1);
end;
$function$


CREATE OR REPLACE FUNCTION public.chess_get_state(p_code text, p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
declare
  r public.chk_rooms%rowtype;
  pl public.chk_players%rowtype;
  g private.chess_games%rowtype;
  elapsed_ms integer := 0;
  w_ms integer;
  b_ms integer;
  expired boolean := false;
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code));
  if not found or r.game_type <> 'chess' then raise exception 'Chess room not found.'; end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid player session. Rejoin with the room code.'; end if;
  select * into g from private.chess_games where room_id=r.id;
  if not found then raise exception 'Chess game state is missing.'; end if;
  if g.status='playing' and g.clock_started_at is not null then
    elapsed_ms := greatest(0,floor(extract(epoch from (clock_timestamp()-g.clock_started_at))*1000)::integer);
  end if;
  w_ms := greatest(0,g.white_time_ms - case when g.active_color='w' and g.status='playing' then elapsed_ms else 0 end);
  b_ms := greatest(0,g.black_time_ms - case when g.active_color='b' and g.status='playing' then elapsed_ms else 0 end);
  expired := g.status='playing' and ((g.active_color='w' and w_ms=0) or (g.active_color='b' and b_ms=0));
  return jsonb_build_object(
    'room_id',r.id,'code',r.code,'status',g.status,'seat',pl.seat,'player_name',pl.name,
    'players',r.public_state->'players','fen',g.fen,'active_color',g.active_color,
    'white_time_ms',w_ms,'black_time_ms',b_ms,'clock_started_at',g.clock_started_at,
    'version',g.version,'moves',g.moves,'draw_offer_by',g.draw_offer_by,
    'result',g.result,'clock_expired',expired,'last_action',r.public_state->>'last_action'
  );
end;
$function$


CREATE OR REPLACE FUNCTION public.chess_join_room(p_code text, p_name text, p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
declare
  r public.chk_rooms%rowtype;
  v_name text := trim(coalesce(p_name,''));
  v_players jsonb;
  v_count integer;
begin
  if length(v_name) < 1 or length(v_name) > 18 then
    raise exception 'Enter your nickname (1–18 characters).';
  end if;
  if length(coalesce(p_token,'')) < 32 then
    raise exception 'Invalid player session.';
  end if;
  select * into r from public.chk_rooms where code=upper(trim(p_code)) for update;
  if not found or r.game_type <> 'chess' then
    raise exception 'Chess room not found.';
  end if;
  if r.status <> 'waiting' then
    raise exception 'This Chess room is already full or the game has started.';
  end if;
  select count(*) into v_count from public.chk_players where room_id=r.id;
  if v_count >= 2 then raise exception 'This Chess room is full.'; end if;
  insert into public.chk_players(room_id,token,name,seat)
  values(r.id,p_token,v_name,2);
  select coalesce(jsonb_agg(jsonb_build_object('name',name,'seat',seat) order by seat),'[]'::jsonb)
    into v_players from public.chk_players where room_id=r.id;
  update private.chess_games set status='playing',clock_started_at=clock_timestamp(),updated_at=now()
    where room_id=r.id;
  update public.chk_rooms
    set status='playing',
        public_state = r.public_state || jsonb_build_object(
          'players',v_players,'active_color','w','white_time_ms',600000,
          'black_time_ms',600000,'version',0,
          'last_action','Chess started! White to move.'
        )
    where id=r.id;
  return jsonb_build_object('room_id',r.id,'code',r.code,'token',p_token,'seat',2,'game_type','chess');
end;
$function$


CREATE OR REPLACE FUNCTION public.chess_timeout(p_code text, p_token text, p_expected_version integer, p_insufficient_material boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
declare
  r public.chk_rooms%rowtype;
  pl public.chk_players%rowtype;
  g private.chess_games%rowtype;
  elapsed_ms integer;
  remaining_ms integer;
  new_result text;
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code)) for update;
  if not found or r.game_type <> 'chess' then raise exception 'Chess room not found.'; end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid player session.'; end if;
  select * into g from private.chess_games where room_id=r.id for update;
  if g.status <> 'playing' or g.version <> p_expected_version then
    return jsonb_build_object('status',g.status,'version',g.version);
  end if;
  elapsed_ms := greatest(0,floor(extract(epoch from (clock_timestamp()-g.clock_started_at))*1000)::integer);
  remaining_ms := case when g.active_color='w' then g.white_time_ms else g.black_time_ms end;
  if elapsed_ms < remaining_ms then
    return jsonb_build_object('status','playing','version',g.version);
  end if;
  new_result := case when p_insufficient_material then 'draw' when g.active_color='w' then 'black' else 'white' end;
  update private.chess_games set
    white_time_ms=case when g.active_color='w' then 0 else g.white_time_ms end,
    black_time_ms=case when g.active_color='b' then 0 else g.black_time_ms end,
    status='finished',result=new_result,clock_started_at=null,version=version+1,updated_at=now()
    where room_id=r.id;
  update public.chk_rooms set status='finished',public_state=public_state || jsonb_build_object(
    'status','finished','result',new_result,'version',g.version+1,
    'white_time_ms',case when g.active_color='w' then 0 else g.white_time_ms end,
    'black_time_ms',case when g.active_color='b' then 0 else g.black_time_ms end,
    'last_action',case when new_result='draw' then 'Time expired. The game is drawn.' else initcap(new_result)||' wins on time.' end
  ) where id=r.id;
  return jsonb_build_object('status','finished','result',new_result,'version',g.version+1);
end;
$function$


revoke all on function public.chess_create_room(text,text) from public, anon, authenticated;
revoke all on function public.chess_join_room(text,text,text) from public, anon, authenticated;
revoke all on function public.chess_get_state(text,text) from public, anon, authenticated;
revoke all on function public.chess_commit_move(text,text,integer,text,text,jsonb,text,boolean,text,boolean) from public, anon, authenticated;
revoke all on function public.chess_timeout(text,text,integer,boolean) from public, anon, authenticated;
revoke all on function public.chess_game_action(text,text,integer,text,boolean,boolean) from public, anon, authenticated;
grant execute on function public.chess_create_room(text,text) to service_role;
grant execute on function public.chess_join_room(text,text,text) to service_role;
grant execute on function public.chess_get_state(text,text) to service_role;
grant execute on function public.chess_commit_move(text,text,integer,text,text,jsonb,text,boolean,text,boolean) to service_role;
grant execute on function public.chess_timeout(text,text,integer,boolean) to service_role;
grant execute on function public.chess_game_action(text,text,integer,text,boolean,boolean) to service_role;
