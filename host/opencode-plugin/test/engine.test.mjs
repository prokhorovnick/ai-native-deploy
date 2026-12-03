// Тесты движка: 30 векторов из закреплённого redact-patterns.json; sha-проверка; сбой — EngineError.
import { test } from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { loadEngine, redact, EngineError, DEFAULT_PATTERNS } from "../lib/engine.mjs";

test("закреплённый файл шаблонов грузится, 30 векторов проходят", () => {
  const spec = loadEngine(DEFAULT_PATTERNS);
  assert.equal(spec.vectors.length, 30);
  for (const v of spec.vectors) assert.equal(redact(v.input, spec), v.expected, v.name);
});

test("изменённый байт шаблонов — отказ по sha256 (fail-closed)", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "mask-"));
  const p = path.join(dir, "p.json");
  const raw = fs.readFileSync(DEFAULT_PATTERNS, "utf8");
  fs.writeFileSync(p, raw.replace('"version": 3', '"version": 3 '));
  assert.throws(() => loadEngine(p), EngineError);
  fs.rmSync(dir, { recursive: true, force: true });
});

test("отсутствующий файл — EngineError без пути значений", () => {
  assert.throws(() => loadEngine("/nonexistent/patterns.json"), (e) => e instanceof EngineError && !/secret/i.test(e.message));
});
