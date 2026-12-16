import test from "node:test";
import assert from "node:assert/strict";
import {
  BOARD_SIZE, CARD_CATALOG, CARD_COUNTS, createGame, hasPathToGoal, legalPawnMoves,
  legalTilePlacements, movePawn, placeTile, resign, toPlayerView, toPublicState,
} from "./engine.mjs";

const fixedRng = () => 0.42;
const catalog = CARD_CATALOG;
const game = () => createGame({ playerNames: ["White", "Black"], now: 0, timeControlMinutes: 3, rng: fixedRng });

test("creates a two-player 11x11 race with the correct goals and a ten-card deck", () => {
  const state = game();
  assert.equal(state.boardSize, BOARD_SIZE);
  assert.deepEqual(state.players.map(p => [p.color,p.x,p.y,p.goalRow]), [
    ["white",5,10,0], ["black",5,0,10],
  ]);
  for (const seat of [1, 2]) {
    assert.equal(state.decks[seat].length + state.hands[seat].length + state.discards[seat].length, 10);
    assert.equal(state.decks[seat].length, 7);
    assert.equal(state.hands[seat].length, 3);
    assert.equal(state.discards[seat].length, 0);
  }
  assert.notEqual(state.hands[1][0].id, state.hands[2][0].id, "card IDs are unique across players");
  assert.deepEqual(Object.fromEntries(Object.entries(CARD_COUNTS)), { I:2,T:2,L:2,J:2,P:1,K:1 });
});

test("rejects unsupported player counts, names, and clocks", () => {
  assert.throws(() => createGame({ playerNames:["Only one"] }), /two-player/);
  assert.throws(() => createGame({ playerNames:["A",""] }), /nickname/);
  assert.throws(() => createGame({ playerNames:["A","B"], timeControlMinutes:5 }), /1, 3, or 10/);
});

test("lists orthogonal steps and forbids diagonal movement", () => {
  const state = game();
  const moves = legalPawnMoves(state,1);
  assert.ok(moves.some(m => m.x===5 && m.y===9 && m.kind==="step"));
  assert.ok(!moves.some(m => m.x===6 && m.y===9));
});

test("jumps straight over an adjacent opponent when the landing square is open", () => {
  const state = game();
  state.players[0].x=5; state.players[0].y=5;
  state.players[1].x=5; state.players[1].y=4;
  const moves = legalPawnMoves(state,1);
  assert.ok(moves.some(m => m.x===5 && m.y===3 && m.kind==="jump"));
  assert.ok(!moves.some(m => m.x===5 && m.y===4));
});

test("uses side detours when the straight jump is blocked", () => {
  const state = game();
  state.players[0].x=5; state.players[0].y=5;
  state.players[1].x=5; state.players[1].y=4;
  state.tiles.push({id:"wall",type:"I",owner:2,cells:[{x:1,y:1}],blockedEdges:[{from:{x:5,y:4},to:{x:5,y:3}}]});
  const moves = legalPawnMoves(state,1);
  assert.ok(moves.some(m => m.x===4 && m.y===4 && m.kind==="detour"));
  assert.ok(moves.some(m => m.x===6 && m.y===4 && m.kind==="detour"));
});

test("a pawn move refreshes only the moving player hand and increments version", () => {
  const state = game();
  const blackHandBefore = structuredClone(state.hands[2]);
  const next = movePawn(state,1,{x:5,y:9},0,100,fixedRng);
  assert.deepEqual([next.players[0].x,next.players[0].y],[5,9]);
  assert.deepEqual(next.hands[2],blackHandBefore,"the inactive player's hand must remain unchanged");
  assert.equal(next.activeSeat,2);
  assert.equal(next.actionCount,1);
  assert.equal(next.version,1);
  assert.equal(next.hands[1].length,3);
  assert.equal(next.hands[2].length,3);
  assert.equal(next.decks[1].length,4,"only White's deck supplies the refreshed hand");
  assert.equal(next.decks[2].length,7,"Black's independent deck is untouched");
  assert.equal(next.discards[1].length,3,"the moving player discards the previous hand before drawing");
  assert.equal(next.discards[2].length,0);
  assert.equal(state.players[0].y,10);
});

test("reshuffles only the active player's discard once when their deck is empty", () => {
  const state = game();
  const blackHand = structuredClone(state.hands[2]);
  state.discards[1].push(...state.decks[1]);
  state.decks[1] = [];
  const next = movePawn(state,1,{x:5,y:9},0,100,fixedRng);
  assert.equal(next.hands[1].length,3);
  assert.equal(next.decks[1].length,7,"the ten-card pile is shuffled once, then three cards are drawn");
  assert.equal(next.discards[1].length,0);
  assert.equal(next.decks[2].length,7);
  assert.deepEqual(next.hands[2],blackHand);
});

test("rejects wrong-turn, stale-version, and illegal moves without mutating input", () => {
  const state = game();
  assert.throws(() => movePawn(state,2,{x:5,y:1},0,100), /not your turn/);
  assert.throws(() => movePawn(state,1,{x:6,y:9},0,100), /not legal/);
  assert.throws(() => movePawn(state,1,{x:5,y:9},4,100), /game changed/);
  assert.equal(state.version,0);
});

