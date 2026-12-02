import { syncAssets, uploadedAssets } from './assets.js';

const $ = id => document.getElementById(id);
const selectionBox = $('selection-box');
const setup = $('setup');
const game = $('game');
const status = $('sync-status');
const progress = $('sync-progress');
const start = $('start');
const maps = $('maps');
const pause = $('pause');
const speed = $('speed');
const audio = $('audio');
const boxMode = $('box-mode');
const landscape = matchMedia('(orientation: landscape)');
const card = $('card');
const host = window.WargameHost;
let worker, audioContext, master;
let muted = false;
let gameState;
let mapOptions = [];
let localMaps = [];
let sourceStatus = '';
let syncInProgress = false;
let noticeTimer;
let cardKey = '';
let gesture;
let lastTap;
let pointerOnMap;
let viewWidth, viewHeight;

function post(type, values = {}, transfers = []) {
  worker?.postMessage({ type, ...values }, transfers);
}

function setStatus(text) {
  status.textContent = text;
}

function showNotice(text) {
  $('toast').textContent = text;
  $('toast').hidden = false;
  clearTimeout(noticeTimer);
  noticeTimer = setTimeout(() => { $('toast').hidden = true; }, 2200);
}

function showSetupError(text, useFallback = true) {
  setStatus(text);
  progress.hidden = true;
  $('retry').hidden = false;
  $('fallback').hidden = !useFallback;
}

function clearSetupError() {
  $('retry').hidden = true;
  $('fallback').hidden = true;
}

function openAudio() {
  if (muted || !window.AudioContext) return;
  if (!audioContext) {
    audioContext = new AudioContext();
    master = audioContext.createGain();
    master.connect(audioContext.destination);
  }
  audioContext.resume().catch(() => {});
}

const channels = new Map();

function stopSound(channel) {
  const item = channels.get(channel);
  channels.delete(channel);
  item?.source?.stop();
}

async function playSound({ channel, id, bytes, volume, pan }) {
  const ended = () => post('sound-ended', { channel, id });
  stopSound(channel);
  if (muted || audioContext?.state !== 'running') return ended();
  const token = {};
  channels.set(channel, token);
  try {
    const buffer = await audioContext.decodeAudioData(bytes);
    if (muted || channels.get(channel) !== token) {
      if (channels.get(channel) === token) channels.delete(channel);
      return ended();
    }
    const source = audioContext.createBufferSource();
    const level = audioContext.createGain();
    const stereo = audioContext.createStereoPanner();
    token.source = source;
    source.buffer = buffer;
    level.gain.value = volume / 128;
    stereo.pan.value = pan / 255;
    source.connect(level).connect(stereo).connect(master);
    source.onended = () => {
      if (channels.get(channel) === token) channels.delete(channel);
      source.disconnect();
      level.disconnect();
      stereo.disconnect();
      ended();
    };
    source.start();
  } catch {
    if (channels.get(channel) === token) channels.delete(channel);
    ended();
  }
}

function drawCard(state) {
  const buttons = state.card.map(item => ({ ...item, label: item.label || 'Ability' }));
  if (state.placing) buttons.unshift({ slot: -1, label: 'Place here', available: true });
  // The card stays in place while minerals change or workers return cargo.
  const key = JSON.stringify(buttons);
  if (key === cardKey) return;
  cardKey = key;
  const focused = card.contains(document.activeElement) ? document.activeElement.dataset.slot : undefined;
  card.replaceChildren();
  for (const item of buttons) {
    const button = document.createElement('button');
    button.type = 'button';
    button.dataset.slot = item.slot;
    button.setAttribute('aria-disabled', String(!item.available));
    button.textContent = item.label;
    if (item.minerals || item.gas) {
      const cost = document.createElement('small');
      cost.textContent = [item.minerals && `${item.minerals} M`, item.gas && `${item.gas} G`].filter(Boolean).join(' · ');
      button.append(cost);
    }
    card.append(button);
    if (button.dataset.slot === focused) button.focus({ preventScroll: true });
  }
}

