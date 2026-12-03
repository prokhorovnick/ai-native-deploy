// Побайтная эквивалентность с эталоном redact-check.mjs (skills@7e98f5d3, sha256 ab640d62…) на синтетике.
// Пропускается, если эталон не установлен рядом (нет каталога skills): тогда проверяются только векторы.
import { test } from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { pathToFileURL } from "node:url";
import { loadEngine, redact, DEFAULT_PATTERNS } from "../lib/engine.mjs";

const REF = path.join(os.homedir(), ".config/opencode/office-skills/skills/secrets/scripts/redact-check.mjs");
const REF_SHA = "ab640d62d99d4a947a4bf76320d8e74ea47b59e06ebb70a0c564859c239e1a65";

test("эталон redact-check.mjs побайтно совпадает с закреплённым (если установлен)", { skip: !fs.existsSync(REF) }, async () => {
  const sha = (await import("node:crypto")).createHash("sha256").update(fs.readFileSync(REF)).digest("hex");
  assert.equal(sha, REF_SHA);
});

test("вывод плагина равен эталону на синтетических строках", { skip: !fs.existsSync(REF) }, async () => {
  const ref = await import(pathToFileURL(REF).href);
  const spec = loadEngine(DEFAULT_PATTERNS);
  const refSpec = ref.load(DEFAULT_PATTERNS);
  const labels = ["password", "token", "secret", "api_key", "EC2_SECRET_KEY", "cookie", "session", "auth"];
  const seps = [": ", "=", " = ", " ", "\": \"", ": '", "\\\": \\\""];
  const vals = ["Fake9xQzLmPw2RtYu7", "two words value", "ffeeddccbbaa99887766554433221100", "AKIAFAKEFAKEFAKE1234", "denied", "true"];
  let seed = 7;
  const rnd = (n) => ((seed = (seed * 1103515245 + 12345) >>> 0) % n);
  for (let i = 0; i < 400; i++) {
    const line = `${labels[rnd(labels.length)]}${seps[rnd(seps.length)]}${vals[rnd(vals.length)]} tail ${i}`;
    assert.equal(redact(line, spec), ref.redact(line, refSpec), line);
  }
});
