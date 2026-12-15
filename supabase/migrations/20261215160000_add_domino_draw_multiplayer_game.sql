-- Domino Double-Six Draw game backend
-- Uses shared chk_rooms/chk_players metadata; hands and stock stay private.
alter table public.chk_rooms drop constraint if exists chk_rooms_game_type_check;
alter table public.chk_rooms add constraint chk_rooms_game_type_check
  check (game_type = any (array['chkobba'::text,'rummy'::text,'chess'::text,'domino'::text,'kharbga'::text]));

create table if not exists private.domino_games (
  room_id uuid primary key references public.chk_rooms(id) on delete cascade,
  state jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
alter table private.domino_games enable row level security;
revoke all on table private.domino_games from public, anon, authenticated;

CREATE OR REPLACE FUNCTION private.domino_has_playable(p_hand jsonb, p_left integer, p_right integer)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
  select exists (select 1 from jsonb_array_elements(coalesce(p_hand,'[]'::jsonb)) t
    where (t->>'a')::int in (p_left,p_right) or (t->>'b')::int in (p_left,p_right));
$function$


CREATE OR REPLACE FUNCTION private.domino_deal(p_max_players integer, p_scores jsonb, p_round integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
declare
  v_deck jsonb; v_hands jsonb := '[]'::jsonb; v_hand jsonb; v_remaining jsonb; v_boneyard jsonb;
  v_chain jsonb; v_starter jsonb; v_starter_seat integer; v_hand_size integer := case when p_max_players=4 then 6 else 7 end;
  v_dealt integer; v_turn integer; v_i integer; v_left integer; v_right integer;
begin
  select jsonb_agg(jsonb_build_object('id','d'||a||'-'||b,'a',a,'b',b) order by random())
    into v_deck from generate_series(0,6) a cross join generate_series(a,6) b;
  v_dealt:=v_hand_size*p_max_players;
  for v_i in 1..p_max_players loop
    select coalesce(jsonb_agg(e.value order by e.ord),'[]'::jsonb) into v_hand
    from jsonb_array_elements(v_deck) with ordinality e(value,ord)
    where e.ord<=v_dealt and mod(e.ord-1,p_max_players)=v_i-1;
    v_hands:=v_hands||jsonb_build_array(v_hand);
  end loop;
  select e.value,h.ord::integer into v_starter,v_starter_seat
  from jsonb_array_elements(v_hands) with ordinality h(hand,ord)
  cross join jsonb_array_elements(h.hand) e(value)
  order by case when (e.value->>'a')::int=(e.value->>'b')::int then 1 else 0 end desc,
    ((e.value->>'a')::int+(e.value->>'b')::int) desc,
    greatest((e.value->>'a')::int,(e.value->>'b')::int) desc limit 1;
  select coalesce(jsonb_agg(e.value order by e.ord),'[]'::jsonb) into v_remaining
  from jsonb_array_elements(v_hands->(v_starter_seat-1)) with ordinality e(value,ord)
  where e.value->>'id'<>v_starter->>'id';
  v_hands:=jsonb_set(v_hands,array[(v_starter_seat-1)::text],v_remaining);
  select coalesce(jsonb_agg(e.value order by e.ord),'[]'::jsonb) into v_boneyard
  from jsonb_array_elements(v_deck) with ordinality e(value,ord) where e.ord>v_dealt;
  v_left:=(v_starter->>'a')::integer; v_right:=(v_starter->>'b')::integer;
  v_chain:=jsonb_build_array(jsonb_build_object('id',v_starter->>'id','a',v_left,'b',v_right,
    'left_value',v_left,'right_value',v_right,'is_double',v_left=v_right,'player_seat',v_starter_seat));
  v_turn:=case when v_starter_seat>=p_max_players then 1 else v_starter_seat+1 end;
  return jsonb_build_object(
    'state',jsonb_build_object('hands',v_hands,'boneyard',v_boneyard,'chain',v_chain,'turn',v_turn,
      'scores',coalesce(p_scores,'[0,0,0,0]'::jsonb),'round',p_round,'pass_count',0,'version',0,'phase','playing'),
    'public',jsonb_build_object('chain',v_chain,'open_left',v_left,'open_right',v_right,'turn',v_turn,
      'scores',coalesce(p_scores,'[0,0,0,0]'::jsonb),'round',p_round,'stock_count',jsonb_array_length(v_boneyard),
      'phase','playing','version',0,'last_action','Round started. Highest double (or highest tile) opened the chain.')
  );
end;
$function$


CREATE OR REPLACE FUNCTION private.domino_finish_round(p_room_id uuid, p_winner_seat integer, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
declare
  r public.chk_rooms%rowtype; g jsonb; hands jsonb; scores jsonb; v_points integer:=0;
  v_old_score integer:=0; v_new_score integer; v_target integer; v_winner_name text;
  v_finished boolean:=false; v_i integer; v_hand_pips integer; v_min_pips integer;
  v_min_seats integer:=0; v_version integer; v_public jsonb; v_winner_seat integer;
begin
  select * into r from public.chk_rooms where id=p_room_id for update;
  select state into g from private.domino_games where room_id=p_room_id for update;
  hands:=g->'hands'; scores:=coalesce(g->'scores','[0,0,0,0]'::jsonb); v_winner_seat:=p_winner_seat;
  if v_winner_seat is null then
    v_min_pips:=null;
    for v_i in 0..r.max_players-1 loop
      select coalesce(sum((x.value->>'a')::int+(x.value->>'b')::int),0) into v_hand_pips
      from jsonb_array_elements(hands->v_i) x(value);
      if v_min_pips is null or v_hand_pips<v_min_pips then
        v_min_pips:=v_hand_pips; v_winner_seat:=v_i+1; v_min_seats:=1;
      elsif v_hand_pips=v_min_pips then v_min_seats:=v_min_seats+1;
      end if;
    end loop;
    if v_min_seats<>1 then v_winner_seat:=0; end if;
  end if;
  if coalesce(v_winner_seat,0)>0 then
    for v_i in 0..r.max_players-1 loop
      if v_i<>v_winner_seat-1 then
        select coalesce(sum((x.value->>'a')::int+(x.value->>'b')::int),0) into v_hand_pips
        from jsonb_array_elements(hands->v_i) x(value);
        v_points:=v_points+v_hand_pips;
      end if;
    end loop;
    v_old_score:=coalesce((scores->>(v_winner_seat-1))::int,0);
    v_new_score:=v_old_score+v_points;
    scores:=jsonb_set(scores,array[(v_winner_seat-1)::text],to_jsonb(v_new_score),true);
    select name into v_winner_name from public.chk_players where room_id=p_room_id and seat=v_winner_seat;
    v_target:=case when r.max_players=2 then 100 else 61 end; v_finished:=v_new_score>=v_target;
  end if;
  v_version:=coalesce((g->>'version')::int,0)+1;
  g:=jsonb_set(g,'{scores}',scores,true);
  g:=jsonb_set(g,'{phase}',to_jsonb('round_finished'::text),true);
  g:=jsonb_set(g,'{winner_seat}',to_jsonb(coalesce(v_winner_seat,0)),true);
  g:=jsonb_set(g,'{round_points}',to_jsonb(v_points),true);
  g:=jsonb_set(g,'{version}',to_jsonb(v_version),true);
  g:=jsonb_set(g,'{pass_count}',to_jsonb(r.max_players),true);
  v_public:=r.public_state||jsonb_build_object('scores',scores,'phase','round_finished','winner',v_winner_name,
    'winner_seat',coalesce(v_winner_seat,0),'round_points',v_points,
    'last_action',case when coalesce(v_winner_seat,0)>0
      then coalesce(v_winner_name,'A player')||' won the round ('||p_reason||') and scored '||v_points||' points.'
      else 'The round is blocked and tied. No points awarded.' end,'version',v_version);
  update private.domino_games set state=g,updated_at=now() where room_id=p_room_id;
  update public.chk_rooms set status=case when v_finished then 'finished' else 'playing' end,public_state=v_public where id=p_room_id;
  return v_public;
end;
$function$


CREATE OR REPLACE FUNCTION public.domino_create_room(p_name text, p_max_players integer DEFAULT 2)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
declare rid uuid; v_code text; tok text; v_name text:=trim(coalesce(p_name,''));
begin
  if length(v_name)<1 or length(v_name)>18 then raise exception 'Enter your nickname (1–18 characters).'; end if;
  if p_max_players not between 2 and 4 then raise exception 'Choose 2, 3, or 4 players.'; end if;
  loop
    v_code:=upper(substr(md5(random()::text||clock_timestamp()::text||pg_backend_pid()::text),1,6));
    exit when not exists(select 1 from public.chk_rooms where code=v_code);
  end loop;
  tok:=md5(random()::text||clock_timestamp()::text||pg_backend_pid()::text)||md5(random()::text||clock_timestamp()::text);
  insert into public.chk_rooms(code,status,game_type,max_players,public_state)
  values(v_code,'waiting','domino',p_max_players,jsonb_build_object('game_type','domino','max_players',p_max_players,
    'players',jsonb_build_array(jsonb_build_object('name',v_name,'seat',1)),'scores',jsonb_build_array(0,0,0,0),
    'turn',1,'phase','waiting','last_action','Domino room created. Waiting for players.')) returning id into rid;
  insert into public.chk_players(room_id,token,name,seat) values(rid,tok,v_name,1);
  return jsonb_build_object('room_id',rid,'code',v_code,'token',tok,'seat',1,'game_type','domino','max_players',p_max_players);
end;
$function$


CREATE OR REPLACE FUNCTION public.domino_join_room(p_code text, p_name text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
declare r public.chk_rooms%rowtype; tok text; v_name text:=trim(coalesce(p_name,'')); n integer; seat_no integer;
  players_json jsonb; deal jsonb; pub jsonb;
begin
  if length(v_name)<1 or length(v_name)>18 then raise exception 'Enter a nickname (1–18 characters).'; end if;
  select * into r from public.chk_rooms where code=upper(trim(p_code)) for update;
  if not found or r.game_type<>'domino' then raise exception 'Domino room not found.'; end if;
  if r.status<>'waiting' then raise exception 'This Domino room is already full or started.'; end if;
  select count(*) into n from public.chk_players where room_id=r.id;
  if n>=r.max_players then raise exception 'This Domino room is full.'; end if;
  seat_no:=n+1;
  tok:=md5(random()::text||clock_timestamp()::text||pg_backend_pid()::text)||md5(random()::text||clock_timestamp()::text);
  insert into public.chk_players(room_id,token,name,seat) values(r.id,tok,v_name,seat_no);
  select coalesce(jsonb_agg(jsonb_build_object('name',name,'seat',seat) order by seat),'[]'::jsonb)
    into players_json from public.chk_players where room_id=r.id;
  if seat_no=r.max_players then
    deal:=private.domino_deal(r.max_players,r.public_state->'scores',1);
    insert into private.domino_games(room_id,state) values(r.id,deal->'state');
    pub:=deal->'public'||jsonb_build_object('players',players_json,'game_type','domino','max_players',r.max_players);
    update public.chk_rooms set status='playing',public_state=pub where id=r.id;
  else
    update public.chk_rooms set public_state=r.public_state||jsonb_build_object('players',players_json,
      'last_action',v_name||' joined. Waiting for '||(r.max_players-seat_no)||' more player(s).') where id=r.id;
  end if;
  return jsonb_build_object('room_id',r.id,'code',r.code,'token',tok,'seat',seat_no,'game_type','domino','max_players',r.max_players);
end;
$function$


CREATE OR REPLACE FUNCTION public.domino_get_room(p_code text, p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
declare r public.chk_rooms%rowtype; pl public.chk_players%rowtype; g jsonb;
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code));
  if not found or r.game_type<>'domino' then raise exception 'Domino room not found.'; end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid player session. Rejoin with the room code.'; end if;
  select state into g from private.domino_games where room_id=r.id;
  return jsonb_build_object('code',r.code,'status',r.status,'game_type','domino','max_players',r.max_players,
    'public',r.public_state,'seat',pl.seat,
    'my_hand',case when g is null then '[]'::jsonb else coalesce(g->'hands'->(pl.seat-1),'[]'::jsonb) end,
    'deck_count',case when g is null then 0 else jsonb_array_length(coalesce(g->'boneyard','[]'::jsonb)) end,
    'version',coalesce((g->>'version')::int,0));
end;
$function$


CREATE OR REPLACE FUNCTION public.domino_play_tile(p_code text, p_token text, p_tile_id text, p_end text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
declare
  r public.chk_rooms%rowtype; pl public.chk_players%rowtype; g jsonb; hands jsonb; hand jsonb;
  tile jsonb; new_tile jsonb; chain jsonb; pub jsonb; seat_idx integer; next_turn integer;
  left_open integer; right_open integer; a integer; b integer; oriented_left integer; oriented_right integer; v_version integer;
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code)) for update;
  if not found or r.game_type<>'domino' then raise exception 'Domino room not found.'; end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid player session.'; end if;
  if r.status<>'playing' then raise exception 'The game is not in progress.'; end if;
  select state into g from private.domino_games where room_id=r.id for update;
  if g->>'phase'<>'playing' or (g->>'turn')::int<>pl.seat then raise exception 'It is not your turn.'; end if;
  if p_end not in ('left','right') then raise exception 'Choose the left or right end.'; end if;
  seat_idx:=pl.seat-1; hands:=g->'hands'; hand:=hands->seat_idx;
  select value into tile from jsonb_array_elements(hand) where value->>'id'=p_tile_id;
  if tile is null then raise exception 'That tile is not in your hand.'; end if;
  left_open:=(r.public_state->>'open_left')::int; right_open:=(r.public_state->>'open_right')::int;
  a:=(tile->>'a')::int; b:=(tile->>'b')::int;
  if p_end='right' then
    if a=right_open then oriented_left:=a; oriented_right:=b;
    elsif b=right_open then oriented_left:=b; oriented_right:=a;
    else raise exception 'This tile does not match the right end.'; end if;
  else
    if a=left_open then oriented_left:=b; oriented_right:=a;
    elsif b=left_open then oriented_left:=a; oriented_right:=b;
    else raise exception 'This tile does not match the left end.'; end if;
  end if;
  new_tile:=jsonb_build_object('id',p_tile_id,'a',a,'b',b,'left_value',oriented_left,
    'right_value',oriented_right,'is_double',a=b,'player_seat',pl.seat);
  select coalesce(jsonb_agg(e.value order by e.ord),'[]'::jsonb) into hand
  from jsonb_array_elements(hand) with ordinality e(value,ord) where e.value->>'id'<>p_tile_id;
  hands:=jsonb_set(hands,array[seat_idx::text],hand); chain:=g->'chain';
  if p_end='right' then chain:=chain||jsonb_build_array(new_tile); right_open:=oriented_right;
  else chain:=jsonb_build_array(new_tile)||chain; left_open:=oriented_left; end if;
  v_version:=coalesce((g->>'version')::int,0)+1;
  g:=jsonb_set(g,'{hands}',hands,true); g:=jsonb_set(g,'{chain}',chain,true);
  g:=jsonb_set(g,'{pass_count}','0'::jsonb,true); g:=jsonb_set(g,'{version}',to_jsonb(v_version),true);
  if jsonb_array_length(hand)=0 then
    update private.domino_games set state=g,updated_at=now() where room_id=r.id;
    update public.chk_rooms set public_state=public_state||jsonb_build_object('chain',chain,'open_left',left_open,
      'open_right',right_open,'last_action',pl.name||' emptied their hand!','version',v_version) where id=r.id;
    perform private.domino_finish_round(r.id,pl.seat,'empty hand');
  else
    next_turn:=case when pl.seat>=r.max_players then 1 else pl.seat+1 end;
    g:=jsonb_set(g,'{turn}',to_jsonb(next_turn),true);
    pub:=r.public_state||jsonb_build_object('chain',chain,'open_left',left_open,'open_right',right_open,
      'turn',next_turn,'phase','playing','version',v_version,'last_action',pl.name||' played a tile.');
    update private.domino_games set state=g,updated_at=now() where room_id=r.id;
    update public.chk_rooms set public_state=pub where id=r.id;
  end if;
  return public.domino_get_room(p_code,p_token);
end;
$function$


CREATE OR REPLACE FUNCTION public.domino_draw_tile(p_code text, p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
declare r public.chk_rooms%rowtype; pl public.chk_players%rowtype; g jsonb; hands jsonb; hand jsonb;
  stock jsonb; drawn jsonb; seat_idx integer; left_open integer; right_open integer; v_version integer;
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code)) for update;
  if not found or r.game_type<>'domino' then raise exception 'Domino room not found.'; end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid player session.'; end if;
  if r.status<>'playing' then raise exception 'The game is not in progress.'; end if;
  select state into g from private.domino_games where room_id=r.id for update;
  if (g->>'turn')::int<>pl.seat or g->>'phase'<>'playing' then raise exception 'It is not your turn.'; end if;
  seat_idx:=pl.seat-1; hands:=g->'hands'; hand:=hands->seat_idx;
  left_open:=(r.public_state->>'open_left')::int; right_open:=(r.public_state->>'open_right')::int;
  if private.domino_has_playable(hand,left_open,right_open) then raise exception 'You already have a playable tile.'; end if;
  stock:=coalesce(g->'boneyard','[]'::jsonb);
  if jsonb_array_length(stock)<=2 then raise exception 'Only two tiles remain in the stock. You must pass.'; end if;
  drawn:=stock->(jsonb_array_length(stock)-1);
  select coalesce(jsonb_agg(e.value order by e.ord),'[]'::jsonb) into stock
  from jsonb_array_elements(stock) with ordinality e(value,ord) where e.ord<jsonb_array_length(g->'boneyard');
  hand:=hand||jsonb_build_array(drawn); hands:=jsonb_set(hands,array[seat_idx::text],hand);
  v_version:=coalesce((g->>'version')::int,0)+1;
  g:=jsonb_set(g,'{hands}',hands,true); g:=jsonb_set(g,'{boneyard}',stock,true);
  g:=jsonb_set(g,'{version}',to_jsonb(v_version),true);
  update private.domino_games set state=g,updated_at=now() where room_id=r.id;
  update public.chk_rooms set public_state=public_state||jsonb_build_object('stock_count',jsonb_array_length(stock),
    'version',v_version,'last_action',pl.name||' drew a tile.') where id=r.id;
  return public.domino_get_room(p_code,p_token);
end;
$function$


CREATE OR REPLACE FUNCTION public.domino_pass_turn(p_code text, p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
declare r public.chk_rooms%rowtype; pl public.chk_players%rowtype; g jsonb; hand jsonb; stock jsonb;
  left_open integer; right_open integer; next_turn integer; pass_count integer; v_version integer;
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code)) for update;
  if not found or r.game_type<>'domino' then raise exception 'Domino room not found.'; end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid player session.'; end if;
  if r.status<>'playing' then raise exception 'The game is not in progress.'; end if;
  select state into g from private.domino_games where room_id=r.id for update;
  if (g->>'turn')::int<>pl.seat or g->>'phase'<>'playing' then raise exception 'It is not your turn.'; end if;
  hand:=g->'hands'->(pl.seat-1); stock:=coalesce(g->'boneyard','[]'::jsonb);
  left_open:=(r.public_state->>'open_left')::int; right_open:=(r.public_state->>'open_right')::int;
  if private.domino_has_playable(hand,left_open,right_open) then raise exception 'You have a playable tile and cannot pass.'; end if;
  if jsonb_array_length(stock)>2 then raise exception 'Draw from the stock before passing.'; end if;
  pass_count:=coalesce((g->>'pass_count')::int,0)+1; v_version:=coalesce((g->>'version')::int,0)+1;
  g:=jsonb_set(g,'{pass_count}',to_jsonb(pass_count),true); g:=jsonb_set(g,'{version}',to_jsonb(v_version),true);
  if pass_count>=r.max_players then
    update private.domino_games set state=g,updated_at=now() where room_id=r.id;
    perform private.domino_finish_round(r.id,null,'blocked game');
  else
    next_turn:=case when pl.seat>=r.max_players then 1 else pl.seat+1 end;
    g:=jsonb_set(g,'{turn}',to_jsonb(next_turn),true);
    update private.domino_games set state=g,updated_at=now() where room_id=r.id;
    update public.chk_rooms set public_state=public_state||jsonb_build_object('turn',next_turn,'version',v_version,
      'last_action',pl.name||' passed.') where id=r.id;
  end if;
  return public.domino_get_room(p_code,p_token);
