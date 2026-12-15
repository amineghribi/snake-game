-- Kharbga 7x7 multiplayer mode
-- Existing Chkobba/Rummy tables and room-code system are reused.

alter table public.chk_rooms drop constraint if exists chk_rooms_game_type_check;
alter table public.chk_rooms add constraint chk_rooms_game_type_check
  check (game_type = any (array['chkobba','rummy','chess','domino','kharbga']::text[]));

create or replace function public.kharbga_cell(p_board jsonb, p_row integer, p_col integer)
returns integer language sql immutable set search_path = public, pg_temp
as $$
  select coalesce((p_board -> ((p_row * 7) + p_col))::text::integer, 0);
$$;

create or replace function public.kharbga_set_cell(p_board jsonb, p_row integer, p_col integer, p_value integer)
returns jsonb language sql immutable set search_path = public, pg_temp
as $$
  select jsonb_set(p_board, array[((p_row * 7) + p_col)::text], to_jsonb(p_value), false);
$$;

create or replace function public.kharbga_has_legal_move(p_board jsonb, p_seat integer)
returns boolean language plpgsql immutable set search_path = public, pg_temp
as $$
declare r integer; c integer; nr integer; nc integer; d record;
begin
  for r in 0..6 loop
    for c in 0..6 loop
      if public.kharbga_cell(p_board,r,c)=p_seat then
        for d in select * from (values (1,0),(-1,0),(0,1),(0,-1)) as dirs(dr,dc) loop
          nr:=r+d.dr; nc:=c+d.dc;
          if nr between 0 and 6 and nc between 0 and 6
             and public.kharbga_cell(p_board,nr,nc)=0 then return true; end if;
        end loop;
      end if;
    end loop;
  end loop;
  return false;
end;
$$;

create or replace function public.kharbga_has_capture(p_board jsonb, p_seat integer, p_row integer, p_col integer)
returns boolean language plpgsql immutable set search_path = public, pg_temp
as $$
declare d record; step_no integer; nr integer; nc integer; v integer; seen_enemy boolean;
begin
  for d in select * from (values (1,0),(-1,0),(0,1),(0,-1)) as dirs(dr,dc) loop
    seen_enemy:=false;
    for step_no in 1..4 loop
      nr:=p_row+d.dr*step_no; nc:=p_col+d.dc*step_no;
      if nr not between 0 and 6 or nc not between 0 and 6 then exit; end if;
      v:=public.kharbga_cell(p_board,nr,nc);
      if v=3-p_seat and step_no<=3 then seen_enemy:=true;
      elsif v=p_seat and seen_enemy then return true;
      else exit;
      end if;
    end loop;
  end loop;
  return false;
end;
$$;

create or replace function public.kharbga_create_room(p_name text)
returns jsonb language plpgsql security definer set search_path = public, pg_temp
as $$
declare rid uuid; v_code text; tok text; empty_board jsonb;
begin
  if length(trim(coalesce(p_name,''))) < 1 or length(p_name) > 18 then
    raise exception 'Enter your nickname (1–18 characters).';
  end if;
  empty_board := (select jsonb_agg(0 order by n) from generate_series(0,48) n);
  loop
    v_code := upper(substr(md5(random()::text || clock_timestamp()::text || pg_backend_pid()::text),1,6));
    exit when not exists(select 1 from public.chk_rooms r where r.code=v_code);
  end loop;
  tok := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  insert into public.chk_rooms(code,status,public_state,game_type,max_players)
  values(v_code,'waiting',jsonb_build_object(
    'board',empty_board,'phase','placement','turn',1,'placed',jsonb_build_array(0,0),
    'players',jsonb_build_array(jsonb_build_object('name',trim(p_name),'seat',1)),
    'move_count',0,'captures',jsonb_build_array(0,0),'last_action','Room created. Waiting for the second player.',
    'exchange',jsonb_build_object('status','none')
  ),'kharbga',2) returning id into rid;
  insert into public.chk_players(room_id,token,name,seat) values(rid,tok,trim(p_name),1);
  insert into public.chk_private_games(room_id,state) values(rid,jsonb_build_object(
    'board',empty_board,'phase','placement','turn',1,'placed',jsonb_build_array(0,0),
    'players',jsonb_build_array(jsonb_build_object('name',trim(p_name),'seat',1)),
    'move_count',0,'captures',jsonb_build_array(0,0),'last_action','Room created. Waiting for the second player.',
    'exchange',jsonb_build_object('status','none'),'winner',null,'chain_from',null
  ));
  return jsonb_build_object('room_id',rid,'code',v_code,'token',tok,'game_type','kharbga');
