alter table public.chk_rooms
  add column if not exists game_type text not null default 'chkobba',
  add column if not exists max_players smallint not null default 2;

do $$
begin
  if not exists (select 1 from pg_constraint where conname='chk_rooms_game_type_check') then
    alter table public.chk_rooms add constraint chk_rooms_game_type_check check (game_type in ('chkobba','rummy'));
  end if;
  if not exists (select 1 from pg_constraint where conname='chk_rooms_max_players_check') then
    alter table public.chk_rooms add constraint chk_rooms_max_players_check check (max_players between 2 and 4);
  end if;
end $$;

create or replace function public.rummy_make_deck()
returns jsonb
language sql
volatile
set search_path = public, pg_temp
as $$
  select jsonb_agg(card order by random())
  from (
    select jsonb_build_object(
      'id', 'd'||pack||'_'||suit||'_'||rank,
      'pack', pack, 'suit', suit, 'rank', rank,
      'value', case rank when 'A' then 1 when 'J' then 10 when 'Q' then 10 when 'K' then 10 else rank::int end,
      'joker', false
    ) as card
    from generate_series(1,2) pack
    cross join unnest(array['clubs','diamonds','hearts','spades']) suit
    cross join unnest(array['A','2','3','4','5','6','7','8','9','10','J','Q','K']) rank
    union all
    select jsonb_build_object('id','joker_'||n,'pack',0,'suit',null,'rank','JOKER','value',0,'joker',true)
    from generate_series(1,4) n
  ) cards
$$;

create or replace function public.rummy_create_room(p_name text, p_max_players integer default 2)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare rid uuid; v_code text; tok text; cap integer;
begin
  if length(trim(coalesce(p_name,''))) < 1 or length(p_name) > 18 then
    raise exception 'Enter your nickname (1–18 characters).';
  end if;
  if p_max_players not between 2 and 4 then raise exception 'Choose 2, 3, or 4 players.'; end if;
  cap := p_max_players;
  loop
    v_code := upper(substr(md5(random()::text || clock_timestamp()::text || pg_backend_pid()::text),1,6));
    exit when not exists(select 1 from public.chk_rooms r where r.code=v_code);
  end loop;
  tok := encode(gen_random_bytes(32),'hex');
  insert into public.chk_rooms(code,status,game_type,max_players,public_state)
  values(v_code,'waiting','rummy',cap,jsonb_build_object(
    'game_type','rummy','max_players',cap,'players',jsonb_build_array(jsonb_build_object('name',trim(p_name),'seat',1)),
    'scores',jsonb_build_array(0,0,0,0),'turn',1,'phase','waiting',
    'last_action','Rummy room created. Waiting for players.'
  )) returning id into rid;
  insert into public.chk_players(room_id,token,name,seat) values(rid,tok,trim(p_name),1);
  return jsonb_build_object('room_id',rid,'code',v_code,'token',tok,'game_type','rummy','max_players',cap);
end
$$;

