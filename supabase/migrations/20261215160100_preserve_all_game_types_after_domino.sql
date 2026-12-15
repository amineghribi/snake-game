-- Keep all shipped game modes in the shared room constraint and keep Domino RPC access limited to anonymous room-token sessions.
alter table public.chk_rooms drop constraint if exists chk_rooms_game_type_check;
alter table public.chk_rooms add constraint chk_rooms_game_type_check
  check (game_type = any (array['chkobba'::text,'rummy'::text,'chess'::text,'domino'::text,'kharbga'::text]));
revoke execute on function public.domino_create_room(text,integer) from authenticated;
revoke execute on function public.domino_join_room(text,text) from authenticated;
revoke execute on function public.domino_get_room(text,text) from authenticated;
revoke execute on function public.domino_play_tile(text,text,text,text) from authenticated;
revoke execute on function public.domino_draw_tile(text,text) from authenticated;
revoke execute on function public.domino_pass_turn(text,text) from authenticated;
revoke execute on function public.domino_next_round(text,text) from authenticated;