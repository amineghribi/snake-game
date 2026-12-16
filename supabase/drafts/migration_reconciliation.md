# Supabase migration-history reconciliation — Blockblock release gate

**Do not apply `supabase/drafts/blockblock_backend.sql` to production until this report is resolved.**

## Live ledger observed

Project: `deyltugpgdppcckxepgy`  
PostgreSQL: 17  
Live ledger contains 24 entries:

| Version | Name |
|---|---|
| 20261215135150 | create_chkobba_multiplayer_game |
| 20261215135427 | fix_chkobba_full_40_card_deck |
| 20261215135449 | fix_room_token_generation |
| 20261215135457 | fix_room_code_variable |
| 20261215135508 | fix_jsonb_state_updates |
| 20261215140613 | fix_chkobba_card_play_logic |
| 20261215142155 | add_live_score_action_log |
| 20261215144753 | add_rummy_multiplayer_game |
| 20261215144814 | fix_rummy_rpc_and_validation |
| 20261215144821 | correct_rummy_pure_sequence_validation |
| 20261215144841 | fix_rummy_set_validation |
| 20261215144855 | allow_four_player_rooms |
| 20261215145015 | add_rummy_wild_joker_and_lock_helpers |
| 20261215145224 | add_chess_rapid_multiplayer_game |
| 20261215145349 | prevent_cross_game_room_joins |
| 20261215145411 | allow_chess_game_type |
| 20261215145602 | preserve_existing_game_types_and_enable_chess |
| 20261215145701 | add_domino_draw_multiplayer_game |
| 20261215145801 | restrict_chess_draw_actions |
| 20261215145804 | fix_domino_jsonb_state_updates |
| 20261215150030 | add_kharbga_7x7_multiplayer_game |
| 20261215150054 | restrict_kharbga_rpc_to_anon |
| 20261215150146 | fix_kharbga_exchange_turn_guards |
| 20261215150254 | preserve_kharbga_game_type_and_domino_anon_access |

## Repository files confirmed on this feature branch

Nine migration files are present:

- `20261215000100_add_kharbga_7x7.sql`
- `20261215000200_restrict_kharbga_rpc_to_anon.sql`
- `20261215000300_fix_kharbga_exchange_turn_guards.sql`
- `20261215145224_add_chess_rapid_multiplayer_game.sql`
- `20261215145411_allow_chess_game_type.sql`
- `20261215145602_preserve_existing_game_types_and_enable_chess.sql`
- `20261215145801_restrict_chess_draw_actions.sql`
- `20261215160000_add_domino_draw_multiplayer_game.sql`
- `20261215160100_preserve_all_game_types_after_domino.sql`

## Differences requiring reconciliation

- The live ledger has 24 entries while the checked-in migration folder has nine.
- The initial Chkobba and Rummy migration series in the live ledger are not represented by matching files in this repository snapshot.
- Live Domino migrations use versions `20261215145701` and `20261215145804`; repository files use `20261215160000` and `20261215160100`.
- Live Kharbga migrations use the `202612151500xx` series; repository files use `20261215000100` through `20261215000300`.
- Several fixes may have been applied directly to the live database or represented by a different migration set. Do not infer equivalence from similar names.

## Live schema and privilege snapshot (read-only inspection)

Observed on 2026-12-15 against PostgreSQL 17.12:

- `public.chk_rooms` and `public.chk_players` are RLS-enabled. `public.chk_private_games` is RLS-enabled. `private.chess_games` and `private.domino_games` are RLS-enabled.
- `chk_rooms.game_type` currently allows exactly `chkobba`, `rummy`, `chess`, `domino`, and `kharbga`. Blockblock is not enabled.
- Current shared room table includes `max_players` constrained to 2–4.
- The live schema contains game-specific functions for Chkobba, Rummy, Chess, Domino and Kharbga. Domino state is stored in `private.domino_games`; Chess state in `private.chess_games`; Chkobba/Rummy/Kharbga state uses `public.chk_private_games`.
- Current inspected live function grants show Chess RPCs executable by `service_role` (and owner), Domino and Kharbga room/action RPCs executable by `anon` (and owner), while the legacy `chk_*` Chkobba RPCs retain EXECUTE for `PUBLIC`, `anon`, `authenticated`, and `service_role`. Rummy room/action RPCs are executable by `anon` (and owner).
- Several public game RPCs are `SECURITY DEFINER`; their exact function bodies and grants must be preserved and reviewed, not recreated from names alone.
- The only policy returned by the current `pg_policies` inspection is a SELECT policy on `public.chk_rooms` for `anon` and `authenticated`. This snapshot is not a substitute for a complete RLS/policy audit.

