-- DRAFT ONLY: Memory Cards multiplayer backend.
-- Apply only to an isolated Supabase development branch after migration drift review.
begin;

alter table public.chk_rooms drop constraint if exists chk_rooms_game_type_check;
alter table public.chk_rooms add constraint chk_rooms_game_type_check
  check (game_type = any (array['chkobba','rummy','chess','domino','kharbga','dots','memory']::text[]));

create table if not exists private.memory_games (
  room_id uuid primary key references public.chk_rooms(id) on delete cascade,
  state jsonb not null,
  updated_at timestamptz not null default now()
);
alter table private.memory_games enable row level security;

create or replace function private.memory_public_state(p_state jsonb)
returns jsonb language plpgsql immutable
set search_path = public, private, pg_temp
as $$
declare
  v_cards jsonb;
  v_visible jsonb := '[]'::jsonb;
  v_idx integer;
  v_item jsonb;
  v_matched boolean;
  v_revealed boolean;
begin
  for v_item in select value from jsonb_array_elements(p_state->'matchedPairs') loop
    v_visible := v_visible || jsonb_build_array((v_item->>0)::integer, (v_item->>1)::integer);
  end loop;
  for v_item in select value from jsonb_array_elements(p_state->'revealed') loop
    v_visible := v_visible || jsonb_build_array(v_item);
  end loop;
  select jsonb_agg(jsonb_build_object(
    'index',n-1,
    'value',case when v_visible @> jsonb_build_array(n-1) then p_state->'deck'->>(n-1) else null end,
    'revealed',v_visible @> jsonb_build_array(n-1),
    'matched',exists (
      select 1 from jsonb_array_elements(p_state->'matchedPairs') pair
      where (pair->>0)::integer=n-1 or (pair->>1)::integer=n-1
    )
  ) order by n)
  into v_cards
  from generate_series(1,jsonb_array_length(p_state->'deck')) n;
  return jsonb_build_object(
    'game','memory-cards','playerCount',p_state->'playerCount',
    'version',p_state->'version','turn',p_state->'turn',
    'status',p_state->'status','phase',p_state->'phase',
    'cards',coalesce(v_cards,'[]'::jsonb),'scores',p_state->'scores',
    'winnerSeats',p_state->'winnerSeats','lastAction',p_state->'lastAction','players',coalesce(p_state->'players','[]'::jsonb),
    'mismatchUntil',case when p_state->>'phase'='mismatch' then p_state->'mismatchUntil' else null end
  );
end;
$$;

create or replace function public.memory_create_room(p_name text,p_max_players integer default 2,p_pairs integer default 8)
returns jsonb language plpgsql security definer
set search_path = public, private, pg_temp
as $$
declare
  v_room uuid; v_code text; v_token text; v_deck jsonb; v_state jsonb;
begin
  if length(trim(coalesce(p_name,''))) not between 1 and 18 then raise exception 'Enter a nickname (1–18 characters).'; end if;
  if p_max_players is null or p_max_players not between 2 and 4 then raise exception 'Choose 2, 3, or 4 players.'; end if;
  if p_pairs is null or p_pairs not between 4 and 32 then raise exception 'Choose between 4 and 32 pairs.'; end if;
  loop
    v_code:=upper(substr(md5(random()::text||clock_timestamp()::text),1,6));
    exit when not exists(select 1 from public.chk_rooms where code=v_code);
  end loop;
  v_token:=replace(gen_random_uuid()::text||gen_random_uuid()::text,'-','');
  select jsonb_agg(card order by random()) into v_deck
  from (select n::text card from generate_series(1,p_pairs) n
        union all select n::text from generate_series(1,p_pairs) n) cards;
  v_state:=jsonb_build_object('game','memory-cards','playerCount',p_max_players,
    'version',0,'turn',0,'status','waiting','phase','first_pick','deck',v_deck,
    'revealed','[]'::jsonb,'matchedPairs','[]'::jsonb,
    'scores',(select jsonb_agg(0 order by n) from generate_series(1,p_max_players) n),
    'mismatchUntil',null,'nextTurn',null,'winnerSeats','[]'::jsonb,'lastAction',null,
    'players',jsonb_build_array(jsonb_build_object('name',trim(p_name),'seat',1)));
  insert into public.chk_rooms(code,status,public_state,game_type,max_players)
  values(v_code,'waiting',private.memory_public_state(v_state),'memory',p_max_players) returning id into v_room;
  insert into public.chk_players(room_id,token,name,seat) values(v_room,v_token,trim(p_name),1);
  insert into private.memory_games(room_id,state) values(v_room,v_state);
  return jsonb_build_object('room_id',v_room,'code',v_code,'token',v_token,'game_type','memory','max_players',p_max_players);
end;
$$;

