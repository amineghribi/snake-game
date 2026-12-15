# Blockblock backend verification plan

This plan is for a dedicated Supabase development branch after migration-history reconciliation. It must not be run against production as-is.

## Room lifecycle

1. Create a room with a valid nickname and each supported time control (1, 3, 10).
2. Confirm the creator receives seat 1 and a 64-character server-generated token.
3. Join from a second client; confirm it receives seat 2 and the game starts once.
4. Confirm a third join is rejected and the first player's token cannot impersonate seat 2.
5. Confirm the waiting room remains recoverable after a refresh or reconnect.

## Authoritative move handling

1. Submit one legal pawn move from the active seat and confirm version increments once.
2. Submit a diagonal, out-of-range, occupied, or otherwise illegal move; confirm no state change.
3. Submit a move from the inactive seat; confirm rejection.
4. Submit two actions with the same expected version concurrently; confirm only one commits.
5. Submit a stale version; confirm HTTP 409 and require a state refresh.
6. Exercise jump and blocked-jump detour cases using deterministic fixtures.
7. Test both resignation seats and each time control, including timeout detected during get.

## Private information and Realtime

1. Confirm `private.blockblock_games` has RLS enabled and no anon/authenticated table privileges.
2. Confirm all Blockblock RPCs are executable only by service_role.
3. Confirm `blockblock_get_state` requires a valid room token.
4. Confirm `chk_rooms.public_state` never contains `hands`, `deck`, `discard`, or private tokens.
5. Confirm each Edge Function response includes only the requesting seat's hand.
6. Confirm the existing `chk_rooms` Realtime publication emits sanitized public snapshots and both clients refresh through the existing room channel.

## Release gates

- Reconcile all 24 live migration-ledger entries with repository history before promoting the SQL draft into a migration.
- Apply only to a disposable Supabase development branch first.
- Add the verified card catalog and placement integration before enabling tile placement.
- Confirm line-clear removal semantics against the reference game.
- Run Supabase security advisors and review function grants/RLS before any production release.
