// Opens samples/edited.pdf in Chrome's PDF viewer, pdf.js (Firefox's viewer)
// and Poppler, then checks how each line looks, copies and is found.
// Usage: node tool/check_viewers.mjs [folder for screenshots]
import { execFileSync } from 'node:child_process';
import { mkdirSync, readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { createRequire } from 'node:module';
import { dirname, join } from 'node:path';
import { chromium } from 'playwright';

const root = join(import.meta.dirname, '..');
const output = process.argv[2] ?? join(root, 'build');
mkdirSync(output, { recursive: true });
const pdf = join(root, 'samples/edited.pdf');
const samples = JSON.parse(readFileSync(join(root, 'samples/lines.json')));
const lines = [...samples.words, ...samples.added];
const pdfjs = dirname(
  createRequire(import.meta.url).resolve('pdfjs-dist/package.json'),
);

execFileSync('pdftoppm', ['-r', '144', '-png', '-singlefile', pdf, join(output, 'poppler')]);

const page = `<!doctype html><meta charset="utf-8">
<link rel="stylesheet" href="/pdfjs/web/pdf_viewer.css">
<style>
@font-face { font-family: Sample; src: url(/font.ttf); }
#container { position: absolute; width: 900px; height: 1200px; overflow: auto; }
</style>
<textarea id="paste"></textarea>
<div id="container"><div class="pdfViewer"></div></div>`;
const files = {
  '/': ['text/html', () => page],
  '/sample.pdf': ['application/pdf', () => readFileSync(pdf)],
  '/font.ttf': ['font/ttf', () => readFileSync(join(root, 'fonts/NotoSansSinhala-Regular.ttf'))],
  '/poppler.png': ['image/png', () => readFileSync(join(output, 'poppler.png'))],
};
const server = createServer((request, response) => {
  const path = new URL(request.url, 'http://localhost').pathname;
  try {
    const [type, read] = files[path] ?? [
      path.endsWith('.css') ? 'text/css' : 'text/javascript',
      () => {
        if (!path.startsWith('/pdfjs/') || path.includes('..')) throw new Error();
        return readFileSync(join(pdfjs, path.slice('/pdfjs/'.length)));
      },
    ];
    const body = read();
    response.setHeader('content-type', type);
    response.end(body);
  } catch {
    response.writeHead(404).end();
  }
});
await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
const origin = `http://127.0.0.1:${server.address().port}`;

const failures = [];
const report = (viewer, check, bad) => {
  console.log(`${bad.length ? 'FAIL' : 'pass'}  ${viewer}: ${check}`, ...bad);
  failures.push(...bad);
};
const missing = (text) => {
  const copied = text.split(/\r?\n/).map((line) => line.trim());
  return lines.map((line) => line.text).filter((line) => !copied.includes(line));
};

// "chromium" is the full browser. The smaller headless one has no PDF viewer.
const browser = await chromium.launch({ channel: 'chromium' });
try {
  const context = await browser.newContext({ viewport: { width: 1000, height: 1250 } });
  await context.grantPermissions(['clipboard-read', 'clipboard-write'], { origin });

  const chrome = await context.newPage();
  await chrome.goto(`${origin}/sample.pdf`);
  await chrome.waitForTimeout(3000); // The viewer gives no signal when ready.
  await chrome.screenshot({ path: join(output, 'chrome.png') });
  await chrome.mouse.click(650, 900);
  await chrome.keyboard.press('Control+a');
  await chrome.waitForTimeout(500);
  await chrome.keyboard.press('Control+c');
  await chrome.waitForTimeout(500);
  const tab = await context.newPage();
  await tab.goto(origin);
  await tab.click('#paste', { force: true });
  await tab.keyboard.press('Control+v');
  report('Chrome', 'copy', missing(await tab.inputValue('#paste')));
  await chrome.close();

  // pdf.js with the same text layer and find code that Firefox uses.
  await tab.evaluate(async () => {
    const lib = await import('/pdfjs/build/pdf.mjs');
    globalThis.pdfjsLib = lib;
    lib.GlobalWorkerOptions.workerSrc = '/pdfjs/build/pdf.worker.mjs';
    const view = await import('/pdfjs/web/pdf_viewer.mjs');
    const eventBus = new view.EventBus();
    const linkService = new view.PDFLinkService({ eventBus });
    const findController = new view.PDFFindController({ eventBus, linkService });
    const viewer = new view.PDFViewer({
      container: document.getElementById('container'),
      eventBus,
      linkService,
      findController,
    });
    linkService.setViewer(viewer);
    const document_ = await lib.getDocument({ url: '/sample.pdf' }).promise;
    const ready = new Promise((resolve) => eventBus.on('textlayerrendered', resolve, { once: true }));
    viewer.setDocument(document_);
    linkService.setDocument(document_);
    await ready;
    Object.assign(globalThis, { eventBus, document_ });
  });
  await tab.screenshot({ path: join(output, 'pdfjs.png') });
  const selected = await tab.evaluate(() => {
    getSelection().selectAllChildren(document.querySelector('.textLayer'));
    return getSelection().toString();
  });
  report('pdf.js', 'copy', missing(selected));

  const find = (query) =>
    tab.evaluate(
      (query) =>
        new Promise((resolve) => {
          // States: 1 is not found and 3 is still searching. After any other
          // state the number of matches follows in a second event.
          const finish = (count) => {
            eventBus.off('updatefindcontrolstate', onState);
            eventBus.off('updatefindmatchescount', onCount);
            resolve(count);
          };
          const onState = ({ state }) => state === 1 && finish(0);
          const onCount = ({ matchesCount }) => finish(matchesCount.total);
          eventBus.on('updatefindcontrolstate', onState);
          eventBus.on('updatefindmatchescount', onCount);
          eventBus.dispatch('find', { type: '', query, caseSensitive: false, entireWord: false, highlightAll: true, findPrevious: false, matchDiacritics: false });
        }),
      query,
    );
  const notFound = [];
  for (const { text } of lines) if (!(await find(text))) notFound.push(text);
  report('pdf.js', 'search', notFound);
  report('Control', 'absent text is not found', (await find('කකකක')) ? ['කකකක'] : []);
  const counts = [];
  for (const query of ['ශ්\u200dරී ලංකා', 'ශ්රී ලංකා']) counts.push(await find(query));
  console.log(`      pdf.js: ශ්‍රී ලංකා typed with and without the joiner: ${counts.join(' and ')} of 3 found`);

  report('Poppler', 'copy', missing(
    execFileSync('pdftotext', ['-raw', pdf, '-'], { encoding: 'utf8' }).replaceAll('\f', ''),
  ));

  // Draws each line with the browser's own shaping and the original font, and
  // compares the ink. One pixel of difference at 144 dpi is allowed.
  const looks = await tab.evaluate(async (lines) => {
    await document.fonts.load('26px Sample', 'ශ');
    const scale = 2;
    const size = [595 * scale, 842 * scale];
    const canvas = () => {
      const context = new OffscreenCanvas(...size).getContext('2d', { willReadFrequently: true });
      context.fillStyle = '#fff';
      context.fillRect(0, 0, ...size);
      return context;
    };
    const draw = (change) => {
      const context = canvas();
      context.fillStyle = '#000';
      for (const line of lines) {
        context.font = `${line.size * scale}px Sample`;
        context.fillText(change(line.text), line.x * scale, (842 - line.y) * scale);
      }
      return context;
    };
    const poppler = canvas();
    poppler.drawImage(await createImageBitmap(await (await fetch('/poppler.png')).blob()), 0, 0);
    const pdfPage = await document_.getPage(1);
    const element = document.createElement('canvas');
    [element.width, element.height] = size;
    await pdfPage.render({ canvas: element, viewport: pdfPage.getViewport({ scale }) }).promise;
    const js = canvas();
    js.drawImage(element, 0, 0);

    // Share of dark pixels in a with nothing dark beside them in b.
    const stray = (a, b, width, height) => {
      let dark = 0, alone = 0;
      for (let y = 1; y < height - 1; y++) {
        for (let x = 1; x < width - 1; x++) {
          if (a[(y * width + x) * 4] > 100) continue;
          dark++;
          let near = false;
          for (let dy = -1; dy <= 1; dy++) {
            for (let dx = -1; dx <= 1; dx++) {
              near ||= b[((y + dy) * width + x + dx) * 4] < 200;
            }
          }
          if (!near) alone++;
        }
      }
      return dark ? alone / dark : 1;
    };
    const compare = (a, b) =>
      lines.map((line) => {
        const box = [line.x * scale - 10, (842 - line.y - line.size * 1.1) * scale, 500, line.size * 1.6 * scale].map(Math.round);
        const [p, q] = [a, b].map((c) => c.getImageData(...box).data);
        return Math.max(stray(p, q, box[2], box[3]), stray(q, p, box[2], box[3]));
      });
    const correct = draw((text) => text);
    const broken = draw((text) => text.replaceAll('\u200d', ''));
    return { 'pdf.js': compare(js, correct), Poppler: compare(poppler, correct), broken: compare(js, broken) };
  }, lines);
  const limit = 0.01;
  for (const viewer of ['pdf.js', 'Poppler']) {
    report(viewer, `look (worst ${(Math.max(...looks[viewer]) * 100).toFixed(2)}% stray ink)`,
      lines.filter((_, i) => looks[viewer][i] > limit).map((line) => line.text));
  }
  // The comparison is only worth something if it notices unjoined letters.
  const joined = lines.flatMap((line, i) => (line.text.includes('\u200d') ? [i] : []));
  report('Control', `unjoined letters are noticed (least ${(Math.min(...joined.map((i) => looks.broken[i])) * 100).toFixed(1)}%)`,
    joined.filter((i) => looks.broken[i] <= limit).map((i) => lines[i].text));
} finally {
  await browser.close();
  server.close();
}
process.exitCode = failures.length ? 1 : 0;
