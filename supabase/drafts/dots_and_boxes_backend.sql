-- DRAFT ONLY: Dots and Boxes multiplayer backend.
-- Apply to a dedicated Supabase development branch first. Do not run against production
-- until the migration history is reconciled and the complete room lifecycle is tested.

begin;

alter table public.chk_rooms
  drop constraint if exists chk_rooms_game_type_check;

alter table public.chk_rooms
  add constraint chk_rooms_game_type_check
  check (game_type = any (array['chkobba','rummy','chess','domino','kharbga','dots']::text[]));

create table if not exists private.dots_games (
  room_id uuid primary key references public.chk_rooms(id) on delete cascade,
  state jsonb not null,
  updated_at timestamptz not null default now()
);

alter table private.dots_games enable row level security;

create or replace function public.dots_create_room(
  p_name text,
  p_max_players integer default 2
) returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_room_id uuid;
  v_code text;
  v_token text;
  v_players jsonb;
  v_scores jsonb;
  v_boxes jsonb;
  v_state jsonb;
begin
  if length(trim(coalesce(p_name,''))) < 1 or length(trim(p_name)) > 18 then
    raise exception 'Enter a nickname (1–18 characters).';
  end if;
  if p_max_players not between 2 and 4 then
    raise exception 'Choose 2, 3, or 4 players.';
  end if;

  loop
    v_code := upper(substr(md5(random()::text || clock_timestamp()::text || pg_backend_pid()::text),1,6));
    exit when not exists(select 1 from public.chk_rooms r where r.code=v_code);
  end loop;
  v_token := replace(gen_random_uuid()::text || gen_random_uuid()::text,'-','');

  select jsonb_agg(0 order by n) into v_scores from generate_series(1,p_max_players) n;
  select jsonb_agg(null::jsonb order by n) into v_boxes from generate_series(1,16) n;
  v_players := jsonb_build_array(jsonb_build_object('name',trim(p_name),'seat',1));
  v_state := jsonb_build_object(
    'game','dots-and-boxes','board_size',4,'player_count',p_max_players,
    'version',0,'turn',1,'edges','{}'::jsonb,'edge_owners','{}'::jsonb,
    'boxes',v_boxes,'scores',v_scores,'winner_seats','[]'::jsonb,
    'last_move',null,'players',v_players
  );

  insert into public.chk_rooms(code,status,public_state,game_type,max_players)
  values(v_code,'waiting',v_state,'dots',p_max_players)
  returning id into v_room_id;

  insert into public.chk_players(room_id,token,name,seat)
  values(v_room_id,v_token,trim(p_name),1);

  insert into private.dots_games(room_id,state) values(v_room_id,v_state);
  return jsonb_build_object('room_id',v_room_id,'code',v_code,'token',v_token,
    'game_type','dots','max_players',p_max_players);
end;
$function$;

create or replace function public.dots_join_room(
  p_code text,
  p_name text
) returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  r public.chk_rooms%rowtype;
  v_token text;
  v_seat integer;
  v_players jsonb;
  v_state jsonb;
begin
  if length(trim(coalesce(p_name,''))) < 1 or length(trim(p_name)) > 18 then
    raise exception 'Enter a nickname (1–18 characters).';
  end if;

  select * into r from public.chk_rooms
  where code=upper(trim(p_code)) for update;
  if not found then raise exception 'Room code not found.'; end if;
  if r.game_type <> 'dots' then raise exception 'This is not a Dots and Boxes room.'; end if;
  if r.status <> 'waiting' then raise exception 'This room is already full or the game has started.'; end if;

  select state into v_state from private.dots_games where room_id=r.id for update;
  if not found then raise exception 'Game state is unavailable.'; end if;

  select count(*)+1 into v_seat from public.chk_players where room_id=r.id;
  if v_seat > r.max_players then raise exception 'This room is full.'; end if;

  v_token := replace(gen_random_uuid()::text || gen_random_uuid()::text,'-','');
  insert into public.chk_players(room_id,token,name,seat)
  values(r.id,v_token,trim(p_name),v_seat);

  select jsonb_agg(jsonb_build_object('name',name,'seat',seat) order by seat)
  into v_players from public.chk_players where room_id=r.id;

  v_state := jsonb_set(v_state,'{players}',coalesce(v_players,'[]'::jsonb),true);
  update private.dots_games set state=v_state,updated_at=now() where room_id=r.id;
  update public.chk_rooms
    set status=case when v_seat=r.max_players then 'playing' else 'waiting' end,
        public_state=v_state
    where id=r.id;

  return jsonb_build_object('room_id',r.id,'code',r.code,'token',v_token,
    'game_type','dots','max_players',r.max_players);
