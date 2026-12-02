const databaseName = 'wargame-broodwar';
const storeName = 'assets';
const prefix = '/api/broodwar/files/';

function openCache() {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open(databaseName, 1);
    request.onupgradeneeded = () => request.result.createObjectStore(storeName);
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
    request.onblocked = () => reject(new Error('The Brood War cache is open in another tab.'));
  });
}

function cacheRequest(db, mode, action) {
  return new Promise((resolve, reject) => {
    const tx = db.transaction(storeName, mode);
    const request = action(tx.objectStore(storeName));
    tx.oncomplete = () => resolve(request.result);
    tx.onabort = () => reject(tx.error);
  });
}

const classic = ['patch_rt.mpq', 'broodat.mpq', 'stardat.mpq'];
const discs = ['broodwar.mpq', 'starcraft.mpq'];

export function pickArchives(entries, useDiscMaps) {
  const byName = new Map(entries.map(entry => [entry.name.toLowerCase(), entry]));
  const hasClassic = classic.slice(1).every(name => byName.has(name));
  // Keep the much larger CD archives out of the first sync when loose maps
  // and the classic install archives are available.
  const names = hasClassic && !useDiscMaps ? classic : [...classic, ...discs];
  const ordered = names.map(name => byName.get(name)).filter(Boolean);
  return ordered.length ? ordered : entries;
}

async function download(entry, advance) {
  const path = entry.path || entry.name;
  const url = prefix + path.split('/').map(encodeURIComponent).join('/');
  const response = await fetch(url);
  if (!response.ok || !response.body) throw new Error(`Could not download ${entry.name}.`);
  let size = 0;
  const stream = response.body.pipeThrough(new TransformStream({
    transform(chunk, controller) {
      size += chunk.length;
      if (size > entry.size) throw new Error(`${entry.name} changed during sync. Try again.`);
      advance(chunk.length);
      controller.enqueue(chunk);
    },
  }));
  const blob = await new Response(stream).blob();
  if (blob.size !== entry.size) throw new Error(`${entry.name} changed during sync. Try again.`);
  return blob;
}

export async function syncAssets(progress, { manifestUrl = '/api/broodwar/manifest', onBundled = () => {} } = {}) {
  const response = await fetch(manifestUrl);
  if (!response.ok) throw new Error('Could not read the game files on this server.');
  const manifest = await response.json();
  if (!manifest.available) return null;

  const archives = pickArchives(manifest.mpqs, !manifest.maps.length);
  const bundled = manifest.bundled === true;
  if (bundled) onBundled();
  const entries = [...archives, ...manifest.maps];
  const total = entries.reduce((sum, entry) => sum + entry.size, 0);
  let loaded = 0;
  let transferred = false;
  let cacheAvailable = true;
  const db = bundled ? null : await openCache().catch(() => { cacheAvailable = false; });
  const files = new Map();
  try {
    for (const entry of entries) {
      const path = entry.path || entry.name;
      const advance = bytes => {
        loaded += bytes;
        progress(loaded, total, entry.name);
      };
      const cached = db && await cacheRequest(db, 'readonly', store => store.get(path)).catch(() => null);
      if (cached?.blob.size === entry.size && cached.mtimeMs === entry.mtimeMs) {
        files.set(path, cached.blob);
        advance(entry.size);
        continue;
      }
      transferred = true;
      advance(0);
      const blob = await download(entry, advance);
      files.set(path, blob);
      if (db) {
        await cacheRequest(db, 'readwrite', store => store.put({ blob, mtimeMs: entry.mtimeMs }, path))
          .catch(() => { cacheAvailable = false; });
      }
    }
    return {
      archives: archives.map(({ name }) => files.get(name)),
      maps: manifest.maps.map(({ name, path }) => ({ name, blob: files.get(path) })),
      status: bundled ? 'Bundled game files ready' :
        cacheAvailable ? (transferred ? 'Game files saved on this device' : 'Game files loaded from this device') :
        'Game files ready. Device storage is unavailable.',
    };
  } finally {
    db?.close();
  }
}

export function uploadedAssets(files) {
  const entries = [...files];
  return {
    archives: pickArchives(entries.filter(file => /\.mpq$/i.test(file.name)), true),
    maps: entries.filter(file => /\.sc[mx]$/i.test(file.name)).map(file => ({ name: file.name, blob: file })),
    status: 'Local game files ready',
  };
}
