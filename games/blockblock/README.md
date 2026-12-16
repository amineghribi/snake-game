# Blockblock implementation notes

Blockblock is now wired into the main game selector and has a dedicated online room UI client. The browser can create/join rooms through the `blockblock` Edge Function, subscribe to room updates, render the 11×11 board, move pawns, display private hands, run clocks, and resign. The database migration and Edge Function are still drafts and have not been deployed; the online UI will only become functional after those backend components are safely installed.

## Rules encoded

- 11×11 orthogonal movement board; White starts at the bottom and races to the top edge, Black starts at the top and races to the bottom.
- Exactly one normal action per turn: move the pawn or place one card tile.
- Opponent interaction: jump straight over an adjacent pawn if the landing square is open; if blocked, detour to either open side square.
- Each player receives a three-card hand from the ten-card deck (I×2, T×2, L×2, J×2, P×1, K×1).
- A normal pawn move discards and refreshes only the moving player's hand; normal tile placements consume the selected card, discard the other cards in that player's hand, and draw a fresh hand.
- A completed row or column triggers a bonus action and retains the remaining hand.
- A pawn move or tile placement counts as one action; action 100 is a draw, even if that action reaches the goal.
- 1, 3, and 10 minute clocks; resignation; public state masks card faces and private deck/discard.

## Provisional geometry assumptions

The official public rules explain the card types and rotation counts but do not expose machine-readable footprints. To keep implementation moving, `CARD_CATALOG` now supplies explicit provisional footprints: I is a four-cell bar; T, L and J are four-cell tetrominoes; P is a five-cell plus; K is a six-cell 2×3 block. Rotations follow the researched counts. These are design assumptions, not verified copies of the reference game's artwork, and can be replaced centrally.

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

The `../blockblock-preview.html` page remains a local pass-and-play preview. The integrated client is `../../blockblock.mjs` with styling in `../../blockblock.css`; it is loaded from the main `index.html` lobby. Both clients use the shared engine. Tile placement remains disabled until the official card geometry and lane mapping are verified.


The current playable model uses a unified 11×11 square grid: placed tile cells are blocked movement squares. This is a deliberate simplification until a reference image clarifies whether build slots and movement lanes are offset layers.

## Automated tests

Run with Node.js 22 or newer: `node --test games/blockblock/engine.test.mjs`.

## Online backend draft

The online backend is drafted but deliberately not deployed:

- `supabase/drafts/blockblock_backend.sql` creates a private game-state table and service-role-only RPCs for room creation, joining, loading, starting, and version-checked commits.
- `supabase/functions/blockblock/index.ts` is the guest-token Edge Function. It generates room tokens server-side, validates actions through the shared engine, and returns only the requesting player's hand.
- `supabase/functions/_shared/blockblock-engine.mjs` is the single engine source used by both the browser preview and the Edge Function.
- `public.chk_rooms.public_state` contains only a sanitized snapshot for the existing Realtime room subscription. Full hands, deck, and discard remain in the private schema.

### Production migration gate

The live project currently has 24 migration-ledger entries. The repository migration history must be reconciled with that ledger before this SQL can be promoted to a migration or applied. The live `chk_rooms_game_type_check` currently permits Chkobba, Rummy, Chess, Domino, and Kharbga; the draft adds Blockblock while preserving those five values.

The Edge Function draft supports create, join, get, pawn move, tile placement, and resignation. Tile placement uses the provisional catalog and is validated server-side. No production SQL or function deployment has been performed.


## Current implementation status

- Main lobby includes a Blockblock selector and 1/3/10 minute clock choice.
- Integrated client supports room creation/joining, six-character invite codes, Realtime refresh, board orientation, legal pawn steps/jumps/detours, clocks, hand privacy, resignation, and refresh.
- The integrated UI supports card selection, rotation, legal placement previews, and server-validated tile placement using the provisional catalog.
- CI checks the integrated client syntax, shared lobby routing, all engine tests, and Deno type-check for the Edge Function.
- The live Supabase project has no Blockblock function and no Blockblock schema. Do not advertise online play as live until the migration and function are deployed and tested on a development branch.
