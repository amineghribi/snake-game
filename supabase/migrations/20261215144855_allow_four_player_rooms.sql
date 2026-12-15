alter table public.chk_players drop constraint if exists chk_players_seat_check;
alter table public.chk_players add constraint chk_players_seat_check check (seat between 1 and 4);
