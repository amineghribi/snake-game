create or replace function public.rummy_make_deck()
returns jsonb language sql volatile set search_path=public,pg_temp as $$
 with wild as (
  select (array['A','2','3','4','5','6','7','8','9','10','J','Q','K'])[floor(random()*13)::int+1] as wild_rank
 ), cards as (
  select jsonb_build_object(
   'id','d'||pack||'_'||suit||'_'||rank,'pack',pack,'suit',suit,'rank',rank,
   'value',case rank when 'A' then 1 when 'J' then 10 when 'Q' then 10 when 'K' then 10 else rank::int end,
   'joker',(rank=wild.wild_rank),'wild',(rank=wild.wild_rank)
  ) as card, wild.wild_rank
  from generate_series(1,2) pack
  cross join unnest(array['clubs','diamonds','hearts','spades']) suit
  cross join unnest(array['A','2','3','4','5','6','7','8','9','10','J','Q','K']) rank
  cross join wild
  union all
  select jsonb_build_object('id','joker_'||n,'pack',0,'suit',null,'rank','JOKER','value',0,'joker',true,'wild',false) as card, wild.wild_rank
  from generate_series(1,4) n cross join wild
 )
 select jsonb_agg(card||jsonb_build_object('wild_rank',wild_rank) order by random()) from cards
$$;

create or replace function public.rummy_join_room(p_code text,p_name text)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare r public.chk_rooms%rowtype; tok text; n integer; seat_no integer; deck jsonb; hands jsonb:='[]'::jsonb;
 one_hand jsonb; rest jsonb; top_card jsonb; i integer; players_json jsonb; wild_rank text;
begin
 if length(trim(coalesce(p_name,'')))<1 or length(p_name)>18 then raise exception 'Enter a nickname (1–18 characters).'; end if;
 select * into r from public.chk_rooms where code=upper(trim(p_code)) for update;
 if not found then raise exception 'Room code not found.'; end if;
 if r.game_type<>'rummy' then raise exception 'This room is for Chkobba. Select Chkobba to join.'; end if;
 if r.status<>'waiting' then raise exception 'This Rummy room has already started.'; end if;
 select count(*) into n from public.chk_players where room_id=r.id;
 if n>=r.max_players then raise exception 'This room is full.'; end if;
 seat_no:=n+1; tok:=md5(random()::text||clock_timestamp()::text||pg_backend_pid()::text)||md5(random()::text||clock_timestamp()::text);
 insert into public.chk_players(room_id,token,name,seat) values(r.id,tok,trim(p_name),seat_no);
 select coalesce(jsonb_agg(jsonb_build_object('name',name,'seat',seat) order by seat),'[]'::jsonb)
 into players_json from public.chk_players where room_id=r.id;
 if seat_no=r.max_players then
  deck:=public.rummy_make_deck(); wild_rank:=deck->0->>'wild_rank';
  for i in 1..r.max_players loop
   select coalesce(jsonb_agg(d.card order by d.ord),'[]'::jsonb) into one_hand
   from jsonb_array_elements(deck) with ordinality d(card,ord)
   where d.ord between ((i-1)*13+1) and (i*13);
   hands:=hands||jsonb_build_array(one_hand);
  end loop;
  top_card:=deck->(r.max_players*13);
  select coalesce(jsonb_agg(d.card order by d.ord),'[]'::jsonb) into rest
  from jsonb_array_elements(deck) with ordinality d(card,ord) where d.ord>(r.max_players*13+1);
  insert into public.chk_private_games(room_id,state) values(r.id,jsonb_build_object(
   'game_type','rummy','hands',hands,'deck',rest,'discard_pile',jsonb_build_array(top_card),
   'turn',1,'phase','draw','round',1,'scores',jsonb_build_array(0,0,0,0),'max_players',r.max_players,'last_drawn_card',null,'wild_rank',wild_rank));
  update public.chk_rooms set status='playing',public_state=jsonb_build_object(
   'game_type','rummy','max_players',r.max_players,'players',players_json,'scores',jsonb_build_array(0,0,0,0),
   'turn',1,'phase','draw','stock_count',jsonb_array_length(rest),'discard_top',top_card,'wild_rank',wild_rank,
   'last_action','Rummy started! All players are seated.')
  where id=r.id;
 else
  update public.chk_rooms set public_state=jsonb_build_object('game_type','rummy','max_players',r.max_players,
   'players',players_json,'scores',jsonb_build_array(0,0,0,0),'turn',1,'phase','waiting',
   'last_action',trim(p_name)||' joined. Waiting for '||(r.max_players-seat_no)||' more player(s).') where id=r.id;
 end if;
 return jsonb_build_object('room_id',r.id,'code',r.code,'token',tok,'game_type','rummy','max_players',r.max_players);
end $$;

revoke all on function public.rummy_make_deck() from public,anon,authenticated;
revoke all on function public.rummy_group_is_valid(jsonb,text) from public,anon,authenticated;
revoke all on function public.rummy_validate_hand(jsonb,jsonb) from public,anon,authenticated;
revoke all on function public.rummy_create_room(text,integer) from public,authenticated;
revoke all on function public.rummy_join_room(text,text) from public,authenticated;
revoke all on function public.rummy_get_room(text,text) from public,authenticated;
revoke all on function public.rummy_draw(text,text,text) from public,authenticated;
revoke all on function public.rummy_discard(text,text,text,boolean,jsonb) from public,authenticated;
grant execute on function public.rummy_create_room(text,integer) to anon;
grant execute on function public.rummy_join_room(text,text) to anon;
grant execute on function public.rummy_get_room(text,text) to anon;
grant execute on function public.rummy_draw(text,text,text) to anon;
grant execute on function public.rummy_discard(text,text,text,boolean,jsonb) to anon;
