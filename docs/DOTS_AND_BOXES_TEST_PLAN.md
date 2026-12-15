# Dots and Boxes — integration and test plan

## Current implementation

- Lobby card and 2/3/4-player room-size selection.
- Dedicated responsive board UI using a 4×4 box grid.
- Game-specific client adapter for create, join, get, move, refresh, invite links, and Realtime refresh.
- Server-side SQL draft using the existing `chk_rooms` / `chk_players` room contract and a private game-state table.
- Rules engine unit tests for 2/3/4 players, turn ownership, stale versions, bounds, duplicate edges, scoring, extra turns, immutable snapshots, and tied results.

## Backend RPC contract

- `dots_create_room(p_name, p_max_players)`
- `dots_join_room(p_code, p_name)`
- `dots_get_room(p_code, p_token)`
- `dots_move(p_code, p_token, p_expected_version, p_orientation, p_row, p_col)`

The acting seat is resolved from the room token in the database. The client never submits a seat or score. Move validation and scoring are done in a single transaction with row locks and an expected-version check.

## Database safeguards

- Private game state belongs in the non-exposed `private` schema.
- The private table has RLS enabled and no client policies.
- Public room state contains only board edges, box owners, scores, turn, and public player names.
- RPCs use SECURITY DEFINER only for the token-authorized room contract, use a fixed search path, fully qualify table names, revoke default PUBLIC execution, and grant only the application roles.
- The existing room game-type check must be extended additively to include `dots`.
- The SQL file under `supabase/drafts` is not a migration and has not been applied. Convert it into a timestamped migration using the Supabase CLI after the development branch is available.

## Required verification before merge

1. Apply the SQL to an isolated Supabase development branch.
2. Run create/join/get/move tests for 2, 3, and 4 players.
3. Confirm wrong-token, wrong-turn, duplicate-edge, out-of-range, stale-version, full-room, wrong-game, and post-finish requests are rejected.
4. Confirm two concurrent moves cannot both commit for the same version.
5. Confirm all clients receive updated board state through Realtime.
6. Confirm refresh/reconnect restores the same seat and board.
7. Confirm a client cannot read the private game-state table directly.
8. Browser-test the game on desktop and mobile.
9. Point the Vercel preview environment to the development branch and run multiplayer browser E2E.
10. Only after those gates pass, merge the migration and frontend through the normal release path.

## Current limitations

- The UI and RPC adapter are committed, but the SQL backend remains a draft.
- The SQL has not been executed or validated against a PostgreSQL development database.
- No production database objects, policies, grants, or deployments have been changed.
