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

## Backend integration requirements
- Store authoritative state in a private table; do not accept client-authored positions or scores.
- A room-token RPC may queue a direction after validating the player's seat and expected version.
- Any client may request a tick, but the RPC must lock the game row and compare server time against `nextTickAt`; at most one request may advance each tick.
- Use PostgreSQL row locks and optimistic versions to serialize concurrent tick requests.
- Publish only the public snapshot through the existing room row/Realtime channel.
- Do not add a production migration until the migration ledger is reconciled and an isolated development database has passed integration tests.

## Release gates
- Unit tests cover 2–4 players, movement, direction buffering, timing, walls, body collision, simultaneous collision, tail-vacating, food growth, stale versions, and match completion.
- Next phase: server RPC integration and browser multiplayer tests, including concurrent tick requests and reconnects.
