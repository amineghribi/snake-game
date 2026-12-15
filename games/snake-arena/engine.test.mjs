import test from "node:test";
import assert from "node:assert/strict";
import { advanceTick, createGame, setDirection, toPublicState } from "./engine.mjs";

const fixedRng = () => 0.99;
const at = (state, x, y) => state.players.some((p) => p.alive && p.snake.some((cell) => cell.x === x && cell.y === y));

function customState(overrides = {}) {
  const base = createGame({ playerNames: ["A", "B"], now: 0, rng: fixedRng });
  return {
    ...base,
    ...overrides,
    players: overrides.players || base.players.map((p) => ({ ...p, snake: p.snake.map((c) => ({ ...c })) })),
  };
}

test("creates isolated 2, 3, and 4 player arenas", () => {
  for (const count of [2, 3, 4]) {
    const state = createGame({ playerNames: Array.from({ length: count }, (_, i) => `P${i + 1}`), rng: fixedRng });
    assert.equal(state.players.length, count);
    assert.equal(state.phase, "playing");
    const cells = state.players.flatMap((p) => p.snake.map((c) => `${c.x},${c.y}`));
    assert.equal(new Set(cells).size, cells.length);
    assert.ok(state.food);
    assert.equal(at(state, state.food.x, state.food.y), false);
  }
});

test("rejects invalid player counts, names, and board sizes", () => {
  assert.throws(() => createGame({ playerNames: ["Only one"] }), /2, 3, or 4/);
  assert.throws(() => createGame({ playerNames: ["A", "B", "C", "D", "E"] }), /2, 3, or 4/);
  assert.throws(() => createGame({ playerNames: ["A", ""] }), /nickname/);
  assert.throws(() => createGame({ playerNames: ["A", "B"], gridSize: 8 }), /Grid size/);
});

test("queues a legal turn and rejects an immediate reverse", () => {
  const state = createGame({ playerNames: ["A", "B"], rng: fixedRng });
  const turned = setDirection(state, 1, "up", state.version);
  assert.equal(turned.players[0].pendingDirection, "up");
  assert.throws(() => setDirection(turned, 1, "down", turned.version), /cannot reverse/);
  assert.equal(state.players[0].pendingDirection, null);
});

test("checks reversals against the current heading even when a turn is queued", () => {
  const state = createGame({ playerNames: ["A", "B"], rng: fixedRng });
  const turned = setDirection(state, 1, "up", state.version);
  assert.throws(() => setDirection(turned, 1, "left", turned.version), /cannot reverse/);
  const cancelled = setDirection(turned, 1, "right", turned.version);
  assert.equal(cancelled.players[0].pendingDirection, null);
  assert.equal(cancelled.version, turned.version + 1);
});

test("rejects stale direction changes and stale tick advances", () => {
  const state = createGame({ playerNames: ["A", "B"], rng: fixedRng });
  assert.throws(() => setDirection(state, 1, "up", 99), /game changed/);
  assert.throws(() => advanceTick(state, { now: 200, expectedVersion: 99, rng: fixedRng }), /game changed/);
});

test("does not advance before the authoritative tick deadline", () => {
  const state = createGame({ playerNames: ["A", "B"], now: 100, rng: fixedRng });
  assert.throws(() => advanceTick(state, { now: 299, expectedVersion: 0, rng: fixedRng }), /not due/);
});

test("advances all living snakes simultaneously", () => {
  const state = createGame({ playerNames: ["A", "B"], now: 0, rng: fixedRng });
  const next = advanceTick(state, { now: 200, expectedVersion: 0, rng: fixedRng });
  assert.equal(next.tick, 1);
  assert.deepEqual(next.players[0].snake[0], { x: 4, y: 10 });
  assert.deepEqual(next.players[1].snake[0], { x: 15, y: 10 });
  assert.equal(next.version, 1);
});

test("grows and scores when food is eaten", () => {
  const state = customState({ food: { x: 4, y: 10 } });
  const next = advanceTick(state, { now: 200, expectedVersion: 0, rng: () => 0.5 });
  assert.equal(next.players[0].snake.length, 4);
  assert.equal(next.players[0].score, 1);
  assert.notDeepEqual(next.food, { x: 4, y: 10 });
  assert.equal(at(next, next.food.x, next.food.y), false);
});

test("eliminates a snake that hits a wall", () => {
  const state = customState({
    players: [
      { seat: 1, name: "A", snake: [{ x: 19, y: 10 }, { x: 18, y: 10 }], direction: "right", pendingDirection: null, alive: true, score: 0 },
      { seat: 2, name: "B", snake: [{ x: 10, y: 3 }, { x: 10, y: 4 }], direction: "up", pendingDirection: null, alive: true, score: 0 },
    ],
    food: { x: 0, y: 0 },
  });
  const next = advanceTick(state, { now: 200, expectedVersion: 0, rng: fixedRng });
  assert.equal(next.players[0].alive, false);
  assert.equal(next.players[1].alive, true);
  assert.deepEqual(next.winnerSeats, [2]);
  assert.equal(next.phase, "finished");
});