end;
$function$;

create or replace function public.dots_get_room(
  p_code text,
  p_token text
) returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  r public.chk_rooms%rowtype;
  pl public.chk_players%rowtype;
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code));
  if not found or r.game_type <> 'dots' then raise exception 'Dots and Boxes room not found.'; end if;

  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Your room session is invalid.'; end if;

  return jsonb_build_object(
    'code',r.code,'status',r.status,'game_type',r.game_type,
    'max_players',r.max_players,'public',r.public_state,'seat',pl.seat
  );
end;
$function$;

create or replace function public.dots_move(
  p_code text,
  p_token text,
  p_expected_version integer,
  p_orientation text,
  p_row integer,
  p_col integer
) returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  r public.chk_rooms%rowtype;
  pl public.chk_players%rowtype;
  v_state jsonb;
  v_edges jsonb;
  v_edge_owners jsonb;
  v_boxes jsonb;
  v_scores jsonb;
  v_edge_key text;
  v_top text;
  v_bottom text;
  v_left text;
  v_right text;
  v_box_row integer;
  v_box_col integer;
  v_box_index integer;
  v_min_row integer;
  v_max_row integer;
  v_min_col integer;
  v_max_col integer;
  v_completed integer := 0;
  v_owner integer;
  v_i integer;
  v_version integer;
  v_next_turn integer;
  v_max_score integer;
  v_winners jsonb;
  v_finished boolean;
  v_last_move jsonb;