end;
$$;

create or replace function public.kharbga_join_room(p_code text, p_name text)
returns jsonb language plpgsql security definer set search_path = public, pg_temp
as $$
declare r public.chk_rooms%rowtype; tok text; g jsonb; players jsonb;
begin
  if length(trim(coalesce(p_name,''))) < 1 or length(p_name) > 18 then raise exception 'Enter a nickname (1–18 characters).'; end if;
  select * into r from public.chk_rooms where code=upper(trim(p_code)) for update;
  if not found or r.game_type <> 'kharbga' then raise exception 'Kharbga room not found.'; end if;
  if r.status <> 'waiting' then raise exception 'This room is already full or the game has started.'; end if;
  if exists(select 1 from public.chk_players where room_id=r.id and seat=2) then raise exception 'This room is full.'; end if;
  tok := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  insert into public.chk_players(room_id,token,name,seat) values(r.id,tok,trim(p_name),2);
  select state into g from public.chk_private_games where room_id=r.id for update;
  players := jsonb_build_array(g->'players'->0,jsonb_build_object('name',trim(p_name),'seat',2));
  g := jsonb_set(g,array['players'],players);
  g := jsonb_set(g,array['last_action'],to_jsonb('Both players are ready. Attacker places first.'::text));
  update public.chk_private_games set state=g where room_id=r.id;
  update public.chk_rooms set status='playing',public_state=(g - 'winner' - 'chain_from') where id=r.id;
  return jsonb_build_object('room_id',r.id,'code',r.code,'token',tok,'game_type','kharbga');
end;
$$;

create or replace function public.kharbga_get_room(p_code text, p_token text)
returns jsonb language plpgsql security definer set search_path = public, pg_temp
as $$
declare r public.chk_rooms%rowtype; pl public.chk_players%rowtype; g jsonb;
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code)) and game_type='kharbga';
  if not found then raise exception 'Kharbga room not found.'; end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Your room session is invalid. Rejoin with the room code.'; end if;
  select state into g from public.chk_private_games where room_id=r.id;
  return jsonb_build_object('code',r.code,'status',r.status,'public',r.public_state,'seat',pl.seat,
    'game_state',g);
end;
$$;

create or replace function public.kharbga_place_piece(p_code text,p_token text,p_row integer,p_col integer)
returns jsonb language plpgsql security definer set search_path = public, pg_temp
as $$
declare r public.chk_rooms%rowtype; pl public.chk_players%rowtype; g jsonb; b jsonb; placed jsonb; n1 integer; n2 integer; next_turn integer; total integer;
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code)) and game_type='kharbga' for update;
  if not found then raise exception 'Kharbga room not found.'; end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid player session.'; end if;
  select state into g from public.chk_private_games where room_id=r.id for update;
  if r.status<>'playing' or g->>'phase'<>'placement' then raise exception 'Piece placement is closed.'; end if;
  if (g->>'turn')::integer<>pl.seat then raise exception 'It is not your turn.'; end if;
  if p_row not between 0 and 6 or p_col not between 0 and 6 then raise exception 'Invalid board position.'; end if;
  if p_row=3 and p_col=3 then raise exception 'The central Malha must remain empty.'; end if;
  b:=g->'board';
  if public.kharbga_cell(b,p_row,p_col)<>0 then raise exception 'That cell is already occupied.'; end if;
  b:=public.kharbga_set_cell(b,p_row,p_col,pl.seat);
  placed:=g->'placed';
  if pl.seat=1 then placed:=jsonb_set(placed,array['0'],to_jsonb((placed->>0)::integer+1));
  else placed:=jsonb_set(placed,array['1'],to_jsonb((placed->>1)::integer+1)); end if;
  n1:=(placed->>0)::integer; n2:=(placed->>1)::integer; total:=n1+n2;
  next_turn:=3-pl.seat;
  g:=jsonb_set(g,array['board'],b); g:=jsonb_set(g,array['placed'],placed);
  if total=48 then g:=jsonb_set(g,array['phase'],to_jsonb('movement'::text)); next_turn:=1;
    g:=jsonb_set(g,array['last_action'],to_jsonb('All 48 pieces are placed. Attacker moves first.'::text));
  else g:=jsonb_set(g,array['last_action'],to_jsonb('Player '||pl.seat||' placed a piece.'::text)); end if;
  g:=jsonb_set(g,array['turn'],to_jsonb(next_turn));
  update public.chk_private_games set state=g where room_id=r.id;
  update public.chk_rooms set public_state=(g - 'winner' - 'chain_from') where id=r.id;
  return jsonb_build_object('code',r.code,'status',r.status,'public',r.public_state,'seat',pl.seat,'game_state',g - 'winner' - 'chain_from');
