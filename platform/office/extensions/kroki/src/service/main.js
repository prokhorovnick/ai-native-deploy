// Служба расширения «Kroki»: рисует диаграммы локальным шлюзом Kroki (127.0.0.1:8000) командой kroki.
import http from 'node:http';
import fs from 'node:fs/promises';
import { spawn } from 'node:child_process';

const token = process.env.OPENCHAMBER_SERVICE_TOKEN;
const KROKI = '/opt/office/bin/kroki';
const MAX_SOURCE = 1024 * 1024;
const MAX_SVG = 16 * 1024 * 1024;
const TIMEOUT_MS = 30_000;

// Тип Kroki по расширению файла.
const TYPES = {
  '.bpmn': 'bpmn',
  '.mmd': 'mermaid',
  '.mermaid': 'mermaid',
  '.d2': 'd2',
  '.wavedrom': 'wavedrom',
  '.svgbob': 'svgbob',
};

class RequestError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

const send = (res, status, value) => {
  res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8' }).end(JSON.stringify(value));
};

const typeOf = (path) => TYPES[path.slice(path.lastIndexOf('.')).toLowerCase()] ?? null;

// Рисуем через CLI офиса: тот сам зовёт Kroki и отдаёт SVG либо текст ошибки Kroki.
function render(type, source) {
  return new Promise((resolve, reject) => {
    const child = spawn(KROKI, [type, '-'], {
      env: { PATH: process.env.PATH ?? '/opt/office/bin:/usr/local/bin:/usr/bin:/bin' },
      stdio: ['pipe', 'pipe', 'pipe'],
    });
    const out = [];
    const err = [];
    let size = 0;
    let failure = null;
    const stop = (message) => {
      if (!failure) failure = message;
      child.kill('SIGKILL');
    };
    const timer = setTimeout(() => stop('Рендер не уложился в 30 секунд'), TIMEOUT_MS);

    child.stdout.on('data', (chunk) => {
      size += chunk.length;
      if (size > MAX_SVG) {
        stop('Результат больше 16 МБ');
        return;
      }
      out.push(chunk);
    });
    child.stderr.on('data', (chunk) => err.push(chunk));
    child.on('error', (error) => {
      clearTimeout(timer);
      reject(new RequestError(500, `Не запустился kroki: ${error.message}`));
    });
    child.on('close', (code) => {
      clearTimeout(timer);
      if (failure) {
        reject(new RequestError(504, failure));
        return;
      }
      const svg = Buffer.concat(out).toString('utf8');
      if (code === 0 && svg.includes('<svg')) {
        resolve(svg);
        return;
      }
      // При ошибке Kroki отдаёт пояснение в теле ответа — оно в stdout, а curl пишет в stderr.
      const detail = [...err, ...out]
        .map((chunk) => Buffer.concat([chunk]).toString('utf8'))
        .join(' ')
        .replace(/curl:\s*\(\d+\)[^)]*\)?/g, '')
        .trim();
      reject(new RequestError(400, (detail || `kroki завершился с кодом ${code}`).slice(0, 400)));
    });
    child.stdin.end(source);
  });
}

async function handle(path, raw) {
  let input = {};
  try {
    input = JSON.parse(raw || '{}');
  } catch {
    input = {};
  }

  if (path === '/render') {
    if (typeof input.source !== 'string') throw new RequestError(400, 'Нет содержимого диаграммы (source)');
    const type = typeof input.type === 'string' ? input.type : 'bpmn';
    if (input.source.length > MAX_SOURCE) throw new RequestError(413, 'Файл больше 1 МБ');
    return [200, { svg: await render(type, input.source) }];
  }

  if (path === '/render-file') {
    if (typeof input.path !== 'string' || !input.path.startsWith('/')) {
      throw new RequestError(400, 'Нужен абсолютный путь к файлу');
    }
    const type = typeOf(input.path);
    if (!type) throw new RequestError(400, 'Расширение файла не поддерживается Kroki');
    const real = await fs.realpath(input.path).catch(() => null);
    if (!real) throw new RequestError(404, `Файл не найден: ${input.path}`);
    const stat = await fs.stat(real);
    if (!stat.isFile()) throw new RequestError(400, 'Путь ведёт не к файлу');
    if (stat.size > MAX_SOURCE) throw new RequestError(413, 'Файл больше 1 МБ');
    const source = await fs.readFile(real, 'utf8');
    return [200, { path: real, svg: await render(type, source) }];
  }

  throw new RequestError(404, 'Нет такого пути');
}

http
  .createServer((req, res) => {
    if (req.headers.authorization !== `Bearer ${token}`) {
      res.writeHead(401).end();
      return;
    }
    const path = new URL(req.url ?? '/', 'http://x').pathname;
    if (path === '/health') {
      send(res, 200, { ok: true });
      return;
    }
    if (req.method !== 'POST' || !['/render', '/render-file'].includes(path)) {
      send(res, 404, { error: 'Нет такого пути' });
      return;
    }
    const chunks = [];
    let total = 0;
    req.on('data', (chunk) => {
      total += chunk.length;
      if (total > 2 * MAX_SOURCE) {
        send(res, 413, { error: 'Слишком большой запрос' });
        req.destroy();
        return;
      }
      chunks.push(chunk);
    });
    req.on('end', () => {
      handle(path, Buffer.concat(chunks).toString('utf8')).then(
        ([status, value]) => send(res, status, value),
        (error) => {
          if (error instanceof RequestError) send(res, error.status, { error: error.message });
          else send(res, 500, { error: error instanceof Error ? error.message : 'Неизвестная ошибка' });
        },
      );
    });
  })
  .listen(Number(process.env.OPENCHAMBER_SERVICE_PORT), '127.0.0.1');