create or replace function public.memory_join_room(p_code text,p_name text)
returns jsonb language plpgsql security definer
set search_path = public, private, pg_temp
as $$
declare r public.chk_rooms%rowtype; v_token text; v_seat integer; v_players jsonb; v_state jsonb;
begin
  if length(trim(coalesce(p_name,''))) not between 1 and 18 then raise exception 'Enter a nickname (1–18 characters).'; end if;
  select * into r from public.chk_rooms where code=upper(trim(p_code)) for update;
  if not found or r.game_type<>'memory' then raise exception 'Memory Cards room not found.'; end if;
  if r.status<>'waiting' then raise exception 'This room is full or already started.'; end if;
  select state into v_state from private.memory_games where room_id=r.id for update;
  select count(*)+1 into v_seat from public.chk_players where room_id=r.id;
  if v_seat>r.max_players then raise exception 'This room is full.'; end if;
  v_token:=replace(gen_random_uuid()::text||gen_random_uuid()::text,'-','');
  insert into public.chk_players(room_id,token,name,seat) values(r.id,v_token,trim(p_name),v_seat);
  select jsonb_agg(jsonb_build_object('name',name,'seat',seat) order by seat) into v_players from public.chk_players where room_id=r.id;
  v_state:=jsonb_set(v_state,'{players}',coalesce(v_players,'[]'::jsonb),true);
  v_state:=jsonb_set(v_state,'{status}',to_jsonb(case when v_seat=r.max_players then 'playing' else 'waiting' end),true);
  update private.memory_games set state=v_state,updated_at=now() where room_id=r.id;
  update public.chk_rooms set status=case when v_seat=r.max_players then 'playing' else 'waiting' end,
    public_state=private.memory_public_state(v_state) where id=r.id;
  return jsonb_build_object('room_id',r.id,'code',r.code,'token',v_token,'game_type','memory','max_players',r.max_players);
end;
$$;

create or replace function public.memory_get_room(p_code text,p_token text)
returns jsonb language plpgsql security definer
set search_path = public, private, pg_temp
as $$
declare r public.chk_rooms%rowtype; pl public.chk_players%rowtype; v_state jsonb; v_players jsonb;
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code)) and game_type='memory';
  if not found then raise exception 'Memory Cards room not found.'; end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Your room session is invalid.'; end if;
  select state into v_state from private.memory_games where room_id=r.id;
  select jsonb_agg(jsonb_build_object('name',name,'seat',seat) order by seat) into v_players from public.chk_players where room_id=r.id;
  v_state:=jsonb_set(v_state,'{players}',coalesce(v_players,'[]'::jsonb),true);
  return jsonb_build_object('code',r.code,'status',r.status,'game_type','memory','max_players',r.max_players,
    'public',private.memory_public_state(v_state),'seat',pl.seat-1);
end;
$$;

create or replace function public.memory_pick_card(p_code text,p_token text,p_expected_version integer,p_index integer)
returns jsonb language plpgsql security definer
set search_path = public, private, pg_temp
as $$
declare r public.chk_rooms%rowtype; pl public.chk_players%rowtype; s jsonb; v_first integer; v_value text; v_second text; v_matched jsonb; v_scores jsonb; v_pairs integer; v_best integer; v_winners jsonb;
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code)) for update;
  if not found or r.game_type<>'memory' then raise exception 'Memory Cards room not found.'; end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid room session.'; end if;
  if r.status<>'playing' then raise exception 'The game has not started or is finished.'; end if;
  select state into s from private.memory_games where room_id=r.id for update;
  if p_expected_version is distinct from (s->>'version')::integer then raise exception 'The game changed. Refresh and try again.'; end if;
  if (pl.seat-1)<>(s->>'turn')::integer then raise exception 'It is not your turn.'; end if;
  if s->>'phase'='mismatch' then raise exception 'Wait for the cards to turn face down.'; end if;
  if p_index is null or p_index<0 or p_index>=jsonb_array_length(s->'deck') then raise exception 'Invalid card position.'; end if;
  if s->'revealed' @> jsonb_build_array(p_index) or exists(select 1 from jsonb_array_elements(s->'matchedPairs') q where (q->>0)::int=p_index or (q->>1)::int=p_index) then raise exception 'That card is already revealed or matched.'; end if;
  s:=jsonb_set(s,'{version}',to_jsonb((s->>'version')::int+1),true);
  if s->>'phase'='first_pick' then
    s:=jsonb_set(s,'{revealed}',jsonb_build_array(p_index),true);
    s:=jsonb_set(s,'{phase}','"second_pick"'::jsonb,true);
  else
    v_first:=(s->'revealed'->>0)::int;
    s:=jsonb_set(s,'{revealed}',jsonb_build_array(v_first,p_index),true);
    v_value:=s->'deck'->>v_first; v_second:=s->'deck'->>p_index;
    if v_value=v_second then
      s:=jsonb_set(s,'{matchedPairs}',(s->'matchedPairs')||jsonb_build_array(jsonb_build_array(v_first,p_index,pl.seat-1)),true);
      v_scores:=s->'scores';v_scores:=jsonb_set(v_scores,array[(pl.seat-1)::text],to_jsonb((v_scores->>(pl.seat-1))::int+1),true);
      s:=jsonb_set(s,'{scores}',v_scores,true);s:=jsonb_set(s,'{revealed}','[]'::jsonb,true);s:=jsonb_set(s,'{phase}','"first_pick"'::jsonb,true);
      v_pairs:=jsonb_array_length(s->'matchedPairs');
      if v_pairs*2=jsonb_array_length(s->'deck') then
        select max((value)::int) into v_best from jsonb_array_elements_text(v_scores);
        select jsonb_agg(n-1 order by n) into v_winners from jsonb_array_elements_text(v_scores) with ordinality t(value,n) where (value)::int=v_best;
        s:=jsonb_set(s,'{winnerSeats}',coalesce(v_winners,'[]'::jsonb),true);s:=jsonb_set(s,'{status}','"finished"'::jsonb,true);s:=jsonb_set(s,'{phase}','"finished"'::jsonb,true);
        update public.chk_rooms set status='finished' where id=r.id;
      end if;
    else
      s:=jsonb_set(s,'{phase}','"mismatch"'::jsonb,true);
      s:=jsonb_set(s,'{mismatchUntil}',to_jsonb((extract(epoch from clock_timestamp())*1000)::bigint+1200),true);
      s:=jsonb_set(s,'{nextTurn}',to_jsonb((pl.seat) % r.max_players),true);
    end if;
  end if;
  s:=jsonb_set(s,'{lastAction}',jsonb_build_object('type','pick','seat',pl.seat-1,'index',p_index),true);
  update private.memory_games set state=s,updated_at=now() where room_id=r.id;
  update public.chk_rooms set public_state=private.memory_public_state(s) where id=r.id;
  return jsonb_build_object('code',r.code,'status',case when s->>'status'='finished' then 'finished' else r.status end,'game_type','memory','max_players',r.max_players,'public',private.memory_public_state(s),'seat',pl.seat-1);
