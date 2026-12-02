let engine, battlefield, minimap, battleContext, mapContext;
let timer, lastTick, elapsed, lastDraw, lastStatus;
let speed = 1;
let active = false;
let muted = false;
let mapWidth, mapHeight;
const sounds = new Map();
let soundId = 0;

function message(type, payload = {}) {
  postMessage({ type, ...payload });
}

function paint(context, width, height, words) {
  const bytes = new Uint8ClampedArray(words.buffer, words.byteOffset, words.byteLength);
  context.putImageData(new ImageData(bytes, width, height), 0, 0);
}

function notice(text) {
  if (text) message('notice', { text });
}

function showError(error) {
  const explanation = typeof error === 'number' && engine?.getExceptionMessage
    ? engine.getExceptionMessage(error)[1]
    : error.message || String(error);
  stop();
  message('error', { text: explanation });
}

function publish() {
  const state = engine.state();
  message('state', { state });
  if (state.result) speed = 0;
}

function tick() {
  try {
    const now = performance.now();
    elapsed += Math.min(100, now - lastTick) * speed;
    lastTick = now;
    while (elapsed >= 42) {
      notice(engine.nextFrame());
      elapsed -= 42;
    }
    if (now - lastDraw >= 28) {
      paint(battleContext, battlefield.width, battlefield.height, engine.render());
      paint(mapContext, mapWidth, mapHeight, engine.minimap());
      lastDraw = now;
    }
    if (now - lastStatus >= 180) {
      publish();
      lastStatus = now;
    }
  } catch (error) {
    showError(error);
  }
}

function stop() {
  clearInterval(timer);
  if (active) engine.endMatch();
  active = false;
  sounds.clear();
  message('silence');
}

function resize(width, height) {
  battlefield.width = width;
  battlefield.height = height;
  if (active) engine.resize(width, height);
}

async function initialize(data) {
  let factory;
  try {
    const module = await import('./wasm/openbw.js');
    factory = module.default;
  } catch {
    throw new Error('OpenBW is missing on this server. Run tools/build_openbw_wasm.sh on the server.');
  }
  engine = await factory({
    playSound(channel, view, volume, pan) {
      if (muted) return;
      const id = ++soundId;
      sounds.set(channel, id);
      const bytes = view.slice().buffer;
      postMessage({ type: 'sound', channel, id, bytes, volume, pan }, [bytes]);
    },
    isSoundPlaying: channel => sounds.has(channel),
    stopSound(channel) {
      sounds.delete(channel);
      message('stop-sound', { channel });
    },
  });
  battlefield = data.battlefield;
  minimap = data.minimap;
  battleContext = battlefield.getContext('2d', { alpha: false });
  mapContext = minimap.getContext('2d', { alpha: false });
  const archiveFiles = data.archives.map((data, i) => ({ name: `archive-${i}.mpq`, data }));
  const mapFiles = data.maps.map(({ blob }, i) => ({ name: `map-${i}.scx`, data: blob }));
  const { FS, WORKERFS } = engine;
  FS.mkdir('/game-files');
  // WORKERFS reads Blob slices synchronously on demand instead of copying
  // the full MPQs into WASM linear memory.
  FS.mount(WORKERFS, { blobs: [...archiveFiles, ...mapFiles] }, '/game-files');
  const error = engine.initArchives(archiveFiles.map(file => `/game-files/${file.name}`));
  if (error) throw new Error(error);
  message('ready', { bundledMaps: engine.archiveMaps() });
}

function start(data) {
  stop();
  resize(data.width, data.height);
  const path = data.bundled ? data.map : `/game-files/map-${data.map}.scx`;
  const error = engine.startMatch(path, data.bundled, data.player, data.enemy,
    data.seed, data.width, data.height);
  if (error) throw new Error(error);
  active = true;
  engine.setMuted(muted);
  const state = engine.state();
  mapWidth = minimap.width = state.mapWidth;
  mapHeight = minimap.height = state.mapHeight;
  speed = 1;
  elapsed = lastDraw = lastStatus = 0;
  lastTick = performance.now();
  message('started', { state });
  tick();
  if (active) timer = setInterval(tick, 16);
}

addEventListener('message', async ({ data }) => {
  try {
    if (data.type === 'init') return await initialize(data);
    if (data.type === 'start') return start(data);
    if (data.type === 'stop') return stop();
    if (data.type === 'sound-ended') {
      if (sounds.get(data.channel) === data.id) sounds.delete(data.channel);
      return;
    }
    if (data.type === 'mute') {
      muted = data.muted;
      if (active) engine.setMuted(muted);
      return;
    }
    if (!active) return;
    if (data.type === 'resize') resize(data.width, data.height);
    if (data.type === 'speed') speed = data.speed;
    if (data.type === 'pan') engine.pan(data.dx, data.dy);
    if (data.type === 'center') engine.center(data.x * mapWidth * 32, data.y * mapHeight * 32);
    if (data.type === 'preview') engine.preview(data.x, data.y);
    if (data.type === 'tap') notice(engine.tap(data.x, data.y, data.sameType, data.command));
    if (data.type === 'box') engine.box(data.x, data.y, data.toX, data.toY);
    if (data.type === 'activate') notice(engine.activate(data.slot));
    if (['tap', 'box', 'activate'].includes(data.type)) publish();
  } catch (error) {
    showError(error);
  }
});
