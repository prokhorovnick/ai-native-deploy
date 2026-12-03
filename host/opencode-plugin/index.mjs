// Плагин OpenCode «office-secret-mask» (спецификация d55eaac2, условия security b44356e4).
// tool.execute.before — маскирует аргументы инструментов (текст команд, содержимое write/edit) до выполнения и до записи в историю.
// tool.execute.after  — маскирует вывод и метаданные результата до возврата модели и до записи в историю, tool-output, log.
// Fail-closed: плагин не загрузился (sha, векторы, файл) или сбой на вызове — вызов блокируется / вывод заменяется заглушкой.
// Значения не логируются; сети нет; отключить плагин конфигом сессии нельзя (код не читает переключателей).
import { loadEngine, maskAll, EngineError, DEFAULT_PATTERNS } from "./lib/engine.mjs";

export const LIMIT_BYTES = 2 * 1024 * 1024;
export const STUB = "[вывод скрыт: маскирование не активно или сбой; сообщите PM]";
export const BLOCK = "вызов заблокирован: маскирование не активно или сбой; сообщите PM";
const BINARY_PROBE = 8192;

const bytesOf = (s) => Buffer.byteLength(s, "utf8");

// Текст: бинарное — заглушка (не пропускаем сырые байты); иначе маска и усечение хвоста до лимита.
function maskText(s, spec) {
  if (s.slice(0, BINARY_PROBE).includes("\u0000")) return `[бинарный вывод скрыт: ${bytesOf(s)} байт]`;
  const masked = maskAll(s, spec);
  const total = bytesOf(masked);
  if (total <= LIMIT_BYTES) return masked;
  const head = Buffer.from(masked, "utf8").subarray(0, LIMIT_BYTES).toString("utf8");
  return `${head}\n[обрезано: ${total - LIMIT_BYTES} байт сверх лимита]`;
}

// Рекурсивно по строкам значения; ключи и числа не трогаем.
function maskDeep(v, fn, depth = 0) {
  if (depth > 64) throw new EngineError("слишком глубокая структура");
  if (typeof v === "string") return fn(v);
  if (Array.isArray(v)) return v.map((x) => maskDeep(x, fn, depth + 1));
  if (v && typeof v === "object") {
    const out = {};
    for (const [k, x] of Object.entries(v)) out[k] = maskDeep(x, fn, depth + 1);
    return out;
  }
  return v;
}

export function maskArgs(input, spec) {
  const size = JSON.stringify(input ?? null)?.length ?? 0;
  if (size > LIMIT_BYTES) throw new EngineError("аргументы больше лимита");
  return maskDeep(input, (s) => maskAll(s, spec));
}

export function maskResult(result, spec) {
  const out = { ...result };
  if (typeof result.output === "string") out.output = maskText(result.output, spec);
  if (Array.isArray(result.content)) {
    // Бинарные и файловые вложения (изображения) не трогаем: маска портит данные, это не текстовый вывод.
    out.content = result.content.map((item) =>
      item && item.type === "text" && typeof item.text === "string" ? { ...item, text: maskText(item.text, spec) } : item,
    );
  }
  if (result.metadata !== undefined) out.metadata = maskDeep(result.metadata, (s) => maskText(s, spec));
  return out;
}

export function createPlugin({ patternsPath = DEFAULT_PATTERNS, log = () => {} } = {}) {
  return {
    id: "office-secret-mask",
    async setup(ctx) {
      let spec = null;
      try {
        spec = loadEngine(patternsPath);
      } catch (e) {
        // Только фиксированный текст причины, без значений.
        log(`office-secret-mask: не активен: ${e instanceof EngineError ? e.message : "сбой загрузки"}`);
      }

      await ctx.tool.hook("execute.before", (event) => {
        if (!spec) throw new Error(BLOCK);
        event.input = maskArgs(event.input, spec);
      });

      await ctx.tool.hook("execute.after", (event) => {
        if (!spec) return failClosed(event);
        try {
          if (event.status === "error") {
            event.error.message = maskAll(String(event.error.message ?? ""), spec);
          } else {
            event.result = maskResult(event.result ?? {}, spec);
          }
        } catch {
          failClosed(event);
        }
      });
    },
  };
}

function failClosed(event) {
  if (event.status === "error") {
    try {
      event.error.message = STUB;
      if (event.error.message === STUB) return;
    } catch {
      /* ниже — исключение */
    }
    throw new Error(STUB);
  }
  event.result = { content: [{ type: "text", text: STUB }], output: STUB };
}

export default createPlugin();
