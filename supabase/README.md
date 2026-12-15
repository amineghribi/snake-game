# Supabase game backend

This project uses the existing Supabase project for private multiplayer rooms. The browser stores only a per-player room token; private hands and the stock remain in `chk_private_games`, while `chk_rooms.public_state` contains only shared table information.

## Room metadata

- `chk_rooms.game_type`: `chkobba` or `rummy`.
- `chk_rooms.max_players`: 2–4 (Chkobba continues to use 2).
- `chk_players.seat`: 1–4.
- RLS remains enabled on `chk_rooms`, `chk_players`, and `chk_private_games`. Public clients read room updates through the existing room-state SELECT policy; private hands are returned only by token-checking RPCs.

## Rummy 13-card rules

- Two 52-card decks plus four printed jokers.
- One randomly selected rank is the wild-joker rank; both copies of all four suits of that rank are wild.
- 13 cards are dealt to each of 2–4 players.
- On a turn, draw from stock or discard, then discard one card.
- A valid declaration must partition all 13 remaining cards into groups of at least 3, with at least two sequences including at least one pure sequence. Groups can be sets or sequences.
- The server validates groups and calculates penalty points (face cards and aces = 10, printed/wild jokers = 0, number cards = face value; opponents' penalty is capped at 80).

## Rummy RPCs

- `rummy_create_room(p_name, p_max_players)`
- `rummy_join_room(p_code, p_name)`
- `rummy_get_room(p_code, p_token)`
- `rummy_draw(p_code, p_token, p_source)`
- `rummy_discard(p_code, p_token, p_card_id, p_declare, p_groups)`

The deck builder and declaration validators are internal helpers; execution is revoked from public client roles. Public RPCs are granted to `anon` because this game uses room tokens rather than Supabase Auth accounts.

## Remote database history

Rummy backend changes are recorded in the linked Supabase project's migration history under:

- `add_rummy_multiplayer_game`
- `fix_rummy_rpc_and_validation`
- `correct_rummy_pure_sequence_validation`
- `fix_rummy_set_validation`
- `allow_four_player_rooms`
- `add_rummy_wild_joker_and_lock_helpers`
- `prevent_cross_game_room_joins`

The remote project is the deployed database source of truth. Keep future schema changes in checked-in SQL migrations before promoting them to production.


## Domino Double-Six Draw

The Domino mode shares `chk_rooms` and `chk_players` but stores the complete tile stock and all player hands in the RLS-protected `private.domino_games` table. Public room state contains only the visible chain, open ends, turn, scores, round, and stock count. All state transitions run through token-checked SECURITY DEFINER RPCs.

- Rules: Double-Six (28 tiles), Draw variant, 2–4 individual players.
- Deal: 7 tiles per player for 2–3 players; 6 tiles each for 4 players. The opening tile is the highest double in the dealt hands, or the highest tile if no double was dealt.
- Draw: players draw only when they have no playable tile; drawing stops when two stock tiles remain.
- Block: when every player passes, the player with the lowest pip total wins the round; a tie awards no points.
- Scoring: round winner receives the opponents' remaining pips. Match target is 100 points for 2 players and 61 for 3–4 players.
- Interface: English/Arabic toggle; four-player mode is individual, not teams.

### Domino RPCs

- `domino_create_room(p_name, p_max_players)`
- `domino_join_room(p_code, p_name)`
- `domino_get_room(p_code, p_token)`
- `domino_play_tile(p_code, p_token, p_tile_id, p_end)`
- `domino_draw_tile(p_code, p_token)`
- `domino_pass_turn(p_code, p_token)`
- `domino_next_round(p_code, p_token)`

The reproducible database migration is `supabase/migrations/20261215160000_add_domino_draw_multiplayer_game.sql`. It extends the existing game-type constraint without removing Chkobba, Rummy, or Chess, and adds only the Domino private state table and RPCs.