This is a live-state snapshot, not proof that any particular migration file produced the current definition. The live catalog can confirm current objects, but it cannot reconstruct historical SQL or prove which migration introduced each object.

## Safe reconciliation procedure

1. Export the full live migration ledger and current definitions of all relevant tables, constraints, indexes, triggers, functions, grants, and RLS policies.
2. Compare each live migration version with the SQL currently in the repository and identify missing, renamed, squashed, and manually applied changes.
3. Recover the exact historical SQL where possible. If exact source is unavailable, build a reviewed baseline from the live schema and document the provenance; do not fabricate historical migration contents.
4. Use Supabase migration repair only after a version-by-version review. Never delete or rewrite production ledger rows just to make the folder counts match.
5. Rebuild and test the reconciled history on a disposable development branch.
6. Only then promote the Blockblock SQL draft into a timestamped migration and test the full room lifecycle, RLS, concurrency, and Realtime behavior on that branch.

## Current disposition

- No production schema, migration ledger, Edge Function, or live site change was made during this reconciliation step.
- Exact historical Chkobba/Rummy migration SQL is still missing from the inspected repository branch.
- Version mapping for the renamed/re-timestamped Domino and Kharbga migrations remains unproven.
- Blockblock SQL and Edge Function remain drafts only.
- The next safe step is to recover the missing historical migration sources from Git history/backups or produce a separately reviewed schema baseline with provenance. Do not use `migration repair` to paper over these gaps.


## Git-history recovery result (2026-12-15)

Inspected the repository tree at commit `719a12777fbd734a11097007fab239a3f72a5ebf`, the parent of the Kharbga integration commit. That tree contains only `supabase/README.md` under `supabase/`; it contains no `supabase/migrations/` directory and no checked-in historical Chkobba/Rummy SQL files. The README explicitly describes the remote Supabase project as the deployed database source of truth and lists the Rummy migration names, but it does not include their SQL bodies.

**Conclusion:** the missing initial Chkobba/Rummy SQL cannot be recovered from the inspected repository history at that baseline. The live catalog is evidence of current definitions only, not the exact historical migration source. Recovery must come from another backup/export or a provenance-documented baseline generated from the live schema.

## Focused privilege verification

A separate read-only catalog query confirmed these current EXECUTE ACLs:

| Function | Current EXECUTE roles |
|---|---|
| `chk_create_room(text)` | PUBLIC, anon, authenticated, postgres, service_role |
| `chk_get_room(text,text)` | PUBLIC, anon, authenticated, postgres, service_role |
| `chk_join_room(text,text)` | PUBLIC, anon, authenticated, postgres, service_role |
| `chk_play_card(text,text,text)` | PUBLIC, anon, authenticated, postgres, service_role |
| `rummy_create_room(text,integer)` | anon, postgres, service_role |
| `rummy_get_room(text,text)` | anon, postgres, service_role |
| `rummy_join_room(text,text)` | anon, postgres, service_role |

Because PostgreSQL's PUBLIC grant is inherited by all roles, the explicit anon/authenticated entries on the legacy Chkobba functions are redundant. These functions are SECURITY DEFINER, so their function bodies, token validation, fixed search_path, and reachable helper functions need a focused security review before changing privileges. **No grants were changed.**


## Additional legacy Chkobba RPC review

Read-only inspection of the current `chk_*` functions shows:

- `chk_create_room`, `chk_get_room`, `chk_join_room`, and `chk_play_card` are `SECURITY DEFINER` with `search_path = public`.
- Several statements inside these functions use unqualified relation names (for example, `chk_rooms`, `chk_players`, and `chk_private_games`) rather than schema-qualified names.
- PostgreSQL temporary schemas can affect relation lookup when `pg_temp` is not explicitly placed last in a function's search path. This is a hardening concern for privileged functions, particularly where caller-controlled temporary objects could shadow unqualified relation references.
- This inspection identifies a potential attack surface, not a confirmed exploit. The actual reachability through the application's PostgREST connection model and the effective privileges to create temporary objects must be validated before assigning severity.
- `chk_make_deck()` is a non-definer helper that returns a freshly generated shuffled deck definition; its current public EXECUTE grant should be reviewed for necessity, but it does not by itself return a room's stored private hand or deck.
- `chk_append_score_log()` is a trigger function, not a room RPC. Its EXECUTE ACL is not equivalent to a callable game action.

