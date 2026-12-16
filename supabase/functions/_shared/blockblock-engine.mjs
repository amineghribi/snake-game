/**
 * Blockblock rules engine.
 *
 * Board movement is an 11x11 orthogonal grid. Tile footprints are injected as a
 * catalog because the official public rules do not publish machine-readable
 * footprints for every card. A rotation can be a cell array or:
 * { cells: [[0,0], ...], blockedEdges: [[[x1,y1],[x2,y2]], ...] }.
 * Build-slot cells and blocked movement lanes are modeled separately.
 *
 * Coordinates use x=column (0..10), y=row (0..10). White starts at y=10 and
 * races toward y=0; Black starts at y=0 and races toward y=10.
 */

export const BOARD_SIZE = 11;
export const MAX_ACTIONS = 100;
export const HAND_SIZE = 3;
export const TIME_CONTROLS_MINUTES = Object.freeze([1, 3, 10]);

export const CARD_COUNTS = Object.freeze({
  I: 2, T: 2, L: 2, J: 2, P: 1, K: 1,
});
export const CARD_ROTATIONS = Object.freeze({
  I: 2, T: 4, L: 4, J: 4, P: 1, K: 2,
});

// Provisional, editable footprints chosen to make the full rules playable.
// Coordinates are build-slot squares; occupied squares also block pawn travel.
export const CARD_CATALOG = Object.freeze({
  I: Object.freeze([
    [[0,0],[1,0],[2,0],[3,0]],
    [[0,0],[0,1],[0,2],[0,3]],
  ]),
  T: Object.freeze([
    [[0,0],[1,0],[2,0],[1,1]],
    [[0,0],[0,1],[0,2],[1,1]],
    [[1,0],[0,1],[1,1],[2,1]],
    [[1,0],[0,1],[1,1],[1,2]],
  ]),
  L: Object.freeze([
    [[0,0],[0,1],[0,2],[1,2]],
    [[0,0],[1,0],[2,0],[0,1]],
    [[0,0],[1,0],[1,1],[1,2]],
    [[2,0],[0,1],[1,1],[2,1]],
  ]),
  J: Object.freeze([
    [[1,0],[1,1],[1,2],[0,2]],
    [[0,0],[0,1],[1,1],[2,1]],
    [[0,0],[1,0],[0,1],[0,2]],
    [[0,0],[1,0],[2,0],[2,1]],
  ]),
  P: Object.freeze([
    [[1,0],[0,1],[1,1],[2,1],[1,2]],
  ]),
  K: Object.freeze([
    [[0,0],[1,0],[2,0],[0,1],[1,1],[2,1]],
    [[0,0],[1,0],[0,1],[1,1],[0,2],[1,2]],
  ]),
});

const DIRECTIONS = Object.freeze([
  { x: 0, y: -1, name: "up" },
  { x: 1, y: 0, name: "right" },
  { x: 0, y: 1, name: "down" },
  { x: -1, y: 0, name: "left" },
]);

const clone = (value) => structuredClone(value);
const key = (x, y) => `${x},${y}`;
const inside = (x, y) => x >= 0 && y >= 0 && x < BOARD_SIZE && y < BOARD_SIZE;

function randomIndex(rng, length) {
  const value = rng();
  if (!Number.isFinite(value) || value < 0 || value >= 1) {
    throw new Error("Random source must return a number in [0, 1).");
  }
  return Math.floor(value * length);
}

function shuffle(items, rng) {
  const result = [...items];
  for (let i = result.length - 1; i > 0; i -= 1) {
    const j = randomIndex(rng, i + 1);
    [result[i], result[j]] = [result[j], result[i]];
  }
  return result;
}

function drawCards(state, seat, count, rng) {
  const hand = state.hands[seat];
  for (let i = 0; i < count; i += 1) {
    if (state.decks[seat].length === 0 && state.discards[seat].length > 0) {
      state.decks[seat] = shuffle(state.discards[seat], rng);
      state.discards[seat] = [];
    }
    if (state.decks[seat].length === 0) break;
    hand.push(state.decks[seat].pop());
  }
}

function createDeck(seat) {
  return Object.entries(CARD_COUNTS).flatMap(([type, count]) =>
    Array.from({ length: count }, (_, index) => ({ id: `${seat}-${type}-${index + 1}`, type })),
  );
}

