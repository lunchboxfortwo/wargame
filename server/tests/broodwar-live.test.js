import assert from 'node:assert/strict';
import { once } from 'node:events';
import { existsSync } from 'node:fs';
import { userInfo } from 'node:os';
import test from 'node:test';
import { broodWarDirectory } from '../broodwar.js';
import { createLobbyServer } from '../index.js';

const viewport = { width: 844, height: 390 };
const hostChrome = '/opt/google/chrome/chrome';
const executablePath = process.env.BW_CHROMIUM ?? (existsSync(hostChrome) ? hostChrome : undefined);

async function waitForText(page, selector, pattern, timeout = 10_000) {
  try {
    await page.waitForFunction(
      ({ selector, pattern }) => new RegExp(pattern).test(document.querySelector(selector).textContent),
      { selector, pattern: pattern.source }, { timeout });
  } catch (error) {
    const observed = await page.locator(selector).textContent();
    const status = await page.locator('#sync-status').textContent();
    throw new Error(`${selector} did not match ${pattern}. Saw "${observed}". Setup status "${status}".`, { cause: error });
  }
}

async function drag(session, from, to) {
  await session.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [from] });
  for (let step = 1; step <= 6; step++) {
    const point = { x: from.x + (to.x - from.x) * step / 6, y: from.y + (to.y - from.y) * step / 6 };
    await session.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: [point] });
  }
  await session.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
}

async function pixels(page, clip) {
  const screenshot = await page.screenshot({ clip, scale: 'css' });
  return page.evaluate(async bytes => {
    const bitmap = await createImageBitmap(new Blob([Uint8Array.from(bytes)], { type: 'image/png' }));
    const canvas = document.createElement('canvas');
    canvas.width = bitmap.width;
    canvas.height = bitmap.height;
    const context = canvas.getContext('2d');
    context.drawImage(bitmap, 0, 0);
    bitmap.close();
    const rgba = context.getImageData(0, 0, canvas.width, canvas.height).data;
    const unique = new Set();
    for (let i = 0; i < rgba.length; i += 4) unique.add(rgba[i] << 16 | rgba[i + 1] << 8 | rgba[i + 2]);
    return { unique: unique.size, sample: Array.from(rgba.filter((_, i) => i % 1024 < 3)) };
  }, Array.from(screenshot));
}

