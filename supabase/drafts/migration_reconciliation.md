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

## Safe reconciliation procedure

1. Export the full live migration ledger and current definitions of all relevant tables, constraints, indexes, triggers, functions, grants, and RLS policies.
2. Compare each live migration version with the SQL currently in the repository and identify missing, renamed, squashed, and manually applied changes.
3. Recover the exact historical SQL where possible. If exact source is unavailable, build a reviewed baseline from the live schema and document the provenance; do not fabricate historical migration contents.
4. Use Supabase migration repair only after a version-by-version review. Never delete or rewrite production ledger rows just to make the folder counts match.
5. Rebuild and test the reconciled history on a disposable development branch.
6. Only then promote the Blockblock SQL draft into a timestamped migration and test the full room lifecycle, RLS, concurrency, and Realtime behavior on that branch.

The Blockblock backend SQL and Edge Function in this PR are drafts only. No production schema or function has been changed.
