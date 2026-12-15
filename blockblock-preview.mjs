import { createGame, legalPawnMoves, movePawn, resign, toPlayerView } from "./games/blockblock/engine.mjs";
const $ = (id) => document.getElementById(id);
let state;
let moveMode = true;
let selectedClock = 3;
let lastError = "";
let interval;
let renderedVersion = -1;
let renderedMode = null;
let renderedStatus = null;
function start() {
  clearInterval(interval);
  selectedClock = Number($("clockSelect").value);
  state = createGame({ playerNames: ["White", "Black"], timeControlMinutes: selectedClock });
  moveMode = true;
  lastError = "";
  render();
  interval = setInterval(render, 200);
}
function format(ms) {
  const seconds = Math.max(0, Math.ceil(ms / 1000));
  return String(Math.floor(seconds / 60)).padStart(2,"0") + ":" + String(seconds % 60).padStart(2,"0");
}
function remaining(seat) {
  const elapsed = state.status === "playing" && state.activeSeat === seat ? Date.now() - state.clockStartedAt : 0;
  return Math.max(0, state.clocks[seat] - elapsed);
}
function render() {
  if (!state) return;
  const active = state.activeSeat;
  $("whitePlayer").classList.toggle("active", active === 1 && state.status === "playing");
  $("blackPlayer").classList.toggle("active", active === 2 && state.status === "playing");
  $("whiteClock").textContent = format(remaining(1));
  $("blackClock").textContent = format(remaining(2));
  const shouldDrawBoard = renderedVersion !== state.version || renderedMode !== moveMode || renderedStatus !== state.status;
  if (shouldDrawBoard) {
    const moves = moveMode && state.status === "playing" ? legalPawnMoves(state, active) : [];
    const legal = new Set(moves.map(m => m.x + "," + m.y));
    const board = $("board");
    board.replaceChildren();
    for (let y=0;y<11;y++) for (let x=0;x<11;x++) {
    const square = document.createElement("button");
    square.type = "button";
    square.className = "square" + (y===0 ? " goal-white" : "") + (y===10 ? " goal-black" : "");
    square.setAttribute("role","gridcell");
    const pawn = state.players.find(p => p.x===x && p.y===y);
    if (pawn) {
      const token = document.createElement("span");
      token.className = pawn.seat===1 ? "pawn-white" : "pawn-black";
      token.textContent = pawn.seat===1 ? "W" : "B";
      square.append(token);
      square.setAttribute("aria-label", (pawn.color || (pawn.seat===1?"White":"Black")) + " pawn");
    } else {
      square.textContent = "";
      square.setAttribute("aria-label", "Column " + (x+1) + ", row " + (y+1));
    }
    if (legal.has(x+","+y)) square.classList.add("legal");
    square.disabled = !legal.has(x+","+y);
    square.addEventListener("click", () => actMove({x,y}));
      board.append(square);
    }
    const view = toPlayerView(state, active);
    $("hand").replaceChildren(...view.hand.map(card => {
    const node = document.createElement("span");
    node.className = "card";
    node.textContent = card.type;
    node.title = "Card " + card.type + " · placement awaits verified geometry";
      return node;
    }));
    $("handCaption").textContent = "Active player sees " + view.hand.length + " card(s). The other player's hand is hidden.";
    renderedVersion = state.version;
    renderedMode = moveMode;
    renderedStatus = state.status;
  }
  $("moveMode").disabled = state.status !== "playing";
  $("resign").disabled = state.status !== "playing";
  $("status").textContent = state.status === "finished"
    ? (state.result === "timeout" ? (state.winnerSeat===1?"White":"Black") + " wins on time." : state.result === "resignation" ? (state.winnerSeat===1?"White":"Black") + " wins by resignation." : "Match finished.")
    : (active===1?"White":"Black") + (moveMode ? " to move · choose a highlighted square." : " to move.");
  if (lastError) $("status").textContent = lastError;
  if (state.status === "playing" && remaining(active) <= 0) {
    $("status").textContent = (active===1?"White":"Black") + " has run out of time. Make no further moves; restart the preview.";
  }
}
function actMove(destination) {
  if (!state || state.status !== "playing") return;
  try {
    state = movePawn(state, state.activeSeat, destination, state.version, Date.now());
    lastError = "";
    render();
  } catch (error) {
    lastError = error.message || "Move rejected.";
    render();
  }
}
$("moveMode").addEventListener("click", () => { moveMode = true; render(); });
$("resign").addEventListener("click", () => {
  if (state?.status !== "playing") return;
  try { state = resign(state, state.activeSeat, state.version, Date.now()); lastError = ""; render(); }
  catch (error) { lastError = error.message; render(); }
});
$("reset").addEventListener("click", start);
$("reset2").addEventListener("click", start);
$("clockSelect").addEventListener("change", start);
start();