create or replace function public.rummy_join_room(p_code text, p_name text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  r public.chk_rooms%rowtype;
  tok text;
  n integer;
  seat_no integer;
  deck jsonb;
  hands jsonb := '[]'::jsonb;
  one_hand jsonb;
  rest jsonb;
  top_card jsonb;
  i integer;
  players_json jsonb;
begin
  if length(trim(coalesce(p_name,''))) < 1 or length(p_name) > 18 then
    raise exception 'Enter a nickname (1–18 characters).';
  end if;
  select * into r from public.chk_rooms where code=upper(trim(p_code)) for update;
  if not found then raise exception 'Room code not found.'; end if;
  if r.game_type <> 'rummy' then raise exception 'This room is for Chkobba. Select Chkobba to join.'; end if;
  if r.status <> 'waiting' then raise exception 'This Rummy room has already started.'; end if;
  select count(*) into n from public.chk_players where room_id=r.id;
  if n >= r.max_players then raise exception 'This room is full.'; end if;
  seat_no := n+1;
  tok := encode(gen_random_bytes(32),'hex');
  insert into public.chk_players(room_id,token,name,seat) values(r.id,tok,trim(p_name),seat_no);
  select coalesce(jsonb_agg(jsonb_build_object('name',name,'seat',seat) order by seat),'[]'::jsonb)
    into players_json from public.chk_players where room_id=r.id;
  if seat_no = r.max_players then
    deck := public.rummy_make_deck();
    for i in 1..r.max_players loop
      select coalesce(jsonb_agg(card order by ord),'[]'::jsonb) into one_hand
      from jsonb_array_elements(deck) with ordinality d(card,ord)
      where ord between ((i-1)*13+1) and (i*13);
      hands := hands || jsonb_build_array(one_hand);
    end loop;
    top_card := deck->(r.max_players*13);
    select coalesce(jsonb_agg(card order by ord),'[]'::jsonb) into rest
    from jsonb_array_elements(deck) with ordinality d(card,ord)
    where ord > (r.max_players*13+1);
    insert into public.chk_private_games(room_id,state)
    values(r.id,jsonb_build_object(
      'game_type','rummy','hands',hands,'deck',rest,'discard_pile',jsonb_build_array(top_card),
      'turn',1,'phase','draw','round',1,'scores',jsonb_build_array(0,0,0,0),
      'max_players',r.max_players,'last_drawn_card',null
    ));
    update public.chk_rooms set status='playing',public_state=jsonb_build_object(
      'game_type','rummy','max_players',r.max_players,'players',players_json,
      'scores',jsonb_build_array(0,0,0,0),'turn',1,'phase','draw',
      'stock_count',jsonb_array_length(rest),'discard_top',top_card,'last_action','Rummy started! All players are seated.'
    ) where id=r.id;
  else
    update public.chk_rooms set public_state=jsonb_build_object(
      'game_type','rummy','max_players',r.max_players,'players',players_json,
      'scores',jsonb_build_array(0,0,0,0),'turn',1,'phase','waiting',
      'last_action',trim(p_name)||' joined. Waiting for '||(r.max_players-seat_no)||' more player(s).'
    ) where id=r.id;
  end if;
  return jsonb_build_object('room_id',r.id,'code',r.code,'token',tok,'game_type','rummy','max_players',r.max_players);
end
$$;

create or replace function public.rummy_get_room(p_code text, p_token text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare r public.chk_rooms%rowtype; pl public.chk_players%rowtype; g jsonb;
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code));
  if not found then raise exception 'Room not found.'; end if;
  if r.game_type <> 'rummy' then raise exception 'This is not a Rummy room.'; end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Your room session is invalid. Rejoin with the room code.'; end if;
  select state into g from public.chk_private_games where room_id=r.id;
  return jsonb_build_object(
    'code',r.code,'status',r.status,'game_type',r.game_type,'max_players',r.max_players,
    'public',r.public_state,'seat',pl.seat,
    'my_hand',case when g is null then '[]'::jsonb else coalesce(g->'hands'->(pl.seat-1),'[]'::jsonb) end,
    'deck_count',case when g is null then 0 else jsonb_array_length(coalesce(g->'deck','[]'::jsonb)) end,
    'discard_pile',case when g is null then '[]'::jsonb else coalesce(g->'discard_pile','[]'::jsonb) end
  );
end
$$;

