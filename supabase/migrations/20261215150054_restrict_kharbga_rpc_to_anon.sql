-- Kharbga uses anonymous room tokens, not Supabase Auth sessions.
revoke execute on function public.kharbga_create_room(text) from authenticated;
revoke execute on function public.kharbga_join_room(text,text) from authenticated;
revoke execute on function public.kharbga_get_room(text,text) from authenticated;
revoke execute on function public.kharbga_place_piece(text,text,integer,integer) from authenticated;
revoke execute on function public.kharbga_move_piece(text,text,integer,integer,integer,integer) from authenticated;
revoke execute on function public.kharbga_exchange(text,text,text,integer,integer) from authenticated;
revoke execute on function public.kharbga_resign(text,text) from authenticated;