function refresh(state) {
  gameState = state;
  $('minerals').textContent = state.minerals;
  $('gas').textContent = state.gas;
  $('supply').textContent = `${state.supply}/${state.capacity}`;
  $('selection').textContent = state.selectionCount > 1
    ? `${state.selectionCount} selected`
    : state.selected || 'No selection';
  const max = Math.max(state.mapWidth, state.mapHeight);
  currentMinimap.style.setProperty('--minimap-width', `${Math.max(44, Math.round(116 * state.mapWidth / max))}px`);
  currentMinimap.style.setProperty('--minimap-height', `${Math.max(44, Math.round(116 * state.mapHeight / max))}px`);
  const hint = $('target-hint');
  hint.hidden = !state.placing && !state.armed;
  hint.textContent = state.placing ? `${state.placing} · Tap a site` : 'Tap a target';
  $('production').hidden = !state.production;
  if (state.production) {
    $('production-label').textContent = state.queued > 1 ? `${state.production} · ${state.queued} queued` : state.production;
    const bar = $('build-progress');
    bar.max = Math.max(1, state.buildTime);
    bar.value = Math.max(0, bar.max - state.remaining);
  }
  drawCard(state);
  if (state.result) {
    $('pause-title').textContent = state.result;
    $('resume').hidden = true;
    pause.hidden = false;
  }
}

function setupMaps(bundledMaps) {
  mapOptions = [
    ...localMaps.map(({ name }, map) => ({ name, map, bundled: false })),
    ...bundledMaps.map(map => ({ name: map.split('/').at(-1), map, bundled: true })),
  ];
  maps.replaceChildren(...mapOptions.map(({ name }, index) => new Option(name.replace(/\.sc[mx]$/i, ''), index)));
  maps.disabled = mapOptions.length === 0;
  start.disabled = maps.disabled;
  setStatus(mapOptions.length ? sourceStatus : 'No melee maps found. Choose a map with your MPQ archives.');
  $('fallback').hidden = mapOptions.length > 0;
}

function onEngineMessage({ data }) {
  if (data.type === 'sound') return void playSound(data);
  if (data.type === 'stop-sound') return stopSound(data.channel);
  if (data.type === 'silence') {
    for (const channel of channels.keys()) stopSound(channel);
    return;
  }
  if (data.type === 'notice') return showNotice(data.text);
  if (data.type === 'ready') return setupMaps(data.bundledMaps);
  if (data.type === 'state') return refresh(data.state);
  if (data.type === 'started') {
    setup.hidden = true;
    game.hidden = false;
    pause.hidden = true;
    $('resume').hidden = false;
    $('pause-title').textContent = 'Paused';
    $('box-mode').setAttribute('aria-pressed', 'false');
    speed.value = '1';
    refresh(data.state);
    return;
  }
  if (data.type === 'error') {
    const wasActive = !game.hidden;
    game.hidden = true;
    setup.hidden = false;
    if (wasActive || mapOptions.length) {
      setStatus(data.text);
      start.disabled = !mapOptions.length;
    } else {
      showSetupError(data.text);
    }
  }
}

let canvasTransferred = false;
let currentBattlefield = $('battlefield');
let currentMinimap = $('minimap');

function prepareEngine(assets) {
  if (!assets.archives.length) return showSetupError('Choose the MPQ archives from your Brood War installation.');
  if (!currentBattlefield.transferControlToOffscreen) {
    return showSetupError('This browser cannot run the Brood War renderer. Open the page in Chrome or another current mobile browser.', false);
  }
  worker?.terminate();
  localMaps = assets.maps;
  sourceStatus = assets.status;
  mapOptions = [];
  maps.disabled = start.disabled = true;
  setStatus('Reading Brood War archives…');
  worker = new Worker('./engine-worker.js', { type: 'module' });
  worker.addEventListener('message', onEngineMessage);
  worker.addEventListener('error', () => showSetupError('The Brood War engine could not start.'));
  if (canvasTransferred) {
    const nextBattlefield = currentBattlefield.cloneNode();
    const nextMinimap = currentMinimap.cloneNode();
    currentBattlefield.replaceWith(nextBattlefield);
    currentMinimap.replaceWith(nextMinimap);
    currentBattlefield = nextBattlefield;
    currentMinimap = nextMinimap;
    bindField();
  }
  const field = currentBattlefield.transferControlToOffscreen();
  const map = currentMinimap.transferControlToOffscreen();
  canvasTransferred = true;
  post('init', { battlefield: field, minimap: map, archives: assets.archives, maps: assets.maps }, [field, map]);
  post('mute', { muted });
}

