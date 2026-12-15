create or replace function public.chk_join_room(p_code text,p_name text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare r public.chk_rooms%rowtype; tok text; deck jsonb; h1 jsonb; h2 jsonb; tab jsonb; rest jsonb;
begin
 if length(trim(coalesce(p_name,'')))<1 or length(p_name)>18 then raise exception 'Enter a nickname (1–18 characters).'; end if;
 select * into r from public.chk_rooms where code=upper(trim(p_code)) for update;
 if not found then raise exception 'Room code not found.'; end if;
 if r.game_type<>'chkobba' then raise exception 'This room is for Rummy. Select Rummy to join.'; end if;
 if r.status<>'waiting' then raise exception 'This room is already full or the game has started.'; end if;
 tok:=md5(random()::text||clock_timestamp()::text||pg_backend_pid()::text)||md5(random()::text||clock_timestamp()::text);
 insert into public.chk_players(room_id,token,name,seat) values(r.id,tok,trim(p_name),2);
 deck:=public.chk_make_deck();
 h1:=jsonb_build_array(deck->0,deck->1,deck->2);
 h2:=jsonb_build_array(deck->3,deck->4,deck->5);
 tab:=jsonb_build_array(deck->6,deck->7,deck->8,deck->9);
 select coalesce(jsonb_agg(x order by n),'[]'::jsonb) into rest
 from jsonb_array_elements(deck) with ordinality a(x,n) where n>10;
 insert into public.chk_private_games(room_id,state) values(r.id,jsonb_build_object(
  'hands',jsonb_build_array(h1,h2),'deck',rest,'captured',jsonb_build_array('[]'::jsonb,'[]'::jsonb),
  'turn',1,'last_capture',1,'scobas',jsonb_build_array(0,0)));
 update public.chk_rooms set status='playing',public_state=jsonb_build_object(
  'table',tab,
  'players',(select jsonb_agg(jsonb_build_object('name',name,'seat',seat) order by seat) from public.chk_players where room_id=r.id),
  'scores',jsonb_build_array(0,0),'turn',1,'last_action','Game started! '||trim(p_name)||' joined the table.'
 ) where id=r.id;
 return jsonb_build_object('room_id',r.id,'code',r.code,'token',tok);
end $$;