end;
$$;

create or replace function public.kharbga_move_piece(p_code text,p_token text,p_from_row integer,p_from_col integer,p_to_row integer,p_to_col integer)
returns jsonb language plpgsql security definer set search_path = public, pg_temp
as $$
declare r public.chk_rooms%rowtype; pl public.chk_players%rowtype; g jsonb; b jsonb; v integer; dr integer; dc integer; step_no integer; nr integer; nc integer; captured jsonb:='[]'::jsonb; cap_count integer:=0; d record; cell integer; next_turn integer; move_count integer; opp_count integer; own_count integer; winner integer; more_capture boolean:=false; chain jsonb;
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code)) and game_type='kharbga' for update;
  if not found then raise exception 'Kharbga room not found.'; end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid player session.'; end if;
  select state into g from public.chk_private_games where room_id=r.id for update;
  if r.status<>'playing' or g->>'phase'<>'movement' then raise exception 'The game is not in movement phase.'; end if;
  if (g->>'turn')::integer<>pl.seat then raise exception 'It is not your turn.'; end if;
  if coalesce(g->'exchange'->>'status','none')<>'none' then raise exception 'Complete the exchange protocol before moving.'; end if;
  if p_from_row is null or p_from_col is null or p_to_row is null or p_to_col is null or p_from_row not between 0 and 6 or p_from_col not between 0 and 6 or p_to_row not between 0 and 6 or p_to_col not between 0 and 6 then raise exception 'Invalid board position.'; end if;
  if abs(p_from_row-p_to_row)+abs(p_from_col-p_to_col)<>1 then raise exception 'Move one cell horizontally or vertically.'; end if;
  b:=g->'board';
  if public.kharbga_cell(b,p_from_row,p_from_col)<>pl.seat then raise exception 'Select one of your own pieces.'; end if;
  if public.kharbga_cell(b,p_to_row,p_to_col)<>0 then raise exception 'The destination cell is occupied.'; end if;
  chain:=g->'chain_from';
  if chain is not null and chain<>'null'::jsonb then
    if (chain->>0)::integer<>p_from_row or (chain->>1)::integer<>p_from_col then raise exception 'Continue the capture with the same piece.'; end if;
  end if;
  b:=public.kharbga_set_cell(b,p_from_row,p_from_col,0);
  b:=public.kharbga_set_cell(b,p_to_row,p_to_col,pl.seat);
  for d in select * from (values (1,0),(-1,0),(0,1),(0,-1)) as dirs(dr,dc) loop
    captured:='[]'::jsonb;
    for step_no in 1..4 loop
      nr:=p_to_row+d.dr*step_no; nc:=p_to_col+d.dc*step_no;
      if nr not between 0 and 6 or nc not between 0 and 6 then exit; end if;
      cell:=public.kharbga_cell(b,nr,nc);
      if cell=3-pl.seat and step_no<=3 then
        captured:=captured||jsonb_build_array(jsonb_build_array(nr,nc));
      elsif cell=pl.seat and jsonb_array_length(captured)>0 then
        for v in 0..jsonb_array_length(captured)-1 loop
          b:=public.kharbga_set_cell(b,(captured->v->>0)::integer,(captured->v->>1)::integer,0);
          cap_count:=cap_count+1;
        end loop;
        exit;
      else exit;
      end if;
    end loop;
  end loop;
  if cap_count>0 then
    for d in select * from (values (1,0),(-1,0),(0,1),(0,-1)) as dirs(dr,dc) loop
      nr:=p_to_row+d.dr; nc:=p_to_col+d.dc;
      if nr between 0 and 6 and nc between 0 and 6 and public.kharbga_cell(b,nr,nc)=0
         and public.kharbga_has_capture(public.kharbga_set_cell(public.kharbga_set_cell(b,p_to_row,p_to_col,0),nr,nc,pl.seat),pl.seat,nr,nc) then
        more_capture:=true; exit;
      end if;
    end loop;
  end if;
  move_count:=coalesce((g->>'move_count')::integer,0)+1;
  g:=jsonb_set(g,array['board'],b); g:=jsonb_set(g,array['move_count'],to_jsonb(move_count));
  g:=jsonb_set(g,array['captures',(pl.seat-1)::text],to_jsonb(coalesce((g->'captures'->>(pl.seat-1))::integer,0)+cap_count),true);
  if more_capture then
    g:=jsonb_set(g,array['chain_from'],jsonb_build_array(p_to_row,p_to_col));
    next_turn:=pl.seat;
    g:=jsonb_set(g,array['last_action'],to_jsonb('Capture! Continue moving the same piece.'::text));
  else
    g:=g-'chain_from'; next_turn:=3-pl.seat;
    g:=jsonb_set(g,array['last_action'],to_jsonb(case when cap_count>0 then 'Captured '||cap_count||' piece(s).' else 'Piece moved.' end));
  end if;
  select count(*) into opp_count from generate_series(0,48) n where public.kharbga_cell(b,n/7,n%7)=3-pl.seat;
  select count(*) into own_count from generate_series(0,48) n where public.kharbga_cell(b,n/7,n%7)=pl.seat;
  if opp_count=0 then winner:=pl.seat;
  elsif pl.seat=1 and move_count=1 and not public.kharbga_has_legal_move(b,2) then winner:=2;
  elsif not more_capture and not public.kharbga_has_legal_move(b,next_turn) then winner:=pl.seat;
  else winner:=null; end if;
  g:=jsonb_set(g,array['turn'],to_jsonb(next_turn));
  if winner is not null then
    g:=jsonb_set(g,array['winner'],to_jsonb(winner));
    g:=jsonb_set(g,array['last_action'],to_jsonb('Player '||winner||' wins!'::text));
    update public.chk_rooms set status='finished' where id=r.id;
  end if;
  update public.chk_private_games set state=g where room_id=r.id;
  update public.chk_rooms set public_state=(g - 'winner' - 'chain_from') where id=r.id;
  return jsonb_build_object('code',r.code,'status',case when winner is null then 'playing' else 'finished' end,
    'public',g - 'winner' - 'chain_from','seat',pl.seat,'game_state',g - 'winner' - 'chain_from');