function validateNames(names) {
  if (!Array.isArray(names) || names.length !== 2) {
    throw new Error("Blockblock is a two-player game.");
  }
  if (names.some((name) => typeof name !== "string" || !name.trim() || name.trim().length > 18)) {
    throw new Error("Each player needs a nickname of 1–18 characters.");
  }
}

/** @param {{ playerNames: string[], now?: number, timeControlMinutes?: number, rng?: () => number }} options */
export function createGame({
  playerNames,
  now = Date.now(),
  timeControlMinutes = 3,
  rng = Math.random,
} = {}) {
  validateNames(playerNames);
  if (!TIME_CONTROLS_MINUTES.includes(timeControlMinutes)) {
    throw new Error("Choose a 1, 3, or 10 minute clock.");
  }
  if (!Number.isFinite(now)) throw new Error("Invalid start time.");

  const state = {
    game: "blockblock",
    boardSize: BOARD_SIZE,
    status: "playing",
    version: 0,
    actionCount: 0,
    activeSeat: 1,
    bonusActions: 0,
    players: [
      { seat: 1, name: playerNames[0].trim(), color: "white", x: 5, y: 10, goalRow: 0 },
      { seat: 2, name: playerNames[1].trim(), color: "black", x: 5, y: 0, goalRow: 10 },
    ],
    tiles: [],
    // Each player owns an independent ten-card deck and discard pile.
    decks: { 1: shuffle(createDeck(1), rng), 2: shuffle(createDeck(2), rng) },
    discards: { 1: [], 2: [] },
    hands: { 1: [], 2: [] },
    timeControlMs: timeControlMinutes * 60_000,
    clocks: { 1: timeControlMinutes * 60_000, 2: timeControlMinutes * 60_000 },
    clockStartedAt: now,
    lastAction: "White moves first.",
    result: null,
    winnerSeat: null,
  };
  drawCards(state, 1, HAND_SIZE, rng);
  drawCards(state, 2, HAND_SIZE, rng);
  return state;
}

function playerFor(state, seat) {
  const player = state.players.find((item) => item.seat === seat);
  if (!player) throw new Error("Unknown player seat.");
  return player;
}

function opponentFor(state, seat) {
  return playerFor(state, seat === 1 ? 2 : 1);
}

function occupiedCells(state, ignoreTileId = null) {
  const occupied = new Set();
  for (const tile of state.tiles) {
    if (tile.id === ignoreTileId) continue;
    for (const cell of tile.cells) occupied.add(key(cell.x, cell.y));
  }
  return occupied;
}

function edgeKey(a, b) {
  const first = key(a.x, a.y), second = key(b.x, b.y);
  return first < second ? first + "|" + second : second + "|" + first;
}

function blockedEdges(tiles) {
  return new Set((tiles || []).flatMap((tile) =>
    (tile.blockedEdges || []).map((edge) => edgeKey(edge.from, edge.to)),
  ));
}

function canTraverse(state, from, to, tiles = state.tiles) {
  if (!inside(to.x, to.y)) return false;
  const dx = Math.abs(from.x - to.x), dy = Math.abs(from.y - to.y);
  if (dx + dy !== 1) return false;
  if (blockedEdges(tiles).has(edgeKey(from, to))) return false;
  // The provisional board model uses one square grid for build slots and
  // movement lanes: occupied tile squares cannot be entered or crossed.
  const occupied = occupiedCells({ tiles });
  return !occupied.has(key(to.x, to.y));
}

function isOpenSquare(x, y) {
  return inside(x, y);
}

function assertTurn(state, seat, expectedVersion) {
  if (state.status !== "playing") throw new Error("The match is finished.");
  if (expectedVersion !== state.version) throw new Error("The game changed. Refresh before moving.");
  if (seat !== state.activeSeat) throw new Error("It is not your turn.");
  if (state.clocks[seat] <= 0) throw new Error("Your clock has expired.");
}

function pathExists(state, player, tiles = state.tiles) {
  const start = { x: player.x, y: player.y };
  const queue = [start];
  const visited = new Set([key(start.x, start.y)]);
  while (queue.length) {
    const current = queue.shift();
    if (current.y === player.goalRow) return true;
    for (const direction of DIRECTIONS) {
      const next = { x: current.x + direction.x, y: current.y + direction.y };
      const cellKey = key(next.x, next.y);
      if (!canTraverse(state, current, next, tiles) || visited.has(cellKey)) continue;
      visited.add(cellKey);
      queue.push(next);
    }
  }
  return false;
}

