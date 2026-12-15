create or replace function public.chk_create_room(p_name text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare rid uuid; v_code text; tok text;
begin
  if length(trim(coalesce(p_name,''))) < 1 or length(p_name) > 18 then raise exception 'Enter your nickname (1–18 characters).'; end if;
  loop
    v_code := upper(substr(md5(random()::text || clock_timestamp()::text || pg_backend_pid()::text),1,6));
    exit when not exists(select 1 from public.chk_rooms r where r.code=v_code);
  end loop;
  tok := md5(random()::text || clock_timestamp()::text || pg_backend_pid()::text) || md5(random()::text || clock_timestamp()::text);
  insert into public.chk_rooms(code,status,public_state) values(v_code,'waiting',jsonb_build_object(
    'table', '[]'::jsonb, 'players', jsonb_build_array(jsonb_build_object('name',trim(p_name),'seat',1)),
    'scores', jsonb_build_array(0,0), 'turn',1, 'last_action','Room created. Waiting for a friend.'
  )) returning id into rid;
  insert into public.chk_players(room_id,token,name,seat) values(rid,tok,trim(p_name),1);
  return jsonb_build_object('room_id',rid,'code',v_code,'token',tok);
end $$;
