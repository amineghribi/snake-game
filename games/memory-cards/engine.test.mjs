import test from "node:test";
import assert from "node:assert/strict";
import {
  createDeck, createInitialState, pickCard, resolveMismatch,
  toPublicState, MemoryRuleError,
} from "./engine.mjs";

const errorCode = (fn, code) => assert.throws(fn,
  (error) => error instanceof MemoryRuleError && error.code === code);
const pick = (state, seat, index, now=1000) =>
  pickCard(state,{seat,index,expectedVersion:state.version,now});

test("creates a shuffled pair deck and initializes 2–4 players", () => {
  const deck=createDeck({pairs:4,random:()=>0.5});
  assert.equal(deck.length,8);
  for(const players of [2,3,4]){
    const state=createInitialState({playerCount:players,deck});
    assert.equal(state.scores.length,players);
    assert.equal(state.phase,"first_pick");
  }
});

test("rejects invalid player counts and malformed decks", () => {
  errorCode(()=>createInitialState({playerCount:1}),"INVALID_PLAYER_COUNT");
  errorCode(()=>createInitialState({playerCount:5}),"INVALID_PLAYER_COUNT");
  errorCode(()=>createInitialState({playerCount:2,deck:["A","A","B","C"]}),"INVALID_STATE");
});

test("public projection never leaks unrevealed card identities", () => {
  const state=createInitialState({playerCount:2,deck:["A","B","C","D","A","B","C","D"]});
  const publicState=toPublicState(state);
  assert.ok(publicState.cards.every(card=>card.value===null));
  const revealed=pick(state,{seat:0,index:0});
  const view=toPublicState(revealed);
  assert.equal(view.cards[0].value,"A");
  assert.equal(view.cards[1].value,null);
});

test("a matching pair scores and gives the same player another turn", () => {
  let state=createInitialState({playerCount:2,deck:["A","B","C","D","A","B","C","D"]});
  state=pick(state,0,0);
  state=pick(state,0,4);
  assert.deepEqual(state.scores,[1,0]);
  assert.equal(state.turn,0);
  assert.equal(state.phase,"first_pick");
  assert.deepEqual(state.matchedPairs,[[0,4,0]]);
});

test("a mismatch remains visible until the delay, then passes the turn", () => {
  let state=createInitialState({playerCount:3,deck:["A","B","C","D","A","B","C","D"]});
  state=pick(state,0,0,500);
  state=pick(state,0,1,700);
  assert.equal(state.phase,"mismatch");
  assert.deepEqual(toPublicState(state).cards.slice(0,2).map(card=>card.value),["A","B"]);
  errorCode(()=>resolveMismatch(state,{seat:0,expectedVersion:state.version,now:1800}),"MISMATCH_PENDING");
  state=resolveMismatch(state,{seat:0,expectedVersion:state.version,now:1900});
  assert.equal(state.turn,1);
  assert.equal(state.phase,"first_pick");
  assert.deepEqual(toPublicState(state).cards.slice(0,2).map(card=>card.value),[null,null]);
});

test("rejects wrong turns, stale versions, repeated cards, and matched cards", () => {
  let state=createInitialState({playerCount:2,deck:["A","B","C","D","A","B","C","D"]});
  errorCode(()=>pick(state,1,0),"NOT_YOUR_TURN");
  errorCode(()=>pickCard(state,{seat:0,index:0,expectedVersion:9}),"STALE_VERSION");
  state=pick(state,0,0);
  errorCode(()=>pick(state,0,0),"CARD_UNAVAILABLE");
  state=pick(state,0,4);
  errorCode(()=>pick(state,0,0),"CARD_UNAVAILABLE");
});

test("finishes and detects tied winners when all pairs are matched", () => {
  let state=createInitialState({playerCount:2,deck:["A","B","C","D","A","B","C","D"]});
  state=pick(state,0,0);state=pick(state,0,4);
  state=pick(state,0,1);state=pick(state,0,5);
  state=pick(state,0,2);state=pick(state,0,3);
  state=resolveMismatch(state,{seat:0,expectedVersion:state.version,now:5000});
  state=pick(state,1,2);state=pick(state,1,6);
  state=pick(state,1,3);state=pick(state,1,7);
  assert.equal(state.status,"finished");
  assert.deepEqual(state.scores,[2,2]);
  assert.deepEqual(state.winnerSeats,[0,1]);
});

test("does not mutate prior snapshots", () => {
  const state=createInitialState({playerCount:4,deck:["A","B","C","D","A","B","C","D"]});
  const next=pick(state,0,0);
  assert.deepEqual(state.revealed,[]);
  assert.deepEqual(next.revealed,[0]);
  assert.equal(state.version,0);
  assert.equal(next.version,1);
});