test("eliminates both snakes when they target the same cell", () => {
  const state = customState({
    players: [
      { seat: 1, name: "A", snake: [{ x: 4, y: 5 }, { x: 3, y: 5 }], direction: "right", pendingDirection: null, alive: true, score: 0 },
      { seat: 2, name: "B", snake: [{ x: 6, y: 5 }, { x: 7, y: 5 }], direction: "left", pendingDirection: null, alive: true, score: 0 },
    ],
    food: { x: 0, y: 0 },
  });
  const next = advanceTick(state, { now: 200, expectedVersion: 0, rng: fixedRng });
  assert.equal(next.players.every((p) => !p.alive), true);
  assert.equal(next.phase, "finished");
  assert.deepEqual(next.winnerSeats, []);
});

test("eliminates a snake that turns into its own body", () => {
  const state = customState({
    players: [
      { seat: 1, name: "A", snake: [{ x: 5, y: 5 }, { x: 5, y: 6 }, { x: 4, y: 6 }, { x: 4, y: 5 }, { x: 3, y: 5 }], direction: "left", pendingDirection: null, alive: true, score: 0 },
      { seat: 2, name: "B", snake: [{ x: 15, y: 15 }, { x: 15, y: 16 }], direction: "up", pendingDirection: null, alive: true, score: 0 },
    ],
    food: { x: 0, y: 0 },
  });
  const next = advanceTick(state, { now: 200, expectedVersion: 0, rng: fixedRng });
  assert.equal(next.players[0].alive, false);
  assert.deepEqual(next.winnerSeats, [2]);
});

test("eliminates a snake that enters an opponent body", () => {
  const state = customState({
    players: [
      { seat: 1, name: "A", snake: [{ x: 4, y: 5 }, { x: 3, y: 5 }], direction: "right", pendingDirection: null, alive: true, score: 0 },
      { seat: 2, name: "B", snake: [{ x: 10, y: 10 }, { x: 5, y: 5 }, { x: 6, y: 5 }], direction: "up", pendingDirection: null, alive: true, score: 0 },
    ],
    food: { x: 0, y: 0 },
  });
  const next = advanceTick(state, { now: 200, expectedVersion: 0, rng: fixedRng });
  assert.equal(next.players[0].alive, false);
  assert.equal(next.players[1].alive, true);
  assert.deepEqual(next.winnerSeats, [2]);
});

test("eliminates both snakes when their heads swap cells", () => {
  const state = customState({
    players: [
      { seat: 1, name: "A", snake: [{ x: 4, y: 5 }, { x: 3, y: 5 }], direction: "right", pendingDirection: null, alive: true, score: 0 },
      { seat: 2, name: "B", snake: [{ x: 5, y: 5 }, { x: 6, y: 5 }], direction: "left", pendingDirection: null, alive: true, score: 0 },
    ],
    food: { x: 0, y: 0 },
  });
  const next = advanceTick(state, { now: 200, expectedVersion: 0, rng: fixedRng });
  assert.equal(next.players.every((p) => !p.alive), true);
  assert.deepEqual(next.winnerSeats, []);
});

test("permits entering a tail cell on the same tick that tail vacates", () => {
  const state = customState({
    players: [
      { seat: 1, name: "A", snake: [{ x: 5, y: 5 }, { x: 5, y: 6 }, { x: 4, y: 6 }, { x: 4, y: 5 }], direction: "left", pendingDirection: null, alive: true, score: 0 },
      { seat: 2, name: "B", snake: [{ x: 15, y: 15 }, { x: 15, y: 16 }], direction: "up", pendingDirection: null, alive: true, score: 0 },
    ],
    food: { x: 0, y: 0 },
  });
  const next = advanceTick(state, { now: 200, expectedVersion: 0, rng: fixedRng });
  assert.equal(next.players[0].alive, true);
  assert.deepEqual(next.players[0].snake[0], { x: 4, y: 5 });
});

test("keeps prior snapshots immutable and public state omits pending input", () => {
  const state = createGame({ playerNames: ["A", "B"], rng: fixedRng });
  const changed = setDirection(state, 1, "up", state.version);
  const snapshot = toPublicState(changed);
  assert.equal(state.version, 0);
  assert.equal(state.players[0].direction, "right");
  assert.equal("pendingDirection" in snapshot.players[0], false);
});

test("rejects dead players and stops after match completion", () => {
  const state = customState({
    players: [
      { seat: 1, name: "A", snake: [{ x: 19, y: 10 }], direction: "right", pendingDirection: null, alive: true, score: 0 },
      { seat: 2, name: "B", snake: [{ x: 10, y: 3 }], direction: "up", pendingDirection: null, alive: true, score: 0 },
    ],
    food: { x: 0, y: 0 },
  });
  const next = advanceTick(state, { now: 200, expectedVersion: 0, rng: fixedRng });
  assert.equal(next.phase, "finished");
  assert.throws(() => setDirection(next, 1, "up", next.version), /finished/);
  assert.throws(() => advanceTick(next, { now: 400, expectedVersion: next.version, rng: fixedRng }), /finished/);
});

test("rejects a tick with an invalid random source when food must respawn", () => {
  const state = customState({ food: { x: 4, y: 10 } });
  assert.throws(() => advanceTick(state, { now: 200, expectedVersion: 0, rng: () => 2 }), /Random source/);
});
