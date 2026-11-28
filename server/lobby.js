import { randomBytes, randomInt, randomUUID } from 'node:crypto';
import { WebSocket } from 'ws';
import { advanceMatch, createMatch, MAPS, parseCommand, snapshotMatch } from './simulation.js';

export const TICK_RATE = 10;
const MAX_ROOMS = 128;
const MAX_PLAYERS = 4;
const MAX_LEAD_TICKS = 20;
const MAX_COMMANDS_PER_TICK = 8;
const MAX_SOCKET_BUFFER = 1024 * 1024;
const ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ';

const CIVS = ['teutons', 'vikings', 'ottomans', 'japanese'];
const COLORS = ['#C62828', '#1565C0', '#2E7D32', '#F9A825'];

function publicPlayer({ id, name, civ, resolvedCiv, team, color, ready, bot, connection }) {
  return { id, name, civ, resolvedCiv, team, color, ready, bot, connection };
}

function summary(room) {
  const host = room.players.get(room.hostId);
  const playerCount = [...room.players.values()].filter(player => player.connection !== 'departed').length;
  return {
    roomId: room.id,
    code: room.code,
    hostName: host.name,
    mapId: room.mapId,
    mapName: MAPS[room.mapId].name,
    gameSpeed: room.gameSpeed,
    playerCount,
    maxPlayers: MAX_PLAYERS,
    status: room.match ? 'in_game' : 'waiting',
    joinable: !room.match && playerCount < MAX_PLAYERS,
  };
}

function publicRoom(room) {
  return {
    ...summary(room),
    hostId: room.hostId,
    players: [...room.players.values()].map(publicPlayer),
  };
}

function send(socket, message) {
  if (socket?.readyState !== WebSocket.OPEN) return;
  if (socket.bufferedAmount > MAX_SOCKET_BUFFER) {
    socket.terminate();
    return;
  }
  socket.send(message);
}

export function sendError(socket, code, details = {}) {
  send(socket, JSON.stringify({ type: 'S2C_ERROR', code, ...details }));
}

function broadcast(room, message) {
  const encoded = JSON.stringify(message);
  for (const player of room.players.values()) send(player.socket, encoded);
}

function publishRoom(room) {
  broadcast(room, { type: 'S2C_LOBBY_STATE', room: publicRoom(room) });
}

function addSeat(room, name, bot, expiresAt) {
  const usedColors = new Set([...room.players.values()].map(player => player.color));
  const slot = COLORS.findIndex(color => !usedColors.has(color));
  const player = {
    id: randomUUID(),
    token: bot ? null : randomBytes(32).toString('base64url'),
    name,
    civ: 'random',
    resolvedCiv: null,
    team: (slot % 2) + 1,
    color: COLORS[slot],
    ready: bot,
    bot,
    connection: bot ? 'bot' : 'reserved',
    socket: null,
    expiresAt,
    nextSequence: 1,
    lastAcceptedTick: 0,
  };
  room.players.set(player.id, player);
  return player;
}

function addBot(room) {
  const names = new Set([...room.players.values()].filter(player => player.bot).map(player => player.name));
  const name = ['Bot 1', 'Bot 2', 'Bot 3'].find(candidate => !names.has(candidate));
  return addSeat(room, name, true, Infinity);
}

function normalizedName(value) {
  if (typeof value !== 'string') return null;
  const name = value.trim();
  return name.length > 0 && name.length <= 24 && !/[\p{Cc}\p{Cf}]/u.test(name) ? name : null;
}

function snapshot(room, player) {
  return JSON.stringify({
    type: 'S2C_FULL_SNAPSHOT',
    room: publicRoom(room),
    you: {
      playerId: player.id,
      playerToken: player.token,
      nextSequence: player.nextSequence,
      lastAcceptedTick: player.lastAcceptedTick,
    },
    match: snapshotMatch(room.match, player.id),
  });
}

