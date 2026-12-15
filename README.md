# Tunisian Games

A real-time multiplayer platform for traditional Tunisian games and online chess, using private room codes.

## Stack

- Static HTML/CSS/JavaScript frontend
- Supabase Postgres RPC, Realtime and Edge Functions
- Vercel hosting connected to GitHub

## Game modes

- **Chkobba:** two-player Tunisian card game.
- **Rummy 13:** 2–4 players, draw/discard, sets, sequences, jokers and server-validated declarations.
- **Kharbga 7×7:** two-player Tunisian strategy game with placement/movement phases, captures and exchange rules.
- **Chess Rapid:** standard 1v1 chess, 10 minutes per player (10+0), private six-character rooms and authoritative live clocks.

The shared room constraint also preserves the existing Domino game-type value; its frontend integration is separate.

## Chess Rapid

- Room creator plays White; the second player joins as Black.
- All legal moves are validated server-side with chess.js.
- Castling, en passant, promotion, checkmate, stalemate and insufficient-material draws are supported.
- Threefold-repetition and fifty-move claims, automatic fivefold repetition and seventy-five-move draws are supported.
- Resignation, draw offers and acceptance are supported.
- Server-authoritative clocks continue during refreshes and disconnects.
- Move history and FEN are stored in the private schema.

## Deployment and security

- The browser uses only the Supabase publishable key.
- The Chess Edge Function uses SUPABASE_SERVICE_ROLE_KEY server-side; never expose it in browser code.
- Chess RPC functions are executable only by service_role. Anonymous room tokens are validated by the Edge Function.
- JWT gateway verification is disabled for the Chess function because the game uses its own room-token authentication.
- Deploy supabase/functions/chess and apply the Chess SQL migrations in timestamp order.
- Vercel deploys the static frontend from GitHub.

## Setup

1. Link the Supabase project and apply the SQL migrations in supabase/migrations.
2. Deploy the Chess Edge Function with the repository Supabase configuration.
3. Connect the GitHub repository to Vercel and deploy the frontend.
4. Open the site, choose a game, create a room and share its invite code.

## Domino Double-Six Draw

- Double-Six set (28 tiles), Draw variant, 2–4 players with individual scoring.
- 7 tiles each for 2–3 players; 6 each for 4 players. Highest double opens; highest tile is fallback.
- Draw only when no legal tile is held; two stock tiles remain undrawn.
- Lowest pip total wins a blocked round; ties score no points.
- Match target: 100 points for 2 players; 61 points for 3–4 players.
- English/Arabic interface. Private hands and stock are stored in the RLS-protected `private.domino_games` table and accessed through token-checked RPCs.