test("catalog-driven placements reject overlaps and preserve a route for both pawns", () => {
  const state = game();
  const options = legalTilePlacements(state,1,catalog);
  assert.ok(options.length>0);
  const chosen = options.find(p => p.x===0 && p.y===0 && p.rotation===0 && p.type==="I");
  if (chosen) {
    const next = placeTile(state,1,chosen,0,catalog,100,fixedRng);
    assert.equal(next.tiles.length,1);
    assert.equal(next.activeSeat,2);
    assert.ok(hasPathToGoal(next,1));
    assert.ok(hasPathToGoal(next,2));
  }
});

test("tile placement consumes selected card and refreshes hand after a normal build", () => {
  const state = game();
  const options = legalTilePlacements(state,1,catalog);
  const chosen = options.find(p => p.cardId===state.hands[1][0].id);
  assert.ok(chosen);
  const next = placeTile(state,1,chosen,0,catalog,100,fixedRng);
  assert.equal(next.tiles.length,1);
  assert.equal(next.hands[1].length,3);
  assert.equal(next.activeSeat,2);
  assert.equal(next.actionCount,1);
});

test("rejects malformed tile catalogs and invalid placements", () => {
  const state = game();
  assert.throws(() => legalTilePlacements(state,1,{}), /tile catalog/);
  const card=state.hands[1][0];
  assert.throws(() => placeTile(state,1,{cardId:card.id,x:10,y:10,rotation:0},0,catalog,100), /overlaps or leaves/);
});

test("hides both private hands in public state and reveals only the requesting seat's hand", () => {
  const state = game();
  const pub = toPublicState(state);
  const white = toPlayerView(state,1);
  const black = toPlayerView(state,2);
  assert.equal("hands" in pub,false);
  assert.equal("deck" in pub,false);
  assert.equal("hand" in white,true);
  assert.equal("hand" in black,true);
  assert.notDeepEqual(white.hand,black.hand);
});


test("pathfinding treats placed tile squares as blocked movement lanes", () => {
  const state = game();
  state.tiles = Array.from({length:BOARD_SIZE},(_,x)=>({
    id:`barrier-${x}`,type:"I",owner:2,cells:[{x,y:5}],
    blockedEdges:[],
  }));
  assert.equal(hasPathToGoal(state,1),false);
  assert.equal(hasPathToGoal(state,2),false);
});

test("a completed build-slot line clears tiles and preserves the remaining hand for a bonus action", () => {
  const state = game();
  state.tiles = Array.from({length:9},(_,i)=>({
    id:`row-${i+2}`,type:"I",owner:2,cells:[{x:i+2,y:5}],
  }));
  const selected = state.hands[1][0];
  const lineCatalog = structuredClone(catalog);
  lineCatalog[selected.type][0] = [[0,0],[1,0]];
  const before = state.hands[1].filter(card=>card.id!==selected.id);
  const next = placeTile(state,1,{cardId:selected.id,x:0,y:5,rotation:0},0,lineCatalog,100,fixedRng);
  assert.equal(next.tiles.length,0);
  assert.deepEqual(next.hands[1],before);
  assert.equal(next.activeSeat,1);
  assert.equal(next.actionCount,1);
  assert.equal(next.bonusActions,0);
  assert.ok(!next.hands[1].some(card=>card.id===selected.id),"the placed card is consumed");
  assert.ok(!next.discards[1].some(card=>card.id===selected.id),"a cleared tile card is not recycled into the discard pile");
});

test("either player can resign, including while it is the opponent's turn", () => {
  const next = resign(game(),2,0,100);
  assert.equal(next.status,"finished");
  assert.equal(next.result,"resignation");
  assert.equal(next.winnerSeat,1);
});

test("the active player's clock can expire and award the match to the opponent", () => {
  const state = game();
  const next = movePawn(state,1,{x:5,y:9},0,180000,fixedRng);
  assert.equal(next.status,"finished");
  assert.equal(next.result,"timeout");
  assert.equal(next.winnerSeat,2);
  assert.equal(next.actionCount,0);
  assert.equal(next.version,1,"a terminal timeout must advance the version");
});

test("a 100th action is a draw even if it reaches the goal on that action", () => {
  const state = game();
  state.actionCount=99;
  state.players[0].y=1;
  state.players[1].x=0;
  state.players[1].y=0;
  state.activeSeat=1;
  const next=movePawn(state,1,{x:5,y:0},0,100,fixedRng);
  assert.equal(next.status,"finished");
  assert.equal(next.result,"draw");
  assert.equal(next.winnerSeat,null);
});

test("provisional production catalog defines every card and required rotation count", () => {
  for (const type of Object.keys(CARD_COUNTS)) {
    assert.equal(CARD_CATALOG[type].length, ({I:2,T:4,L:4,J:4,P:1,K:2})[type]);
    assert.ok(CARD_CATALOG[type].every(rotation => rotation.length >= 4));
  }
});
test("a pawn cannot step onto a placed tile square", () => {
  const state = game();
  state.tiles.push({id:"block",type:"I",owner:2,cells:[{x:5,y:9}]});
  assert.ok(!legalPawnMoves(state,1).some(move => move.x===5 && move.y===9));
});