function configure(socket, room, player, message) {
  if (!CIVS.includes(message.civ) && message.civ !== 'random') return sendError(socket, 'invalid_civ');
  if (!Number.isInteger(message.team) || message.team < 1 || message.team > MAX_PLAYERS) {
    return sendError(socket, 'invalid_team');
  }
  if (!COLORS.includes(message.color)) return sendError(socket, 'invalid_color');
  if ([...room.players.values()].some(other => other !== player && other.color === message.color)) {
    return sendError(socket, 'color_taken');
  }
  Object.assign(player, { civ: message.civ, team: message.team, color: message.color, ready: false });
  publishRoom(room);
}

function startMatch(socket, room) {
  if ([...room.players.values()].some(player => !player.bot && (!player.ready || !player.socket))) {
    return sendError(socket, 'players_not_ready');
  }
  for (const player of room.players.values()) {
    player.resolvedCiv = player.civ === 'random' ? CIVS[randomInt(CIVS.length)] : player.civ;
  }
  room.match = createMatch(room);
  for (const player of room.players.values()) send(player.socket, snapshot(room, player));
}

function queueCommand(socket, room, player, message) {
  const match = room.match;
  if (!match) return sendError(socket, 'match_not_started');
  const { sequence, tick } = message;
  if (!Number.isSafeInteger(sequence) || sequence !== player.nextSequence) {
    return sendError(socket, 'invalid_sequence', { nextSequence: player.nextSequence, tick: match.tick });
  }
  if (!Number.isSafeInteger(tick) || tick <= match.tick || tick < player.lastAcceptedTick
    || tick > match.tick + MAX_LEAD_TICKS) {
    return sendError(socket, 'invalid_tick', { nextSequence: player.nextSequence, tick: match.tick });
  }
  const command = parseCommand(message.command, match);
  if (!command) return sendError(socket, 'invalid_command', { nextSequence: player.nextSequence, tick: match.tick });

  const queued = match.pending.get(tick) ?? [];
  if (queued.filter(entry => entry.playerId === player.id).length >= MAX_COMMANDS_PER_TICK) {
    return sendError(socket, 'tick_queue_full', { nextSequence: player.nextSequence, tick: match.tick });
  }
  queued.push({ playerId: player.id, sequence, tick, command });
  match.pending.set(tick, queued);
  player.nextSequence++;
  player.lastAcceptedTick = tick;
  send(socket, JSON.stringify({ type: 'S2C_COMMAND_ACK', sequence, tick }));
}