end;
$$;

create or replace function public.kharbga_exchange(p_code text,p_token text,p_action text,p_row integer default null,p_col integer default null)
returns jsonb language plpgsql security definer set search_path = public, pg_temp
as $$
declare r public.chk_rooms%rowtype; pl public.chk_players%rowtype; g jsonb; b jsonb; ex jsonb; v integer; first_piece jsonb; defender_piece jsonb; winner integer:=null; n1 integer; n2 integer;
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code)) and game_type='kharbga' for update;
  if not found then raise exception 'Kharbga room not found.'; end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid player session.'; end if;
  select state into g from public.chk_private_games where room_id=r.id for update;
  if r.status<>'playing' or g->>'phase'<>'movement' then raise exception 'Exchange is only available during movement.'; end if;
  if (g->>'turn')::integer<>pl.seat then raise exception 'It is not your turn.'; end if;
  if g->'chain_from' is not null and g->'chain_from'<>'null'::jsonb then raise exception 'Finish the capture continuation before requesting an exchange.'; end if;
  b:=g->'board'; ex:=coalesce(g->'exchange',jsonb_build_object('status','none'));
  if p_action='request' then
    if pl.seat<>2 or ex->>'status'<>'none' then raise exception 'Only the defender can request an exchange on their turn.'; end if;
    if p_row not between 0 and 6 or p_col not between 0 and 6 or public.kharbga_cell(b,p_row,p_col)<>2 then raise exception 'Select one of your own pieces to exchange.'; end if;
    ex:=jsonb_build_object('status','requested','defender_piece',jsonb_build_array(p_row,p_col));
    g:=jsonb_set(g,array['exchange'],ex); g:=jsonb_set(g,array['turn'],to_jsonb(1));
    g:=jsonb_set(g,array['last_action'],to_jsonb('Defender requested an exchange. Attacker: offer the first piece.'::text));
  elsif p_action='offer_first' then
    if pl.seat<>1 or ex->>'status'<>'requested' then raise exception 'No exchange request is waiting.'; end if;
    if p_row not between 0 and 6 or p_col not between 0 and 6 or public.kharbga_cell(b,p_row,p_col)<>1 then raise exception 'Select one of your own pieces.'; end if;
    ex:=ex||jsonb_build_object('status','first_offered','first_piece',jsonb_build_array(p_row,p_col));
    g:=jsonb_set(g,array['exchange'],ex); g:=jsonb_set(g,array['turn'],to_jsonb(2));
    g:=jsonb_set(g,array['last_action'],to_jsonb('Attacker offered the first piece. Defender: confirm or decline.'::text));
  elsif p_action='confirm' or p_action='decline' then
    if pl.seat<>2 or ex->>'status'<>'first_offered' then raise exception 'There is no first offer to respond to.'; end if;
    if p_action='decline' then
      g:=jsonb_set(g,array['exchange'],jsonb_build_object('status','none')); g:=jsonb_set(g,array['turn'],to_jsonb(1));
      g:=jsonb_set(g,array['last_action'],to_jsonb('Exchange declined. Attacker turn.'::text));
    else
      g:=jsonb_set(g,array['exchange'],ex||jsonb_build_object('status','confirmed')); g:=jsonb_set(g,array['turn'],to_jsonb(1));
      g:=jsonb_set(g,array['last_action'],to_jsonb('First offer accepted. Attacker: offer the second piece.'::text));
    end if;
  elsif p_action='offer_second' then
    if pl.seat<>1 or ex->>'status'<>'confirmed' then raise exception 'The first offer has not been accepted.'; end if;
    if p_row not between 0 and 6 or p_col not between 0 and 6 or public.kharbga_cell(b,p_row,p_col)<>1 then raise exception 'Select another one of your own pieces.'; end if;
    first_piece:=ex->'first_piece'; defender_piece:=ex->'defender_piece';
    if (first_piece->>0)::integer=p_row and (first_piece->>1)::integer=p_col then raise exception 'Offer a different second piece.'; end if;
    if public.kharbga_cell(b,(first_piece->>0)::integer,(first_piece->>1)::integer)<>1
       or public.kharbga_cell(b,(defender_piece->>0)::integer,(defender_piece->>1)::integer)<>2 then raise exception 'An exchange piece is no longer available.'; end if;
    b:=public.kharbga_set_cell(b,(first_piece->>0)::integer,(first_piece->>1)::integer,0);
    b:=public.kharbga_set_cell(b,(defender_piece->>0)::integer,(defender_piece->>1)::integer,0);
    b:=public.kharbga_set_cell(b,p_row,p_col,0);
    g:=jsonb_set(g,array['board'],b); g:=jsonb_set(g,array['exchange'],jsonb_build_object('status','none'));
    g:=jsonb_set(g,array['turn'],to_jsonb(2)); g:=jsonb_set(g,array['last_action'],to_jsonb('Exchange completed: one defender piece and two attacker pieces removed.'::text));
    select count(*) into n1 from generate_series(0,48) n where public.kharbga_cell(b,n/7,n%7)=1;
    select count(*) into n2 from generate_series(0,48) n where public.kharbga_cell(b,n/7,n%7)=2;
    if n1=0 then winner:=2; elsif n2=0 then winner:=1; elsif not public.kharbga_has_legal_move(b,2) then winner:=1; end if;
    if winner is not null then
      g:=jsonb_set(g,array['winner'],to_jsonb(winner)); g:=jsonb_set(g,array['last_action'],to_jsonb('Player '||winner||' wins!'::text));
      update public.chk_rooms set status='finished' where id=r.id;
    end if;
  else raise exception 'Unknown exchange action.'; end if;
  update public.chk_private_games set state=g where room_id=r.id;
  update public.chk_rooms set public_state=(g - 'winner' - 'chain_from') where id=r.id;
  return jsonb_build_object('code',r.code,'status',case when winner is null then r.status else 'finished' end,
    'public',g - 'winner' - 'chain_from','seat',pl.seat,'game_state',g - 'winner' - 'chain_from');
