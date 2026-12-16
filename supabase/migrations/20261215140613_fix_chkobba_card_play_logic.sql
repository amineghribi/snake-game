CREATE OR REPLACE FUNCTION public.chk_play_card(p_code text, p_token text, p_card_id text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  r chk_rooms%rowtype;
  pl chk_players%rowtype;
  g jsonb;
  pub jsonb;
  hand jsonb;
  tab jsonb;
  card jsonb;
  chosen jsonb := '[]'::jsonb;
  remain jsonb := '[]'::jsonb;
  cap jsonb;
  hands jsonb;
  deck jsonb;
  captured jsonb;
  scobas jsonb;
  i int;
  mask int;
  n int;
  sumv int;
  exact_found boolean := false;
  nextturn int;
  lastcap int;
  h1 jsonb;
  h2 jsonb;
  v1 int;
  v2 int;
  winner text;
  pts int[] := array[0,0];
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code)) for update;
  if not found then raise exception 'Room not found.'; end if;

  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid player session.'; end if;
  if r.status <> 'playing' then raise exception 'The game is not in progress.'; end if;

  select state into g from public.chk_private_games where room_id=r.id for update;
  if g is null then raise exception 'Game state is missing.'; end if;
  if (g->>'turn')::int <> pl.seat then raise exception 'It is not your turn.'; end if;

  hand := g->'hands'->(pl.seat-1);
  tab := coalesce(r.public_state->'table','[]'::jsonb);
  select x into card from jsonb_array_elements(hand) x where x->>'id'=p_card_id;
  if card is null then raise exception 'That card is not in your hand. Refresh the game.'; end if;

  select coalesce(jsonb_agg(x),'[]'::jsonb) into hand
  from jsonb_array_elements(hand) x where x->>'id'<>p_card_id;

  -- Chkobba capture rule: take one equal-value card if available.
  for i in 0..jsonb_array_length(tab)-1 loop
    if (tab->i->>'value')::int=(card->>'value')::int then
      chosen := jsonb_build_array(tab->i);
      exact_found := true;
      exit;
    end if;
  end loop;

  -- Otherwise capture a combination whose values sum to the played card.
  if not exact_found and jsonb_array_length(tab)>0 then
    n := jsonb_array_length(tab);
    for mask in 1..(power(2,n)::int-1) loop
      sumv := 0;
      chosen := '[]'::jsonb;
      for i in 0..n-1 loop
        if (mask & (1<<i))<>0 then
          sumv := sumv+(tab->i->>'value')::int;
          chosen := chosen||jsonb_build_array(tab->i);
        end if;
      end loop;
      if sumv=(card->>'value')::int then
        exit;
      end if;
      chosen := '[]'::jsonb;
    end loop;
  end if;

  if jsonb_array_length(chosen)>0 then
    for i in 0..jsonb_array_length(tab)-1 loop
      if not exists(select 1 from jsonb_array_elements(chosen) c where c->>'id'=tab->i->>'id') then
        remain := remain||jsonb_build_array(tab->i);
      end if;
    end loop;

    cap := g->'captured'->(pl.seat-1);
    cap := cap||chosen||jsonb_build_array(card);
    captured := g->'captured';
    captured := jsonb_set(captured,array[(pl.seat-1)::text],cap);
    lastcap := pl.seat;

    if jsonb_array_length(remain)=0 then
      scobas := g->'scobas';
      scobas := jsonb_set(scobas,array[(pl.seat-1)::text],to_jsonb((scobas->>(pl.seat-1))::int+1));
      g := jsonb_set(g,'scobas',scobas);
    end if;
  else
    remain := tab||jsonb_build_array(card);
    captured := g->'captured';
    lastcap := coalesce((g->>'last_capture')::int,1);
  end if;

  hands := g->'hands';
  hands := jsonb_set(hands,array[(pl.seat-1)::text],hand);
  nextturn := case when pl.seat=1 then 2 else 1 end;
  deck := g->'deck';

  -- Deal a new batch only after both players have used all three cards.
  if jsonb_array_length(hands->0)=0 and jsonb_array_length(hands->1)=0 and jsonb_array_length(deck)>0 then
    if jsonb_array_length(deck)<6 then raise exception 'The remaining deck is incomplete.'; end if;
    h1 := jsonb_build_array(deck->0,deck->1,deck->2);
    h2 := jsonb_build_array(deck->3,deck->4,deck->5);
    select coalesce(jsonb_agg(x order by ord),'[]'::jsonb) into deck
    from jsonb_array_elements(deck) with ordinality a(x,ord) where ord>6;
    hands := jsonb_build_array(h1,h2);
  end if;

  g := jsonb_set(g,'hands',hands);
  g := jsonb_set(g,'deck',deck);
  g := jsonb_set(g,'captured',captured);
  g := jsonb_set(g,'turn',to_jsonb(nextturn));
  g := jsonb_set(g,'last_capture',to_jsonb(lastcap));

  pub := jsonb_set(r.public_state,'table',remain);
  pub := jsonb_set(pub,'turn',to_jsonb(nextturn));
  pub := jsonb_set(pub,'last_action',to_jsonb(
    pl.name || ' played ' || (card->>'rank') || ' of ' || (card->>'suit') || '.'
  ));

  if jsonb_array_length(hands->0)=0 and jsonb_array_length(hands->1)=0 and jsonb_array_length(deck)=0 then
    if jsonb_array_length(remain)>0 then
      cap := g->'captured'->(lastcap-1);
      cap := cap||remain;
      captured := g->'captured';
      captured := jsonb_set(captured,array[(lastcap-1)::text],cap);
      g := jsonb_set(g,'captured',captured);
      remain := '[]'::jsonb;
      pub := jsonb_set(pub,'table',remain);
    end if;

    h1 := g->'captured'->0;
    h2 := g->'captured'->1;

    if jsonb_array_length(h1)>jsonb_array_length(h2) then pts[1]:=pts[1]+1;
    elsif jsonb_array_length(h2)>jsonb_array_length(h1) then pts[2]:=pts[2]+1; end if;

    select count(*) into v1 from jsonb_array_elements(h1) x where x->>'suit'='diamonds';
    select count(*) into v2 from jsonb_array_elements(h2) x where x->>'suit'='diamonds';
    if v1>v2 then pts[1]:=pts[1]+1; elsif v2>v1 then pts[2]:=pts[2]+1; end if;

    select count(*) into v1 from jsonb_array_elements(h1) x where x->>'rank'='7';
    select count(*) into v2 from jsonb_array_elements(h2) x where x->>'rank'='7';
    if v1>v2 then pts[1]:=pts[1]+1; elsif v2>v1 then pts[2]:=pts[2]+1; end if;

    if exists(select 1 from jsonb_array_elements(h1) x where x->>'id'='diamonds_7') then pts[1]:=pts[1]+1;
    elsif exists(select 1 from jsonb_array_elements(h2) x where x->>'id'='diamonds_7') then pts[2]:=pts[2]+1; end if;

    pts[1] := pts[1]+(g->'scobas'->>0)::int;
    pts[2] := pts[2]+(g->'scobas'->>1)::int;
    pub := jsonb_set(pub,'scores',jsonb_build_array(pts[1],pts[2]));
    winner := case when pts[1]>pts[2] then (pub->'players'->0->>'name')
                   when pts[2]>pts[1] then (pub->'players'->1->>'name')
                   else 'Draw' end;

    update public.chk_rooms set status='finished',
      public_state=pub||jsonb_build_object('last_action','Game over! '||winner||' wins this round.','winner',winner)
    where id=r.id;
  else
    update public.chk_rooms set public_state=pub where id=r.id;
  end if;

  update public.chk_private_games set state=g where room_id=r.id;
  return public.chk_get_room(p_code,p_token);
end
$function$;
