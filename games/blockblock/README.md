# Blockblock implementation notes

This folder contains the first isolated rules-engine milestone for the Blockblock-inspired two-player mode.

## Rules encoded

- 11×11 orthogonal movement board; White starts at the bottom and races to the top edge, Black starts at the top and races to the bottom.
- Exactly one normal action per turn: move the pawn or place one card tile.
- Opponent interaction: jump straight over an adjacent pawn if the landing square is open; if blocked, detour to either open side square.
- Each player receives a three-card hand from the ten-card deck (I×2, T×2, L×2, J×2, P×1, K×1).
- A normal pawn move discards and refreshes only the moving player's hand; normal tile placements consume the selected card, discard the other cards in that player's hand, and draw a fresh hand.
- A completed row or column triggers a bonus action and retains the remaining hand.
- A pawn move or tile placement counts as one action; action 100 is a draw, even if that action reaches the goal.
- 1, 3, and 10 minute clocks; resignation; public state masks card faces and private deck/discard.

## Explicitly unresolved geometry

The official public rules explain the card types and rotation counts but do not expose a sufficiently clear, machine-readable footprint for every card. The engine therefore accepts a tile catalog as an input instead of silently inventing production card geometry. The test suite uses small synthetic footprints solely to test placement mechanics. Before wiring the live board, replace those fixtures with a verified catalog from the actual game.

The official wording also does not unambiguously establish whether a tile crossing a completed row/column is removed whole or only the cells on that line. The current engine implements whole-tile removal as a provisional interpretation; confirm against the reference game before release.

## API

- `createGame({ playerNames, now, timeControlMinutes, rng })`
- `legalPawnMoves(state, seat)`
- `movePawn(state, seat, destination, expectedVersion, now, rng)`
- `legalTilePlacements(state, seat, catalog)`
- `placeTile(state, seat, placement, expectedVersion, catalog, now, rng)`
- `hasPathToGoal(state, seat)`
- `resign(state, seat, expectedVersion, now)`
- `toPublicState(state)` and `toPlayerView(state, seat)`

The separate `../blockblock-preview.html` page is a local pass-and-play board preview. It exercises pawn movement only; tile placement remains disabled until the official card geometry is verified. It is not connected to online rooms. No existing lobby, Supabase schema, Edge Functions, Vercel configuration, or production deployment is changed.


Movement lanes and build slots are separate coordinate layers; the final card catalog must explicitly map each placed piece to the lanes it blocks.

## Automated tests

Run with Node.js 22 or newer: `node --test games/blockblock/engine.test.mjs`.

## Online backend draft

The next online milestone is drafted but deliberately not applied:

- `supabase/drafts/blockblock_backend.sql` creates a private game-state table and service-role-only RPCs for room creation, joining, loading, starting, and version-checked commits.
- `supabase/functions/blockblock/index.ts` is the guest-token Edge Function. It generates room tokens server-side, validates actions through the shared engine, and returns only the requesting player's hand.
- `supabase/functions/_shared/blockblock-engine.mjs` is the single engine source used by both the browser preview and the Edge Function.
- `public.chk_rooms.public_state` contains only a sanitized snapshot for the existing Realtime room subscription. Full hands, deck, and discard remain in the private schema.

### Production migration gate

The live project currently has 24 migration-ledger entries. The repository migration history must be reconciled with that ledger before this SQL can be promoted to a migration or applied. The live `chk_rooms_game_type_check` currently permits Chkobba, Rummy, Chess, Domino, and Kharbga; the draft adds Blockblock while preserving those five values.

The Edge Function currently supports create, join, get, pawn move, and resignation. Tile placement intentionally returns a controlled error until verified card footprints and blocked-lane mappings are available. No production SQL or function deployment has been performed.
