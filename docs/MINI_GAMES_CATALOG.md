# 2–4 player mini-games catalogue

## Product requirements

- Every mini-game must support 2, 3, and 4 human players.
- Players use the same guest identity, room codes, invite links, presence, reconnection, and match lifecycle as the existing games.
- A game may offer free-for-all or team play, but the supported player counts must be explicit and tested.
- The server is authoritative for turns, movement, collisions, scoring, round completion, and match results. The browser is a renderer/input client, not the source of truth.
- Existing Chkobba, Rummy, Kharbga, Chess, and Domino modes must remain available.
- The catalogue and games must support Arabic, French, and English, with RTL for Arabic.

## Recommended collection

| Mini-game | 2 players | 3 players | 4 players | Main interaction |
| --- | --- | --- | --- | --- |
| Snake Arena | 1v1 | 3-player FFA | 4-player FFA | Real-time movement, collision, survival |
| Mini Football | 1v1 | 3-player FFA | 2v2 or 4-player FFA | Real-time ball and player movement |
| Sumo Arena | 1v1 | 3-player FFA | 4-player FFA | Real-time movement, pushing, arena hazards |
| Tank Battle | 1v1 | 3-player FFA | 2v2 or 4-player FFA | Turn/real-time movement, aiming, projectiles |
| Micro Racing | 1v1 | 3-player race | 4-player race | Real-time race, checkpoints, lap validation |
| Bomber Arena | 1v1 | 3-player FFA | 2v2 or 4-player FFA | Grid movement, timed hazards, elimination |
| Air Hockey | 1v1 | 3-player triangular arena | 2v2 | Real-time puck physics and scoring |
| Pool | 1v1 | 3-player rotation/cutthroat | 2v2 or cutthroat | Turn-based shots and rules validation |
| Dots and Boxes | 1v1 | 3-player turn order | 4-player turn order | Turn-based edge placement and box scoring |
| Memory Cards | 1v1 | 3-player turn order | 4-player turn order | Turn-based card matching and scoring |

Team and free-for-all formats should be selectable only where the rules are clearly defined. A 3-player mode must not be a hidden or unbalanced workaround for a 2v2 game.

## Implementation order

### 1. Dots and Boxes — first technical pilot
- Deterministic, turn-based rules make server validation straightforward.
- Supports 2, 3, and 4 players without real-time physics.
- Exercises shared rooms, seat assignment, turn ownership, scoring, reconnection, and completed-match recording.
- Acceptance: reject out-of-range edges, already occupied edges, wrong-turn moves, stale versions, and client-authored score changes. Grant an extra turn only when a valid move completes one or more boxes, according to the selected ruleset.

### 2. Memory Cards
- Reuse the turn and scoring foundation from Dots and Boxes.
- Keep unmatched card identities hidden from other players until a match is revealed.
- Validate picks, pair resolution, turn changes, and completion on the server.

### 3. Snake Arena
- Introduce server-authoritative or server-verified real-time tick simulation only after room presence and reconnect behavior are proven.
- Validate input rate, movement direction, collision, food spawning, round end, and score server-side.
- Avoid accepting arbitrary client coordinates or client-declared winners.

### 4. Real-time arena games
- Sumo Arena, Mini Football, Air Hockey, Tank Battle, Micro Racing, and Bomber Arena.
- Choose a simulation strategy per game (server tick, deterministic lockstep, or validated action events) after latency and concurrency tests.
- Never use client-only physics outcomes for competitive rankings.

### 5. Pool
- Implement turn-based rules and shot validation with a server-authoritative rules engine.
- Validate legal first contact, pocketed balls, turn ownership, fouls, and match completion.

## Shared multiplayer contract

Each mini-game should integrate through a narrow adapter rather than duplicate the lobby:

- `createRoom(options)`
- `joinRoom(code, options)`
- `getSnapshot(room, playerToken)`
- `submitAction(room, playerToken, expectedVersion, action)`
- `subscribe(room, onSnapshot)`
- `leaveRoom(room, playerToken)`
- `reconnect(room, playerToken)`

The backend must derive the acting seat from the player token. It must not trust a seat, player ID, nickname, or score submitted by the browser.

## Data and ranking rules

- Record a match only when the server transitions it to a valid completed state.
- Keep per-game stats separate from the global ranking.
- Do not reward abandoned games, duplicate result submissions, repeated self-play farming, or invalidated matches.
- Define and publish the global ranking formula before enabling public rankings.
- Keep leaderboards read-only to clients and derive entries from validated match records.

## Release gates

- Unit tests for every legal and illegal game action.
- Integration tests for 2, 3, and 4 seats, full rooms, wrong game codes, invalid tokens, stale versions, disconnect/reconnect, and match completion.
- Privacy tests for hidden hands/cards and unrevealed information.
- Browser E2E on preview deployments before any production release.
- No production database schema changes until a verified backup and migration reconciliation are complete.
