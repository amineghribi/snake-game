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