Recommended remediation design (not applied): schema-qualify every table and helper reference in each privileged function; set a trusted fixed search path with `pg_catalog` first and `pg_temp` last; revoke EXECUTE from PUBLIC explicitly and grant only the intended client role(s) after confirming the frontend's actual role usage. Validate on a development database with tests for normal room creation/join/play, invalid tokens, cross-room access, and temporary-name shadowing.

**No function definitions, ACLs, RLS policies, or production data were changed.**


## Live table, policy, trigger, and constraint inventory

Additional read-only catalog inspection returned these five application tables:

- `public.chk_rooms`: RLS enabled; columns include UUID id, unique room code, status, public_state JSONB, game_type, and max_players. Its current game-type CHECK lists only Chkobba, Rummy, Chess, Domino, and Kharbga.
- `public.chk_players`: RLS enabled; room_id, token, name, seat; unique token and unique (room_id, seat).
- `public.chk_private_games`: RLS enabled; room_id primary key and private state JSONB.
- `private.chess_games`: RLS enabled; FEN, active color, clocks, version, moves, draw offer, status, result, timestamps.
- `private.domino_games`: RLS enabled; room_id primary key, private state JSONB, updated_at.

The only row returned by `pg_policies` for these schemas is a permissive SELECT policy on `public.chk_rooms` for `anon` and `authenticated`, with predicate `true`. No policies were returned for the other four tables. All five tables have RLS enabled according to the table inventory. This means direct client access to those other tables is not granted by a row policy; game access is mediated through the SECURITY DEFINER RPCs and service-role-backed paths currently in use.

One non-internal trigger was found: `chk_rooms_score_log`, a BEFORE UPDATE OF `public_state` trigger invoking `chk_append_score_log()`.

The live constraint inventory confirms cascading foreign keys from player/private game rows to `chk_rooms`, room-code uniqueness, seat uniqueness, valid room status, and max_players range 2–4. These definitions should be included in any future baseline and compared exactly, including indexes and grants.

This inventory is an observed catalog snapshot only; it is not a generated full schema dump and does not identify which migration created each object.


## Follow-up: Chkobba temporary-schema exposure assessment

A focused live catalog check confirms:

- All four legacy Chkobba RPCs are SECURITY DEFINER with `search_path = public`.
- `chk_get_room` and `chk_play_card` contain unqualified relation references (`chk_rooms`, `chk_players`, `chk_private_games`). The other two use schema-qualified table references for their core operations.
- PostgreSQL reports TEMP privilege for `anon`, `authenticated`, and `authenticator` in the current database.
- The newer Chess RPCs use `search_path = pg_catalog, public, private` and schema-qualified table references. Kharbga/Rummy functions commonly set `public, pg_temp` and qualify key relations.

This establishes a hardening gap in the legacy function definitions, but **does not establish a remotely exploitable cross-request attack**: PostgreSQL temporary objects are session-scoped, and ordinary PostgREST requests generally execute in separate transactions/sessions. Exploitability depends on whether an untrusted caller can create a temporary shadow relation and invoke the SECURITY DEFINER function in the same database session/transaction through any exposed path. No such path has been demonstrated here.

Recommended safe correction remains to schema-qualify every relation and set a fixed search path that explicitly places `pg_temp` last (for example, `pg_catalog, public, pg_temp`), then validate via controlled same-session tests in a disposable environment. Do not revoke TEMP database privilege globally as a quick fix: that can affect unrelated Supabase functionality and must be evaluated separately.

**No production changes were made.**

## Follow-up: exact migration SQL recovered from the live ledger

A read-only query of `supabase_migrations.schema_migrations` confirmed that all 24 live migration records contain exactly one stored SQL statement. None of the 24 records contains a rollback statement. This is a much stronger provenance source than reconstructing migrations from the current catalog.

Recovery work on this branch:
- Recovered the live-ledger SQL into `supabase/migrations/` for 20 migration versions whose canonical filenames were absent.
- Four same-version files already existed in the branch but were not byte-identical to the live ledger. Their exact live-ledger SQL was therefore preserved separately under `supabase/drafts/live_migration_ledger/` rather than overwriting existing repository history.
- The existing files for versions `20261215145411` and `20261215145602` materially differ from their corresponding live-ledger statements: the repository versions already include additional game types (Domino/Kharbga) that are not present in those historical live statements. These must not be silently substituted for one another.
- The Chess and draw-action files at `20261215145224` and `20261215145801` also differ byte-for-byte (formatting/statement text); the archived copies preserve the exact database ledger content for later semantic comparison.
- The repository also contains later/rebased migration filenames for Domino and Kharbga that do not match the live ledger's recorded versions. They remain untouched pending a version-by-version mapping.

