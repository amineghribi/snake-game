import test from "node:test";
import assert from "node:assert/strict";
import { applyMove, createInitialState, GameRuleError } from "./engine.mjs";

function move(state, seat, orientation, row, col) {
  return applyMove(state, {
    seat,
    orientation,
    row,
    col,
    expectedVersion: state.version,
  });
}

function errorCode(fn, code) {
  assert.throws(fn, (error) => error instanceof GameRuleError && error.code === code);
}

test("creates games for 2, 3, and 4 players", () => {
  for (const playerCount of [2, 3, 4]) {
    const state = createInitialState({ playerCount });
    assert.equal(state.playerCount, playerCount);
    assert.equal(state.boardSize, 4);
    assert.equal(state.boxes.length, 16);
    assert.deepEqual(state.scores, Array(playerCount).fill(0));
  }
});

test("rejects unsupported player counts and board sizes", () => {
  errorCode(() => createInitialState({ playerCount: 1 }), "INVALID_PLAYER_COUNT");
  errorCode(() => createInitialState({ playerCount: 5 }), "INVALID_PLAYER_COUNT");
  errorCode(() => createInitialState({ playerCount: 2, boardSize: 9 }), "INVALID_BOARD_SIZE");
});

test("rejects a move from the wrong seat", () => {
  const state = createInitialState({ playerCount: 2, boardSize: 1 });
  errorCode(() => move(state, 1, "h", 0, 0), "NOT_YOUR_TURN");
});

test("rejects stale versions, invalid edges, and duplicate edges", () => {
  const state = createInitialState({ playerCount: 2, boardSize: 1 });
  errorCode(() => applyMove(state, {
    seat: 0, orientation: "h", row: 0, col: 0, expectedVersion: 7,
  }), "STALE_VERSION");
  errorCode(() => move(state, 0, "diagonal", 0, 0), "INVALID_EDGE");
  errorCode(() => move(state, 0, "h", 2, 0), "INVALID_EDGE");
  const after = move(state, 0, "h", 0, 0);
  errorCode(() => move(after, 1, "h", 0, 0), "EDGE_ALREADY_TAKEN");
});

test("awards a box and grants the same player another turn", () => {
  let state = createInitialState({ playerCount: 2, boardSize: 1 });
  state = move(state, 0, "h", 0, 0);
  state = move(state, 1, "v", 0, 0);
  state = move(state, 0, "h", 1, 0);
  state = move(state, 1, "v", 0, 1);

  assert.deepEqual(state.scores, [0, 1]);
  assert.deepEqual(state.boxes, [1]);
  assert.equal(state.turn, 1);
  assert.equal(state.status, "finished");
  assert.deepEqual(state.winnerSeats, [1]);
  assert.equal(state.lastMove.boxesCompleted, 1);
});

test("a move that does not complete a box passes the turn", () => {
  const state = createInitialState({ playerCount: 3, boardSize: 2 });
  const after = move(state, 0, "h", 0, 0);
  assert.equal(after.turn, 1);
  assert.equal(after.status, "playing");
  assert.deepEqual(after.scores, [0, 0, 0]);
});

test("supports 4-player scoring without mutating the prior snapshot", () => {
  const original = createInitialState({ playerCount: 4, boardSize: 1 });
  const after = move(original, 0, "h", 0, 0);
  assert.equal(original.version, 0);
  assert.deepEqual(original.scores, [0, 0, 0, 0]);
  assert.equal(after.version, 1);
  assert.equal(after.playerCount, 4);
});

test("detects a tie when the final scores are equal", () => {
  const state = createInitialState({ playerCount: 2, boardSize: 2 });
  state.edges = {
    "h:0:0": true, "h:1:0": true, "v:0:0": true, "v:0:1": true,
    "h:0:1": true, "h:1:1": true, "v:0:2": true,
    "h:2:0": true, "v:1:0": true, "v:1:1": true, "v:1:2": true,
  };
  state.boxes = [0, 0, 1, null];
  state.scores = [2, 1];
  state.turn = 1;

  const after = move(state, 1, "h", 2, 1);
  assert.deepEqual(after.scores, [2, 2]);
  assert.deepEqual(after.winnerSeats, [0, 1]);
  assert.equal(after.status, "finished");
});