end;
$function$


CREATE OR REPLACE FUNCTION public.domino_next_round(p_code text, p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
declare r public.chk_rooms%rowtype; pl public.chk_players%rowtype; g jsonb; deal jsonb; pub jsonb;
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code)) for update;
  if not found or r.game_type<>'domino' then raise exception 'Domino room not found.'; end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid player session.'; end if;
  if r.status<>'playing' then raise exception 'The match is finished.'; end if;
  select state into g from private.domino_games where room_id=r.id for update;
  if g->>'phase'<>'round_finished' then raise exception 'The current round is not finished.'; end if;
  deal:=private.domino_deal(r.max_players,g->'scores',coalesce((g->>'round')::int,1)+1);
  pub:=deal->'public'||jsonb_build_object('players',r.public_state->'players','game_type','domino','max_players',r.max_players);
  update private.domino_games set state=deal->'state',updated_at=now() where room_id=r.id;
  update public.chk_rooms set status='playing',public_state=pub where id=r.id;
  return public.domino_get_room(p_code,p_token);
end;
$function$

revoke all on function public.domino_create_room(text,integer) from public;
revoke all on function public.domino_join_room(text,text) from public;
revoke all on function public.domino_get_room(text,text) from public;
revoke all on function public.domino_play_tile(text,text,text,text) from public;
revoke all on function public.domino_draw_tile(text,text) from public;
revoke all on function public.domino_pass_turn(text,text) from public;
revoke all on function public.domino_next_round(text,text) from public;
grant execute on function public.domino_create_room(text,integer) to anon,authenticated;
grant execute on function public.domino_join_room(text,text) to anon,authenticated;
grant execute on function public.domino_get_room(text,text) to anon,authenticated;
grant execute on function public.domino_play_tile(text,text,text,text) to anon,authenticated;
grant execute on function public.domino_draw_tile(text,text) to anon,authenticated;
grant execute on function public.domino_pass_turn(text,text) to anon,authenticated;
grant execute on function public.domino_next_round(text,text) to anon,authenticated;
revoke all on function private.domino_has_playable(jsonb,integer,integer) from public,anon,authenticated;
revoke all on function private.domino_deal(integer,jsonb,integer) from public,anon,authenticated;
revoke all on function private.domino_finish_round(uuid,integer,text) from public,anon,authenticated;
