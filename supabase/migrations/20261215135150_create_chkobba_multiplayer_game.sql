create extension if not exists pgcrypto;

create table if not exists public.chk_rooms (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  status text not null default 'waiting' check (status in ('waiting','playing','finished')),
  public_state jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create table if not exists public.chk_players (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.chk_rooms(id) on delete cascade,
  token text not null unique,
  name text not null,
  seat int not null check (seat in (1,2)),
  created_at timestamptz not null default now(),
  unique(room_id, seat)
);

create table if not exists public.chk_private_games (
  room_id uuid primary key references public.chk_rooms(id) on delete cascade,
  state jsonb not null
);

alter table public.chk_rooms enable row level security;
alter table public.chk_players enable row level security;
alter table public.chk_private_games enable row level security;
drop policy if exists "Public room updates for realtime" on public.chk_rooms;
create policy "Public room updates for realtime" on public.chk_rooms for select to anon, authenticated using (true);
revoke all on public.chk_players, public.chk_private_games from anon, authenticated;
grant select on public.chk_rooms to anon, authenticated;

create or replace function public.chk_make_deck()
returns jsonb language plpgsql immutable as $$
declare d jsonb := '[]'::jsonb; s text; r text; v int; c jsonb;
begin
  foreach s in array array['clubs','diamonds','hearts','spades'] loop
    foreach r in array array['A','2','3','4','5','6','7','J','Q','K'] loop
      v := case r when 'A' then 1 when 'J' then 8 when 'Q' then 9 when 'K' then 10 else r::int end;
      c := jsonb_build_object('id',s||'_'||r,'suit',s,'rank',r,'value',v);
      d := d || jsonb_build_array(c);
    end loop;
  end loop;
  select jsonb_agg(x order by random()) into d from jsonb_array_elements(d) x;
  return d;
end $$;

create or replace function public.chk_create_room(p_name text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare rid uuid; code text; tok text;
begin
  if length(trim(coalesce(p_name,''))) < 1 or length(p_name) > 18 then raise exception 'Enter a nickname (1–18 characters).'; end if;
  loop
    code := upper(substr(encode(gen_random_bytes(6),'hex'),1,6));
    exit when not exists(select 1 from chk_rooms where chk_rooms.code=code);
  end loop;
  tok := encode(gen_random_bytes(24),'hex');
  insert into chk_rooms(code,status,public_state) values(code,'waiting',jsonb_build_object(
    'table', '[]'::jsonb, 'players', jsonb_build_array(jsonb_build_object('name',trim(p_name),'seat',1)),
    'scores', jsonb_build_array(0,0), 'turn',1, 'last_action','Room created. Waiting for a friend.'
  )) returning id into rid;
  insert into chk_players(room_id,token,name,seat) values(rid,tok,trim(p_name),1);
  return jsonb_build_object('room_id',rid,'code',code,'token',tok);
end $$;

create or replace function public.chk_join_room(p_code text,p_name text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare r chk_rooms%rowtype; tok text; deck jsonb; h1 jsonb; h2 jsonb; tab jsonb; rest jsonb;
begin
  if length(trim(coalesce(p_name,''))) < 1 or length(p_name) > 18 then raise exception 'Enter a nickname (1–18 characters).'; end if;
  select * into r from chk_rooms where code=upper(trim(p_code)) for update;
  if not found then raise exception 'Room code not found.'; end if;
  if r.status <> 'waiting' then raise exception 'This room is already full or the game has started.'; end if;
  tok := encode(gen_random_bytes(24),'hex');
  insert into chk_players(room_id,token,name,seat) values(r.id,tok,trim(p_name),2);
  deck := chk_make_deck();
  h1 := jsonb_build_array(deck->0,deck->1,deck->2);
  h2 := jsonb_build_array(deck->3,deck->4,deck->5);
  tab := jsonb_build_array(deck->6,deck->7,deck->8,deck->9);
  select coalesce(jsonb_agg(x order by n),'[]'::jsonb) into rest from jsonb_array_elements(deck) with ordinality a(x,n) where n>10;
  insert into chk_private_games(room_id,state) values(r.id,jsonb_build_object(
    'hands',jsonb_build_array(h1,h2),'deck',rest,
    'captured',jsonb_build_array('[]'::jsonb,'[]'::jsonb),
    'turn',1,'last_capture',1,'scobas',jsonb_build_array(0,0)
  ));
  update chk_rooms set status='playing',public_state=jsonb_build_object(
    'table',tab,
    'players',(select jsonb_agg(jsonb_build_object('name',name,'seat',seat) order by seat) from chk_players where room_id=r.id),
    'scores',jsonb_build_array(0,0),'turn',1,
    'last_action','Game started! '||trim(p_name)||' joined the table.'
  ) where id=r.id;
  return jsonb_build_object('room_id',r.id,'code',r.code,'token',tok);
end $$;

create or replace function public.chk_get_room(p_code text,p_token text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare r chk_rooms%rowtype; pl chk_players%rowtype; g jsonb;
begin
  select * into r from chk_rooms where code=upper(trim(p_code));
  if not found then raise exception 'Room not found.'; end if;
  select * into pl from chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Your room session is invalid. Rejoin with the room code.'; end if;
  select state into g from chk_private_games where room_id=r.id;
  return jsonb_build_object(
    'code',r.code,'status',r.status,'public',r.public_state,'seat',pl.seat,
    'my_hand',case when g is null then '[]'::jsonb else g->'hands'->(pl.seat-1) end,
    'deck_count',case when g is null then 0 else jsonb_array_length(g->'deck') end,
    'my_captured',case when g is null then '[]'::jsonb else g->'captured'->(pl.seat-1) end
  );
end $$;

create or replace function public.chk_play_card(p_code text,p_token text,p_card_id text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare r chk_rooms%rowtype; pl chk_players%rowtype; g jsonb; pub jsonb;
  hand jsonb; tab jsonb; card jsonb; chosen jsonb:='[]'::jsonb; remain jsonb:='[]'::jsonb;
  cap jsonb; hands jsonb; deck jsonb; captured jsonb; scobas jsonb;
  i int; mask int; n int; sumv int; exact_found boolean:=false; nextturn int;
  lastcap int; h1 jsonb; h2 jsonb; v1 int; v2 int; winner text; pts int[]:=array[0,0];
  allcards jsonb; dcount int; seven_count int; diamonds_count int; total_count int;
begin
  select * into r from chk_rooms where code=upper(trim(p_code)) for update;
  if not found then raise exception 'Room not found.'; end if;
  select * into pl from chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid player session.'; end if;
  if r.status <> 'playing' then raise exception 'The game is not in progress.'; end if;
  select state into g from chk_private_games where room_id=r.id for update;
  if (g->>'turn')::int <> pl.seat then raise exception 'It is not your turn.'; end if;
  hand := g->'hands'->(pl.seat-1); tab := r.public_state->'table';
  select x into card from jsonb_array_elements(hand) x where x->>'id'=p_card_id;
  if card is null then raise exception 'That card is not in your hand.'; end if;
  select coalesce(jsonb_agg(x),'[]'::jsonb) into hand from jsonb_array_elements(hand) x where x->>'id'<>p_card_id;

  -- If an equal-value card exists, it takes priority; otherwise take the first valid sum.
  for i in 0..jsonb_array_length(tab)-1 loop
    if (tab->i->>'value')::int=(card->>'value')::int then
      chosen:=jsonb_build_array(tab->i); exact_found:=true; exit;
    end if;
  end loop;
  if not exact_found then
    n:=jsonb_array_length(tab);
    for mask in 1..(power(2,n)::int-1) loop
      sumv:=0; chosen:='[]'::jsonb;
      for i in 0..n-1 loop
        if (mask & (1<<i))<>0 then
          sumv:=sumv+(tab->i->>'value')::int;
          chosen:=chosen||jsonb_build_array(tab->i);
        end if;
      end loop;
      if sumv=(card->>'value')::int then exit; end if;
      chosen:='[]'::jsonb;
    end loop;
  end if;
  if jsonb_array_length(chosen)>0 then
    for i in 0..jsonb_array_length(tab)-1 loop
      if not exists(select 1 from jsonb_array_elements(chosen) c where c->>'id'=tab->i->>'id') then
        remain:=remain||jsonb_build_array(tab->i);
      end if;
    end loop;
    cap:=g->'captured'->(pl.seat-1);
    cap:=cap||chosen||jsonb_build_array(card);
    captured:=g->'captured';
    captured:=jsonb_set(captured,array[(pl.seat-1)::text],cap);
    lastcap:=pl.seat;
    if jsonb_array_length(remain)=0 then
      scobas:=g->'scobas';
      scobas:=jsonb_set(scobas,array[(pl.seat-1)::text],to_jsonb((scobas->>(pl.seat-1))::int+1));
      g:=jsonb_set(g,'scobas',scobas);
    end if;
  else
    remain:=tab||jsonb_build_array(card);
    captured:=g->'captured';
    lastcap:=(g->>'last_capture')::int;
  end if;

  hands:=g->'hands';
  hands:=jsonb_set(hands,array[(pl.seat-1)::text],hand);
  nextturn:=case when pl.seat=1 then 2 else 1 end;
  deck:=g->'deck';
  -- Deal three cards to each player when both hands are empty.
  if jsonb_array_length(hands->0)=0 and jsonb_array_length(hands->1)=0 and jsonb_array_length(deck)>0 then
    h1:=jsonb_build_array(deck->0,deck->1,deck->2);
    h2:=jsonb_build_array(deck->3,deck->4,deck->5);
    select coalesce(jsonb_agg(x order by ord),'[]'::jsonb) into deck from jsonb_array_elements(deck) with ordinality a(x,ord) where ord>6;
    hands:=jsonb_build_array(h1,h2);
  end if;
  g:=jsonb_set(g,'hands',hands); g:=jsonb_set(g,'deck',deck);
  g:=jsonb_set(g,'captured',captured); g:=jsonb_set(g,'turn',to_jsonb(nextturn));
  g:=jsonb_set(g,'last_capture',to_jsonb(lastcap));
  pub:=jsonb_set(r.public_state,'table',remain);
  pub:=jsonb_set(pub,'turn',to_jsonb(nextturn));
  pub:=jsonb_set(pub,'last_action',to_jsonb(pl.name||' played '||card->>'rank'||' of '||card->>'suit'||'.'));
  if jsonb_array_length(hands->0)=0 and jsonb_array_length(hands->1)=0 and jsonb_array_length(deck)=0 then
    -- Remaining table cards go to the last player who captured.
    if jsonb_array_length(remain)>0 then
      cap:=g->'captured'->(lastcap-1);
      cap:=cap||remain;
      captured:=g->'captured';
      captured:=jsonb_set(captured,array[(lastcap-1)::text],cap);
      g:=jsonb_set(g,'captured',captured);
      remain:='[]'::jsonb;
      pub:=jsonb_set(pub,'table',remain);
    end if;
    -- Round points: most cards, most diamonds, most sevens, seven of diamonds, and scobas.
    h1:=g->'captured'->0; h2:=g->'captured'->1;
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
    pts[1]:=pts[1]+(g->'scobas'->>0)::int;
    pts[2]:=pts[2]+(g->'scobas'->>1)::int;
    pub:=jsonb_set(pub,'scores',jsonb_build_array(pts[1],pts[2]));
    winner:=case when pts[1]>pts[2] then (pub->'players'->0->>'name') when pts[2]>pts[1] then (pub->'players'->1->>'name') else 'Draw' end;
    update chk_rooms set status='finished',public_state=pub||jsonb_build_object('last_action','Game over! '||winner||' wins this round.','winner',winner) where id=r.id;
  else
    update chk_rooms set public_state=pub where id=r.id;
  end if;
  update chk_private_games set state=g where room_id=r.id;
  return public.chk_get_room(p_code,p_token);
end $$;

grant execute on function public.chk_create_room(text) to anon, authenticated;
grant execute on function public.chk_join_room(text,text) to anon, authenticated;
grant execute on function public.chk_get_room(text,text) to anon, authenticated;
grant execute on function public.chk_play_card(text,text,text) to anon, authenticated;

alter publication supabase_realtime add table public.chk_rooms;