export function hasPathToGoal(state, seat, tiles = state.tiles) {
  return pathExists(state, playerFor(state, seat), tiles);
}

export function legalPawnMoves(state, seat = state.activeSeat) {
  if (state.status !== "playing") return [];
  const player = playerFor(state, seat);
  const opponent = opponentFor(state, seat);
  const moves = [];
  for (const direction of DIRECTIONS) {
    const x = player.x + direction.x;
    const y = player.y + direction.y;
    if (!inside(x, y) || !canTraverse(state, player, { x, y })) continue;
    if (x === opponent.x && y === opponent.y) {
      const landing = { x: x + direction.x, y: y + direction.y };
      if (canTraverse(state, opponent, landing)) {
        moves.push({ ...landing, kind: "jump" });
      } else {
        const sides = direction.x === 0
          ? [{ x: x - 1, y }, { x: x + 1, y }]
          : [{ x, y: y - 1 }, { x, y: y + 1 }];
        for (const side of sides) {
          if (isOpenSquare(side.x, side.y) && canTraverse(state, opponent, side)) {
            moves.push({ ...side, kind: "detour" });
          }
        }
      }
      continue;
    }
    if (isOpenSquare(x, y)) moves.push({ x, y, kind: "step" });
  }
  return moves;
}

function finishIfNeeded(state, seat) {
  // The official rules specify that action 100 is a draw, even if it also
  // reaches the goal. Therefore the action limit is checked first.
  if (state.actionCount >= MAX_ACTIONS) {
    state.status = "finished";
    state.result = "draw";
    state.winnerSeat = null;
    state.lastAction = "Draw: the 100-action limit was reached.";
    return;
  }
  const player = playerFor(state, seat);
  if (player.y === player.goalRow) {
    state.status = "finished";
    state.result = "win";
    state.winnerSeat = seat;
    state.lastAction = `${player.name} reached the opposite edge.`;
  }
}

function debitClock(state, seat, now) {
  if (!Number.isFinite(now) || now < state.clockStartedAt) throw new Error("Invalid action timestamp.");
  state.clocks[seat] = Math.max(0, state.clocks[seat] - (now - state.clockStartedAt));
  state.clockStartedAt = now;
  if (state.clocks[seat] === 0) {
    state.status = "finished";
    state.result = "timeout";
    state.winnerSeat = seat === 1 ? 2 : 1;
    state.lastAction = `${playerFor(state, state.winnerSeat).name} wins on time.`;
    state.clockStartedAt = null;
    state.version += 1;
    return false;
  }
  return true;
}

function completeAction(state, seat, now) {
  state.actionCount += 1;
  state.version += 1;
  finishIfNeeded(state, seat);
  if (state.status !== "playing") return;
  if (state.bonusActions > 0) {
    state.bonusActions -= 1;
    state.activeSeat = seat;
  } else {
    state.activeSeat = seat === 1 ? 2 : 1;
  }
  state.clockStartedAt = now;
}

export function movePawn(state, seat, destination, expectedVersion, now = Date.now(), rng = Math.random) {
  const next = clone(state);
  assertTurn(next, seat, expectedVersion);
  if (!debitClock(next, seat, now)) return next;
  if (!destination || !Number.isInteger(destination.x) || !Number.isInteger(destination.y)) {
    throw new Error("Choose a valid destination square.");
  }
  const move = legalPawnMoves(next, seat).find((item) => item.x === destination.x && item.y === destination.y);
  if (!move) throw new Error("That pawn move is not legal.");
  const player = playerFor(next, seat);
  player.x = move.x;
  player.y = move.y;
  next.discards[seat].push(...next.hands[seat]);
  next.hands[seat] = [];
  drawCards(next, seat, HAND_SIZE, rng);
  next.lastAction = `${player.name} moved (${move.kind}).`;
  next.bonusActions = 0;
  completeAction(next, seat, now);
  return next;
}

