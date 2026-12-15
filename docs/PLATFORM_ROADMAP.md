# Platform roadmap and product specification

## Confirmed product decisions

- Guest-only onboarding: players can enter with a nickname and avatar; no mandatory email/password registration.
- Supported interface languages: Arabic, French, and English. Arabic must use RTL layout; French and English use LTR.
- Global rankings, with per-game statistics and rankings as supporting views.
- Existing games remain available: Chkobba, Rummy 13, Kharbga 7×7, and Chess Rapid. Domino Draw is to be integrated without replacing or regressing existing modes.
- The platform is built around private room codes and multiplayer play with friends.

## Architecture principles

1. Keep game rules authoritative on the server. The browser submits actions; database RPCs or trusted server functions validate identity, turn, state version, legal move, and result.
2. Reuse a shared room lifecycle: create, join, wait, start, play, reconnect, finish, rematch, and leave.
3. Do not expose private hands or hidden game state through public room snapshots or Realtime payloads.
4. Use stable guest identity rather than trusting a nickname or player number supplied by the browser. Nicknames and avatars are display profile data, not authorization credentials.
5. Keep language concerns out of game rules. Store stable game/action codes and translate only at the presentation layer.
6. Keep schema changes additive and migration history recoverable. Do not run production DDL until the database backup and migration reconciliation checkpoints are complete.

## Proposed shared data model

Inspect the live schema and existing RPC contracts before creating any of these objects; reuse existing structures where they already satisfy the requirement.

- `guest_profiles`: stable guest UUID, nickname, avatar key, preferred locale, created/updated timestamps.
- `game_matches`: game type, room/match identifiers, lifecycle status, timestamps, validated result metadata.
- `player_game_stats`: per-player/per-game played, won, lost, drawn, and score totals.
- `player_ratings`: per-game rating and uncertainty/participation metadata.
- `global_leaderboard`: derived or materialized aggregate ranking, not a client-editable score table.
- `seasons`: weekly/monthly competition windows and lifecycle.
- `match_events`: append-only audit events for validated match transitions where useful.

These names are proposals, not a directive to create duplicate tables.

## Delivery phases

### Phase 1 — Stabilization and integration
- Keep production untouched while recovering a verified backup.
- Reconcile all remote migration versions with their original SQL.
- Strengthen CI checks for game selectors, duplicate DOM IDs, local script references, and JavaScript syntax.
- Transplant Domino-only changes onto a branch based on current `main`; preserve Chess and all other existing modes.
- Add browser-based smoke/E2E coverage for room creation, join, reconnect, invalid tokens, turn enforcement, and game completion.

### Phase 2 — Guest identity and shared lobby
- Implement Supabase anonymous sign-in or an equivalent server-verified guest identity flow.
- Persist a guest profile and restore a session after refresh.
- Provide a clear recovery/upgrade path without making registration mandatory.
- Add avatar and nickname editing, locale preference, and consistent lobby state.
- Ensure guest identity is checked server-side for every protected action.

### Phase 3 — Localization
- Introduce one translation catalog for Arabic, French, and English.
- Translate lobby, room lifecycle, controls, errors, game instructions, and result screens.
- Apply RTL direction for Arabic and LTR for French/English, including board/control alignment.
- Add automated checks for missing translation keys and a manual pass on narrow mobile screens.

### Phase 4 — Mini-games for 2, 3, and 4 players
- Add a dedicated mini-games category and game cards without changing existing game selection.
- Reuse room codes, guest identity, player presence, reconnection, and match lifecycle.
- Define each mini-game's rules and validation separately; do not let clients authoritatively submit winners or scores.
- Validate 2-, 3-, and 4-player seating, late joins, disconnects, and rematches.

### Phase 5 — Statistics and global rankings
- Count only completed, server-validated matches.
- Maintain per-game statistics and ratings.
- Define a transparent global score that accounts for participation and avoids rewarding score farming or penalizing players who specialize in fewer games.
- Add weekly/monthly seasons, anti-abuse checks, and leaderboard pagination.
- Keep rankings read-only to clients; calculate them from trusted match results.

### Phase 6 — Social and operational quality
- Friends/invites, reactions, rematch flow, and optional chat with moderation controls.
- Accessibility, mobile polish, loading/error states, telemetry, and operational alerts.
- Performance testing for Realtime subscriptions and concurrent rooms.

## Acceptance gates

- No regression in Chkobba, Rummy, Kharbga, Chess, or Domino.
- No player can act as another player by changing client-supplied IDs, nicknames, seat numbers, or room tokens.
- No private hand/state is visible to another seat.
- Reconnection restores the correct player and game state.
- Every game action is checked against the authoritative current state/version.
- Arabic RTL and French/English LTR work across the complete user journey.
- Leaderboard entries come only from validated completed matches.
- Production deployment follows passing CI, preview E2E, database backup, and migration/security review.