end;
$$;

create or replace function public.memory_resolve_mismatch(p_code text,p_token text,p_expected_version integer)
returns jsonb language plpgsql security definer
set search_path = public, private, pg_temp
as $$
declare r public.chk_rooms%rowtype; pl public.chk_players%rowtype; s jsonb;
begin
  select * into r from public.chk_rooms where code=upper(trim(p_code)) for update;
  if not found or r.game_type<>'memory' then raise exception 'Memory Cards room not found.'; end if;
  select * into pl from public.chk_players where room_id=r.id and token=p_token;
  if not found then raise exception 'Invalid room session.'; end if;
  select state into s from private.memory_games where room_id=r.id for update;
  if s->>'phase'<>'mismatch' then raise exception 'There is no pending mismatch.'; end if;
  if p_expected_version is distinct from (s->>'version')::int then raise exception 'The game changed. Refresh and try again.'; end if;
  if (pl.seat-1)<>(s->>'turn')::int then raise exception 'Only the active player can resolve the mismatch.'; end if;
  if (extract(epoch from clock_timestamp())*1000)::bigint < (s->>'mismatchUntil')::bigint then raise exception 'Wait until both cards have been shown.'; end if;
  s:=jsonb_set(s,'{version}',to_jsonb((s->>'version')::int+1),true);
  s:=jsonb_set(s,'{revealed}','[]'::jsonb,true);s:=jsonb_set(s,'{phase}','"first_pick"'::jsonb,true);
  s:=jsonb_set(s,'{turn}',s->'nextTurn',true);s:=jsonb_set(s,'{mismatchUntil}','null'::jsonb,true);
  s:=jsonb_set(s,'{nextTurn}','null'::jsonb,true);
  s:=jsonb_set(s,'{lastAction}',jsonb_build_object('type','mismatch_resolved','seat',pl.seat-1),true);
  update private.memory_games set state=s,updated_at=now() where room_id=r.id;
  update public.chk_rooms set public_state=private.memory_public_state(s) where id=r.id;
  return jsonb_build_object('code',r.code,'status',r.status,'game_type','memory','max_players',r.max_players,'public',private.memory_public_state(s),'seat',pl.seat-1);
end;
$$;

revoke all on function private.memory_public_state(jsonb) from public, anon, authenticated;
revoke all on function public.memory_create_room(text,integer,integer) from public;
revoke all on function public.memory_join_room(text,text) from public;
revoke all on function public.memory_get_room(text,text) from public;
revoke all on function public.memory_pick_card(text,text,integer,integer) from public;
revoke all on function public.memory_resolve_mismatch(text,text,integer) from public;
grant execute on function public.memory_create_room(text,integer,integer) to anon,authenticated;
grant execute on function public.memory_join_room(text,text) to anon,authenticated;
grant execute on function public.memory_get_room(text,text) to anon,authenticated;
grant execute on function public.memory_pick_card(text,text,integer,integer) to anon,authenticated;
grant execute on function public.memory_resolve_mismatch(text,text,integer) to anon,authenticated;

commit;
