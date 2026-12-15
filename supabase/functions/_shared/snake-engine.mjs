export const GRID_SIZE = 20;
export const TICK_MS = 200;
export const DIRECTIONS = Object.freeze({
  up: Object.freeze({ x: 0, y: -1 }),
  right: Object.freeze({ x: 1, y: 0 }),
  down: Object.freeze({ x: 0, y: 1 }),
  left: Object.freeze({ x: -1, y: 0 }),
});

const OPPOSITE = Object.freeze({ up: "down", down: "up", left: "right", right: "left" });

function cloneState(state) {
  return {
    ...state,
    food: state.food ? { ...state.food } : null,
    winnerSeats: [...(state.winnerSeats || [])],
    players: state.players.map((player) => ({
      ...player,
      snake: player.snake.map((point) => ({ ...point })),
    })),
  };
}

function cellKey(point) {
  return `${point.x},${point.y}`;
}

function sameCell(a, b) {
  return a.x === b.x && a.y === b.y;
}

function isInside(point, gridSize) {
  return point.x >= 0 && point.y >= 0 && point.x < gridSize && point.y < gridSize;
}

function spawnFood(gridSize, players, rng) {
  const occupied = new Set();
  for (const player of players) {
    if (player.alive) for (const point of player.snake) occupied.add(cellKey(point));
  }
  const freeCount = gridSize * gridSize - occupied.size;
  if (freeCount <= 0) return null;
  const sample = Number(rng());
  if (!Number.isFinite(sample) || sample < 0 || sample >= 1) {
    throw new Error("Random source must return a number in [0, 1).");
  }
  const start = Math.floor(sample * gridSize * gridSize);
  for (let offset = 0; offset < gridSize * gridSize; offset += 1) {
    const index = (start + offset) % (gridSize * gridSize);
    const point = { x: index % gridSize, y: Math.floor(index / gridSize) };
    if (!occupied.has(cellKey(point))) return point;
  }
  return null;
}

function initialSnake(seat, gridSize) {
  const middle = Math.floor(gridSize / 2);
  const edge = gridSize - 4;
  const spawns = [
    { head: { x: 3, y: middle }, direction: "right", body: [{ x: 2, y: middle }, { x: 1, y: middle }] },
    { head: { x: gridSize - 4, y: middle }, direction: "left", body: [{ x: gridSize - 3, y: middle }, { x: gridSize - 2, y: middle }] },
    { head: { x: middle, y: gridSize - 4 }, direction: "up", body: [{ x: middle, y: gridSize - 3 }, { x: middle, y: gridSize - 2 }] },
    { head: { x: middle, y: 3 }, direction: "down", body: [{ x: middle, y: 2 }, { x: middle, y: 1 }] },
  ];
  const spawn = spawns[seat - 1];
  if (!spawn || spawn.head.x >= gridSize || spawn.head.y >= gridSize || spawn.head.x < 0 || spawn.head.y < 0) {
    throw new Error("Grid is too small for the selected player count.");
  }
  return { head: spawn.head, direction: spawn.direction, body: spawn.body };
}

export function createGame({ playerNames, gridSize = GRID_SIZE, now = 0, rng = Math.random } = {}) {
  if (!Array.isArray(playerNames) || playerNames.length < 2 || playerNames.length > 4) {
    throw new Error("Snake Arena requires 2, 3, or 4 players.");
  }
  if (!Number.isInteger(gridSize) || gridSize < 12 || gridSize > 40) {
    throw new Error("Grid size must be an integer between 12 and 40.");
  }
  if (!Number.isFinite(now) || now < 0) throw new Error("Start time must be a non-negative number.");
  const players = playerNames.map((rawName, index) => {
    const name = String(rawName ?? "").trim();
    if (!name || name.length > 18) throw new Error("Each player needs a nickname of 1–18 characters.");
    const spawn = initialSnake(index + 1, gridSize);
    return {
      seat: index + 1,
      name,
      snake: [spawn.head, ...spawn.body],
      direction: spawn.direction,
      pendingDirection: null,
      alive: true,
      score: 0,
    };
  });
  const occupied = new Set(players.flatMap((player) => player.snake.map(cellKey)));
  if (occupied.size !== players.reduce((sum, player) => sum + player.snake.length, 0)) {
    throw new Error("Initial snake positions overlap.");
  }
  return {
    game: "snake-arena",
    gridSize,
    tickMs: TICK_MS,
    tick: 0,
    version: 0,
    phase: "playing",
    players,
    food: spawnFood(gridSize, players, rng),
    winnerSeats: [],
    nextTickAt: now + TICK_MS,
    lastAction: "The arena is live.",
  };
}

