import assert from 'node:assert/strict';
import { once } from 'node:events';
import { mkdir, mkdtemp, rm, symlink, writeFile } from 'node:fs/promises';
import { get } from 'node:http';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { broodWarDirectory } from '../broodwar.js';
import { createLobbyServer } from '../index.js';

async function directory(t) {
  const root = await mkdtemp(join(tmpdir(), 'broodwar-test-'));
  t.after(() => rm(root, { recursive: true, force: true }));
  return root;
}

async function listen(t, mpqDir) {
  const { server, close } = createLobbyServer({ mpqDir });
  t.after(close);
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  return `http://127.0.0.1:${server.address().port}`;
}

function statusOf(base, path) {
  const url = new URL(base);
  return new Promise((resolve, reject) => {
    get({ hostname: url.hostname, port: url.port, path }, response => {
      response.resume();
      resolve(response.statusCode);
    }).on('error', reject);
  });
}

test('Brood War prefers bw-mpq, falls back to sc-mpq, and honors an explicit directory', async t => {
  const home = await directory(t);
  assert.equal(await broodWarDirectory(undefined, home), null);
  const fallback = join(home, 'sc-mpq');
  await mkdir(fallback);
  assert.equal(await broodWarDirectory(undefined, home), fallback);
  const preferred = join(home, 'bw-mpq');
  await mkdir(preferred);
  assert.equal(await broodWarDirectory(undefined, home), preferred);
  assert.equal(await broodWarDirectory(fallback, home), fallback);
  assert.equal(await broodWarDirectory(join(home, 'missing'), home), null);
});

test('Brood War serves the landscape client and an empty manifest without game files', async t => {
  const root = await directory(t);
  const base = await listen(t, join(root, 'missing'));
  const response = await fetch(base + '/broodwar', { redirect: 'manual' });
  assert.equal(response.status, 308);
  assert.equal(response.headers.get('location'), '/broodwar/');
  const page = await fetch(base + '/broodwar/');
  assert.match(await page.text(), /Start Skirmish/);
  const manifest = await fetch(base + '/broodwar/manifest.webmanifest');
  assert.equal((await manifest.json()).orientation, 'landscape');
  const assets = await fetch(base + '/api/broodwar/manifest');
  assert.deepEqual(await assets.json(), { available: false, mpqs: [], maps: [] });
});

test('Brood War lists and streams only supported files contained in the game directory', async t => {
  const root = await directory(t);
  const game = join(root, 'game');
  const maps = join(game, 'maps');
  await mkdir(maps, { recursive: true });
  await Promise.all([
    writeFile(join(game, 'StarDat.MPQ'), 'archive bytes'),
    writeFile(join(game, 'Home Map.SCM'), 'map bytes'),
    writeFile(join(maps, 'Test #2.scx'), 'expansion map bytes'),
    writeFile(join(game, 'ignore.txt'), 'ignored'),
    writeFile(join(root, 'outside.mpq'), 'outside'),
  ]);
  await symlink(join(root, 'outside.mpq'), join(game, 'escape.mpq'));
  await symlink(join(game, 'ignore.txt'), join(game, 'wrong-format.mpq'));
  const base = await listen(t, game);
  const response = await fetch(base + '/api/broodwar/manifest');
  assert.equal(response.status, 200);
  const { available, mpqs, maps: listedMaps } = await response.json();
  assert.equal(available, true);
  assert.deepEqual(mpqs.map(({ name, size }) => [name, size]), [['StarDat.MPQ', 13]]);
  assert.ok(mpqs[0].mtimeMs > 0);
  assert.deepEqual(listedMaps.map(({ name, path }) => [name, path]), [
    ['Home Map.SCM', 'Home Map.SCM'],
    ['Test #2.scx', 'maps/Test #2.scx'],
  ]);
  const url = base + '/api/broodwar/files/StarDat.MPQ';
  const file = await fetch(url);
  assert.equal(file.headers.get('content-length'), '13');
  assert.match(file.headers.get('cache-control'), /private/);
  assert.equal(await file.text(), 'archive bytes');
  const cached = await fetch(url, { headers: { 'If-None-Match': file.headers.get('etag') } });
  assert.equal(cached.status, 304);
  const map = await fetch(base + '/api/broodwar/files/maps/Test%20%232.scx');
  assert.equal(await map.text(), 'expansion map bytes');
  for (const path of ['../outside.mpq', '%2e%2e/outside.mpq', 'maps%2f..%2fStarDat.MPQ',
    'maps%5c..%5cStarDat.MPQ', 'escape.mpq', 'wrong-format.mpq', 'ignore.txt', 'StarDat.MPQ%00']) {
    assert.equal(await statusOf(base, '/api/broodwar/files/' + path), 404, path);
  }

  await rm(maps, { recursive: true });
  await writeFile(join(root, 'Outside.scx'), 'outside map');
  await symlink(root, maps, 'dir');
  const refreshed = await fetch(base + '/api/broodwar/manifest');
  assert.deepEqual((await refreshed.json()).maps.map(({ path }) => path), ['Home Map.SCM']);
  assert.equal(await statusOf(base, '/api/broodwar/files/maps/Outside.scx'), 404);
});