create or replace function public.rummy_draw(p_code text, p_token text, p_source text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  r public.chk_rooms%rowtype; pl public.chk_players%rowtype; g jsonb; pub jsonb;
  hands jsonb; hand jsonb; deck jsonb; disc jsonb; drawn jsonb;
  seat_idx integer; turn_no integer; phase text;
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code)) for update;
  if not found or r.game_type<>'rummy' then raise exception 'Rummy room not found.'; end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid player session.'; end if;
  if r.status<>'playing' then raise exception 'The game is not in progress.'; end if;
  select state into g from public.chk_private_games where room_id=r.id for update;
  turn_no := (g->>'turn')::int; phase := g->>'phase'; seat_idx:=pl.seat-1;
  if turn_no<>pl.seat then raise exception 'It is not your turn.'; end if;
  if phase<>'draw' then raise exception 'Discard a card to finish your turn.'; end if;
  hands:=g->'hands'; hand:=hands->seat_idx; deck:=coalesce(g->'deck','[]'::jsonb); disc:=coalesce(g->'discard_pile','[]'::jsonb);
  if p_source='discard' then
    if jsonb_array_length(disc)=0 then raise exception 'The discard pile is empty.'; end if;
    drawn:=disc->(jsonb_array_length(disc)-1);
    disc:=disc-'(invalid)';
    select coalesce(jsonb_agg(value order by ord),'[]'::jsonb) into disc
    from jsonb_array_elements(coalesce(g->'discard_pile','[]'::jsonb)) with ordinality e(value,ord)
    where ord < jsonb_array_length(coalesce(g->'discard_pile','[]'::jsonb));
  elsif p_source='stock' then
    if jsonb_array_length(deck)=0 and jsonb_array_length(disc)>1 then
      select coalesce(jsonb_agg(value order by random()),'[]'::jsonb) into deck
      from jsonb_array_elements(disc) with ordinality e(value,ord)
      where ord < jsonb_array_length(disc);
      disc:=jsonb_build_array(disc->(jsonb_array_length(disc)-1));
    end if;
    if jsonb_array_length(deck)=0 then raise exception 'No cards remain in the stock.'; end if;
    drawn:=deck->(jsonb_array_length(deck)-1);
    select coalesce(jsonb_agg(value order by ord),'[]'::jsonb) into deck
    from jsonb_array_elements(deck) with ordinality e(value,ord)
    where ord < jsonb_array_length(deck);
  else
    raise exception 'Choose stock or discard pile.';
  end if;
  hand:=hand||jsonb_build_array(drawn);
  hands:=jsonb_set(hands,array[seat_idx::text],hand);
  g:=jsonb_set(g,'hands',hands);
  g:=jsonb_set(g,'deck',deck);
  g:=jsonb_set(g,'discard_pile',disc);
  g:=jsonb_set(g,'phase',to_jsonb('discard'::text));
  g:=jsonb_set(g,'last_drawn_card',drawn);
  pub:=r.public_state;
  pub:=jsonb_set(pub,'phase',to_jsonb('discard'::text));
  pub:=jsonb_set(pub,'stock_count',to_jsonb(jsonb_array_length(deck)));
  pub:=jsonb_set(pub,'discard_top',case when jsonb_array_length(disc)>0 then disc->(jsonb_array_length(disc)-1) else 'null'::jsonb end);
  pub:=jsonb_set(pub,'last_action',to_jsonb(pl.name||' drew from the '||p_source||'.'));
  update public.chk_private_games set state=g where room_id=r.id;
  update public.chk_rooms set public_state=pub where id=r.id;
  return public.rummy_get_room(p_code,p_token);
end
$$;

create or replace function public.rummy_group_is_valid(p_cards jsonb, p_kind text)
returns boolean
language plpgsql
immutable
set search_path = public, pg_temp
as $$
declare
  total integer; jokers integer; nonj integer; c jsonb; s text; rankv integer;
  ranks integer[] := '{}'; suits text[] := '{}'; gaps integer:=0; i integer; ace_high boolean:=false;
