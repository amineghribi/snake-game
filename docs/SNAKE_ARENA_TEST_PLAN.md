# Snake Arena — engine and simulation rules

## First playable ruleset
- Supports 2, 3, or 4 individual players in one arena.
- 20×20 grid, three-segment starting snakes, one shared food item.
- One authoritative simulation tick every 200 ms.
- Players submit only a direction; the server decides positions, growth, collisions, food, scores, and winners.
- Immediate 180° reversals are rejected. A new direction is buffered and takes effect on the next tick.
- Hitting a wall, any non-vacating body segment, or another snake's head eliminates that snake.
- Simultaneous heads targeting the same cell are all eliminated.
- A snake may enter a tail cell only when that tail vacates on the same tick.
- Eating food grows the snake and adds one point.
- The match ends when at most one snake remains. If all remaining snakes collide on the same tick, the result is a draw.

## Engine contract
- `createGame({ playerNames, gridSize?, now?, rng? })`
- `setDirection(state, seat, direction, expectedVersion)`
- `advanceTick(state, { now, expectedVersion, rng? })`
- `toPublicState(state)`

The engine is deterministic when supplied with a deterministic random source and timestamp. It is immutable: each action returns a new state and does not modify prior snapshots.

## Backend draft now present
- `supabase/drafts/snake_arena_backend.sql` adds a private state table and service-role-only RPCs for create, join, read, and versioned state commits.
- `supabase/functions/snake-arena/index.ts` is the guest-token Edge Function. It runs the shared engine server-side; the browser submits directions and tick requests, never positions or scores.
- The database locks the room/state rows, validates the player token and expected version, and rejects ticks before the database server's `nextTickAt`.
- Public Realtime snapshots strip the pending direction and do not expose the private state table.
- The backend is a draft only; no migration or Edge Function has been applied to Supabase production.

## Release gates
- Node unit tests cover 2–4 players, movement, direction buffering, timing, walls, body collision, simultaneous collision, tail-vacating, food growth, stale versions, and match completion.
- PostgreSQL 17 integration tests cover 2/3/4-player room lifecycle, private-state isolation, direction commits, stale versions, and server-time tick guards.
- The browser adapter is wired into the lobby and renders the 20×20 arena on a canvas. It supports room-code create/join, keyboard and on-screen steering, Realtime updates, and reconnect through the saved room token.
- Next phase: Edge Function runtime checks and browser multiplayer tests, including concurrent tick requests, reconnects, mobile controls, and a full 2–4 player match.