async function loadAssets() {
  if (syncInProgress) return;
  syncInProgress = true;
  clearSetupError();
  try {
    setStatus(host ? 'Loading bundled game files…' : 'Checking OpenBW on this server…');
    const engineFiles = await Promise.all(
      ['openbw.js', 'openbw.wasm'].map(file => fetch(`./wasm/${file}`, { method: 'HEAD' })),
    ).catch(() => null);
    if (engineFiles?.some(response => response.status === 404)) {
      return showSetupError(host ? 'The bundled OpenBW engine is missing.' :
        'OpenBW is missing on this server. Run tools/build_openbw_wasm.sh on the server.', false);
    }
    if (!engineFiles?.every(response => response.ok)) {
      return showSetupError(host ? 'Could not check the bundled OpenBW engine. Try again.' :
        'Could not check the OpenBW engine on this server. Try again.', false);
    }
    progress.hidden = false;
    progress.removeAttribute('value');
    let bundled = false;
    const assets = await syncAssets((loaded, total, filename) => {
      progress.max = Math.max(total, 1);
      progress.value = loaded;
      if (!bundled) setStatus(`Syncing ${filename} · ${Math.floor(100 * loaded / progress.max)}%`);
    }, {
      manifestUrl: host ? './manifest.json' : undefined,
      onBundled: () => {
        bundled = true;
        setStatus('Loading bundled game files…');
      },
    });
    if (assets) prepareEngine(assets);
    else showSetupError('No game archives on this server. Choose the files from your Brood War installation.');
  } catch (error) {
    showSetupError(error.message);
  } finally {
    progress.hidden = true;
    syncInProgress = false;
  }
}

function fieldSize() {
  // Render at game-pixel resolution. Keep the same scale in both axes.
  const ratio = Math.min(1, 1440 / window.innerWidth, 900 / window.innerHeight);
  viewWidth = Math.round(window.innerWidth * ratio);
  viewHeight = Math.round(window.innerHeight * ratio);
  return { width: viewWidth, height: viewHeight };
}

function point(event) {
  const rect = currentBattlefield.getBoundingClientRect();
  return {
    x: Math.max(0, Math.min(viewWidth - 1, Math.round((event.clientX - rect.left) * viewWidth / rect.width))),
    y: Math.max(0, Math.min(viewHeight - 1, Math.round((event.clientY - rect.top) * viewHeight / rect.height))),
  };
}

function pointerDown(event) {
  if (gesture || !event.isPrimary || (event.button !== 0 && event.button !== 2)) return;
  currentBattlefield.setPointerCapture(event.pointerId);
  const origin = point(event);
  const box = boxMode.getAttribute('aria-pressed') === 'true' && !gameState.placing;
  gesture = { origin, last: origin, clientX: event.clientX, clientY: event.clientY, id: event.pointerId,
    box, dragged: false, command: event.button === 2 };
}

function pointerMove(event) {
  if (event.pointerId !== gesture?.id) return;
  const next = point(event);
  const { origin, last, clientX, clientY, box } = gesture;
  if (!gesture.dragged && Math.hypot(event.clientX - clientX, event.clientY - clientY) < 6) return;
  gesture.dragged = true;
  if (box) {
    selectionBox.hidden = false;
    selectionBox.style.left = `${Math.min(clientX, event.clientX)}px`;
    selectionBox.style.top = `${Math.min(clientY, event.clientY)}px`;
    selectionBox.style.width = `${Math.abs(event.clientX - clientX)}px`;
    selectionBox.style.height = `${Math.abs(event.clientY - clientY)}px`;
  } else if (gameState.placing) {
    post('preview', next);
  } else {
    post('pan', { dx: last.x - next.x, dy: last.y - next.y });
  }
  gesture.last = next;
}

