import { readFileSync } from "node:fs";

const html = readFileSync(new URL("../index.html", import.meta.url), "utf8");
const divTokens = [...html.matchAll(/<div\b[^>]*>|<\/div>/gi)];
const stack = [];
let dominoOpen = -1;
let dominoClose = -1;
let rummyOpen = -1;
let formOpen = -1;

for (const token of divTokens) {
  const source = token[0];
  const offset = token.index ?? 0;
  if (/^<\/div/i.test(source)) {
    const closed = stack.pop();
    if (closed?.id === "dominoOptions") dominoClose = offset;
    continue;
  }
  const id = source.match(/\bid=["']([^"']+)["']/i)?.[1] ?? "";
  const className = source.match(/\bclass=["']([^"']+)["']/i)?.[1] ?? "";
  if (id === "dominoOptions") dominoOpen = offset;
  if (id === "rummyOptions") {
    rummyOpen = offset;
    if (stack.some((item) => item.id === "dominoOptions")) {
      throw new Error("Rummy options must not be nested inside Domino options.");
    }
  }
  if (className.split(/\s+/).includes("form")) {
    formOpen = offset;
    if (stack.some((item) => ["dominoOptions", "rummyOptions"].includes(item.id))) {
      throw new Error("The shared nickname/Create/Join form must be outside game-specific option containers.");
    }
  }
  stack.push({ id, offset });
}

if (dominoOpen < 0 || dominoClose < 0 || dominoClose < dominoOpen) {
  throw new Error("Domino options container is not properly closed.");
}
if (rummyOpen < dominoClose) {
  throw new Error("Rummy options must follow the closed Domino options container.");
}
if (formOpen < dominoClose || formOpen < rummyOpen) {
  throw new Error("The shared room form must follow both game option containers.");
}
for (const id of ["create", "join", "nickname", "roomcode"]) {
  if (!html.includes(`id="${id}"`)) throw new Error(`Missing shared lobby control: ${id}`);
}
for (const game of ["chkobba", "rummy", "kharbga", "chess", "domino", "snake"]) {
  if (!html.includes(`data-game="${game}"`)) throw new Error(`Missing game selector: ${game}`);
}
console.log("Lobby structure check passed: every game can access the shared room controls.");
