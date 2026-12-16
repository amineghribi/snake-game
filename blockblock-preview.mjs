import { CARD_CATALOG, createGame, legalPawnMoves, legalTilePlacements, movePawn, placeTile, resign, toPlayerView } from "./games/blockblock/engine.mjs";
const $ = (id) => document.getElementById(id);
let state;
let moveMode = true;
let selectedCardId = null;
let selectedRotation = 0;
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
  moveMode = true; selectedCardId = null; selectedRotation = 0;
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
    const selectedCard = state.hands[active].find(card => card.id === selectedCardId);
    const placements = !moveMode && selectedCard && state.status === "playing"
      ? legalTilePlacements(state, active, CARD_CATALOG).filter(p => p.cardId === selectedCard.id && p.rotation === selectedRotation)
      : [];
    const legalOrigins = new Set(placements.map(p => p.x + "," + p.y));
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
    if (legalOrigins.has(x+","+y)) square.classList.add("legal","tile-legal");
    square.disabled = !legal.has(x+","+y) && !legalOrigins.has(x+","+y);
    square.addEventListener("click", () => legalOrigins.has(x+","+y) ? actPlace({x,y}) : actMove({x,y}));
      board.append(square);
    }
    const view = toPlayerView(state, active);
    $("hand").replaceChildren(...view.hand.map(card => {
    const node = document.createElement("button");
    node.type = "button";
    node.className = "card" + (selectedCardId === card.id ? " selected" : "");
    node.textContent = card.type;
    node.title = "Select " + card.type + " tile";
    node.disabled = state.status !== "playing";
    node.addEventListener("click", () => { selectedCardId = card.id; selectedRotation = 0; moveMode = false; render(); });
      return node;
    }));
    $("handCaption").textContent = "Active player sees " + view.hand.length + " card(s). The other player's hand is hidden. Footprints are provisional.";
    renderedVersion = state.version;
    renderedMode = moveMode;
    renderedStatus = state.status;
  }
  $("moveMode").disabled = state.status !== "playing";
  $("placeMode").disabled = state.status !== "playing" || !state.hands[active].length;
  $("rotateTile").disabled = state.status !== "playing" || moveMode || !selectedCard;
  $("rotateTile").textContent = "Rotate (" + (selectedRotation + 1) + ")";
  $("resign").disabled = state.status !== "playing";
  $("status").textContent = state.status === "finished"
    ? (state.result === "timeout" ? (state.winnerSeat===1?"White":"Black") + " wins on time." : state.result === "resignation" ? (state.winnerSeat===1?"White":"Black") + " wins by resignation." : "Match finished.")
    : (active===1?"White":"Black") + (moveMode ? " to move · choose a highlighted square or select a card." : " to move · choose a highlighted tile location.");
  if (lastError) $("status").textContent = lastError;
  if (state.status === "playing" && remaining(active) <= 0) {
    $("status").textContent = (active===1?"White":"Black") + " has run out of time. Make no further moves; restart the preview.";
  }
}
function actPlace(origin) {
  if (!state || state.status !== "playing" || moveMode || !selectedCardId) return;
  try {
    const placement = legalTilePlacements(state, state.activeSeat, CARD_CATALOG).find(p =>
      p.cardId === selectedCardId && p.rotation === selectedRotation && p.x === origin.x && p.y === origin.y);
    if (!placement) return;
    state = placeTile(state, state.activeSeat, placement, state.version, CARD_CATALOG, Date.now());
    selectedCardId = null; selectedRotation = 0; moveMode = true; lastError = ""; render();
  } catch (error) { lastError = error.message || "Tile placement rejected."; render(); }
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
$("moveMode").addEventListener("click", () => { moveMode = true; selectedCardId = null; selectedRotation = 0; render(); });
$("placeMode").addEventListener("click", () => {
  if (!state || state.status !== "playing") return;
  if (moveMode) { selectedCardId = state.hands[state.activeSeat][0]?.id || null; selectedRotation = 0; }
  moveMode = false; render();
});
$("rotateTile").addEventListener("click", () => {
  const card = state?.hands[state.activeSeat].find(item => item.id === selectedCardId);
  if (!card) return;
  selectedRotation = (selectedRotation + 1) % CARD_CATALOG[card.type].length; render();
});
$("resign").addEventListener("click", () => {
  if (state?.status !== "playing") return;
  try { state = resign(state, state.activeSeat, state.version, Date.now()); lastError = ""; render(); }
  catch (error) { lastError = error.message; render(); }
});
$("reset").addEventListener("click", start);
$("reset2").addEventListener("click", start);
$("clockSelect").addEventListener("change", start);
start();