This is a source-recovery step, **not** a declaration that the repository migration history is reconciled. Before using these files against any database, compare the entire ordered sequence, check dependencies and idempotency, and test on a disposable database. Do not run `supabase db push`, `db reset`, `migration repair`, or apply any of these historical files to production as part of this recovery.

The live application schema and game data were not changed. All database operations in this phase were read-only; only the GitHub feature branch was updated.


## Superseding migration inventory update — 2026-12-15

A subsequent read-only recovery extracted the single stored SQL statement for each of the 24 live ledger entries. The feature branch now contains a filename for every live version:

- 20 canonical migration files were recovered from the live ledger where the repository file was missing.
- Four files already existed with the same version but were not byte-identical to the live SQL. Exact ledger copies are preserved under `supabase/drafts/live_migration_ledger/` for review; the canonical files were not silently overwritten. The affected versions are `20261215145224`, `20261215145411`, `20261215145602`, and `20261215145801`.
- The ledger contains 24 versions, each with one SQL statement and no rollback statement.

The migration directory currently contains 29 SQL files: the 24 live-version filenames plus five additional versions not present in the live ledger:

- `20261215000100_add_kharbga_7x7.sql`
- `20261215000200_restrict_kharbga_rpc_to_anon.sql`
- `20261215000300_fix_kharbga_exchange_turn_guards.sql`
- `20261215160000_add_domino_draw_multiplayer_game.sql`
- `20261215160100_preserve_all_game_types_after_domino.sql`

Those five files must be mapped to their provenance and effects before a clean migration replay. In addition, the four same-version mismatches must be semantically reconciled. The repository now has much more complete historical evidence, but it is **not yet safe to replay or push as-is**.

A Supabase development branch is the intended place to test the reconciled sequence. The project currently has no development branches. Supabase quoted the branch compute cost as **$0.01344 per hour**; obtain explicit user approval before creating it. Production migrations and Edge Function deployment remain on hold until replay and backend tests pass.


## Replay mapping completed — 2026-12-16

The repository files have now been compared against the 24 versions returned by the live Supabase migration ledger. The safe replay manifest is implemented in `scripts/replay-live-migrations.sh`: it replays the exact 24 SQL statements in ledger order and deliberately selects the archived live-ledger copy for each of the four same-version mismatches.

### Four same-version mismatches

| Version | Canonical repository file vs live-ledger archive | Reconciliation |
|---|---|---|
| `20261215145224` | 17,403 vs 16,826 bytes; six Chess RPCs in both, but not the same SQL text | Replay archived live-ledger copy only. Do not substitute canonical file. |
| `20261215145411` | Canonical constraint includes Domino and Kharbga; live ledger statement includes only Chkobba, Rummy and Chess | Material schema-history difference. Replay archived copy only. |
| `20261215145602` | Canonical constraint includes Domino; live ledger statement includes Kharbga but not Domino | Material schema-history difference. Replay archived copy only. |
| `20261215145801` | 3,354 vs 3,334 bytes; same Chess action function signature, but SQL text differs | Replay archived live-ledger copy only. |

The two canonical files for versions `20261215145411` and `20261215145602` currently have the same Git blob SHA, even though the corresponding production ledger statements differ. This is a concrete repository-history defect; neither canonical file is a faithful substitute for its production version.

### Five additional repository migrations

These are not extra production ledger versions and must not be replayed as separate migrations:

| Repository-only version | Comparison with live history | Safe treatment |
|---|---|---|
| `20261215000100_add_kharbga_7x7.sql` | Consolidated/rebased Kharbga variant. It already contains exchange-turn guard logic that appears in the later live `20261215150146` fix; its function body differs from the initial live `20261215150030` migration. | Exclude from exact replay. Use the three live Kharbga versions in ledger order. |
| `20261215000200_restrict_kharbga_rpc_to_anon.sql` | Whitespace-normalized SQL matches live `20261215150054`. | Duplicate of a live migration effect; exclude. |
| `20261215000300_fix_kharbga_exchange_turn_guards.sql` | Whitespace-normalized SQL matches live `20261215150146`. | Duplicate of a live migration effect; exclude. |
| `20261215160000_add_domino_draw_multiplayer_game.sql` | Not the live `20261215145701` statement: the repository variant already includes Kharbga in the room constraint and uses anon-only grants, while the initial live Domino migration used a four-game constraint and granted anon plus authenticated. The repository file is larger and is not a byte-identical copy. | Exclude. Replay the live Domino create migration, its JSONB fix, and the later live constraint/grant migration. |
| `20261215160100_preserve_all_game_types_after_domino.sql` | Same final intent as live `20261215150254`: preserve the five shipped game types and revoke authenticated execution from Domino room-token RPCs. It is not an additional production ledger version. | Exclude; the live version is replayed at its recorded position. |

### Disposable full-history replay gate

Added three CI-only files:

- `scripts/live-migration-replay-fixture.sql` creates only the roles and Realtime publication needed by the historical migrations in a fresh disposable PostgreSQL database.
- `scripts/replay-live-migrations.sh` applies the exact 24 statements in production-ledger order, selecting the archived SQL for the four mismatches.
- `scripts/test-live-migration-replay.sql` checks the final five-game constraint, expected game-state tables and RLS, Realtime publication membership, and the final Chess/Domino/Kharbga RPC grants.

The GitHub Actions workflow now has a separate PostgreSQL 17 job that runs this replay, then applies the Blockblock SQL draft and runs the existing Blockblock backend lifecycle/security tests against the resulting historical schema.

**Status:** the replay harness passed in GitHub Actions run [49772524136](https://github.com/amineghribi/snake-game/actions/runs/49772524136) on commit `763af61`. The run replayed all 24 statements, passed final-schema/RLS/ACL/publication-membership assertions, applied the Blockblock SQL draft, and passed the Blockblock lifecycle/security test. The separate isolated Blockblock backend test, engine tests, syntax checks, Deno type-check, and lobby check also passed. The disposable PostgreSQL log warns that `wal_level` is below `logical`; the test proves publication membership, not actual logical replication or Supabase Realtime delivery. This remains a PostgreSQL test, not a hosted Supabase Edge Function/Realtime test. No production schema, migration ledger, Edge Function, or website was changed.


## Repository migration directory normalized — 2026-12-16

After the exact 24-version replay passed, the feature branch was normalized so the canonical `supabase/migrations/` directory now represents the production ledger rather than the mixed historical/rebased set:

- Replaced the four mismatched canonical files (`20261215145224`, `20261215145411`, `20261215145602`, `20261215145801`) with the exact SQL recovered from the live `schema_migrations` ledger. The original archived copies remain under `supabase/drafts/live_migration_ledger/` as provenance.
- Moved the five repository-only/rebased migrations out of `supabase/migrations/` into `supabase/drafts/rebased_migrations/`. Their SQL is preserved for reference; they are not deleted from the repository.
- Updated `scripts/replay-live-migrations.sh` to replay the now-canonical 24 migration files directly, in production ledger order.

The intended final canonical migration directory count is now 24, matching the 24 live ledger versions. The next CI run is required to verify this normalized canonical directory still replays successfully. This is a feature-branch source-history correction only; the production database and migration ledger remain untouched.


## Blockblock incremental migration generated and validated — 2026-12-16

Used Supabase CLI `3.4.0` and `supabase migration new blockblock_backend` to generate the timestamped migration path:

`supabase/migrations/20261216101907_blockblock_backend.sql`

The tested SQL from `supabase/drafts/blockblock_backend.sql` was copied into that CLI-generated migration file. The CI workflow now replays the 24 canonical historical migrations, applies this exact committed 25th migration, and runs the Blockblock backend lifecycle/security assertions.

**Validation passed:** GitHub Actions run [49773574773](https://github.com/amineghribi/snake-game/actions/runs/49773574773) completed successfully on commit `d7c7064`. All four jobs passed, including the canonical full-history replay followed by the committed Blockblock migration and the Blockblock backend tests.

**Production verification:** a fresh read-only `list_migrations` call still returns exactly the original 24 production versions. The new Blockblock migration is only in the GitHub feature branch; no production migration, schema, Edge Function, or deployment has been changed.

The SQL migration is now prepared and PostgreSQL-tested. It is not yet deployed. The remaining runtime gap is a Supabase-compatible Edge Function/RPC + actual Realtime delivery test; the disposable PostgreSQL instance only verified publication membership and emitted a warning that `wal_level` was below `logical`.
