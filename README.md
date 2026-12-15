# Tunisian Games

A lightweight, real-time multiplayer games platform for playing with friends using private room codes.

## Stack

- Static HTML, CSS and JavaScript frontend
- Supabase PostgreSQL RPC and Realtime
- Supabase Edge Functions for server-validated game logic
- Vercel hosting, connected to GitHub

## Playable frontend modes

- **Chkobba** — two-player Tunisian card game with server-side card actions and score history.
- **Chess Rapid** — standard 1v1 chess, 10 minutes per player (10+0), private six-character rooms, live clocks and move synchronization.

The database also contains game-mode backend work for Rummy, Kharbga and Domino. Their frontend integration is tracked separately; the current game selector exposes Chkobba and Chess.

## Chess mode

- White is assigned to the room creator; Black joins second.
- Legal moves are validated server-side with chess.js.
- Supports castling, en passant, promotion, checkmate, stalemate and insufficient-material draws.
- Supports threefold-repetition and fifty-move draw claims, plus automatic fivefold-repetition and seventy-five-move draws.
- Supports resignation, draw offers and draw acceptance.
- The 10-minute clocks are authoritative on the server; refreshing or disconnecting does not pause the clock.
- Move history and the current FEN are persisted in a private schema.

## Deployment and security

- The browser uses only the Supabase publishable key.
- The Chess Edge Function uses the server-side SUPABASE_SERVICE_ROLE_KEY; never place this key in frontend code.
- Chess database RPC functions are executable only by service_role. Player room tokens are validated by the Edge Function.
- Deploy the chess Edge Function from supabase/functions/chess.
- Apply the Chess SQL migrations in timestamp order from supabase/migrations.
- Vercel deploys the static frontend from the connected GitHub branch.

## Chkobba rules note

This is an initial playable rules implementation. Local Chkobba variants differ, and the scoring/combination rules should be validated with Tunisian players before a public competitive launch.