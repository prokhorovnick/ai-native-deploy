// Движок маскирования: алгоритм как redact() в skills/secrets/scripts/redact-check.mjs (эталон, sha256 ab640d62…).
// Шаблоны — redact-patterns.json (office-redact v3) с закреплённым sha256. Сбой любой проверки — EngineError (fail-closed).
// Сеть не используется; значения секретов нигде не логируются и не попадают в сообщения об ошибках.
import fs from "node:fs";
import crypto from "node:crypto";
import { fileURLToPath } from "node:url";

export const PATTERNS_SHA256 = "d0f8bc0010b83bbf40e3e788a7ba36206bd49d43cae96a419398f78cd2cdf72b";
export const EXPECTED_VECTORS = 30;
export const DEFAULT_PATTERNS = fileURLToPath(new URL("../redact-patterns.json", import.meta.url));

export class EngineError extends Error {
  constructor(message) {
    super(message);
    this.name = "EngineError";
  }
}

// Защита от квадратичного времени регулярных выражений на длинных строках без пробелов (base64-блобы, минифицированный JSON):
// эталон на 10 КБ такой строки работает ~12 с, на 2 МБ — не завершается. Такие строки заменяются заглушкой с отпечатком sha256/8.
// Отклонение от эталона только для строк длиннее RUN_LIMIT; короткие строки маскируются тем же алгоритмом.
export const RUN_LIMIT = 256;

export function compileSpec(spec) {
  const compile = (r) => ({ ...r, rx: new RegExp(r.pattern.replaceAll("{LABEL}", spec.label), "g" + (r.flags || "")) });
  spec._rules = spec.rules.map(compile);
  spec._line = spec.line_rules.map((r) => ({ ...compile(r), skip: new RegExp(r.skip_line_if, r.skip_line_flags || "") }));
  spec._final = spec.final_rules.map(compile);
  spec._safe = new Set(spec.safe_values.map((v) => v.toLowerCase()));
  return spec;
}

export function redact(text, spec) {
  const apply = (rule, s) =>
    s.replace(rule.rx, (...args) => {
      const groups = args.slice(0, args.findIndex((x) => typeof x === "number"));
      const value = groups[rule.value] ?? "";
      if (value.startsWith("[скрыто") || (rule.check_safe && spec._safe.has(value.trim().toLowerCase()))) return groups[0];
      const prefix = (rule.prefix || []).map((g) => groups[g] ?? "").join("");
      const fp8 = crypto.createHash("sha256").update(value, "utf8").digest("hex").slice(0, 8);
      return prefix + spec.replacement.replace("{kind}", rule.kind).replace("{fp8}", fp8);
    });
  for (const r of spec._rules) text = apply(r, text);
  let lines = text.split("\n");
  for (const r of spec._line) lines = lines.map((l) => (r.skip.test(l) ? l : apply(r, l)));
  text = lines.join("\n");
  for (const r of spec._final) text = apply(r, text);
  return text;
}

// Загрузка: sha256 файла по байтам → разбор → компиляция → все векторы побайтно. Любой сбой — EngineError.
// Полное маскирование текста: защита длинных строк, затем алгоритм эталона. Все вызовы плагина — через неё.
export function maskAll(text, spec) {
  const guarded = text.replace(new RegExp(`\\S{${RUN_LIMIT + 1},}`, "g"), (run) => {
    const fp8 = crypto.createHash("sha256").update(run, "utf8").digest("hex").slice(0, 8);
    return `[длинная строка скрыта: ${Buffer.byteLength(run, "utf8")} байт, ${fp8}]`;
  });
  return redact(guarded, spec);
}

export function loadEngine(path = DEFAULT_PATTERNS) {
  let bytes;
  try {
    bytes = fs.readFileSync(path);
  } catch {
    throw new EngineError("файл шаблонов не читается");
  }
  const sha = crypto.createHash("sha256").update(bytes).digest("hex");
  if (sha !== PATTERNS_SHA256) throw new EngineError(`sha256 шаблонов не совпал с закреплённым (${sha.slice(0, 8)})`);
  let spec;
  try {
    spec = compileSpec(JSON.parse(bytes.toString("utf8")));
  } catch {
    throw new EngineError("шаблоны не разбираются");
  }
  if (!Array.isArray(spec.vectors) || spec.vectors.length !== EXPECTED_VECTORS) {
    throw new EngineError(`векторов не ${EXPECTED_VECTORS}`);
  }
  let failed = 0;
  for (const v of spec.vectors) {
    if (maskAll(v.input, spec) !== v.expected) failed++;
  }
  if (failed) throw new EngineError(`сбой векторов: ${failed} из ${EXPECTED_VECTORS}`);
  return spec;
}
