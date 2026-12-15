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
