import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.89.0";
import { advanceTick, setDirection } from "../_shared/snake-engine.mjs";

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
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}
function fail(message: string, status = 400) {
  return response({ error: message }, status);
}
function makeToken() {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
}
async function rpc<T = any>(name: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await admin.rpc(name, args);
  if (error) throw new Error(error.message);
  return data as T;
}
function snapshot(data: any) {
  return {
    code: data.code,
    status: data.status,
    game_type: "snake",
    max_players: data.max_players,
    seat: data.seat,
    public: data.public,
  };
}
async function readRoom(code: string, token: string) {
  return await rpc<any>("snake_get_private_state", { p_code: code, p_token: token });
}
async function latestSnapshot(code: string, token: string) {
  return snapshot(await readRoom(code, token));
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
      const maxPlayers = Number(body.maxPlayers ?? 2);
      if (!name || name.length > 18) return fail("Enter a nickname (1–18 characters).");
      if (![2, 3, 4].includes(maxPlayers)) return fail("Choose 2, 3, or 4 players.");
      const playerToken = makeToken();
      const created = await rpc<any>("snake_create_room", {
        p_name: name, p_max_players: maxPlayers, p_token: playerToken,
      });
      return response({ ...await latestSnapshot(created.code, playerToken), token: playerToken });
    }

    if (action === "join") {
      if (!/^[A-Z0-9]{6}$/.test(code)) return fail("Enter a valid six-character room code.");
      if (!name || name.length > 18) return fail("Enter a nickname (1–18 characters).");
      const playerToken = makeToken();
      const joined = await rpc<any>("snake_join_room", {
        p_code: code, p_name: name, p_token: playerToken,
      });
      return response({ ...await latestSnapshot(code, playerToken), token: playerToken, seat: joined.seat });
    }

    if (!/^[A-Z0-9]{6}$/.test(code) || token.length < 32) {
      return fail("Your Snake Arena room session is missing or invalid.");
    }

    if (action === "get") return response(await latestSnapshot(code, token));

    const current = await readRoom(code, token);
    if (current.status !== "playing" || !current.state) return response(snapshot(current));

    if (action === "direction") {
      const next = setDirection(current.state, Number(current.seat), String(body.direction ?? ""), current.state.version);
      if (next.version === current.state.version) return response(snapshot(current));
      const committed = await rpc<any>("snake_commit_state", {
        p_code: code, p_token: token, p_expected_version: current.state.version,
        p_next_state: next, p_operation: "direction",
      });
      return response(snapshot(committed));
    }

    if (action === "tick") {
      const now = Number(current.server_now_ms);
      if (now < Number(current.state.nextTickAt)) return response(snapshot(current));
      const next = advanceTick(current.state, {
        now, expectedVersion: current.state.version, rng: Math.random,
      });
      try {
        const committed = await rpc<any>("snake_commit_state", {
          p_code: code, p_token: token, p_expected_version: current.state.version,
          p_next_state: next, p_operation: "tick",
        });
        return response(snapshot(committed));
      } catch (error) {
        const message = error instanceof Error ? error.message : "Tick commit failed.";
        if (message.toLowerCase().includes("game changed") || message.toLowerCase().includes("not due")) {
          return response(await latestSnapshot(code, token));
        }
        throw error;
      }
    }

    return fail("Unknown Snake Arena action.");
  } catch (error) {
    const message = error instanceof Error ? error.message : "Unexpected Snake Arena service error.";
    const status = message.toLowerCase().includes("game changed") ? 409 : 400;
    return fail(message, status);
  }
});