end;
$$;

create or replace function public.kharbga_resign(p_code text,p_token text)
returns jsonb language plpgsql security definer set search_path = public, pg_temp
as $$
declare r public.chk_rooms%rowtype; pl public.chk_players%rowtype; g jsonb; winner integer;
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code)) and game_type='kharbga' for update;
  if not found then raise exception 'Kharbga room not found.'; end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid player session.'; end if;
  if r.status<>'playing' then raise exception 'The game is already finished.'; end if;
  select state into g from public.chk_private_games where room_id=r.id for update;
  winner:=3-pl.seat;
  g:=jsonb_set(g,array['winner'],to_jsonb(winner));
  g:=jsonb_set(g,array['last_action'],to_jsonb('Player '||pl.seat||' resigned. Player '||winner||' wins.'::text));
  update public.chk_private_games set state=g where room_id=r.id;
  update public.chk_rooms set status='finished',public_state=(g - 'winner' - 'chain_from') where id=r.id;
  return jsonb_build_object('code',r.code,'status','finished','public',g - 'winner' - 'chain_from','seat',pl.seat);
end;
$$;

revoke all on function public.kharbga_cell(jsonb,integer,integer) from public, anon, authenticated;
revoke all on function public.kharbga_set_cell(jsonb,integer,integer,integer) from public, anon, authenticated;
revoke all on function public.kharbga_has_legal_move(jsonb,integer) from public, anon, authenticated;
revoke all on function public.kharbga_has_capture(jsonb,integer,integer,integer) from public, anon, authenticated;
revoke all on function public.kharbga_create_room(text) from public, anon, authenticated;
revoke all on function public.kharbga_join_room(text,text) from public, anon, authenticated;
revoke all on function public.kharbga_get_room(text,text) from public, anon, authenticated;
revoke all on function public.kharbga_place_piece(text,text,integer,integer) from public, anon, authenticated;
revoke all on function public.kharbga_move_piece(text,text,integer,integer,integer,integer) from public, anon, authenticated;
revoke all on function public.kharbga_exchange(text,text,text,integer,integer) from public, anon, authenticated;
revoke all on function public.kharbga_resign(text,text) from public, anon, authenticated;
grant execute on function public.kharbga_create_room(text) to anon;
grant execute on function public.kharbga_join_room(text,text) to anon;
grant execute on function public.kharbga_get_room(text,text) to anon;
grant execute on function public.kharbga_place_piece(text,text,integer,integer) to anon;
grant execute on function public.kharbga_move_piece(text,text,integer,integer,integer,integer) to anon;
grant execute on function public.kharbga_exchange(text,text,text,integer,integer) to anon;
grant execute on function public.kharbga_resign(text,text) to anon;
