import { constants } from 'node:fs';
import { open, readdir, realpath, stat } from 'node:fs/promises';
import { homedir } from 'node:os';
import { extname, isAbsolute, join, relative, sep } from 'node:path';
import { pipeline } from 'node:stream/promises';
import { fileURLToPath } from 'node:url';

const client = fileURLToPath(new URL('./broodwar/', import.meta.url));
const filesPrefix = '/api/broodwar/files/';
const mapExtensions = new Set(['.scm', '.scx']);
const staticFiles = new Map([
  ['', ['index.html', 'text/html; charset=utf-8']],
  ['broodwar.js', ['broodwar.js', 'text/javascript; charset=utf-8']],
  ['engine-worker.js', ['engine-worker.js', 'text/javascript; charset=utf-8']],
  ['assets.js', ['assets.js', 'text/javascript; charset=utf-8']],
  ['broodwar.css', ['broodwar.css', 'text/css; charset=utf-8']],
  ['manifest.webmanifest', ['manifest.webmanifest', 'application/manifest+json']],
  ['wasm/openbw.js', ['wasm/openbw.js', 'text/javascript; charset=utf-8']],
  ['wasm/openbw.wasm', ['wasm/openbw.wasm', 'application/wasm']],
]);

export async function broodWarDirectory(override, home = homedir()) {
  for (const candidate of override ? [override] : [join(home, 'bw-mpq'), join(home, 'sc-mpq')]) {
    try {
      const root = await realpath(candidate);
      if ((await stat(root)).isDirectory()) return root;
    } catch (error) {
      if (!['ENOENT', 'ENOTDIR'].includes(error.code)) throw error;
    }
  }
  return null;
}

function inside(root, path) {
  const rel = relative(root, path);
  return rel !== '..' && !rel.startsWith('..' + sep) && !isAbsolute(rel);
}

function assetPath(value) {
  const parts = value.split('/');
  const name = parts.at(-1);
  if (parts.length > 2 || (parts.length === 2 && parts[0] !== 'maps')) return null;
  if (parts.some(part => !part || part.startsWith('.') || /[\\\x00-\x1f\x7f]/.test(part))) return null;
  const extension = extname(name).toLowerCase();
  if (mapExtensions.has(extension) || (parts.length === 1 && extension === '.mpq')) return parts;
  return null;
}

async function assetInfo(root, parts) {
  try {
    const path = await realpath(join(root, ...parts));
    if (!inside(root, path) || extname(path).toLowerCase() !== extname(parts.at(-1)).toLowerCase()) return null;
    const info = await stat(path);
    return info.isFile() ? { path, info } : null;
  } catch (error) {
    if (['ENOENT', 'ENOTDIR', 'ELOOP'].includes(error.code)) return null;
    throw error;
  }
}

export async function broodWarManifest(root) {
  const mpqs = [], maps = [];
  const scan = async prefix => {
    let entries;
    try {
      const directory = await realpath(join(root, prefix));
      if (!inside(root, directory)) return;
      entries = await readdir(directory);
    } catch (error) {
      if (['ENOENT', 'ENOTDIR', 'ELOOP'].includes(error.code)) return;
      throw error;
    }
    for (const name of entries.sort()) {
      const path = prefix + name;
      const parts = assetPath(path);
      const asset = parts && await assetInfo(root, parts);
      if (!asset) continue;
      const { size, mtimeMs } = asset.info;
      if (extname(name).toLowerCase() === '.mpq') mpqs.push({ name, size, mtimeMs });
      else maps.push({ name, path, size, mtimeMs });
    }
  };
  if (root) {
    await scan('');
    await scan('maps/');
  }
  return { available: mpqs.length > 0, mpqs, maps };
}

function json(response, status, body) {
  response.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
    'Cross-Origin-Resource-Policy': 'same-origin',
  });
  response.end(JSON.stringify(body));
}

async function sendFile(request, response, path, contentType, verified) {
  let file;
  try {
    file = await open(path, constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
    const info = await file.stat();
    if (!info.isFile() || (verified && (verified.dev !== info.dev || verified.ino !== info.ino))) {
      return json(response, 404, { error: 'not_found' });
    }
    const etag = `"${info.size.toString(16)}-${info.mtimeMs.toString(16)}"`;
    const headers = {
      'Content-Type': contentType,
      'Cache-Control': verified ? 'private, no-store' : 'no-cache',
      'Cross-Origin-Resource-Policy': 'same-origin',
      'X-Content-Type-Options': 'nosniff',
      ETag: etag,
    };
    if (request.headers['if-none-match'] === etag) {
      response.writeHead(304, headers).end();
    } else {
      response.writeHead(200, { ...headers, 'Content-Length': info.size });
      if (request.method === 'HEAD') response.end();
      // The server's request timeout covers receipt of the request, not this response.
      else await pipeline(file.createReadStream({ autoClose: false }), response);
    }
  } catch (error) {
    if (!response.destroyed && !response.headersSent) {
      if (['ENOENT', 'ENOTDIR', 'ELOOP'].includes(error.code)) json(response, 404, { error: 'not_found' });
      else throw error;
    }
  } finally {
    await file?.close();
  }
}

export function isBroodWarRequest(path) {
  return path === '/broodwar' || path.startsWith('/broodwar/') ||
    path === '/api/broodwar/manifest' || path.startsWith(filesPrefix);
}

export async function serveBroodWar(request, response, path, mpqDir) {
  if (!['GET', 'HEAD'].includes(request.method)) {
    response.setHeader('Allow', 'GET, HEAD');
    return json(response, 405, { error: 'method_not_allowed' });
  }
  try {
    if (path === '/broodwar') return response.writeHead(308, { Location: '/broodwar/' }).end();
    if (path.startsWith('/broodwar/')) {
      const entry = staticFiles.get(path.slice('/broodwar/'.length));
      if (!entry) return json(response, 404, { error: 'not_found' });
      return await sendFile(request, response, join(client, entry[0]), entry[1]);
    }
    const root = await broodWarDirectory(mpqDir);
    if (path === '/api/broodwar/manifest') return json(response, 200, await broodWarManifest(root));

    let decoded;
    try {
      decoded = decodeURIComponent(path.slice(filesPrefix.length));
    } catch {
      return json(response, 400, { error: 'invalid_path' });
    }
    const parts = assetPath(decoded);
    const asset = root && parts && await assetInfo(root, parts);
    if (!asset) return json(response, 404, { error: 'not_found' });
    return await sendFile(request, response, asset.path, 'application/octet-stream', asset.info);
  } catch (error) {
    console.error('Brood War request failed:', error.code ?? error.name);
    if (!response.headersSent && !response.destroyed) json(response, 500, { error: 'broodwar_files_unavailable' });
    else response.destroy();
  }
}
