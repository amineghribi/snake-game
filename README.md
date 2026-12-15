# Tunisian Games

A lightweight, real-time multiplayer platform for traditional Tunisian games, built with static HTML/CSS/JavaScript, Supabase Postgres RPC + Realtime, and Vercel.

## Stack
- Static HTML/CSS/JavaScript frontend
- Supabase Postgres RPC + Realtime
- Vercel hosting (GitHub-connected deployment)

## Game modes
- **Chkobba:** existing two-player Tunisian card game.
- **Rummy:** existing 13-card Rummy mode for 2–4 players, with sets, sequences, jokers and server-validated declarations.
- **Kharbga 7×7:** two-player Tunisian strategy game with 24 pieces each, placement and movement phases, orthogonal moves, sandwich captures, forced continuation of additional captures, and the defender-requested one-for-two exchange sequence.

## Kharbga setup
1. Apply `supabase/migrations/20261215000100_add_kharbga_7x7.sql` to the linked Supabase project.
2. Deploy the repository to Vercel.
3. Select Kharbga, enter a nickname, create a room, and share the six-character invite code or invite link.
4. The second player selects Kharbga, enters a nickname and joins with the code.

Kharbga reuses the existing `chk_rooms`, `chk_players`, and `chk_private_games` tables. All game actions are validated by Postgres RPC functions; clients never write the authoritative board directly.

## Security
- The browser uses only the Supabase publishable key.
- Never put a service-role key in browser code.
- Kharbga RPCs validate the per-player room token, turn, phase, piece ownership, and legal movement.
- Private session tokens are not included in public room state.

## Existing modes
The Kharbga migration preserves existing Chkobba, Rummy, Chess and Domino game-type values in the shared room constraint. The Rummy client and its 13-card rules are retained.


## Domino Double-Six Draw

- Double-Six set (28 tiles), Draw variant, 2–4 players.
- Individual scoring for every player, including four-player rooms; no teams.
- Deal 7 tiles each for 2–3 players and 6 each for 4 players.
- The highest double in the dealt hands opens the chain; if no double is dealt, the highest tile opens.
- Draw only when no legal tile is available; stop drawing when two stock tiles remain.
- The lowest pip total wins a blocked round; a tied block awards no points.
- Match target: 100 points for 2 players; 61 points for 3–4 players.
- Bilingual English/Arabic Domino interface.

Domino uses the existing room codes, player tokens, server-validated Supabase RPCs and Realtime updates. The stock and all private hands live in the RLS-protected private.domino_games table.