export function setDirection(state, seat, direction, expectedVersion) {
  if (state.phase !== "playing") throw new Error("The match is finished.");
  if (expectedVersion !== state.version) throw new Error("The game changed. Refresh before steering.");
  if (!Object.hasOwn(DIRECTIONS, direction)) throw new Error("Choose up, right, down, or left.");
  const next = cloneState(state);
  const player = next.players.find((item) => item.seat === seat);
  if (!player || !player.alive) throw new Error("This player is no longer in the arena.");
  if (direction === OPPOSITE[player.direction]) throw new Error("A snake cannot reverse into itself.");
  if (direction === player.direction) {
    if (!player.pendingDirection) return next;
    player.pendingDirection = null;
  } else {
    if (direction === player.pendingDirection) return next;
    player.pendingDirection = direction;
  }
  next.version += 1;
  next.lastAction = `${player.name} changed direction.`;
  return next;
}

export function advanceTick(state, { now, expectedVersion, rng = Math.random } = {}) {
  if (state.phase !== "playing") throw new Error("The match is finished.");
  if (expectedVersion !== state.version) throw new Error("The game changed. Refresh before advancing.");
  if (!Number.isFinite(now) || now < state.nextTickAt) throw new Error("The next arena tick is not due yet.");

  const next = cloneState(state);
  const movers = next.players.filter((player) => player.alive);
  const planned = new Map();
  for (const player of movers) {
    const direction = player.pendingDirection || player.direction;
    const delta = DIRECTIONS[direction];
    const head = player.snake[0];
    const destination = { x: head.x + delta.x, y: head.y + delta.y };
    planned.set(player.seat, { direction, destination, grows: Boolean(next.food && sameCell(destination, next.food)) });
  }

  const destinations = new Map();
  for (const [seat, move] of planned) {
    const key = cellKey(move.destination);
    destinations.set(key, [...(destinations.get(key) || []), seat]);
  }
  const collisions = new Set();
  for (const seats of destinations.values()) if (seats.length > 1) seats.forEach((seat) => collisions.add(seat));

  const occupied = new Set();
  for (const player of movers) {
    const move = planned.get(player.seat);
    const body = move.grows ? player.snake : player.snake.slice(0, -1);
    for (const point of body) occupied.add(cellKey(point));
  }
  for (const player of movers) {
    const move = planned.get(player.seat);
    if (!isInside(move.destination, next.gridSize) || occupied.has(cellKey(move.destination))) {
      collisions.add(player.seat);
    }
  }

  let foodEaten = false;
  for (const player of movers) {
    const move = planned.get(player.seat);
    player.direction = move.direction;
    player.pendingDirection = null;
    if (collisions.has(player.seat)) {
      player.alive = false;
      continue;
    }
    player.snake = move.grows
      ? [move.destination, ...player.snake]
      : [move.destination, ...player.snake.slice(0, -1)];
    if (move.grows) {
      player.score += 1;
      foodEaten = true;
    }
  }

  if (foodEaten) next.food = spawnFood(next.gridSize, next.players, rng);
  next.tick += 1;
  next.version += 1;
  next.nextTickAt = now + next.tickMs;
  const alive = next.players.filter((player) => player.alive);
  if (alive.length <= 1) {
    next.phase = "finished";
    next.winnerSeats = alive.length === 1 ? [alive[0].seat] : [];
    next.lastAction = alive.length === 1
      ? `${alive[0].name} wins the arena.`
      : "All snakes crashed. The match is a draw.";
  } else {
    next.lastAction = collisions.size
      ? `${collisions.size} snake(s) crashed.`
      : foodEaten ? "Food collected. Keep moving!" : "Arena tick advanced.";
  }
  return next;
}

export function toPublicState(state) {
  return {
    game: state.game,
    gridSize: state.gridSize,
    tick: state.tick,
    version: state.version,
    phase: state.phase,
    food: state.food ? { ...state.food } : null,
    winnerSeats: [...state.winnerSeats],
    nextTickAt: state.nextTickAt,
    lastAction: state.lastAction,
    players: state.players.map(({ seat, name, snake, direction, alive, score }) => ({
      seat, name, snake: snake.map((point) => ({ ...point })), direction, alive, score,
    })),
  };
}