test('Brood War syncs its host MPQs and plays a skirmish with landscape touch controls', {
  timeout: 120_000,
}, async t => {
  const mpqDir = process.env.BW_MPQ_DIR;
  const engineBuilt = ['openbw.js', 'openbw.wasm'].every(file =>
    existsSync(new URL(`../broodwar/wasm/${file}`, import.meta.url)));
  if (!engineBuilt) {
    const instruction = 'Run bash tools/build_openbw_wasm.sh from the repository root first.';
    if (mpqDir) assert.fail(`BW_MPQ_DIR is set but the local OpenBW engine is missing. ${instruction}`);
    return t.skip(`Local OpenBW engine is missing. ${instruction}`);
  }
  const root = await broodWarDirectory(mpqDir, userInfo().homedir);
  if (!root) return t.skip('No BW_MPQ_DIR, bw-mpq, or sc-mpq directory');

  const { chromium } = await import('playwright-core');
  const { server, close } = createLobbyServer({ mpqDir: root });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(close);
  const browser = await chromium.launch({ executablePath });
  t.after(() => browser.close());
  const context = await browser.newContext({ viewport, isMobile: true, hasTouch: true, deviceScaleFactor: 2 });
  const page = await context.newPage();
  const session = await context.newCDPSession(page);
  const errors = [];
  const downloads = [];
  let manifestRequests = 0;
  page.on('pageerror', error => errors.push(error.message));
  page.on('request', request => {
    const { pathname } = new URL(request.url());
    if (pathname === '/api/broodwar/manifest') manifestRequests++;
    if (pathname.startsWith('/api/broodwar/files/')) downloads.push(pathname);
  });

  // Keep the same starts and starting camera across runs on the host test map.
  await page.addInitScript(() => {
    Object.defineProperty(crypto, 'getRandomValues', {
      value: array => { array[0] = 42; return array; },
    });
    window.startedSounds = 0;
    const start = AudioBufferSourceNode.prototype.start;
    AudioBufferSourceNode.prototype.start = function (...args) {
      window.startedSounds++;
      return start.apply(this, args);
    };
  });
  await page.route('**/wasm/openbw.wasm', route => route.fulfill({ status: 404 }), { times: 1 });
  await page.goto(`http://127.0.0.1:${server.address().port}/broodwar/`);
  await waitForText(page, '#sync-status', /OpenBW is missing.*build_openbw_wasm\.sh/);
  assert.equal(manifestRequests, 0, 'Check the engine before looking up game files');
  assert.deepEqual(downloads, []);
  await page.getByRole('button', { name: 'Retry' }).tap();
  await waitForText(page, '#sync-status', /Game files saved on this device/, 60_000);
  assert.ok(downloads.some(path => /stardat\.mpq$/i.test(path)));
  assert.ok(downloads.some(path => /broodat\.mpq$/i.test(path)));
  assert.ok(downloads.some(path => /ICCup%20Python%201\.3\.scx$/i.test(path)));
  const cached = await page.evaluate(() => new Promise((resolve, reject) => {
    const request = indexedDB.open('wargame-broodwar', 1);
    request.onsuccess = () => {
      const db = request.result;
      const records = db.transaction('assets').objectStore('assets').getAll();
      records.onsuccess = () => { resolve(records.result.map(record => record.blob.size)); db.close(); };
      records.onerror = () => reject(records.error);
    };
    request.onerror = () => reject(request.error);
  }));
  assert.equal(cached.length, downloads.length);
  assert.ok(cached.every(size => size > 0));
  downloads.length = 0;
  await page.reload();
  await waitForText(page, '#sync-status', /Game files loaded from this device/);
  assert.deepEqual(downloads, []);
  await page.locator('#maps').selectOption({ label: 'ICCup Python 1.3' });
  await page.locator('#start').tap();
  await waitForText(page, '#supply', /^4\/10$/);
  await page.locator('#battlefield').waitFor({ state: 'visible' });
  const terrain = { x: 310, y: 100, width: 185, height: 190 };
  const map = { x: 8, y: 266, width: 116, height: 116 };
  let base;
  for (let attempt = 0; attempt < 20; attempt++) {
    base = await pixels(page, terrain);
    if (base.unique > 100) break;
  }
  assert.ok(base.unique > 100, 'Skirmish must render the real terrain and base');
  assert.ok((await pixels(page, map)).unique > 10, 'The minimap must render live terrain and units');

  const emptyTerrain = { x: 215, y: 125, width: 85, height: 75 };
  const beforePan = await pixels(page, emptyTerrain);
  await drag(session, { x: 470, y: 99 }, { x: 620, y: 99 });
  assert.notDeepEqual((await pixels(page, emptyTerrain)).sample, beforePan.sample, 'Touch drag must pan the battlefield');
  await drag(session, { x: 32, y: 350 }, { x: 36, y: 352 });
  assert.ok((await pixels(page, terrain)).unique < 4, 'Minimap drag must jump to new, unexplored terrain');
  await page.touchscreen.tap(84, 274);
  assert.ok((await pixels(page, terrain)).unique > 100, 'Minimap tap must return to the starting base');

  // The minimap jump is at tile resolution. Pan back to the exact starting
  // camera for the map-specific touch coordinates used below.
  await page.locator('#menu').tap();
  await page.locator('#quit').tap();
  await page.locator('#start').tap();
  await page.locator('#battlefield').waitFor({ state: 'visible' });
  await waitForText(page, '#supply', /^4\/10$/);
  await page.touchscreen.tap(420, 190);
  await waitForText(page, '#selection', /Command Center/);
  const training = page.locator('#card button').filter({ hasText: /SCV/ });
  await training.tap();
  await waitForText(page, '#minerals', /^0$/);
  await waitForText(page, '#production-label', /SCV/);
  await page.locator('#speed').selectOption('4');
  await waitForText(page, '#supply', /^5\/10$/);

  await page.touchscreen.tap(371, 250);
  await waitForText(page, '#selection', /SCV/);
  await page.touchscreen.tap(371, 250);
  await waitForText(page, '#selection', /[45] selected/);
  await page.waitForFunction(() => window.startedSounds > 0);
  await page.touchscreen.tap(420, 190);
  await waitForText(page, '#selection', /Command Center/);
  await page.locator('#box-mode').tap();
  await drag(session, { x: 334, y: 228 }, { x: 549, y: 292 });
  await waitForText(page, '#selection', /[45] selected/);
  await page.locator('#box-mode').tap();
  await page.touchscreen.tap(642, 159);
  await page.waitForFunction(() => Number(document.querySelector('#minerals').textContent) >= 100);

  await page.getByRole('button', { name: 'BUILD', exact: true }).tap();
  await page.locator('#card button').filter({ hasText: /Supply Depot/ }).tap();
  await waitForText(page, '#target-hint', /Supply Depot/);
  await page.touchscreen.tap(420, 190);
  await page.getByRole('button', { name: 'Place here', exact: true }).tap();
  await waitForText(page, '#toast', /Cannot build there/);
  await page.touchscreen.tap(272, 276);
  await page.getByRole('button', { name: 'Place here', exact: true }).tap();
  await waitForText(page, '#supply', /^5\/18$/, 25_000);
  if (process.env.BW_SCREENSHOT) await page.screenshot({ path: process.env.BW_SCREENSHOT, scale: 'css' });
  assert.ok(await page.locator('#game').isVisible());

  // An unreadable archive sends the player to Retry after the worker has
  // taken control of the canvases. Retry replaces both canvases.
  const brokenArchive = 'Invalid archive';
  await page.route('**/api/broodwar/files/Broken.mpq', route => route.fulfill({ body: brokenArchive }), { times: 1 });
  await page.route('**/api/broodwar/manifest', route => route.fulfill({
    json: { available: true, mpqs: [{ name: 'Broken.mpq', size: brokenArchive.length, mtimeMs: 1 }], maps: [] },
  }), { times: 1 });
  await page.reload();
  await page.locator('#fallback').waitFor({ state: 'visible' });
  const previousMinimap = await page.locator('#minimap').elementHandle();
  await page.getByRole('button', { name: 'Retry' }).tap();
  await waitForText(page, '#sync-status', /Game files loaded from this device/);
  assert.equal(await previousMinimap.evaluate(canvas => canvas.isConnected), false);
  await page.locator('#maps').selectOption({ label: 'ICCup Python 1.3' });
  await page.locator('#start').tap();
  await page.locator('#minimap').waitFor({ state: 'visible' });
  const { width, height } = await page.locator('#minimap').boundingBox();
  assert.deepEqual({ width, height }, { width: 116, height: 116 });
  assert.deepEqual(errors, []);
});