function normalizedRotations(catalog, type) {
  const rotations = catalog?.[type];
  if (!Array.isArray(rotations) || rotations.length !== CARD_ROTATIONS[type]) {
    throw new Error(`The tile catalog for ${type} must define ${CARD_ROTATIONS[type]} rotations.`);
  }
  return rotations.map((rotation) => {
    const cells = Array.isArray(rotation) ? rotation : rotation?.cells;
    const edges = Array.isArray(rotation) ? [] : (rotation?.blockedEdges || []);
    if (!Array.isArray(cells) || cells.length === 0) throw new Error(`Invalid ${type} tile footprint.`);
    const seen = new Set();
    const normalizedCells = cells.map((cell) => {
      if (!Array.isArray(cell) || cell.length !== 2 || !cell.every(Number.isInteger)) {
        throw new Error(`Invalid ${type} tile coordinate.`);
      }
      const [x, y] = cell;
      const cellKey = key(x, y);
      if (seen.has(cellKey)) throw new Error(`Duplicate ${type} tile coordinate.`);
      seen.add(cellKey);
      return { x, y };
    });
    const normalizedEdges = edges.map((edge) => {
      if (!Array.isArray(edge) || edge.length !== 2
        || edge.some((point) => !Array.isArray(point) || point.length !== 2 || !point.every(Number.isInteger))) {
        throw new Error(`Invalid ${type} blocked edge.`);
      }
      const [a, b] = edge;
      if (Math.abs(a[0] - b[0]) + Math.abs(a[1] - b[1]) !== 1) {
        throw new Error(`A ${type} blocked edge must join adjacent squares.`);
      }
      return { from: { x: a[0], y: a[1] }, to: { x: b[0], y: b[1] } };
    });
    return { cells: normalizedCells, blockedEdges: normalizedEdges };
  });
}

function placementCells(origin, footprint) {
  return footprint.cells.map((cell) => ({ x: origin.x + cell.x, y: origin.y + cell.y }));
}

function placementEdges(origin, footprint) {
  return footprint.blockedEdges.map((edge) => ({
    from: { x: origin.x + edge.from.x, y: origin.y + edge.from.y },
    to: { x: origin.x + edge.to.x, y: origin.y + edge.to.y },
  }));
}

function resolveLineClear(tiles) {
  const cleared = lineClears(tiles);
  const hasClear = cleared.rows.length > 0 || cleared.columns.length > 0;
  if (!hasClear) return { tiles, removed: [], cleared };
  const clearedCells = new Set([
    ...cleared.rows.flatMap((y) => Array.from({ length: BOARD_SIZE }, (_, x) => key(x, y))),
    ...cleared.columns.flatMap((x) => Array.from({ length: BOARD_SIZE }, (_, y) => key(x, y))),
  ]);
  const removed = tiles.filter((tile) => tile.cells.some((cell) => clearedCells.has(key(cell.x, cell.y))));
  return { tiles: tiles.filter((tile) => !removed.includes(tile)), removed, cleared };
}

function lineClears(tiles) {
  const rows = [];
  const columns = [];
  for (let y = 0; y < BOARD_SIZE; y += 1) {
    if (Array.from({ length: BOARD_SIZE }, (_, x) => key(x, y))
      .every((cellKey) => tiles.some((tile) => tile.cells.some((cell) => key(cell.x, cell.y) === cellKey)))) rows.push(y);
  }
  for (let x = 0; x < BOARD_SIZE; x += 1) {
    if (Array.from({ length: BOARD_SIZE }, (_, y) => key(x, y))
      .every((cellKey) => tiles.some((tile) => tile.cells.some((cell) => key(cell.x, cell.y) === cellKey)))) columns.push(x);
  }
  return { rows, columns };
}

export function legalTilePlacements(state, seat = state.activeSeat, catalog) {
  const player = playerFor(state, seat);
  const occupied = occupiedCells(state);
  const pawnCells = new Set(state.players.map((p) => key(p.x, p.y)));
  const placements = [];
  for (const card of state.hands[seat]) {
    const rotations = normalizedRotations(catalog, card.type);
    rotations.forEach((footprint, rotation) => {
      for (let y = 0; y < BOARD_SIZE; y += 1) {
        for (let x = 0; x < BOARD_SIZE; x += 1) {
          const cells = placementCells({ x, y }, footprint);
          if (cells.some((cell) => !inside(cell.x, cell.y)
            || occupied.has(key(cell.x, cell.y))
            || pawnCells.has(key(cell.x, cell.y)))) continue;
          const candidate = {
            id: card.id, type: card.type, owner: seat, cells,
            blockedEdges: placementEdges({ x, y }, footprint),
          };
          const resolved = resolveLineClear([...state.tiles, candidate]);
          if (!pathExists(state, player, resolved.tiles)
            || !pathExists(state, opponentFor(state, seat), resolved.tiles)) continue;
          placements.push({ cardId: card.id, type: card.type, x, y, rotation, cells });
        }
      }
    });
  }
  return placements;
}

