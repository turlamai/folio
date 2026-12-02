import assert from 'node:assert/strict';
import { mkdir } from 'node:fs/promises';
import { resolve } from 'node:path';
import { chromium } from 'playwright';
import { serveDirectory } from '../tools/static-server.mjs';

const [source, review] = process.argv.slice(2);
if (!source || !review) throw new Error('Usage: node test/site.mjs SITE_DIR SCREENSHOT_DIR');
const server = await serveDirectory(source);
let browser;

try {
  browser = await chromium.launch({
    headless: true,
    ...(process.env.FOLIO_CHROMIUM_CHANNEL ? { channel: process.env.FOLIO_CHROMIUM_CHANNEL } : {}),
  });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 }, locale: 'zh-CN' });
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  assert.ok((await page.goto(server.base.href)).ok());
  await page.getByRole('heading', { level: 1, name: '把技术手稿出版成书' }).waitFor();
  await page.evaluate(() => document.fonts.ready);
  assert.match(await page.locator('[data-docs]').first().getAttribute('href'), /README[.]zh-CN[.]md$/);
  await mkdir(review, { recursive: true });
  await page.screenshot({ path: resolve(review, 'folio-home-1440-light.png'), animations: 'disabled' });
  await page.locator('.kit-lang-btn').click();
  await page.locator('[data-kit-lang=en]').click();
  await page.getByRole('heading', { level: 1, name: 'Publish your technical manuscript' }).waitFor();
  assert.match(await page.locator('[data-docs]').first().getAttribute('href'), /README[.]md$/);
  await page.locator('.kit-theme-toggle').click();
  assert.equal(await page.locator('html').getAttribute('data-theme'), 'dark');
  await page.setViewportSize({ width: 390, height: 844 });
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
  await page.screenshot({ path: resolve(review, 'folio-home-390-dark.png'), animations: 'disabled' });
  await page.getByRole('link', { name: 'Read the sample' }).click();
  await page.locator('#book-toc a').first().click();
  await page.locator('.reader-search-trigger').click();
  await page.locator('#book-search').fill('string-append');
  assert.ok(await page.locator('.reader-results a').count());
  assert.deepEqual(errors, []);
  console.log('Folio product home passed language, theme, layout and demo checks.');
} finally {
  await browser?.close();
  server.close();
}
