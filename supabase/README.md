# Supabase game backend

This project uses the existing Supabase project for private multiplayer rooms. The browser stores only a per-player room token; private hands and the stock remain in `chk_private_games`, while `chk_rooms.public_state` contains shared room and game information.

## Room metadata

- `chk_rooms.game_type`: `chkobba`, `rummy`, `chess`, `domino`, or `kharbga`.
- `chk_rooms.max_players`: 2–4 (Chkobba and Kharbga use 2).
- `chk_players.seat`: 1–4.
- RLS remains enabled on the shared room tables. Public game actions are handled by token-checking RPCs rather than direct browser writes.

## Rummy 13-card rules

- Two 52-card decks plus four printed jokers.
- One randomly selected rank is the wild-joker rank; both copies of all four suits of that rank are wild.
- 13 cards are dealt to each of 2–4 players.
- On a turn, draw from stock or discard, then discard one card.
- A valid declaration must partition all 13 remaining cards into groups of at least 3, with at least two sequences including at least one pure sequence. Groups can be sets or sequences.
- The server validates groups and calculates penalty points (face cards and aces = 10, printed/wild jokers = 0, number cards = face value; opponents' penalty is capped at 80).

## Kharbga 7×7 rules

- Two players; 24 pieces per player on a 7×7 board, leaving the central Malha empty.
- Players alternate placement. Once all 48 pieces are placed, the attacker moves first.
- Movement is one orthogonal cell into an empty cell.
- Sandwich captures remove up to three contiguous enemy pieces when bracketed by the moving player's piece and another friendly piece.
- If another capture is available with the same moved piece, the server requires the capture continuation before the turn changes.
- Defender-requested exchange protocol: defender selects one piece, attacker offers one piece, defender confirms or declines, and after confirmation the attacker offers a second distinct piece; the three selected pieces are removed.
- The database is authoritative for turns, captures, exchange state, and win/resignation state.

## Kharbga RPCs

- `kharbga_create_room(p_name)`
- `kharbga_join_room(p_code, p_name)`
- `kharbga_get_room(p_code, p_token)`
- `kharbga_place_piece(p_code, p_token, p_row, p_col)`
- `kharbga_move_piece(p_code, p_token, p_from_row, p_from_col, p_to_row, p_to_col)`
- `kharbga_exchange(p_code, p_token, p_action, p_row, p_col)`
- `kharbga_resign(p_code, p_token)`

## Existing Rummy RPCs

- `rummy_create_room(p_name, p_max_players)`
- `rummy_join_room(p_code, p_name)`
- `rummy_get_room(p_code, p_token)`
- `rummy_draw(p_code, p_token, p_source)`
- `rummy_discard(p_code, p_token, p_card_id, p_declare, p_groups)`

The deck builder and declaration validators are internal helpers; public actions are token-validated RPCs. Keep the shared room game-type constraint inclusive of all existing modes when adding future games.

## Remote database history

Existing Rummy backend changes are recorded in the linked Supabase project's migration history under:

- `add_rummy_multiplayer_game`
- `fix_rummy_rpc_and_validation`
- `correct_rummy_pure_sequence_validation`
- `fix_rummy_set_validation`
- `allow_four_player_rooms`
- `add_rummy_wild_joker_and_lock_helpers`
- `prevent_cross_game_room_joins`

The remote project is the deployed database source of truth. Keep future schema changes in checked-in SQL migrations before promoting them to production.


## Domino Double-Six Draw

Domino shares chk_rooms and chk_players but stores all hands and the stock in the RLS-protected private.domino_games table. Public room state exposes only the visible chain, open ends, turn, scores, round and stock count. The browser receives only the current player's hand through a token-checked RPC.

### Rules and configuration

- Double-Six tile set: 28 unique tiles.
- Draw variant, 2–4 players, individual scoring (no teams).
- 7 tiles each for 2–3 players; 6 each for 4 players.
- Highest double starts; highest tile is the fallback if no double was dealt.
- Draw only when no playable tile is held; two tiles remain in the stock and are not drawn.
- A blocked round is decided by the lowest pip total; ties score no points.
- Match target: 100 points for 2 players, 61 points for 3–4 players.
- English/Arabic interface toggle.

### Domino RPCs

- domino_create_room(p_name, p_max_players)
- domino_join_room(p_code, p_name)
- domino_get_room(p_code, p_token)
- domino_play_tile(p_code, p_token, p_tile_id, p_end)
- domino_draw_tile(p_code, p_token)
- domino_pass_turn(p_code, p_token)
- domino_next_round(p_code, p_token)

Migrations: 20261215160000_add_domino_draw_multiplayer_game.sql and 20261215160100_preserve_all_game_types_after_domino.sql. The shared room constraint retains Chkobba, Rummy, Chess, Domino and Kharbga.
