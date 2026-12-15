create or replace function private.domino_finish_round(p_room_id uuid,p_winner_seat integer,p_reason text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,private as $$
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
$$;

create or replace function public.domino_play_tile(p_code text,p_token text,p_tile_id text,p_end text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,private as $$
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
$$;

create or replace function public.domino_draw_tile(p_code text,p_token text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,private as $$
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
$$;

create or replace function public.domino_pass_turn(p_code text,p_token text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,private as $$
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
$$;