export function placeTile(state, seat, placement, expectedVersion, catalog, now = Date.now(), rng = Math.random) {
  const next = clone(state);
  assertTurn(next, seat, expectedVersion);
  if (!debitClock(next, seat, now)) return next;
  if (!placement || !Number.isInteger(placement.x) || !Number.isInteger(placement.y)
    || !Number.isInteger(placement.rotation)) throw new Error("Choose a valid tile placement.");
  const cardIndex = next.hands[seat].findIndex((card) => card.id === placement.cardId);
  if (cardIndex < 0) throw new Error("That card is not in your hand.");
  const card = next.hands[seat][cardIndex];
  const rotations = normalizedRotations(catalog, card.type);
  const footprint = rotations[placement.rotation];
  if (!footprint) throw new Error("That tile rotation is not available.");
  const cells = placementCells(placement, footprint);
  const occupied = occupiedCells(next);
  const pawnCells = new Set(next.players.map((p) => key(p.x, p.y)));
  if (cells.some((cell) => !inside(cell.x, cell.y) || occupied.has(key(cell.x, cell.y))
    || pawnCells.has(key(cell.x, cell.y)))) throw new Error("That tile placement overlaps or leaves the board.");
  const candidate = {
    id: card.id, type: card.type, owner: seat, cells,
    blockedEdges: placementEdges(placement, footprint),
  };
  const resolved = resolveLineClear([...next.tiles, candidate]);
  if (!pathExists(next, playerFor(next, seat), resolved.tiles)
    || !pathExists(next, opponentFor(next, seat), resolved.tiles)) {
    throw new Error("A tile must leave both pawns a route to their goal.");
  }

  next.tiles = [...next.tiles, candidate];
  next.hands[seat].splice(cardIndex, 1);
  const didClear = resolved.removed.length > 0;
  if (didClear) {
    // Provisional interpretation pending visual confirmation: a tile touching
    // a completed row/column is removed whole, including its blocked edges.
    next.tiles = resolved.tiles;
    // Placed cards are consumed; clearing their board tiles does not recycle them.
    next.bonusActions += 1;
    next.lastAction = `${playerFor(next, seat).name} cleared a line and earned a bonus action.`;
  } else {
    next.discards[seat].push(...next.hands[seat]);
    next.hands[seat] = [];
    drawCards(next, seat, HAND_SIZE, rng);
    next.lastAction = `${playerFor(next, seat).name} placed a ${card.type} tile.`;
  }
  completeAction(next, seat, now);
  return next;
}

export function resign(state, seat, expectedVersion, now = Date.now()) {
  const next = clone(state);
  if (next.status !== "playing") throw new Error("The match is finished.");
  if (expectedVersion !== next.version) throw new Error("The game changed. Refresh before resigning.");
  playerFor(next, seat);
  if (seat === next.activeSeat && !debitClock(next, seat, now)) return next;
  next.status = "finished";
  next.result = "resignation";
  next.winnerSeat = seat === 1 ? 2 : 1;
  next.version += 1;
  next.lastAction = `${playerFor(next, seat).name} resigned.`;
  return next;
}

export function toPublicState(state) {
  return {
    game: state.game,
    boardSize: state.boardSize,
    status: state.status,
    version: state.version,
    actionCount: state.actionCount,
    activeSeat: state.activeSeat,
    bonusActions: state.bonusActions,
    players: state.players.map(({ seat, name, color, x, y, goalRow }) => ({ seat, name, color, x, y, goalRow })),
    tiles: clone(state.tiles),
    handCounts: { 1: state.hands[1].length, 2: state.hands[2].length },
    clocks: { ...state.clocks },
    timeControlMs: state.timeControlMs,
    clockStartedAt: state.clockStartedAt,
    lastAction: state.lastAction,
    result: state.result,
    winnerSeat: state.winnerSeat,
  };
}

export function toPlayerView(state, seat) {
  playerFor(state, seat);
  return { ...toPublicState(state), seat, hand: clone(state.hands[seat]) };
}
