import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.89.0";
import {
  CARD_CATALOG, createGame, movePawn, placeTile, resign, toPlayerView, toPublicState,
} from "../_shared/blockblock-engine.mjs";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const admin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false, autoRefreshToken: false } },
);

function response(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status, headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}
function fail(message: string, status = 400) { return response({ error: message }, status); }
async function rpc<T = any>(name: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await admin.rpc(name, args);
  if (error) throw new Error(error.message);
  return data as T;
}
function makeToken() {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  return Array.from(bytes, (value) => value.toString(16).padStart(2, "0")).join("");
}
function validCode(code: string) { return /^[A-Z0-9]{6}$/.test(code); }
function validateName(name: string) {
  if (!name || name.length > 18) throw new Error("Enter a nickname (1–18 characters).");
}
function publicPlayerView(row: any) {
  if (!row.state) {
    return {
      game: "blockblock", code: row.code, seat: row.seat,
      status: row.room_status, players: row.players,
      timeControlMinutes: row.time_control_minutes,
      lastAction: row.public_state?.last_action ?? "Waiting for the second player.",
    };
  }
  return { ...toPlayerView(row.state, row.seat), code: row.code };
}
function expiredState(state: any, now: number) {
  if (state.status !== "playing" || state.clockStartedAt == null) return null;
  const seat = state.activeSeat;
  const elapsed = Math.max(0, now - Number(state.clockStartedAt));
  if (elapsed < Number(state.clocks[seat])) return null;
  const next = structuredClone(state);
  next.clocks[seat] = 0;
  next.status = "finished";
  next.result = "timeout";
  next.winnerSeat = seat === 1 ? 2 : 1;
  next.clockStartedAt = null;
  next.version += 1;
  next.lastAction = `${next.players.find((player: any) => player.seat === next.winnerSeat).name} wins on time.`;
  return next;
}
async function commit(code: string, token: string, previous: any, next: any, action: string) {
  await rpc("blockblock_commit_state", {
    p_code: code,
    p_token: token,
    p_expected_version: previous.version,
    p_action: action,
    p_state: next,
    p_public_state: toPublicState(next),
  });
}
async function loadRow(code: string, token: string) {
  let row: any = await rpc("blockblock_get_state", { p_code: code, p_token: token });
  if (row.state) {
    const expired = expiredState(row.state, Date.now());
    if (expired) {
      await commit(code, token, row.state, expired, "timeout");
      row = await rpc("blockblock_get_state", { p_code: code, p_token: token });
    }
  }
  return row;
}
async function ensureStarted(code: string, token: string, row: any) {
  if (row.state || row.room_status !== "playing" || row.players?.length !== 2) return row;
  const names = row.players.sort((a: any, b: any) => a.seat - b.seat).map((player: any) => player.name);
  const initial = createGame({
    playerNames: names,
    timeControlMinutes: Number(row.time_control_minutes),
    now: Date.now(),
  });
  await rpc("blockblock_start_game", {
    p_code: code, p_token: token,
    p_state: initial, p_public_state: toPublicState(initial),
  });
  return await loadRow(code, token);
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return fail("Use POST.", 405);
  try {
    const body = await req.json();
    const action = String(body.action ?? "");
    const code = String(body.code ?? "").trim().toUpperCase();
    const token = String(body.token ?? "");
    const name = String(body.name ?? "").trim();

    if (action === "create") {
      validateName(name);
      const minutes = Number(body.timeControlMinutes ?? 3);
      if (![1, 3, 10].includes(minutes)) return fail("Choose a 1, 3, or 10 minute clock.");
      const playerToken = makeToken();
      const created: any = await rpc("blockblock_create_room", {
        p_name: name, p_token: playerToken, p_time_control_minutes: minutes,
      });
      const row = await loadRow(created.code, playerToken);
      return response({ ...publicPlayerView(row), token: playerToken });
    }

    if (action === "join") {
      if (!validCode(code)) return fail("Enter a valid six-character room code.");
      validateName(name);
      const playerToken = makeToken();
      await rpc("blockblock_join_room", { p_code: code, p_name: name, p_token: playerToken });
      let row = await loadRow(code, playerToken);
      row = await ensureStarted(code, playerToken, row);
      return response({ ...publicPlayerView(row), token: playerToken });
    }

    if (!validCode(code) || token.length !== 64) {
      return fail("Your Blockblock room session is missing or invalid.");
    }

    let row = await loadRow(code, token);
    row = await ensureStarted(code, token, row);
    if (action === "get") return response(publicPlayerView(row));
    if (!row.state) return fail("Waiting for the second player to join.", 409);
    const state = row.state;
    if (Number(body.version) !== state.version) return fail("The board changed. Refresh before moving.", 409);

    if (action === "move") {
      const destination = body.destination;
      const next = movePawn(state, row.seat, destination, state.version, Date.now());
      await commit(code, token, state, next, "move");
      return response(publicPlayerView(await loadRow(code, token)));
    }
    if (action === "resign") {
      const next = resign(state, row.seat, state.version, Date.now());
      await commit(code, token, state, next, "resign");
      return response(publicPlayerView(await loadRow(code, token)));
    }
    if (action === "place") {
      const next = placeTile(state, row.seat, body.placement, state.version, CARD_CATALOG, Date.now());
      await commit(code, token, state, next, "place");
      return response(publicPlayerView(await loadRow(code, token)));
    }
    return fail("Unknown Blockblock action.");
  } catch (error) {
    const message = error instanceof Error ? error.message : "Unexpected Blockblock service error.";
    const conflict = /changed|turn|waiting|finished|expired|not in progress/i.test(message);
    return fail(message, conflict ? 409 : 400);
  }
});
