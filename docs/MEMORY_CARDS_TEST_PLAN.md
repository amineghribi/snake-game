# Memory Cards — playable multiplayer implementation

## Current implementation
- 2–4 player private rooms using the existing six-character room-code lifecycle.
- Configurable 4–32 matching pairs (lobby defaults: 8, 12, or 16).
- Server-owned shuffled deck and authoritative turn/version checks.
- A successful match scores one point and keeps the same player's turn.
- A mismatch stays visible for 1.2 seconds, then the turn advances.
- Public projections mask every unmatched and unrevealed card identity.
- Arabic, French, and English controls; responsive board; room invite link; refresh and reconnect.
- Private game state is stored in `private.memory_games`; clients use RPCs only.

## RPC contract
- `memory_create_room(p_name, p_max_players, p_pairs)`
- `memory_join_room(p_code, p_name)`
- `memory_get_room(p_code, p_token)`
- `memory_pick_card(p_code, p_token, p_expected_version, p_index)`
- `memory_resolve_mismatch(p_code, p_token, p_expected_version)`

## Safety and release
The SQL file is a draft, not an applied migration. Do not apply it to production until the migration history drift is reconciled. Test it on an isolated PostgreSQL 17/Supabase development branch first. No Supabase production schema changes or Vercel deployment are part of this PR.

## CI coverage
- Node unit tests for 2–4 player setup, hidden-card projection, match scoring, extra turns, mismatch timing, turn enforcement, stale versions, duplicate picks, game completion/ties, and immutable snapshots.
- PostgreSQL 17 integration tests for create/join/get, 2/3/4-player rooms, masked hidden cards, matching, mismatch delay/turn handoff, stale version rejection, RPC grants, and private-table isolation.
- Browser E2E against Supabase Realtime remains a pre-deployment requirement.
