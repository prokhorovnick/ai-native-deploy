// Редактор файлов расширения «Kroki»: показывает диаграмму, отрисованную локальным шлюзом Kroki.
// Файл открыт только для чтения — расширение ничего не правит.
import { connectHost } from '@openchamber/sdk';
import { applyHostReady, mountBadge, mountBanner, mountSpinner } from '@openchamber/sdk/ui';

const host = connectHost();
const root = document.querySelector('#root');
const badgeBox = document.createElement('div');
const notice = document.createElement('div');
const view = document.createElement('div');
view.className = 'view';
root.append(badgeBox, notice, view);

let text = '';
let path = '';
let run = 0;
let hostMode = null;

// Код ответа сервиса: { svg } либо { error }.
function parseRender(res) {
  let data = {};
  try {
    data = JSON.parse(String(res.body));
  } catch {
    data = {};
  }
  if (res.status === 200 && typeof data.svg === 'string') return { svg: data.svg };
  return { error: data.error ?? `Сервис вернул ошибку ${res.status}` };
}

// SVG вставляем как <img> с data-URI: скрипты внутри не выполняются.
function svgImage(svg) {
  const bytes = new TextEncoder().encode(svg);
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  const img = document.createElement('img');
  img.alt = 'Диаграмма';
  img.src = 'data:image/svg+xml;base64,' + btoa(binary);
  return img;
}

// Свой простой зум: колесо — масштаб, перетаскивание — сдвиг.
function mountZoom(container, img) {
  const toolbar = document.createElement('div');
  toolbar.className = 'toolbar';
  const viewport = document.createElement('div');
  viewport.className = 'viewport';
  viewport.tabIndex = 0;

  let scale = 1;
  let x = 0;
  let y = 0;

  const apply = () => {
    img.style.transform = `translate(${x}px, ${y}px) scale(${scale})`;
    img.style.transformOrigin = '0 0';
    label.textContent = `${Math.round(scale * 100)}%`;
  };
  const label = document.createElement('span');
  label.className = 'label';
  const button = (text, title, action) => {
    const el = document.createElement('button');
    el.type = 'button';
    el.textContent = text;
    el.title = title;
    el.addEventListener('click', action);
    return el;
  };
  toolbar.append(
    button('−', 'Отдалить', () => {
      scale = Math.max(0.1, scale / 1.2);
      apply();
    }),
    label,
    button('+', 'Приблизить', () => {
      scale = Math.min(8, scale * 1.2);
      apply();
    }),
    button('1:1', 'Исходный размер', () => {
      scale = 1;
      x = 0;
      y = 0;
      apply();
    }),
  );

  viewport.addEventListener(
    'wheel',
    (event) => {
      event.preventDefault();
      const factor = event.deltaY < 0 ? 1.1 : 1 / 1.1;
      const next = Math.min(8, Math.max(0.1, scale * factor));
      const rect = viewport.getBoundingClientRect();
      const px = event.clientX - rect.left;
      const py = event.clientY - rect.top;
      x = px - ((px - x) * next) / scale;
      y = py - ((py - y) * next) / scale;
      scale = next;
      apply();
    },
    { passive: false },
  );

  let dragging = false;
  let lastX = 0;
  let lastY = 0;
  viewport.addEventListener('pointerdown', (event) => {
    dragging = true;
    lastX = event.clientX;
    lastY = event.clientY;
    viewport.classList.add('dragging');
    viewport.setPointerCapture(event.pointerId);
  });
  viewport.addEventListener('pointermove', (event) => {
    if (!dragging) return;
    x += event.clientX - lastX;
    y += event.clientY - lastY;
    lastX = event.clientX;
    lastY = event.clientY;
    apply();
  });
  const stop = () => {
    dragging = false;
    viewport.classList.remove('dragging');
  };
  viewport.addEventListener('pointerup', stop);
  viewport.addEventListener('pointercancel', stop);

  viewport.append(img);
  container.append(toolbar, viewport);
  apply();
  return { dispose: () => container.replaceChildren() };
}

let zoom = null;

function clearView() {
  if (zoom) zoom.dispose();
  zoom = null;
  view.replaceChildren();
}

async function draw() {
  const current = ++run;
  notice.replaceChildren();
  clearView();
  badgeBox.replaceChildren();
  mountSpinner(view, { label: 'Рисуем диаграмму' });
  try {
    // С абсолютным путём читаем файл через службу — так берётся свежая версия.
    const res = await host.serviceRequest({
      method: 'POST',
      path: path.startsWith('/') ? '/render-file' : '/render',
      body: JSON.stringify(path.startsWith('/') ? { path } : { source: text }),
    });
    if (current !== run) return;
    clearView();
    const result = parseRender(res);
    if ('error' in result) {
      mountBanner(notice, { tone: 'error', title: 'Не нарисовали', body: result.error });
      return;
    }
    mountBadge(badgeBox, { label: 'Kroki', tone: 'neutral' });
    zoom = mountZoom(view, svgImage(result.svg));
  } catch (error) {
    if (current !== run) return;
    clearView();
    mountBanner(notice, { tone: 'error', title: 'Не дозвонились до службы', body: String(error) });
  }
}

host.onReady((context) => {
  hostMode = context.theme.mode;
  applyHostReady(context, document.documentElement);
});

host.onFileOpen((file) => {
  if (file.encoding !== 'text') {
    host.reportFileUnsupported();
    return;
  }
  text = file.content;
  path = file.path;
  host.reportFileChange({ dirty: false, edited: false });
  void draw();
});

// Расширение ничего не правит — отдаём открытое содержимое без изменений.
host.onFileSnapshot(() => ({ content: text, version: String(text.length) }));
