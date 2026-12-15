alter table public.chk_rooms drop constraint if exists chk_rooms_game_type_check;
alter table public.chk_rooms add constraint chk_rooms_game_type_check check (game_type = any (array['chkobba'::text,'rummy'::text,'kharbga'::text,'domino'::text,'chess'::text]));