function endPointer(event) {
  if (event.pointerId !== gesture?.id) return;
  const { origin, box, dragged, command } = gesture;
  gesture = undefined;
  selectionBox.hidden = true;
  if (event.type !== 'pointerup') return;
  const next = point(event);
  if (dragged) {
    lastTap = undefined;
    if (box) post('box', { ...origin, toX: next.x, toY: next.y });
    return;
  }
  const time = performance.now();
  const sameType = !command && !!lastTap && time - lastTap.time < 320 &&
    Math.hypot(next.x - lastTap.x, next.y - lastTap.y) < 30;
  lastTap = sameType || command ? undefined : { ...next, time };
  post('tap', { ...next, sameType, command });
}

function moveMinimap(event) {
  if (pointerOnMap !== event.pointerId) return;
  const bounds = currentMinimap.getBoundingClientRect();
  post('center', {
    x: Math.max(0, Math.min(1, (event.clientX - bounds.left) / bounds.width)),
    y: Math.max(0, Math.min(1, (event.clientY - bounds.top) / bounds.height)),
  });
}

function bindField() {
  currentBattlefield.addEventListener('contextmenu', event => event.preventDefault());
  currentBattlefield.addEventListener('pointerdown', pointerDown);
  currentBattlefield.addEventListener('pointermove', pointerMove);
  currentBattlefield.addEventListener('pointerup', endPointer);
  currentBattlefield.addEventListener('pointercancel', endPointer);
  currentBattlefield.addEventListener('lostpointercapture', endPointer);
  currentMinimap.addEventListener('pointerdown', event => {
    if (!event.isPrimary || event.button !== 0) return;
    pointerOnMap = event.pointerId;
    currentMinimap.setPointerCapture(event.pointerId);
    moveMinimap(event);
  });
  currentMinimap.addEventListener('pointermove', moveMinimap);
  currentMinimap.addEventListener('lostpointercapture', () => { pointerOnMap = undefined; });
}

$('skirmish').addEventListener('submit', event => {
  event.preventDefault();
  const map = mapOptions[Number(maps.value)];
  if (!map || start.disabled) return;
  if (!landscape.matches) {
    setStatus('Rotate your phone to landscape to start the match.');
    return;
  }
  openAudio();
  if (!host) {
    document.documentElement.requestFullscreen?.().then(() => screen.orientation?.lock?.('landscape')).catch(() => {});
  }
  start.disabled = true;
  setStatus('Starting Skirmish…');
  post('start', {
    ...map,
    ...fieldSize(),
    player: Number($('player').value),
    enemy: Number($('enemy').value),
    seed: crypto.getRandomValues(new Uint32Array(1))[0],
  });
});

$('retry').addEventListener('click', loadAssets);
for (const button of document.querySelectorAll('[data-close-host]')) {
  button.hidden = !host;
  button.addEventListener('click', () => host?.close());
}
$('upload').addEventListener('change', event => {
  const assets = uploadedAssets(event.target.files);
  clearSetupError();
  prepareEngine(assets);
});
audio.addEventListener('click', () => {
  muted = !muted;
  audio.textContent = muted ? 'Audio off' : 'Audio on';
  audio.setAttribute('aria-pressed', String(!muted));
  openAudio();
  if (master) master.gain.value = Number(!muted);
  post('mute', { muted });
});
speed.addEventListener('change', () => post('speed', { speed: Number(speed.value) }));
boxMode.addEventListener('click', () => {
  boxMode.setAttribute('aria-pressed', String(boxMode.getAttribute('aria-pressed') !== 'true'));
});
card.addEventListener('click', event => {
  const button = event.target.closest('button[data-slot]');
  if (button) post('activate', { slot: Number(button.dataset.slot) });
});
$('menu').addEventListener('click', () => {
  pause.hidden = false;
  post('speed', { speed: 0 });
  $('resume').focus();
});
$('resume').addEventListener('click', () => {
  pause.hidden = true;
  post('speed', { speed: Number(speed.value) });
});
$('quit').addEventListener('click', () => {
  post('stop');
  game.hidden = true;
  setup.hidden = false;
  start.disabled = false;
  setStatus(sourceStatus);
  document.exitFullscreen?.().catch(() => {});
});
window.addEventListener('resize', () => {
  if (!game.hidden || start.disabled && mapOptions.length) post('resize', fieldSize());
});

bindField();
loadAssets();
