# Tunisian Games

A real-time multiplayer games platform for playing with friends using private room codes.

## Stack

- Static HTML, CSS and JavaScript frontend
- Supabase PostgreSQL RPC, Realtime and Edge Functions
- Vercel hosting connected to GitHub

## Playable frontend modes

- **Chkobba** — two-player Tunisian card game with server-side card actions and score history.
- **Rummy 13** — 2–4 players, draw/discard, groups and declaration.
- **Chess Rapid** — standard 1v1 chess, 10 minutes per player (10+0), private six-character rooms, live clocks and move synchronization.

The database also contains backend game-mode work for Kharbga and Domino; their frontend integration is tracked separately.

## Chess mode

- White is assigned to the room creator; Black joins second.
- Legal moves are validated server-side with chess.js.
- Supports castling, en passant, promotion, checkmate, stalemate and insufficient-material draws.
- Supports threefold-repetition and fifty-move draw claims, plus automatic fivefold-repetition and seventy-five-move draws.
- Supports resignation, draw offers and draw acceptance.
- The 10-minute clocks are authoritative on the server; refreshing or disconnecting does not pause the clock.
- Move history and current FEN are persisted in a private schema.

## Deployment and security

- The browser uses only the Supabase publishable key.
- The Chess Edge Function uses SUPABASE_SERVICE_ROLE_KEY server-side; never expose it in browser code.
- Chess RPC functions are executable only by service_role. Room tokens are validated by the Edge Function.
- The Chess function is configured with JWT gateway verification disabled because this game uses anonymous room tokens; its actions validate those tokens server-side.
- Deploy the Chess Edge Function from supabase/functions/chess and apply the Chess migrations in timestamp order.
- Vercel deploys the static frontend from the connected GitHub branch.

## Rules note

Chkobba and Rummy have local variants. Validate scoring and special rules with players before using the platform competitively.