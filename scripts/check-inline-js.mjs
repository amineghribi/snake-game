import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawnSync } from "node:child_process";

const htmlPath = "index.html";
if (!fs.existsSync(htmlPath)) {
  console.error("Missing index.html");
  process.exit(1);
}

const html = fs.readFileSync(htmlPath, "utf8");
const requiredModes = ["chkobba", "rummy", "kharbga", "chess", "domino"];
const missingModes = requiredModes.filter((mode) => !html.includes('data-game="' + mode + '"'));
if (missingModes.length) {
  console.error("Missing game selectors:", missingModes.join(", "));
  process.exit(1);
}

const requiredDominoIds = ["dominoGame", "dominoPlayers", "dominoScores", "dominoChain", "dominoHand", "dominoLog"];
const missingDominoIds = requiredDominoIds.filter((id) => !html.includes('id="' + id + '"'));
if (missingDominoIds.length) {
  console.error("Missing Domino UI elements:", missingDominoIds.join(", "));
  process.exit(1);
}

if (/service_role|sb_secret_/i.test(html)) {
  console.error("Possible privileged Supabase key found in browser HTML.");
  process.exit(1);
}

const ids = [...html.matchAll(/\bid=["']([^"']+)["']/g)].map((match) => match[1]);
const seenIds = new Set();
const duplicateIds = new Set();
for (const id of ids) {
  if (seenIds.has(id)) duplicateIds.add(id);
  seenIds.add(id);
}
if (duplicateIds.size) {
  console.error("Duplicate HTML IDs:", [...duplicateIds].join(", "));
  process.exit(1);
}

const localScripts = [...html.matchAll(/<script\b[^>]*\bsrc=["']([^"']+)["'][^>]*>/gi)]
  .map((match) => match[1])
  .filter((src) => !/^(?:[a-z]+:)?\/\//i.test(src) && !src.startsWith("data:"));
const missingScripts = localScripts.filter((src) => {
  const cleanSrc = src.split(/[?#]/, 1)[0];
  const resolved = path.resolve(process.cwd(), cleanSrc);
  return !resolved.startsWith(process.cwd() + path.sep) || !fs.existsSync(resolved);
});
if (missingScripts.length) {
  console.error("Missing or unsafe local script references:", missingScripts.join(", "));
  process.exit(1);
}

const rootJs = fs.readdirSync(".").filter((file) => file.endsWith(".js"));
const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), "game-platform-check-"));
const inlineScripts = [...html.matchAll(/<script\b(?![^>]*\bsrc=)[^>]*>([\s\S]*?)<\/script>/gi)];
const localScriptFiles = localScripts.map((src) => src.split(/[?#]/, 1)[0].replace(/^\.\//, ""));
const filesToCheck = [...new Set([...rootJs, ...localScriptFiles])];

for (let i = 0; i < inlineScripts.length; i += 1) {
  const file = path.join(tempDir, "inline-" + (i + 1) + ".js");
  fs.writeFileSync(file, inlineScripts[i][1]);
  filesToCheck.push(file);
}

let failed = false;
for (const file of filesToCheck) {
  const result = spawnSync(process.execPath, ["--check", file], { encoding: "utf8" });
  if (result.status !== 0) {
    failed = true;
    console.error("\nSyntax check failed: " + file + "\n" + (result.stderr || result.stdout));
  } else {
    console.log("OK: " + file);
  }
}

fs.rmSync(tempDir, { recursive: true, force: true });
if (failed) process.exit(1);
console.log("Validated " + filesToCheck.length + " JavaScript file(s), " + seenIds.size +
  " unique HTML IDs, local script references, and required game selectors.");
