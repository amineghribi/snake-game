export class MemoryRuleError extends Error {
  constructor(code, message) {
    super(message);
    this.name = "MemoryRuleError";
    this.code = code;
  }
}

const fail = (code, message) => { throw new MemoryRuleError(code, message); };

function assertInt(value, min, max, code, message) {
  if (!Number.isInteger(value) || value < min || value > max) fail(code, message);
}

function validateState(state) {
  if (!state || state.game !== "memory-cards") fail("INVALID_STATE", "Invalid Memory Cards state.");
  assertInt(state.playerCount, 2, 4, "INVALID_STATE", "Invalid player count.");
  assertInt(state.version, 0, Number.MAX_SAFE_INTEGER, "INVALID_STATE", "Invalid version.");
  assertInt(state.turn, 0, state.playerCount - 1, "INVALID_STATE", "Invalid turn.");
  if (!Array.isArray(state.deck) || state.deck.length < 8 || state.deck.length % 2 !== 0 ||
      !Array.isArray(state.revealed) || state.revealed.length > 2 ||
      !Array.isArray(state.matchedPairs) || !Array.isArray(state.scores) ||
      state.scores.length !== state.playerCount ||
      !["first_pick", "second_pick", "mismatch", "finished"].includes(state.phase) ||
      !["playing", "finished"].includes(state.status)) {
    fail("INVALID_STATE", "The stored Memory Cards state is inconsistent.");
  }

  const counts = new Map();
  state.deck.forEach((value) => {
    if (typeof value !== "string" || value.length < 1 || value.length > 32) {
      fail("INVALID_STATE", "Invalid card identity.");
    }
    counts.set(value, (counts.get(value) || 0) + 1);
  });
  if ([...counts.values()].some((count) => count !== 2)) {
    fail("INVALID_STATE", "Every card identity must occur exactly twice.");
  }

  const matchedIndices = new Set();
  const derivedScores = Array(state.playerCount).fill(0);
  for (const pair of state.matchedPairs) {
    if (!Array.isArray(pair) || pair.length !== 3) fail("INVALID_STATE", "Invalid matched pair.");
    const [first, second, owner] = pair;
    assertInt(first, 0, state.deck.length - 1, "INVALID_STATE", "Invalid matched card index.");
    assertInt(second, 0, state.deck.length - 1, "INVALID_STATE", "Invalid matched card index.");
    assertInt(owner, 0, state.playerCount - 1, "INVALID_STATE", "Invalid matched-pair owner.");
    if (first === second || state.deck[first] !== state.deck[second] ||
        matchedIndices.has(first) || matchedIndices.has(second)) {
      fail("INVALID_STATE", "Matched pairs do not match the deck.");
    }
    matchedIndices.add(first);
    matchedIndices.add(second);
    derivedScores[owner] += 1;
  }
  if (derivedScores.some((score, index) => score !== state.scores[index])) {
    fail("INVALID_STATE", "Scores do not match the matched pairs.");
  }

  const uniqueRevealed = new Set(state.revealed);
  if (uniqueRevealed.size !== state.revealed.length ||
      state.revealed.some((index) => !Number.isInteger(index) || index < 0 ||
        index >= state.deck.length || matchedIndices.has(index))) {
    fail("INVALID_STATE", "Invalid revealed cards.");
  }
  if (state.phase === "first_pick" && state.revealed.length !== 0) {
    fail("INVALID_STATE", "No cards should remain revealed before the first pick.");
  }
  if (state.phase === "second_pick" && state.revealed.length !== 1) {
    fail("INVALID_STATE", "Exactly one card must be revealed before the second pick.");
  }
  if (state.phase === "mismatch" && state.revealed.length !== 2) {
    fail("INVALID_STATE", "A mismatch must reveal exactly two cards.");
  }
}

export function createDeck({ pairs = 8, random = Math.random } = {}) {
  assertInt(pairs, 4, 32, "INVALID_PAIR_COUNT", "Choose between 4 and 32 pairs.");
  if (typeof random !== "function") fail("INVALID_RANDOM", "A random-number function is required.");
  const deck = Array.from({ length: pairs }, (_, index) => String(index + 1))
    .flatMap((value) => [value, value]);
  for (let i = deck.length - 1; i > 0; i -= 1) {
    const sample = random();
    if (!Number.isFinite(sample) || sample < 0 || sample >= 1) {
      fail("INVALID_RANDOM", "Random values must be between 0 and 1.");
    }
    const j = Math.floor(sample * (i + 1));
    [deck[i], deck[j]] = [deck[j], deck[i]];
  }
  return deck;
}

