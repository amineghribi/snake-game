import { CARD_CATALOG, legalPawnMoves, legalTilePlacements } from "./games/blockblock/engine.mjs";

const $bb = (id) => document.getElementById(id);
let bbSession = null;
let bbState = null;
let bbChannel = null;
let bbBusy = false;
let bbTick = null;
let bbLastVersion = -1;
let bbLastMessage = "";
let bbPlacementMode = false;
let bbSelectedCardId = null;
let bbSelectedRotation = 0;

function bbCall(body) {
  return window.sb.functions.invoke("blockblock", { body }).then(({ data, error }) => {
    if (error) throw new Error(data?.error || error.message || "Blockblock request failed.");
    if (data?.error) throw new Error(data.error);
    return data;
  });
}
function bbError(message) {
  const node = $bb("blockblockNotice");
  if (node) node.textContent = message || "";
}
function bbFormat(ms) {
  const seconds = Math.max(0, Math.ceil(ms / 1000));
  return Math.floor(seconds / 60) + ":" + String(seconds % 60).padStart(2, "0");
}
function bbClock(seat) {
  if (!bbState) return 0;
  if (!bbState.clocks) return Number(bbState.timeControlMinutes || 3) * 60_000;
  let remaining = Number(bbState.clocks[seat] || 0);
  if (bbState.status === "playing" && bbState.activeSeat === seat && bbState.clockStartedAt != null) {
    remaining -= Date.now() - Number(bbState.clockStartedAt);
  }
  return Math.max(0, remaining);
}
function bbCanAct() {
  return !!bbState && bbState.status === "playing" && bbState.activeSeat === bbState.seat && !bbBusy;
}
// The server intentionally returns only this player's private hand as `hand`,
// while the shared rules engine expects the active hand under `hands[seat]`.
function bbRulesState(seat = Number(bbState?.seat || 1)) {
  return { ...bbState, hands: { [seat]: bbState?.hand || [] } };
}
function bbRender() {
  if (!bbState) return;
  const players = (bbState.players || []).map(player => ({
    ...player,
    x: Number.isInteger(player.x) ? player.x : 5,
    y: Number.isInteger(player.y) ? player.y : (player.seat === 1 ? 10 : 0),
  }));
  const ownSeat = Number(bbState.seat || 1);
  const active = Number(bbState.activeSeat || 1);
  const playing = bbState.status === "playing";
  $bb("blockblockRoomLabel").textContent = "ROOM " + (bbState.code || "------");
  $bb("blockblockStatus").textContent = bbState.status === "waiting" ? "WAITING FOR PLAYER" : bbState.status === "finished" ? "MATCH FINISHED" : "LIVE MATCH";
  $bb("blockblockWhiteName").textContent = players.find(p => p.seat === 1)?.name || "White";
  $bb("blockblockBlackName").textContent = players.find(p => p.seat === 2)?.name || "Waiting…";
  $bb("blockblockWhitePlayer").classList.toggle("active", playing && active === 1);
  $bb("blockblockBlackPlayer").classList.toggle("active", playing && active === 2);
  $bb("blockblockWhiteClock").textContent = bbFormat(bbClock(1));
  $bb("blockblockBlackClock").textContent = bbFormat(bbClock(2));
  $bb("blockblockActionCount").textContent = (bbState.actionCount ?? 0) + " / 100 actions";
  $bb("blockblockHand").replaceChildren();
  for (const card of (bbState.hand || [])) {
    const el = document.createElement("button");
    el.type = "button";
    el.className = "bb-card" + (bbSelectedCardId === card.id ? " selected" : "");
    el.textContent = card.type;
    el.title = "Select " + card.type + " tile";
    el.disabled = !bbCanAct();
    el.addEventListener("click", () => {
      bbSelectedCardId = card.id;
      bbSelectedRotation = 0;
      bbPlacementMode = true;
      bbLastVersion = -1;
      bbRender();
    });
    $bb("blockblockHand").append(el);
  }
  $bb("blockblockHandCount").textContent = (bbState.handCounts?.[ownSeat] ?? bbState.hand?.length ?? 0) + " cards in your hand";
  const board = $bb("blockblockBoard");
  const shouldDraw = bbLastVersion !== bbState.version || board.childElementCount === 0;
  if (shouldDraw) {
    const moves = bbCanAct() && !bbPlacementMode ? legalPawnMoves(bbState, ownSeat) : [];
    const legal = new Set(moves.map(m => m.x + "," + m.y));
    const selectedCard = (bbState.hand || []).find(card => card.id === bbSelectedCardId);
    const placements = bbCanAct() && bbPlacementMode && selectedCard
      ? legalTilePlacements(bbRulesState(ownSeat), ownSeat, CARD_CATALOG).filter(p => p.cardId === selectedCard.id && p.rotation === bbSelectedRotation)
      : [];
    const legalOrigins = new Set(placements.map(p => p.x + "," + p.y));
    const pawnAt = new Map(players.map(p => [p.x + "," + p.y, p]));
    const tileAt = new Map();
    for (const tile of (bbState.tiles || [])) for (const cell of tile.cells || []) tileAt.set(cell.x + "," + cell.y, tile);
    board.replaceChildren();
    for (let visualY = 0; visualY < 11; visualY++) {
      for (let visualX = 0; visualX < 11; visualX++) {
        const x = ownSeat === 1 ? visualX : 10 - visualX;
        const y = ownSeat === 1 ? visualY : 10 - visualY;
        const k = x + "," + y;
        const cell = document.createElement("button");
        cell.type = "button";
        cell.className = "bb-square" + (y === 0 ? " goal-white" : "") + (y === 10 ? " goal-black" : "");
        cell.setAttribute("aria-label", "Column " + (x + 1) + ", row " + (y + 1));
        const tile = tileAt.get(k);
        if (tile) {
          cell.classList.add("tiled");
          cell.textContent = "▦";
        }
        const pawn = pawnAt.get(k);
        if (pawn) {
          const token = document.createElement("span");
          token.className = pawn.seat === 1 ? "bb-pawn white" : "bb-pawn black";
          token.textContent = pawn.seat === 1 ? "W" : "B";
          cell.append(token);
          cell.setAttribute("aria-label", (pawn.seat === 1 ? "White" : "Black") + " pawn");
        }
        if (legal.has(k)) {
          cell.classList.add("legal");
          cell.disabled = false;
          cell.addEventListener("click", () => bbMove({ x, y }));
        } else if (legalOrigins.has(k)) {
          cell.classList.add("legal","tile-legal");
          cell.disabled = false;
          cell.addEventListener("click", () => bbPlace({ x, y }));
        } else {
          cell.disabled = true;
        }
        board.append(cell);
      }
    }
    bbLastVersion = bbState.version;
  }
  const myTurn = bbCanAct();
  $bb("blockblockMove").disabled = !myTurn;
  $bb("blockblockResign").disabled = !playing || bbBusy;
  $bb("blockblockPlace").disabled = !myTurn || !(bbState.hand || []).length;
  $bb("blockblockPlace").textContent = "Place tile";
  $bb("blockblockRotate").disabled = !myTurn || !bbPlacementMode || !bbSelectedCardId;
  $bb("blockblockCancel").disabled = !bbPlacementMode || bbBusy;
  $bb("blockblockRotate").textContent = "Rotate (" + (bbSelectedRotation + 1) + ")";
  $bb("blockblockMove").classList.toggle("primary", !bbPlacementMode);
  $bb("blockblockPlace").classList.toggle("primary", bbPlacementMode);
  $bb("blockblockNotice").textContent = bbLastMessage || (
    bbState.status === "waiting" ? "Share the room code. Your opponent can join from the lobby." :
    bbState.status === "finished" ? (bbState.result === "draw" ? "The match is a draw." :
      (bbState.winnerSeat === ownSeat ? "You won! " : "You lost. ") + (bbState.lastAction || "")) :
    myTurn ? (bbPlacementMode ? "Choose a highlighted tile location. Card shapes are provisional." : "Your turn. Move your pawn or select a card to build.") : "Opponent's turn. Waiting for their move…"
  );
}
function bbShow(state, token) {
  if (token) {
    bbSession = { code: state.code, token };
    localStorage.setItem("blockblock_session", JSON.stringify(bbSession));
  }
  bbState = state;
  bbLastVersion = -1;
  bbLastMessage = "";
  document.querySelectorAll("#lobby,#game,#rummyGame,#dominoGame,#kharbgaGame,#chessGame").forEach(el => el.classList.add("hidden"));
  $bb("blockblockGame").classList.remove("hidden");
  bbRender();
  bbSubscribe();
  clearInterval(bbTick);
  bbTick = setInterval(() => {
    if (!bbState) return;
    $bb("blockblockWhiteClock").textContent = bbFormat(bbClock(1));
    $bb("blockblockBlackClock").textContent = bbFormat(bbClock(2));
    if (bbState.status === "playing" && bbClock(bbState.activeSeat) <= 0) bbRefresh().catch(() => {});
  }, 250);
}
function bbSubscribe() {
  if (bbChannel) window.sb.removeChannel(bbChannel);
  if (!bbSession) return;
  bbChannel = window.sb.channel("blockblock-room-" + bbSession.code)
    .on("postgres_changes", {
      event: "UPDATE", schema: "public", table: "chk_rooms",
      filter: "code=eq." + bbSession.code,
    }, () => bbRefresh().catch(error => bbError(error.message)))
    .subscribe();
}
async function bbRefresh(force = false) {
  if (!bbSession || (bbBusy && !force)) return;
  const state = await bbCall({ action: "get", code: bbSession.code, token: bbSession.token });
  bbState = state;
  bbLastVersion = -1;
  bbRender();
}
async function bbPlace(origin) {
  if (!bbCanAct() || !bbPlacementMode || !bbSelectedCardId) return;
  const placement = legalTilePlacements(bbRulesState(bbState.seat), bbState.seat, CARD_CATALOG)
    .find(p => p.cardId === bbSelectedCardId && p.rotation === bbSelectedRotation && p.x === origin.x && p.y === origin.y);
  if (!placement) return;
  bbBusy = true;
  try {
    const state = await bbCall({
      action: "place", code: bbSession.code, token: bbSession.token,
      version: bbState.version, placement,
    });
    bbState = state;
    bbSelectedCardId = null; bbSelectedRotation = 0; bbPlacementMode = false;
    bbLastVersion = -1; bbLastMessage = ""; bbRender();
  } catch (error) {
    bbLastMessage = error.message || "Tile placement rejected.";
    try { await bbRefresh(true); } catch (_) { bbError(bbLastMessage); }
  } finally {
    bbBusy = false; bbLastVersion = -1; bbRender();
  }
}
async function bbMove(destination) {
  if (!bbCanAct()) return;
  bbBusy = true;
  try {
    const state = await bbCall({
      action: "move", code: bbSession.code, token: bbSession.token,
      version: bbState.version, destination,
    });
    bbState = state; bbLastVersion = -1; bbLastMessage = ""; bbRender();
  } catch (error) {
    bbLastMessage = error.message || "Move rejected.";
    try { await bbRefresh(true); } catch (_) { bbError(bbLastMessage); }
  } finally {
    bbBusy = false;
    // Rebuild legal squares after the request finishes. A line-clear bonus
    // keeps the same player active, and a rejected move may also need retry.
    bbLastVersion = -1;
    bbRender();
  }
}
async function bbResign() {
  if (!bbState || bbState.status !== "playing" || bbBusy) return;
  if (!confirm("Resign this Blockblock match?")) return;
  bbBusy = true;
  try {
    const state = await bbCall({
      action: "resign", code: bbSession.code, token: bbSession.token, version: bbState.version,
    });
    bbState = state; bbLastVersion = -1; bbLastMessage = ""; bbRender();
  } catch (error) {
    bbLastMessage = error.message || "Could not resign.";
    try { await bbRefresh(true); } catch (_) {}
  } finally { bbBusy = false; bbRender(); }
}
async function blockblockCreate() {
  const name = document.getElementById("nickname").value.trim();
  if (!name) throw new Error("Enter your nickname first.");
  const minutes = Number($bb("blockblockClockSelect").value);
  const state = await bbCall({ action: "create", name, timeControlMinutes: minutes });
  bbShow(state, state.token);
}
async function blockblockJoin() {
  const name = document.getElementById("nickname").value.trim();
  const code = document.getElementById("roomcode").value.trim().toUpperCase();
  if (!name) throw new Error("Enter your nickname first.");
  if (!/^[A-Z0-9]{6}$/.test(code)) throw new Error("Enter the six-character room code.");
  const state = await bbCall({ action: "join", name, code });
  bbShow(state, state.token);
}
function bbLeave() {
  if (bbChannel) window.sb.removeChannel(bbChannel);
  bbChannel = null; clearInterval(bbTick); bbTick = null;
  bbSession = null; bbState = null; bbLastVersion = -1;
  localStorage.removeItem("blockblock_session");
  history.replaceState({}, "", location.pathname);
  $bb("blockblockGame").classList.add("hidden");
  $bb("lobby").classList.remove("hidden");
}
$bb("blockblockMove").addEventListener("click", () => {
  bbPlacementMode = false; bbSelectedCardId = null; bbSelectedRotation = 0;
  bbLastVersion = -1; bbRender();
});
$bb("blockblockResign").addEventListener("click", bbResign);
$bb("blockblockRefresh").addEventListener("click", () => bbRefresh().catch(error => bbError(error.message)));
$bb("blockblockLeave").addEventListener("click", () => {
  if (!confirm("Exit this Blockblock room and return to the games lobby?")) return;
  bbLeave();
});
$bb("blockblockBack").addEventListener("click", () => {
  if (bbPlacementMode) { bbPlacementMode = false; bbSelectedCardId = null; bbSelectedRotation = 0; }
  bbLeave();
});
$bb("blockblockCancel").addEventListener("click", () => {
  if (!bbPlacementMode || bbBusy) return;
  bbPlacementMode = false; bbSelectedCardId = null; bbSelectedRotation = 0;
  bbLastVersion = -1; bbRender();
});
$bb("blockblockCopy").addEventListener("click", async () => {
  if (!bbSession) return;
  const url = location.origin + location.pathname + "?blockblock=" + bbSession.code;
  try { await navigator.clipboard.writeText("Join my Blockblock room " + bbSession.code + ": " + url); $bb("blockblockCopy").textContent = "Copied!"; }
  catch (_) { prompt("Copy this invitation:", url); }
});
$bb("blockblockPlace").addEventListener("click", () => {
  if (!bbCanAct()) return;
  if (!bbSelectedCardId && bbState?.hand?.length) bbSelectedCardId = bbState.hand[0].id;
  bbPlacementMode = !!bbSelectedCardId;
  bbLastVersion = -1; bbRender();
});
$bb("blockblockRotate").addEventListener("click", () => {
  if (!bbPlacementMode || !bbSelectedCardId) return;
  const card = bbState.hand.find(item => item.id === bbSelectedCardId);
  const count = CARD_CATALOG[card?.type]?.length || 1;
  bbSelectedRotation = (bbSelectedRotation + 1) % count;
  bbLastVersion = -1; bbRender();
});
window.blockblockCreate = blockblockCreate;
window.blockblockJoin = blockblockJoin;
window.addEventListener("load", async () => {
  const params = new URLSearchParams(location.search);
  const invite = params.get("blockblock");
  if (invite) {
    document.querySelector('[data-game="blockblock"]')?.click();
    $bb("roomcode").value = invite.toUpperCase();
    return;
  }
  const saved = localStorage.getItem("blockblock_session");
  if (!saved) return;
  try {
    bbSession = JSON.parse(saved);
    if (!bbSession?.code || !bbSession?.token) throw new Error("Invalid saved room.");
    const state = await bbCall({ action: "get", code: bbSession.code, token: bbSession.token });
    bbShow(state);
  } catch (error) {
    localStorage.removeItem("blockblock_session");
    bbSession = null;
  }
});
