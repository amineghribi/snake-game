export class GameRuleError extends Error {
  constructor(code, message) {
    super(message);
    this.name = "GameRuleError";
    this.code = code;
  }
}

const fail = (code, message) => {
  throw new GameRuleError(code, message);
};

function assertInteger(value, code, message, min, max) {
  if (!Number.isInteger(value) || value < min || value > max) {
    fail(code, message);
  }
}

function boxEdges(row, col) {
  return [
    "h:" + row + ":" + col,
    "h:" + (row + 1) + ":" + col,
    "v:" + row + ":" + col,
    "v:" + row + ":" + (col + 1),
  ];
}

function isBoxComplete(edges, row, col) {
  return boxEdges(row, col).every((key) => edges[key] === true);
}

function adjacentBoxes(boardSize, orientation, row, col) {
  if (orientation === "h") {
    return [
      ...(row > 0 ? [[row - 1, col]] : []),
      ...(row < boardSize ? [[row, col]] : []),
    ];
  }
  return [
    ...(col > 0 ? [[row, col - 1]] : []),
    ...(col < boardSize ? [[row, col]] : []),
  ];
}

function validateState(state) {
  if (!state || typeof state !== "object") {
    fail("INVALID_STATE", "A game state is required.");
  }
  assertInteger(state.boardSize, "INVALID_STATE", "Invalid board size.", 1, 8);
  assertInteger(state.playerCount, "INVALID_STATE", "Invalid player count.", 2, 4);
  assertInteger(state.version, "INVALID_STATE", "Invalid state version.", 0, Number.MAX_SAFE_INTEGER);
  assertInteger(state.turn, "INVALID_STATE", "Invalid current turn.", 0, state.playerCount - 1);

  if (!["playing", "finished"].includes(state.status) ||
      !state.edges || typeof state.edges !== "object" || Array.isArray(state.edges) ||
      !Array.isArray(state.boxes) || state.boxes.length !== state.boardSize ** 2 ||
      !Array.isArray(state.scores) || state.scores.length !== state.playerCount) {
    fail("INVALID_STATE", "The stored game state is inconsistent.");
  }

  const derivedScores = Array(state.playerCount).fill(0);
  for (let index = 0; index < state.boxes.length; index += 1) {
    const owner = state.boxes[index];
    const row = Math.floor(index / state.boardSize);
    const col = index % state.boardSize;
    const complete = isBoxComplete(state.edges, row, col);
    if (owner !== null) {
      assertInteger(owner, "INVALID_STATE", "A box has an invalid owner.", 0, state.playerCount - 1);
      if (!complete) fail("INVALID_STATE", "A claimed box is missing one or more edges.");
      derivedScores[owner] += 1;
    } else if (complete) {
      fail("INVALID_STATE", "A completed box has not been assigned to a player.");
    }
  }
  if (derivedScores.some((score, index) => score !== state.scores[index])) {
    fail("INVALID_STATE", "Stored scores do not match the claimed boxes.");
  }
}

export function createInitialState({ playerCount, boardSize = 4 } = {}) {
  assertInteger(playerCount, "INVALID_PLAYER_COUNT", "Choose 2, 3, or 4 players.", 2, 4);
  assertInteger(boardSize, "INVALID_BOARD_SIZE", "Board size must be between 1 and 8 boxes.", 1, 8);

  return {
    game: "dots-and-boxes",
    boardSize,
    playerCount,
    version: 0,
    turn: 0,
    status: "playing",
    edges: {},
    boxes: Array(boardSize ** 2).fill(null),
    scores: Array(playerCount).fill(0),
    winnerSeats: [],
    lastMove: null,
  };
}

export function applyMove(state, action = {}) {
  validateState(state);

  if (state.status !== "playing") {
    fail("GAME_FINISHED", "This game has already finished.");
  }
  if (action.expectedVersion !== state.version) {
    fail("STALE_VERSION", "The game changed. Refresh before moving.");
  }
  assertInteger(action.seat, "INVALID_SEAT", "Invalid player seat.", 0, state.playerCount - 1);
  if (action.seat !== state.turn) {
    fail("NOT_YOUR_TURN", "It is not your turn.");
  }

  const { orientation, row, col } = action;
  if (orientation !== "h" && orientation !== "v") {
    fail("INVALID_EDGE", "Choose a horizontal or vertical edge.");
  }
  assertInteger(row, "INVALID_EDGE", "Edge row is outside the board.", 0,
    orientation === "h" ? state.boardSize : state.boardSize - 1);
  assertInteger(col, "INVALID_EDGE", "Edge column is outside the board.", 0,
    orientation === "h" ? state.boardSize - 1 : state.boardSize);

  const edgeKey = orientation + ":" + row + ":" + col;
  if (state.edges[edgeKey] === true) {
    fail("EDGE_ALREADY_TAKEN", "That edge has already been drawn.");
  }

  const edges = { ...state.edges, [edgeKey]: true };
  const boxes = [...state.boxes];
  const completed = [];

  for (const [boxRow, boxCol] of adjacentBoxes(state.boardSize, orientation, row, col)) {
    const boxIndex = boxRow * state.boardSize + boxCol;
    if (boxes[boxIndex] === null && isBoxComplete(edges, boxRow, boxCol)) {
      boxes[boxIndex] = action.seat;
      completed.push(boxIndex);
    }
  }

  const scores = Array(state.playerCount).fill(0);
  for (const owner of boxes) {
    if (owner !== null) scores[owner] += 1;
  }

  const allBoxesClaimed = boxes.every((owner) => owner !== null);
  const maxScore = Math.max(...scores);
  const winnerSeats = allBoxesClaimed
    ? scores.map((score, seat) => score === maxScore ? seat : null).filter((seat) => seat !== null)
    : [];

  return {
    ...state,
    edges,
    boxes,
    scores,
    version: state.version + 1,
    turn: completed.length > 0 ? action.seat : (action.seat + 1) % state.playerCount,
    status: allBoxesClaimed ? "finished" : "playing",
    winnerSeats,
    lastMove: {
      seat: action.seat,
      orientation,
      row,
      col,
      boxesCompleted: completed.length,
      version: state.version + 1,
    },
  };
}