begin
  select * into r from public.chk_rooms
    where code=upper(trim(p_code)) for update;
  if not found or r.game_type <> 'dots' then raise exception 'Dots and Boxes room not found.'; end if;

  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Your room session is invalid.'; end if;
  if r.status <> 'playing' then raise exception 'The game has not started or is already finished.'; end if;

  select state into v_state from private.dots_games where room_id=r.id for update;
  if not found then raise exception 'Game state is unavailable.'; end if;

  if p_expected_version is distinct from (v_state->>'version')::integer then
    raise exception 'The game changed. Refresh before moving.';
  end if;
  if pl.seat <> (v_state->>'turn')::integer then raise exception 'It is not your turn.'; end if;
  if p_orientation is null or p_orientation not in ('h','v') then raise exception 'Invalid edge orientation.'; end if;
  if p_row is null or p_col is null then raise exception 'Edge coordinates are required.'; end if;

  if p_orientation='h' then
    if p_row not between 0 and 4 or p_col not between 0 and 3 then raise exception 'Edge is outside the board.'; end if;
    v_min_row := greatest(0,p_row-1); v_max_row := least(3,p_row);
    v_min_col := p_col; v_max_col := p_col;
  else
    if p_row not between 0 and 3 or p_col not between 0 and 4 then raise exception 'Edge is outside the board.'; end if;
    v_min_row := p_row; v_max_row := p_row;
    v_min_col := greatest(0,p_col-1); v_max_col := least(3,p_col);
  end if;

  v_edge_key := p_orientation || ':' || p_row::text || ':' || p_col::text;
  v_edges := coalesce(v_state->'edges','{}'::jsonb);
  v_edge_owners := coalesce(v_state->'edge_owners','{}'::jsonb);
  if v_edges->v_edge_key = 'true'::jsonb then raise exception 'That edge has already been drawn.'; end if;
  v_edges := jsonb_set(v_edges,array[v_edge_key],'true'::jsonb,true);
  v_edge_owners := jsonb_set(v_edge_owners,array[v_edge_key],to_jsonb(pl.seat),true);

  v_boxes := v_state->'boxes';
  for v_box_row in v_min_row..v_max_row loop
    for v_box_col in v_min_col..v_max_col loop
      v_box_index := v_box_row*4+v_box_col;
      if v_boxes->v_box_index = 'null'::jsonb then
        v_top := 'h:'||v_box_row||':'||v_box_col;
        v_bottom := 'h:'||(v_box_row+1)||':'||v_box_col;
        v_left := 'v:'||v_box_row||':'||v_box_col;
        v_right := 'v:'||v_box_row||':'||(v_box_col+1);
        if v_edges->v_top='true'::jsonb and v_edges->v_bottom='true'::jsonb
          and v_edges->v_left='true'::jsonb and v_edges->v_right='true'::jsonb then
          v_boxes := jsonb_set(v_boxes,array[v_box_index::text],to_jsonb(pl.seat),false);
          v_completed := v_completed+1;
        end if;
      end if;
    end loop;
  end loop;

  select jsonb_agg(0 order by n) into v_scores from generate_series(1,r.max_players) n;
  for v_i in 0..15 loop
    if v_boxes->v_i <> 'null'::jsonb then
      v_owner := (v_boxes->>v_i)::integer;
      v_scores := jsonb_set(v_scores,array[(v_owner-1)::text],
        to_jsonb(coalesce((v_scores->>(v_owner-1))::integer,0)+1),false);
    end if;
  end loop;

  select not exists(
    select 1 from jsonb_array_elements(v_boxes) as b(value) where b.value='null'::jsonb
  ) into v_finished;
  select max(value::integer) into v_max_score from jsonb_array_elements_text(v_scores);
  if v_finished then
    select coalesce(jsonb_agg(s.seat order by s.seat),'[]'::jsonb) into v_winners
    from generate_series(1,r.max_players) as s(seat)
    where (v_scores->>(s.seat-1))::integer=v_max_score;
  else
    v_winners := '[]'::jsonb;
  end if;

  v_version := (v_state->>'version')::integer+1;
  v_next_turn := case when v_completed>0 then pl.seat
    when pl.seat>=r.max_players then 1 else pl.seat+1 end;
  v_last_move := jsonb_build_object('seat',pl.seat,'orientation',p_orientation,
    'row',p_row,'col',p_col,'boxes_completed',v_completed,'version',v_version);

  v_state := jsonb_set(v_state,'{edges}',v_edges,true);
  v_state := jsonb_set(v_state,'{edge_owners}',v_edge_owners,true);
  v_state := jsonb_set(v_state,'{boxes}',v_boxes,true);
  v_state := jsonb_set(v_state,'{scores}',v_scores,true);
  v_state := jsonb_set(v_state,'{version}',to_jsonb(v_version),true);
  v_state := jsonb_set(v_state,'{turn}',to_jsonb(v_next_turn),true);
  v_state := jsonb_set(v_state,'{winner_seats}',v_winners,true);
  v_state := jsonb_set(v_state,'{last_move}',v_last_move,true);

  update private.dots_games set state=v_state,updated_at=now() where room_id=r.id;
  update public.chk_rooms set public_state=v_state,
    status=case when v_finished then 'finished' else 'playing' end
    where id=r.id;

  return public.dots_get_room(p_code,p_token);
end;
$function$;

revoke all on function public.dots_create_room(text,integer) from public;
revoke all on function public.dots_join_room(text,text) from public;
revoke all on function public.dots_get_room(text,text) from public;
revoke all on function public.dots_move(text,text,integer,text,integer,integer) from public;

grant execute on function public.dots_create_room(text,integer) to anon,authenticated;
grant execute on function public.dots_join_room(text,text) to anon,authenticated;
grant execute on function public.dots_get_room(text,text) to anon,authenticated;
grant execute on function public.dots_move(text,text,integer,text,integer,integer) to anon,authenticated;

commit;
