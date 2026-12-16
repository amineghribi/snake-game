import assert from "node:assert/strict";
import { createClient } from "@supabase/supabase-js";

const apiUrl = process.env.API_URL;
const anonKey = process.env.ANON_KEY;
assert.ok(apiUrl, "API_URL is required");
assert.ok(anonKey, "ANON_KEY is required");

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

async function call(payload) {
  let lastError;
  for (let attempt = 0; attempt < 30; attempt += 1) {
    try {
      const response = await fetch(`${apiUrl}/functions/v1/blockblock`, {
        method: "POST",
        headers: {
          apikey: anonKey,
          Authorization: `Bearer ${anonKey}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(payload),
      });
      const body = await response.json();
      return { status: response.status, body };
    } catch (error) {
      lastError = error;
      await sleep(1000);
    }
  }
  throw lastError ?? new Error("Blockblock Edge Function did not become available");
}

const created = await call({ action: "create", name: "Alice", timeControlMinutes: 3 });
assert.equal(created.status, 200, JSON.stringify(created.body));
assert.match(created.body.code, /^[A-Z0-9]{6}$/);
assert.equal(created.body.seat, 1);
assert.equal(created.body.status, "waiting");
assert.equal(created.body.token.length, 64);

const joined = await call({ action: "join", code: created.body.code, name: "Bob" });
assert.equal(joined.status, 200, JSON.stringify(joined.body));
assert.equal(joined.body.seat, 2);
assert.equal(joined.body.version, 0);
assert.equal(joined.body.hand.length, 3);
assert.equal(joined.body.status, "playing");
assert.equal(joined.body.players.length, 2);
assert.equal(joined.body.players[0].name, "Alice");
assert.equal(joined.body.players[1].name, "Bob");
assert.ok(!("decks" in joined.body));
assert.ok(!("discards" in joined.body));

const alice = await call({
  action: "get", code: created.body.code, token: created.body.token,
});
assert.equal(alice.status, 200, JSON.stringify(alice.body));
assert.equal(alice.body.seat, 1);
assert.equal(alice.body.version, 0);
assert.equal(alice.body.hand.length, 3);
assert.ok(!("decks" in alice.body));
assert.ok(!("discards" in alice.body));

const invalidToken = await call({
  action: "get", code: created.body.code, token: "0".repeat(64),
});
assert.equal(invalidToken.status, 400);

const thirdPlayer = await call({
  action: "join", code: created.body.code, name: "Charlie",
});
assert.equal(thirdPlayer.status, 409);

const client = createClient(apiUrl, anonKey, {
  auth: { persistSession: false, autoRefreshToken: false },
});
const { data: room, error: roomLookupError } = await client
  .from("chk_rooms")
  .select("id")
  .eq("code", created.body.code)
  .single();
assert.equal(roomLookupError, null, roomLookupError?.message);
assert.ok(room?.id, "Could not resolve the room primary key for Realtime filtering");
let resolveChange;
let rejectChange;
const changePromise = new Promise((resolve, reject) => {
  resolveChange = resolve;
  rejectChange = reject;
});
let resolveSubscription;
let rejectSubscription;
const subscriptionPromise = new Promise((resolve, reject) => {
  resolveSubscription = resolve;
  rejectSubscription = reject;
});
const channel = client
  .channel(`blockblock-ci-${created.body.code}`)
  .on(
    "postgres_changes",
    {
      event: "UPDATE",
      schema: "public",
      table: "chk_rooms",
    },
    (payload) => resolveChange(payload),
  )
  .subscribe((status) => {
    if (status === "SUBSCRIBED") resolveSubscription();
    if (status === "CHANNEL_ERROR" || status === "TIMED_OUT" || status === "CLOSED") {
      rejectSubscription(new Error(`Realtime subscription failed: ${status}`));
    }
  });

await Promise.race([
  subscriptionPromise,
  sleep(20000).then(() => { throw new Error("Realtime subscription timed out"); }),
]);
await sleep(1000);

const moved = await call({
  action: "move",
  code: created.body.code,
  token: created.body.token,
  version: alice.body.version,
  destination: { x: 5, y: 9 },
});
assert.equal(moved.status, 200, JSON.stringify(moved.body));
assert.equal(moved.body.status, "playing");
assert.equal(moved.body.version, 1);

const { data: updatedRoom, error: updatedRoomError } = await client
  .from("chk_rooms")
  .select("public_state")
  .eq("id", room.id)
  .single();
assert.equal(updatedRoomError, null, updatedRoomError?.message);
assert.equal(updatedRoom.public_state.version, 1);

const realtimeEvent = await Promise.race([
  changePromise,
  sleep(20000).then(() => { throw new Error("No Realtime UPDATE event arrived"); }),
]);
assert.equal(realtimeEvent.new.id, room.id);
assert.equal(realtimeEvent.new.game_type, "blockblock");
assert.equal(realtimeEvent.new.public_state.status, "playing");
assert.equal(realtimeEvent.new.public_state.version, 1);

const resigned = await call({
  action: "resign",
  code: created.body.code,
  token: created.body.token,
  version: moved.body.version,
});
assert.equal(resigned.status, 200, JSON.stringify(resigned.body));
assert.equal(resigned.body.status, "finished");
assert.equal(resigned.body.version, 2);

await client.removeChannel(channel);
console.log("Supabase Edge Function + Realtime integration checks passed.");
