import { copyFile, mkdir, writeFile } from 'node:fs/promises';
import { userInfo } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { broodWarDirectory, broodWarManifest } from '../server/broodwar.js';
import { pickArchives } from '../server/broodwar/assets.js';

const web = fileURLToPath(new URL('../server/broodwar/', import.meta.url));
const webFiles = [
  'index.html', 'broodwar.js', 'broodwar.css', 'assets.js', 'engine-worker.js',
  'manifest.webmanifest', 'wasm/openbw.js', 'wasm/openbw.wasm',
];

export async function stageBroodWar(destination, mpqDir) {
  const root = await broodWarDirectory(mpqDir) ??
    (!mpqDir ? await broodWarDirectory(undefined, userInfo().homedir) : null);
  if (!root) throw new Error('Set BW_MPQ_DIR or put your Brood War archives in ~/bw-mpq or ~/sc-mpq.');
  const { available, mpqs, maps } = await broodWarManifest(root);
  const archives = pickArchives(mpqs, !maps.length);
  const names = new Set(archives.map(entry => entry.name.toLowerCase()));
  for (const name of ['stardat.mpq', 'broodat.mpq', 'patch_rt.mpq']) {
    if (!names.has(name)) throw new Error(`Could not find ${name} in ${root}.`);
  }
  if (!maps.length && !names.has('broodwar.mpq') && !names.has('starcraft.mpq')) {
    throw new Error(`Add loose melee maps or a Brood War or StarCraft disc archive to ${root}.`);
  }

  for (const file of webFiles) {
    const target = join(destination, file);
    await mkdir(dirname(target), { recursive: true });
    await copyFile(join(web, file), target);
  }
  for (const entry of [...archives, ...maps]) {
    const file = entry.path || entry.name;
    const target = join(destination, 'files', file);
    await mkdir(dirname(target), { recursive: true });
    await copyFile(join(root, file), target);
  }
  await writeFile(join(destination, 'manifest.json'),
    JSON.stringify({ bundled: true, available, mpqs: archives, maps }) + '\n');
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  await stageBroodWar(process.argv[2], process.env.BW_MPQ_DIR);
}
