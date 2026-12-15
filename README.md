# Chkobba Tunisia

A lightweight, real-time Tunisian games platform built with static HTML/CSS/JavaScript, Supabase Postgres RPC + Realtime, and Vercel.

## Stack
- Static HTML/CSS/JS frontend
- Supabase Postgres RPC + Realtime
- Vercel hosting (GitHub-connected deployment)

## Game modes
- **Chkobba:** existing two-player Tunisian card game.
- **Kharbga 7×7:** two-player Tunisian strategy game, 24 pieces each, placement and movement phases, orthogonal moves, sandwich captures, forced continuation of additional captures, and the defender-requested one-for-two exchange sequence.
- **Rummy:** existing Supabase RPC/database functions are retained. The current static frontend revision does not yet include its complete playable client UI, so its lobby selector remains disabled rather than incorrectly routing users into Chkobba.

## Kharbga setup
1. Apply `supabase/migrations/20261215000100_add_kharbga_7x7.sql` to the linked Supabase project.
2. Deploy the repository to Vercel.
3. Select Kharbga, enter a nickname, create a room, and share the six-character invite code or link.
4. The second player selects Kharbga, enters a nickname and joins with the code.

The Kharbga mode reuses `chk_rooms`, `chk_players`, and `chk_private_games`. All moves are validated by Postgres RPC functions; clients never write the authoritative board directly.

## Security
- The browser uses only the Supabase publishable key.
- Do not put the service-role key in browser code.
- Game RPCs require the per-player room token and validate turn, phase, ownership, and legal movement.
- Private session tokens are not included in public room state.

## Existing modes
The Kharbga migration preserves the existing Chkobba, Rummy, Chess, and Domino game-type values in the shared room constraint.
