# Stabilization checkpoint — 2026-12-15

## Scope and safety

- Repository: `amineghribi/snake-game`
- Production Supabase project: `deyltugpgdppcckxepgy` (ACTIVE_HEALTHY, eu-central-1, PostgreSQL 17)
- Vercel project: `chkobba-tunisia`
- No production database schema, data, grants, or functions were changed during this stabilization pass.
- No production deployment was triggered.
- Do not apply schema/security migrations until a recoverable database backup is confirmed.

## Branches created

- `safety/pre-stabilization-2026-12-15`: preserved the pre-stabilization `main` commit.
- `stabilization/phase-1-consolidation`: working branch for safe changes.

## Verified application state

- Current `main` includes Chkobba, Rummy, Kharbga 7x7, and Chess Rapid.
- Corrected earlier audit note: Chess is already integrated in current `main`; it is not waiting for a frontend merge.
- Domino remains on `feature/domino-platform` and open draft PR #5.
- PR #5 currently targets `feat/kharbga-7x7-v2`, not `main`.
- `feature/domino-platform` is diverged from `main` (20 commits ahead, 2 behind; common ancestor `719a12777fbd734a11097007fab239a3f72a5ebf`). Do not retarget/merge it directly without transplanting the Domino-only changes and resolving the duplicated Kharbga history.
- Current Vercel production deployment is READY from `main` commit `44782293a61e0884f215eaca8dc8888f3e40aa94`.
- Domino preview deployment is READY from `feature/domino-platform` commit `609123b3baffc9a7cfcc0439bfa079a9d35973c6`.
- Stabilization branch Vercel preview is READY from `7c8cae0a7a7c8c206bafbe69a982fa9690e01e3f`.

## CI improvement added to this branch

- `.github/workflows/validate.yml`
- `scripts/check-inline-js.mjs`

The check validates root-level and inline JavaScript syntax, checks the four existing game selectors, rejects obvious privileged-key strings in browser HTML, detects duplicate HTML IDs, and verifies that locally referenced client scripts exist.

The Vercel preview build is READY. GitHub Actions run #2 passed the original checks (https://github.com/amineghribi/snake-game/actions/runs/49573692772). The expanded smoke-check script initially exposed an escaping bug in its own regular expressions; that was fixed, and run #5 passed: https://github.com/amineghribi/snake-game/actions/runs/49574815437.

## Supabase migration drift

Remote Supabase reports 24 migration entries. The current `main` tree contains 7 migration files. The remote history is:

1. `20261215135150 create_chkobba_multiplayer_game`
2. `20261215135427 fix_chkobba_full_40_card_deck`
3. `20261215135449 fix_room_token_generation`
4. `20261215135457 fix_room_code_variable`
5. `20261215135508 fix_jsonb_state_updates`
6. `20261215140613 fix_chkobba_card_play_logic`
7. `20261215142155 add_live_score_action_log`
8. `20261215144753 add_rummy_multiplayer_game`
9. `20261215144814 fix_rummy_rpc_and_validation`
10. `20261215144821 correct_rummy_pure_sequence_validation`
11. `20261215144841 fix_rummy_set_validation`
12. `20261215144855 allow_four_player_rooms`
13. `20261215145015 add_rummy_wild_joker_and_lock_helpers`
14. `20261215145224 add_chess_rapid_multiplayer_game`
15. `20261215145349 prevent_cross_game_room_joins`
16. `20261215145411 allow_chess_game_type`
17. `20261215145602 preserve_existing_game_types_and_enable_chess`
18. `20261215145701 add_domino_draw_multiplayer_game`
19. `20261215145801 restrict_chess_draw_actions`
20. `20261215145804 fix_domino_jsonb_state_updates`
21. `20261215150030 add_kharbga_7x7_multiplayer_game`
22. `20261215150054 restrict_kharbga_rpc_to_anon`
23. `20261215150146 fix_kharbga_exchange_turn_guards`
24. `20261215150254 preserve_kharbga_game_type_and_domino_anon_access`

The local filenames/timestamps/content do not yet match this remote ledger consistently. Do not fabricate historical migrations or mark them as applied. Recover the original SQL from GitHub branches/PRs or create a clearly documented baseline snapshot after a verified backup.

## Security findings requiring a planned migration

Supabase advisor findings include:
- Anonymous execution of SECURITY DEFINER RPCs: expected for token-validated no-login room flows, but each function must be audited.
- Authenticated execution of several legacy Chkobba SECURITY DEFINER RPCs: verify whether this is needed; ideally expose the intended `anon` + `service_role` roles only.
- `public.rls_auto_enable()` is an event-trigger function and should not be executable by client roles.
- `public.chk_make_deck()` and `public.jsonb_set(...)` are helper functions exposed with default PUBLIC execution; assess and restrict client execution where safe.
- Mutable search path warnings on `public.chk_make_deck()` and `public.jsonb_set(...)`.
- Four RLS-enabled tables have no policies: `private.chess_games`, `private.domino_games`, `public.chk_players`, `public.chk_private_games`. This may be intentional deny-by-default isolation; verify no direct client table access is required.

Important: `chk_append_score_log()` is a trigger function on `public.chk_rooms` and calls the public JSON helper. Keep trigger behavior intact when changing helper grants.

## Product roadmap

The confirmed guest-only, Arabic/French/English, and global-ranking decisions plus phased implementation gates are documented in `docs/PLATFORM_ROADMAP.md`. These are specifications; guest identity, localization, mini-games, and rankings have not yet been implemented.

## Required next actions

1. Confirm/produce a full logical backup of roles, schema and data. Supabase dashboard physical backups may not be downloadable on every plan; use the supported Supabase CLI `db dump` process where needed. Keep dump files private/off-repository because this repository is public.
2. Reconcile all 24 remote migration entries with source SQL. Never apply the old migrations again to production; build a clean bootstrap/recovery path and test it against a separate database first.
3. Prepare a narrow security migration: revoke client access to internal helper/event-trigger functions; set fixed search paths; preserve required anonymous room-code RPC calls; verify all room-token checks.
4. Transplant Domino-only code/migrations onto a branch based on current `main`; do not merge the diverged Domino branch wholesale.
5. Run browser E2E tests for all current modes and Domino, including reconnect, invalid tokens, cross-game joins, and 2/3/4-player flows.
6. Verify GitHub Actions runs and then open a review PR. Do not merge to `main` or deploy production until checks pass.

## Backup procedure reference

Official Supabase backup guidance:
- https://supabase.com/docs/guides/platform/backups
- https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore

CLI logical export commands (run locally; do not paste the database password into chat or commit dumps):
- `supabase db dump --db-url "$DB_URL" -f roles.sql --role-only`
- `supabase db dump --db-url "$DB_URL" -f schema.sql`
- `supabase db dump --db-url "$DB_URL" -f data.sql --use-copy --data-only`