begin
  total:=jsonb_array_length(coalesce(p_cards,'[]'::jsonb));
  if total<3 then return false; end if;
  select count(*) into jokers from jsonb_array_elements(p_cards) x where coalesce((x->>'joker')::boolean,false);
  nonj:=total-jokers;
  if nonj<1 then return false; end if;
  if p_kind='set' then
    if total>4 then return false; end if;
    if exists(
      select 1 from jsonb_array_elements(p_cards) x
      where not coalesce((x->>'joker')::boolean,false)
      group by x->>'rank' having count(*)>1
    ) then return false; end if;
    if (select count(distinct x->>'rank') from jsonb_array_elements(p_cards) x where not coalesce((x->>'joker')::boolean,false))<>1 then return false; end if;
    if (select count(distinct x->>'suit') from jsonb_array_elements(p_cards) x where not coalesce((x->>'joker')::boolean,false))<>nonj then return false; end if;
    return true;
  elsif p_kind<>'sequence' then
    return false;
  end if;
  select count(*) into i from jsonb_array_elements(p_cards) x
  where not coalesce((x->>'joker')::boolean,false) and x->>'rank'='A';
  if i>0 and exists(select 1 from jsonb_array_elements(p_cards) x where x->>'rank' in ('10','J','Q','K')) then ace_high:=true; end if;
  select count(distinct x->>'suit') into i from jsonb_array_elements(p_cards) x where not coalesce((x->>'joker')::boolean,false);
  if i<>1 then return false; end if;
  for c in select value from jsonb_array_elements(p_cards) where not coalesce((value->>'joker')::boolean,false) loop
    rankv:=case c->>'rank' when 'A' then case when ace_high then 14 else 1 end
      when 'J' then 11 when 'Q' then 12 when 'K' then 13 else (c->>'rank')::int end;
    if rankv=any(ranks) then return false; end if;
    ranks:=array_append(ranks,rankv);
  end loop;
  select array_agg(v order by v) into ranks from unnest(ranks) v;
  if cardinality(ranks)>1 then
    for i in 2..cardinality(ranks) loop gaps:=gaps+(ranks[i]-ranks[i-1]-1); end loop;
  end if;
  if gaps>jokers then return false; end if;
  if p_cards is null then return false; end if;
  return true;
end
$$;

create or replace function public.rummy_validate_hand(p_hand jsonb, p_groups jsonb)
returns boolean
language plpgsql
immutable
set search_path = public, pg_temp
as $$
declare
  grp jsonb; ids jsonb; group_cards jsonb; seen text[]:='{}'; total integer:=0;
  sequences integer:=0; pure_sequences integer:=0; card_id text; kind text;
begin
  if jsonb_array_length(coalesce(p_hand,'[]'::jsonb))<>13 then return false; end if;
  if jsonb_typeof(coalesce(p_groups,'null'::jsonb))<>'array' then return false; end if;
  for grp in select value from jsonb_array_elements(p_groups) loop
    kind:=grp->>'type'; ids:=grp->'cards';
    if jsonb_typeof(ids)<>'array' or jsonb_array_length(ids)<3 then return false; end if;
    select coalesce(jsonb_agg(h order by ord),'[]'::jsonb) into group_cards
    from jsonb_array_elements(ids) with ordinality g(id,ord)
    join jsonb_array_elements(p_hand) h on h->>'id'=g.id#>>'{}';
    if jsonb_array_length(group_cards)<>jsonb_array_length(ids) then return false; end if;
    for card_id in select value#>>'{}' from jsonb_array_elements(ids) loop
      if card_id=any(seen) then return false; end if;
      seen:=array_append(seen,card_id); total:=total+1;
    end loop;
    if not public.rummy_group_is_valid(group_cards,kind) then return false; end if;
    if kind='sequence' then
      sequences:=sequences+1;
      if not exists(select 1 from jsonb_array_elements(group_cards) c where coalesce((c->>'joker')::boolean,false)) then
        pure_sequences:=pure_sequences+1;
      end if;
    end if;
  end loop;
  if total<>13 or cardinality(seen)<>13 then return false; end if;
  if exists(select 1 from jsonb_array_elements(p_hand) h where not (h->>'id'=any(seen))) then return false; end if;
  return sequences>=2 and pure_sequences>=1;
end
$$;