export function createInitialState({ playerCount, deck = createDeck() } = {}) {
  assertInt(playerCount, 2, 4, "INVALID_PLAYER_COUNT", "Choose 2, 3, or 4 players.");
  const state = {
    game: "memory-cards",
    playerCount,
    version: 0,
    turn: 0,
    status: "playing",
    phase: "first_pick",
    deck: [...deck],
    revealed: [],
    matchedPairs: [],
    scores: Array(playerCount).fill(0),
    mismatchUntil: null,
    nextTurn: null,
    winnerSeats: [],
    lastAction: null,
  };
  validateState(state);
  return state;
}

export function toPublicState(state) {
  validateState(state);
  const matched = new Set(state.matchedPairs.flatMap(([a, b]) => [a, b]));
  const visible = new Set([...matched, ...state.revealed]);
  return {
    game: state.game,
    playerCount: state.playerCount,
    version: state.version,
    turn: state.turn,
    status: state.status,
    phase: state.phase,
    cards: state.deck.map((value, index) => ({
      index,
      value: visible.has(index) ? value : null,
      revealed: visible.has(index),
      matched: matched.has(index),
    })),
    scores: [...state.scores],
    winnerSeats: [...state.winnerSeats],
    lastAction: state.lastAction,
    mismatchUntil: state.phase === "mismatch" ? state.mismatchUntil : null,
  };
}

export function pickCard(state, { seat, index, expectedVersion, now = Date.now() } = {}) {
  validateState(state);
  if (state.status !== "playing") fail("GAME_FINISHED", "This game has finished.");
  if (expectedVersion !== state.version) fail("STALE_VERSION", "The game changed. Refresh before playing.");
  assertInt(seat, 0, state.playerCount - 1, "INVALID_SEAT", "Invalid player seat.");
  if (seat !== state.turn) fail("NOT_YOUR_TURN", "It is not your turn.");
  if (state.phase === "mismatch") fail("MISMATCH_PENDING", "Wait for the two cards to turn face down.");
  if (!Number.isFinite(now)) fail("INVALID_TIME", "A valid server timestamp is required.");
  assertInt(index, 0, state.deck.length - 1, "INVALID_CARD", "Invalid card position.");

  const matched = new Set(state.matchedPairs.flatMap(([a, b]) => [a, b]));
  if (matched.has(index) || state.revealed.includes(index)) {
    fail("CARD_UNAVAILABLE", "That card is already revealed or matched.");
  }

  const next = { ...state, version: state.version + 1, lastAction: { type: "pick", seat, index } };
  if (state.phase === "first_pick") {
    next.revealed = [index];
    next.phase = "second_pick";
    validateState(next);
    return next;
  }

  const first = state.revealed[0];
  next.revealed = [first, index];
  if (state.deck[first] === state.deck[index]) {
    next.matchedPairs = [...state.matchedPairs, [first, index, seat]];
    next.scores = [...state.scores];
    next.scores[seat] += 1;
    next.revealed = [];
    next.phase = "first_pick";
    const allMatched = next.matchedPairs.length * 2 === next.deck.length;
    if (allMatched) {
      const best = Math.max(...next.scores);
      next.winnerSeats = next.scores.map((score, player) => score === best ? player : null)
        .filter((player) => player !== null);
      next.status = "finished";
      next.phase = "finished";
    }
    validateState(next);
    return next;
  }

  next.phase = "mismatch";
  next.mismatchUntil = now + 1200;
  next.nextTurn = (seat + 1) % state.playerCount;
  validateState(next);
  return next;
}

export function resolveMismatch(state, { seat, expectedVersion, now = Date.now() } = {}) {
  validateState(state);
  if (state.status !== "playing" || state.phase !== "mismatch") {
    fail("NO_MISMATCH", "There is no pending mismatch to resolve.");
  }
  if (expectedVersion !== state.version) fail("STALE_VERSION", "The game changed. Refresh before playing.");
  if (seat !== state.turn) fail("NOT_YOUR_TURN", "Only the player who revealed the cards can resolve this turn.");
  if (!Number.isFinite(now) || now < state.mismatchUntil) {
    fail("MISMATCH_PENDING", "Wait until both cards have been shown.");
  }
  const next = {
    ...state,
    version: state.version + 1,
    revealed: [],
    phase: "first_pick",
    turn: state.nextTurn,
    mismatchUntil: null,
    nextTurn: null,
    lastAction: { type: "mismatch_resolved", seat },
  };
  validateState(next);
  return next;
}
