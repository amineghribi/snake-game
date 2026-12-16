#!/usr/bin/env bash
set -euo pipefail

: "${DATABASE_URL:?DATABASE_URL must point to the disposable PostgreSQL test database}"

psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f scripts/live-migration-replay-fixture.sql

# This is the exact 24-version order observed in the production Supabase ledger.
# Four files use the byte-for-byte SQL archived from schema_migrations because
# their same-version canonical repository files have since drifted.
migrations=(
  "supabase/migrations/20261215135150_create_chkobba_multiplayer_game.sql"
  "supabase/migrations/20261215135427_fix_chkobba_full_40_card_deck.sql"
  "supabase/migrations/20261215135449_fix_room_token_generation.sql"
  "supabase/migrations/20261215135457_fix_room_code_variable.sql"
  "supabase/migrations/20261215135508_fix_jsonb_state_updates.sql"
  "supabase/migrations/20261215140613_fix_chkobba_card_play_logic.sql"
  "supabase/migrations/20261215142155_add_live_score_action_log.sql"
  "supabase/migrations/20261215144753_add_rummy_multiplayer_game.sql"
  "supabase/migrations/20261215144814_fix_rummy_rpc_and_validation.sql"
  "supabase/migrations/20261215144821_correct_rummy_pure_sequence_validation.sql"
  "supabase/migrations/20261215144841_fix_rummy_set_validation.sql"
  "supabase/migrations/20261215144855_allow_four_player_rooms.sql"
  "supabase/migrations/20261215145015_add_rummy_wild_joker_and_lock_helpers.sql"
  "supabase/drafts/live_migration_ledger/20261215145224_add_chess_rapid_multiplayer_game.sql"
  "supabase/migrations/20261215145349_prevent_cross_game_room_joins.sql"
  "supabase/drafts/live_migration_ledger/20261215145411_allow_chess_game_type.sql"
  "supabase/drafts/live_migration_ledger/20261215145602_preserve_existing_game_types_and_enable_chess.sql"
  "supabase/migrations/20261215145701_add_domino_draw_multiplayer_game.sql"
  "supabase/drafts/live_migration_ledger/20261215145801_restrict_chess_draw_actions.sql"
  "supabase/migrations/20261215145804_fix_domino_jsonb_state_updates.sql"
  "supabase/migrations/20261215150030_add_kharbga_7x7_multiplayer_game.sql"
  "supabase/migrations/20261215150054_restrict_kharbga_rpc_to_anon.sql"
  "supabase/migrations/20261215150146_fix_kharbga_exchange_turn_guards.sql"
  "supabase/migrations/20261215150254_preserve_kharbga_game_type_and_domino_anon_access.sql"
)

for migration in "${migrations[@]}"; do
  if [[ ! -f "$migration" ]]; then
    echo "::error::Missing live-ledger migration source: $migration"
    exit 1
  fi
  echo "Replaying $migration"
  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f "$migration"
done

echo "Replayed ${#migrations[@]} exact live-ledger migration statements."
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f scripts/test-live-migration-replay.sql
