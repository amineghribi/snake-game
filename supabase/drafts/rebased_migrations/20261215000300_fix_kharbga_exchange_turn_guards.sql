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

