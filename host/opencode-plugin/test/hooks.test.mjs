// Хуки и проба приёмки (d55eaac2) на синтетике. Значения — фиктивные; проверка: значение не попадает в результат.
import { test } from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { createPlugin, LIMIT_BYTES, STUB, BLOCK } from "../index.mjs";
import { DEFAULT_PATTERNS } from "../lib/engine.mjs";

const EC2 = "ffeeddccbbaa99887766554433221100";
const PWD = "Fake9xQzLmPw2RtYu7";
const PHRASE = "two words value";

async function harness(patternsPath = DEFAULT_PATTERNS) {
  const hooks = {};
  const plugin = createPlugin({ patternsPath });
  await plugin.setup({ tool: { hook: async (name, cb) => ((hooks[name] = cb), { dispose() {} }) } });
  const before = (input) => {
    const ev = { tool: "shell", input };
    hooks["execute.before"](ev);
    return ev.input;
  };
  const after = (result) => {
    const ev = { tool: "shell", status: "completed", result };
    hooks["execute.after"](ev);
    return ev.result;
  };
  const afterErr = (message) => {
    const ev = { tool: "shell", status: "error", error: { message } };
    hooks["execute.after"](ev);
    return ev.error.message;
  };
  return { before, after, afterErr };
}

const dumps = (x) => JSON.stringify(x);

test("проба 1: cat файла с ключом — вывод без значения", async () => {
  const h = await harness();
  const r = h.after({ output: `EC2_SECRET_KEY=${EC2}\n`, content: [{ type: "text", text: `EC2_SECRET_KEY=${EC2}\n` }] });
  assert.ok(!dumps(r).includes(EC2));
  assert.match(r.output, /\[скрыто:label:/);
});

test("проба 2: JSON с многословным значением в кавычках", async () => {
  const h = await harness();
  const r = h.after({ output: `{"password": "${PHRASE}"}`, content: [] });
  assert.ok(!r.output.includes("words"));
});

test("проба 3: HTML dt/dd и input value", async () => {
  const h = await harness();
  const r = h.after({ output: `<dl><dt>EC2 Secret Key</dt><dd>${EC2}</dd></dl><input type="password" value="${PWD}">` });
  assert.ok(!r.output.includes(EC2));
  assert.ok(!r.output.includes(PWD));
});

test("проба 4: дамп env", async () => {
  const h = await harness();
  const r = h.after({ output: `PATH=/usr/bin\nAWS_SECRET_ACCESS_KEY=${PWD}\nHOME=/x\n` });
  assert.ok(!r.output.includes(PWD));
  assert.match(r.output, /PATH=\/usr\/bin/);
});

test("проба 5: таблица CLI | access |", async () => {
  const h = await harness();
  const r = h.after({ output: `| access | ${EC2} |` });
  assert.ok(!r.output.includes(EC2));
});

test("проба 6: экранированный JSON (blob)", async () => {
  const h = await harness();
  const r = h.after({ output: `{\\"secret\\": \\"${PWD}\\"}` });
  assert.ok(!r.output.includes(PWD));
});

test("проба 7: многострочный PEM", async () => {
  const h = await harness();
  const pem = "-----BEGIN PRIVATE KEY-----\nMIIFakeLine1Abc\nFakeLine2Xyz\n-----END PRIVATE KEY-----";
  const r = h.after({ output: pem });
  assert.ok(!r.output.includes("FakeLine1"));
});

test("проба 8: stderr попал в вывод без 2>&1 — маска по тому же правилу", async () => {
  const h = await harness();
  const r = h.after({ output: `token: ${PWD}`, metadata: { stderr: `password=${PWD}` } });
  assert.ok(!dumps(r).includes(PWD));
});

test("проба 9: write с секретом в содержимом — аргументы до выполнения", async () => {
  const h = await harness();
  const a = h.before({ filePath: "/tmp/x.env", content: `API_TOKEN=${PWD}` });
  assert.ok(!dumps(a).includes(PWD));
});

test("проба 10: shell-команда с секретом в тексте — аргументы маскируются", async () => {
  const h = await harness();
  const a = h.before({ command: `echo password=${PWD}` });
  assert.ok(!dumps(a).includes(PWD));
});

test("проба 11: продолженная сессия — маска применяется к каждому вызову (повтор хука)", async () => {
  const h = await harness();
  const r1 = h.after({ output: `secret=${PWD}` });
  const r2 = h.after({ output: `secret=${PWD}` });
  assert.equal(r1.output, r2.output);
  assert.ok(!r2.output.includes(PWD));
});

test("проба 12: падение плагина (шаблоны подменены) — вызов блокируется, вывод — заглушка", async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "mask-"));
  const p = path.join(dir, "p.json");
  fs.writeFileSync(p, fs.readFileSync(DEFAULT_PATTERNS, "utf8") + " ");
  const h = await harness(p);
  assert.throws(() => h.before({ command: "ls" }), new RegExp(BLOCK.slice(0, 20)));
  const r = h.after({ output: `secret=${PWD}`, content: [{ type: "text", text: `secret=${PWD}` }] });
  assert.equal(r.output, STUB);
  assert.ok(!dumps(r).includes(PWD));
  fs.rmSync(dir, { recursive: true, force: true });
});

test("проба 13: sha256 и UUID не тронуты", async () => {
  const h = await harness();
  const sha = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855";
  const uuid = "230c7944-e607-486c-ae63-ced62fea9804";
  const r = h.after({ output: `sha256 ${sha} task ${uuid} commit 7e98f5d` });
  assert.equal(r.output, `sha256 ${sha} task ${uuid} commit 7e98f5d`);
});

test("проба 14: ошибка инструмента — сообщение маскируется", async () => {
  const h = await harness();
  assert.equal(h.afterErr(`ошибка: password=${PWD}`).includes(PWD), false);
});

test("проба 15: модель не видит значение до маски — вход уже замаскирован, вывод замаскирован", async () => {
  const h = await harness();
  const a = h.before({ command: `printf '%s' "${EC2}"`, secret: `EC2_SECRET_KEY=${EC2}` });
  assert.ok(!dumps(a).includes(EC2));
});

test("бинарный вывод — заглушка, сырые байты не проходят", async () => {
  const h = await harness();
  const r = h.after({ output: `ab\u0000${PWD}` });
  assert.match(r.output, /^\[бинарный вывод скрыт: \d+ байт\]$/);
});

test("лимит 2 МиБ: хвост усечён, маркер на месте", async () => {
  const h = await harness();
  const line = "строка вывода ok\n";
  const big = line.repeat(Math.ceil((LIMIT_BYTES + 1000) / Buffer.byteLength(line)));
  const r = h.after({ output: big });
  assert.match(r.output, /обрезано: \d+ байт сверх лимита\]$/);
  assert.ok(Buffer.byteLength(r.output, "utf8") <= LIMIT_BYTES + 100);
});

test("вложения изображений не портятся маской", async () => {
  const h = await harness();
  const uri = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==";
  const r = h.after({ output: "ok", content: [{ type: "file", mime: "image/png", uri }] });
  assert.equal(r.content[0].uri, uri);
});

test("метаданные маскируются рекурсивно", async () => {
  const h = await harness();
  const r = h.after({ output: "ok", metadata: { info: { note: `password=${PWD}` } } });
  assert.ok(!dumps(r.metadata).includes(PWD));
});
