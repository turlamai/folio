import { chromium } from 'playwright';
import { execFileSync } from 'node:child_process';
import { copyFile, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { constants } from 'node:fs';
import { tmpdir } from 'node:os';
import { resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';
import { serveDirectory } from './static-server.mjs';

const [format, source, destination] = process.argv.slice(2);
if (!['pdf', 'epub'].includes(format) || !source || !destination) {
  throw new Error('Usage: export-book.mjs pdf|epub SITE_DIR DESTINATION');
}
const root = resolve(source);
const result = resolve(destination);
if (!result.toLowerCase().endsWith('.' + format)) throw new Error('Output must end in .' + format);
const index = await readFile(resolve(root, 'chapters.js'), 'utf8');
const match = index.match(/^window\.BOOK_CONFIG = (.+);\nwindow\.BOOK_CHAPTERS = (.+);\s*$/);
if (!match) throw new Error('Publication has no Folio chapter index');
const config = JSON.parse(match[1]);
const entries = JSON.parse(match[2]);
if (!config.title || !entries.length) throw new Error('Publication has no title or chapters');
const chapterRoot = 'https://publication.invalid/';
const canonicalDomain = await readFile(resolve(root, 'CNAME'), 'utf8').then(text => text.trim(), error => {
  if (error.code === 'ENOENT') return '';
  throw error;
});
const canonical = /^[a-z0-9.-]+\.[a-z]+$/i.test(canonicalDomain) ? 'https://' + canonicalDomain + '/' : '';
const chapters = await Promise.all(entries.map(async ({ title, url }) => {
  const absolute = new URL(url, chapterRoot);
  if (absolute.origin !== new URL(chapterRoot).origin) throw new Error('Invalid chapter route: ' + url);
  const pathname = decodeURIComponent(absolute.pathname);
  const file = resolve(root, '.' + pathname + (pathname.endsWith('/') ? 'index.html' : ''));
  if (!file.startsWith(root + sep)) throw new Error('Chapter outside publication: ' + url);
  return { title, url: absolute.href, html: await readFile(file, 'utf8') };
}));

const scratch = await mkdtemp(resolve(tmpdir(), 'folio-export-'));
let server;
let browser;
try {
  browser = await chromium.launch({
    headless: true,
    ...(process.env.FOLIO_CHROMIUM_CHANNEL ? { channel: process.env.FOLIO_CHROMIUM_CHANNEL } : {}),
  });
  const page = await browser.newPage();
  const book = await page.evaluate(({ chapters, format, config, canonical, chapterRoot }) => {
    const parsed = chapters.map(({ html, title, url }, index) => {
      const input = new DOMParser().parseFromString(html, 'text/html');
      const main = input.querySelector('main');
      if (!main) throw new Error('Missing manuscript at ' + url);
      main.querySelector(':scope > nav:first-child')?.remove();
      main.querySelector('#chapter-nav')?.remove();
      main.querySelector('#book-search')?.closest('details')?.remove();
      for (const script of main.querySelectorAll('script')) script.remove();
      const heading = main.querySelector('h1');
      if (!heading) throw new Error('Missing chapter title at ' + url);
      const chapter = { main, title, url, id: 'chapter-' + (index + 1), anchors: new Map(), lang: input.documentElement.lang };
      const used = new Set([chapter.id]);
      for (const element of main.querySelectorAll('[id]')) {
        const previous = element.id;
        let next = element === heading ? chapter.id : chapter.id + '-' + previous;
        while (element !== heading && used.has(next)) next += '-';
        element.id = next;
        used.add(next);
        if (!chapter.anchors.has(previous)) chapter.anchors.set(previous, next);
      }
      heading.id = chapter.id;
      return chapter;
    });
    const routes = new Map();
    for (const chapter of parsed) {
      routes.set(new URL(chapter.url).pathname, chapter);
      if (chapter.url.endsWith('/')) routes.set(new URL('index.html', chapter.url).pathname, chapter);
    }
    const output = document.implementation.createHTMLDocument(config.title);
    output.documentElement.lang = config.lang || parsed[0].lang || 'zh-CN';
    const charset = output.createElement('meta');
    charset.setAttribute('charset', 'utf-8');
    output.head.prepend(charset);
    const origin = new URL(chapterRoot).origin;
    const assetPaths = [];
    for (const chapter of parsed) {
      for (const link of chapter.main.querySelectorAll('a[href]')) {
        const target = new URL(link.getAttribute('href'), chapter.url);
        if (target.origin !== origin) continue;
        const next = routes.get(target.pathname);
        if (next) {
          const anchor = decodeURIComponent(target.hash.slice(1));
          link.setAttribute('href', '#' + (next.anchors.get(anchor) || next.id));
        } else if (canonical) {
          link.setAttribute('href', new URL(target.pathname + target.search + target.hash, canonical).href);
        } else {
          link.removeAttribute('href');
        }
      }
      for (const image of chapter.main.querySelectorAll('img[src]')) {
        const target = new URL(image.getAttribute('src'), chapter.url);
        if (target.origin !== origin) throw new Error('Export requires a local copy of image ' + target.href);
        const assetPath = target.pathname.slice(1);
        assetPaths.push(assetPath);
        image.setAttribute('src', assetPath);
        image.removeAttribute('srcset');
        image.removeAttribute('loading');
      }
      for (const source of chapter.main.querySelectorAll('picture source')) source.remove();
      for (const details of chapter.main.querySelectorAll('details')) details.open = true;
      const section = output.createElement('section');
      section.className = 'print-chapter';
      section.append(...chapter.main.childNodes);
      output.body.append(section);
    }
    if (format === 'pdf') {
      const cover = output.createElement('header');
      cover.className = 'print-cover';
      const title = output.createElement('div');
      title.className = 'print-book-title';
      title.textContent = config.title;
      cover.append(title);
      if (config.author) {
        const author = output.createElement('p');
        author.textContent = config.author;
        cover.append(author);
      }
      const toc = output.createElement('ol');
      for (const chapter of parsed) {
        const item = output.createElement('li');
        const link = output.createElement('a');
        link.href = '#' + chapter.id;
        link.textContent = chapter.title;
        item.append(link);
        toc.append(item);
      }
      cover.append(toc);
      output.body.prepend(cover);
    }
    return { html: '<!doctype html>' + output.documentElement.outerHTML, lang: output.documentElement.lang, assetPaths };
  }, { chapters, config, canonical, chapterRoot, format });

  for (const assetPath of new Set(book.assetPaths)) {
    const path = resolve(root, decodeURIComponent(assetPath));
    if (!path.startsWith(root + sep)) throw new Error('Image outside publication: ' + assetPath);
    await readFile(path);
  }
  const temporary = resolve(scratch, 'book.' + format);
  if (format === 'pdf') {
    server = await serveDirectory(root);
    const printUrl = new URL('__folio_print__', server.base).href;
    await page.route('**/*', request => {
      const url = request.request().url();
      if (url === printUrl) return request.fulfill({ contentType: 'text/html; charset=utf-8', body: book.html });
      if (new URL(url).origin === server.base.origin) return request.continue();
      return request.abort();
    });
    await page.goto(printUrl);
    await page.addStyleTag({ path: fileURLToPath(new URL('./print.css', import.meta.url)) });
    await page.evaluate(async () => {
      await document.fonts.ready;
      await Promise.all([...document.images].map(image => image.decode()));
    });
    await page.pdf({ path: temporary, format: 'A4', preferCSSPageSize: true, tagged: true, outline: true });
  } else {
    const pandoc = process.env.FOLIO_PANDOC || 'pandoc';
    const actualVersion = execFileSync(pandoc, ['--version'], { encoding: 'utf8' }).split('\n')[0];
    if (actualVersion !== 'pandoc 3.8.3') throw new Error('EPUB export requires Pandoc 3.8.3');
    const input = resolve(scratch, 'book.html');
    await writeFile(input, book.html, 'utf8');
    const args = [
      '--from=html', '--to=epub3', '--split-level=1', '--toc-depth=2', '--syntax-highlighting=none',
      '--metadata=title:' + config.title, '--metadata=lang:' + book.lang,
      '--resource-path=' + root, '--output=' + temporary,
    ];
    if (config.author) args.push('--metadata=author:' + config.author);
    execFileSync(pandoc, [...args, input], { cwd: root, stdio: 'inherit' });
  }
  await copyFile(temporary, result, constants.COPYFILE_EXCL);
  console.log('Exported ' + result);
} finally {
  server?.close();
  await browser?.close();
  await rm(scratch, { recursive: true, force: true });
}