create or replace function public.rummy_discard(
  p_code text, p_token text, p_card_id text,
  p_declare boolean default false, p_groups jsonb default '[]'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  r public.chk_rooms%rowtype; pl public.chk_players%rowtype; g jsonb; pub jsonb;
  hands jsonb; hand jsonb; disc jsonb; card jsonb; seat_idx integer; nextturn integer;
  i integer; points integer[]:=array[0,0,0,0]; score integer; winner text; players_n integer;
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code)) for update;
  if not found or r.game_type<>'rummy' then raise exception 'Rummy room not found.'; end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid player session.'; end if;
  if r.status<>'playing' then raise exception 'The game is not in progress.'; end if;
  select state into g from public.chk_private_games where room_id=r.id for update;
  if (g->>'turn')::int<>pl.seat then raise exception 'It is not your turn.'; end if;
  if g->>'phase'<>'discard' then raise exception 'Draw a card before discarding.'; end if;
  seat_idx:=pl.seat-1; hands:=g->'hands'; hand:=hands->seat_idx; disc:=coalesce(g->'discard_pile','[]'::jsonb);
  select value into card from jsonb_array_elements(hand) where value->>'id'=p_card_id;
  if card is null then raise exception 'That card is not in your hand.'; end if;
  select coalesce(jsonb_agg(value order by ord),'[]'::jsonb) into hand
  from jsonb_array_elements(hand) with ordinality e(value,ord) where value->>'id'<>p_card_id;
  if jsonb_array_length(hand)<>13 then raise exception 'A discard must leave exactly 13 cards.'; end if;
  if p_declare then
    if not public.rummy_validate_hand(hand,p_groups) then
      raise exception 'Invalid declaration. You need 2 sequences, including 1 pure sequence, and all 13 cards grouped correctly.';
    end if;
    select count(*) into players_n from public.chk_players where room_id=r.id;
    for i in 0..players_n-1 loop
      if i<>seat_idx then
        select coalesce(sum(case when coalesce((value->>'joker')::boolean,false) then 0
          when value->>'rank' in ('J','Q','K') then 10 when value->>'rank'='A' then 10
          else (value->>'rank')::int end),0)
        into score from jsonb_array_elements(hands->i);
        points[i+1]:=least(score,80);
      end if;
    end loop;
    pub:=r.public_state;
    for i in 0..players_n-1 loop
      points[i+1]:=points[i+1]+coalesce((g->'scores'->>i)::int,0);
    end loop;
    g:=jsonb_set(g,'scores',to_jsonb(points));
    g:=jsonb_set(g,'phase',to_jsonb('finished'::text));
    g:=jsonb_set(g,'hands',jsonb_set(hands,array[seat_idx::text],hand));
    winner:=pl.name;
    pub:=jsonb_set(pub,'scores',to_jsonb(points));
    pub:=jsonb_set(pub,'phase',to_jsonb('finished'::text));
    pub:=jsonb_set(pub,'winner',to_jsonb(winner));
    pub:=jsonb_set(pub,'last_action',to_jsonb(winner||' declared a valid Rummy hand and won!'));
    update public.chk_private_games set state=g where room_id=r.id;
    update public.chk_rooms set status='finished',public_state=pub where id=r.id;
    return public.rummy_get_room(p_code,p_token);
  end if;
  disc:=disc||jsonb_build_array(card);
  hands:=jsonb_set(hands,array[seat_idx::text],hand);
  players_n:=r.max_players;
  nextturn:=case when pl.seat>=players_n then 1 else pl.seat+1 end;
  g:=jsonb_set(g,'hands',hands);
  g:=jsonb_set(g,'discard_pile',disc);
  g:=jsonb_set(g,'turn',to_jsonb(nextturn));
  g:=jsonb_set(g,'phase',to_jsonb('draw'::text));
  g:=jsonb_set(g,'last_drawn_card','null'::jsonb);
  pub:=r.public_state;
  pub:=jsonb_set(pub,'turn',to_jsonb(nextturn));
  pub:=jsonb_set(pub,'phase',to_jsonb('draw'::text));
  pub:=jsonb_set(pub,'discard_top',card);
  pub:=jsonb_set(pub,'last_action',to_jsonb(pl.name||' discarded a card.'));
  update public.chk_private_games set state=g where room_id=r.id;
  update public.chk_rooms set public_state=pub where id=r.id;
  return public.rummy_get_room(p_code,p_token);
end
$$;

grant execute on function public.rummy_make_deck() to anon, authenticated;
grant execute on function public.rummy_create_room(text,integer) to anon, authenticated;
grant execute on function public.rummy_join_room(text,text) to anon, authenticated;
grant execute on function public.rummy_get_room(text,text) to anon, authenticated;
grant execute on function public.rummy_draw(text,text,text) to anon, authenticated;
grant execute on function public.rummy_group_is_valid(jsonb,text) to anon, authenticated;
grant execute on function public.rummy_validate_hand(jsonb,jsonb) to anon, authenticated;
grant execute on function public.rummy_discard(text,text,text,boolean,jsonb) to anon, authenticated;