export function createDirectory({ now, graceMs }) {
  const rooms = new Map();
  const codes = new Map();

  function removeRoom(room) {
    rooms.delete(room.id);
    codes.delete(room.code);
  }

  function depart(room, player) {
    if (room.match) {
      Object.assign(player, { token: null, connection: 'departed', expiresAt: Infinity });
    } else {
      room.players.delete(player.id);
    }
  }

  function settleRoom(room) {
    const humans = [...room.players.values()].filter(player => !player.bot && player.connection !== 'departed');
    if (humans.length === 0) {
      removeRoom(room);
      return;
    }
    if (!humans.some(player => player.id === room.hostId)) {
      room.hostId = (humans.find(player => player.socket) ?? humans[0]).id;
    }
    publishRoom(room);
  }

  function sweep() {
    const time = now();
    for (const room of rooms.values()) {
      let changed = false;
      for (const player of room.players.values()) {
        if (player.expiresAt <= time) {
          depart(room, player);
          changed = true;
        }
      }
      if (changed) settleRoom(room);
    }
  }

  function find(key) {
    return rooms.get(key) ?? codes.get(key.toUpperCase());
  }

  function create(input) {
    sweep();
    const hostName = normalizedName(input.hostName);
    const {
      mapId = 'archipelago_river', gameSpeed = 'normal', botCount = 0,
    } = input;
    if (!hostName) return { error: 'invalid_name' };
    if (typeof mapId !== 'string' || !Object.hasOwn(MAPS, mapId)) return { error: 'invalid_map' };
    if (!['normal', 'fast'].includes(gameSpeed)) return { error: 'invalid_speed' };
    if (!Number.isInteger(botCount) || botCount < 0 || botCount >= MAX_PLAYERS) return { error: 'invalid_bot_count' };
    if (rooms.size >= MAX_ROOMS) return { error: 'directory_full' };

    let code;
    do {
      code = Array.from({ length: 4 }, () => ALPHABET[randomInt(ALPHABET.length)]).join('');
    } while (codes.has(code));
    const room = { id: randomUUID(), code, mapId, gameSpeed, players: new Map(), hostId: null, match: null };
    const host = addSeat(room, hostName, false, now() + graceMs);
    room.hostId = host.id;
    for (let index = 0; index < botCount; index++) addBot(room);
    rooms.set(room.id, room);
    codes.set(room.code, room);
    return { room: summary(room), playerId: host.id, playerToken: host.token };
  }

  function join(socket, room, message) {
    sweep();
    if (!rooms.has(room.id)) {
      sendError(socket, 'room_not_found');
      socket.close(1008, 'Room expired');
      return null;
    }

    let player;
    if (Object.hasOwn(message, 'playerToken')) {
      const token = message.playerToken;
      if (typeof token === 'string' && /^[A-Za-z0-9_-]{43}$/.test(token)) {
        player = [...room.players.values()].find(candidate => candidate.token === token);
      }
      if (!player) sendError(socket, 'invalid_token');
    } else {
      const name = normalizedName(message.name);
      if (room.match) sendError(socket, 'match_in_progress');
      else if (!name) sendError(socket, 'invalid_name');
      else if (room.players.size >= MAX_PLAYERS) sendError(socket, 'room_full');
      else player = addSeat(room, name, false, Infinity);
    }
    if (!player) return null;

    const prior = player.socket;
    Object.assign(player, { socket, connection: 'connected', expiresAt: Infinity });
    prior?.close(4001, 'Session replaced');
    send(socket, snapshot(room, player));
    publishRoom(room);
    return player;
  }

  function disconnect(socket, room, player) {
    if (player?.socket !== socket) return;
    Object.assign(player, { socket: null, connection: 'disconnected', expiresAt: now() + graceMs });
    publishRoom(room);
  }

  function handle(socket, room, player, message) {
    if (player.socket !== socket) return;
    if (message.type === 'C2S_COMMAND') return queueCommand(socket, room, player, message);
    if (message.type === 'C2S_LEAVE') {
      player.socket = null;
      depart(room, player);
      settleRoom(room);
      socket.close(1000, 'Left room');
      return;
    }

    const isHost = player.id === room.hostId;
    switch (message.type) {
      case 'C2S_SET_PLAYER':
      case 'C2S_SET_READY':
      case 'C2S_ADD_BOT':
      case 'C2S_REMOVE_BOT':
      case 'C2S_START_MATCH':
        if (room.match) return sendError(socket, 'match_in_progress');
        break;
      default:
        return sendError(socket, 'unknown_type');
    }
    if (message.type === 'C2S_SET_PLAYER') return configure(socket, room, player, message);
    if (message.type === 'C2S_SET_READY') {
      if (typeof message.ready !== 'boolean') return sendError(socket, 'invalid_ready');
      player.ready = message.ready;
      return publishRoom(room);
    }
    if (!isHost) return sendError(socket, 'host_only');
    if (message.type === 'C2S_START_MATCH') return startMatch(socket, room);
    if (message.type === 'C2S_ADD_BOT') {
      if (room.players.size >= MAX_PLAYERS) return sendError(socket, 'room_full');
      addBot(room);
      return publishRoom(room);
    }
    const bot = room.players.get(message.playerId);
    if (!bot?.bot) return sendError(socket, 'invalid_bot');
    room.players.delete(bot.id);
    publishRoom(room);
  }

  return {
    find,
    create,
    join,
    disconnect,
    handle,
    list(code) {
      sweep();
      if (code === null) return [...rooms.values()].map(summary);
      const room = codes.get(code.toUpperCase());
      return room ? [summary(room)] : [];
    },
    tick() {
      sweep();
      for (const room of rooms.values()) {
        if (room.match) broadcast(room, advanceMatch(room.match));
      }
    },
  };
}
