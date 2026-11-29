import { advanceMatch, createMatch, parseCommand } from '../simulation.js';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import test from 'node:test';
import { WebSocket } from 'ws';
import { createLobbyServer } from '../index.js';

const SNAPSHOT = 'S2C_FULL_SNAPSHOT';
const DELTA = 'S2C_DELTA_STATE';
const LOBBY = 'S2C_LOBBY_STATE';
const ACK = 'S2C_COMMAND_ACK';

async function fixture(t, options) {
  const { server, close } = createLobbyServer(options);
  t.after(close);
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const url = `127.0.0.1:${server.address().port}`;
  return {
    async request(path, init) {
      const response = await fetch(`http://${url}${path}`, init);
      return { status: response.status, body: await response.json() };
    },
    async connect(key, options) {
      const socket = new WebSocket(`ws://${url}/ws/${key}`, options);
      const messages = [];
      socket.on('message', data => messages.push(JSON.parse(data)));
      await once(socket, 'open');
      return {
        socket,
        messages,
        send(type, fields) {
          socket.send(JSON.stringify({ type, ...fields }));
        },
        take(type, condition = () => true) {
          const matches = message => message.type === type && condition(message);
          const index = messages.findIndex(matches);
          if (index !== -1) return Promise.resolve(messages.splice(index, 1)[0]);
          return new Promise((resolve, reject) => {
            const cleanup = () => {
              clearTimeout(timer);
              socket.off('message', onMessage);
              socket.off('close', onClose);
            };
            const onMessage = () => {
              const index = messages.findIndex(matches);
              if (index === -1) return;
              cleanup();
              resolve(messages.splice(index, 1)[0]);
            };
            const onClose = () => {
              cleanup();
              reject(new Error(`Socket closed while waiting for ${type}`));
            };
            const timer = setTimeout(() => {
              cleanup();
              reject(new Error(`Timed out waiting for ${type}`));
            }, 3000);
            socket.on('message', onMessage);
            socket.once('close', onClose);
          });
        },
      };
    },
  };
}

function post(app, body) {
  return app.request('/api/lobbies', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify(body),
  });
}

function namedEntity(snapshot, playerId, kind) {
  const entity = snapshot.match.entities.find(entity => entity.ownerId === playerId && entity.kind === kind);
  assert.ok(entity, `Missing ${kind} for ${playerId}`);
  return entity;
}

function canonicalEntities(entities) {
  return [...entities].sort((a, b) => Number(a.id) - Number(b.id));
}

function mirror(snapshot) {
  const entities = new Map(snapshot.match.entities.map(entity => [entity.id, entity]));
  let tick = snapshot.match.tick;
  return {
    apply(delta) {
      assert.equal(delta.tick, ++tick);
      for (const entity of delta.upserts) entities.set(entity.id, entity);
      for (const id of delta.removed) entities.delete(id);
    },
    entities: () => canonicalEntities(entities.values()),
  };
}

test('every map is listed and starts a match on the requested battlefield', async t => {
  const app = await fixture(t);
  for (const [mapId, mapName, width, height] of [
    ['archipelago_river', 'Archipelago River', 201, 131],
    ['twin_castles', 'Twin Castles', 201, 131],
    ['frostfjord_crossing', 'Frostfjord Crossing', 201, 131],
    ['three_beacons', 'Three Beacons', 201, 131],
    ['citadel_of_the_sun', 'Citadel of the Sun', 201, 131],
  ]) {
    const creation = await post(app, { hostName: 'Harbor', mapId, botCount: 1 });
    assert.equal(creation.status, 201);
    const { room, playerToken } = creation.body;
    const listing = await app.request(`/api/lobbies?code=${room.code}`);
    assert.equal(listing.body.rooms[0].mapName, mapName);
    const host = await app.connect(room.roomId);
    host.send('C2S_JOIN', { playerToken });
    const waiting = await host.take(SNAPSHOT);
    assert.equal(waiting.room.mapId, mapId);
    host.send('C2S_SET_READY', { ready: true });
    await host.take(LOBBY, message => message.room.players.every(player => player.ready));
    host.send('C2S_START_MATCH');
    const started = await host.take(SNAPSHOT);
    assert.equal(started.room.mapId, mapId);
    assert.equal(started.match.width, width);
    assert.equal(started.match.height, height);
    host.socket.close();
  }
});

test('directory, ready room, ordered match and exact mobile reconnect', { timeout: 10_000 }, async t => {
  const app = await fixture(t);
  assert.deepEqual(await app.request('/health'), { status: 200, body: { status: 'ok', tickRate: 10 } });
  assert.deepEqual(await app.request('/api/lobbies'), { status: 200, body: { rooms: [] } });
  const creation = await post(app, { hostName: 'Harbor', mapId: 'twin_castles', gameSpeed: 'fast', botCount: 1 });
  assert.equal(creation.status, 201);
  const { room, playerId: hostId, playerToken: hostToken } = creation.body;
  const { roomId, code } = room;
  assert.match(code, /^[A-HJ-NP-Z]{4}$/);
  assert.deepEqual(room, {
    roomId, code, hostName: 'Harbor', mapId: 'twin_castles', mapName: 'Twin Castles',
    gameSpeed: 'fast', playerCount: 2, maxPlayers: 4, status: 'waiting', joinable: true,
  });
  assert.deepEqual((await app.request('/api/lobbies')).body, { rooms: [room] });
  assert.deepEqual((await app.request(`/api/lobbies?code=${code.toLowerCase()}`)).body, { rooms: [room] });

  const host = await app.connect(roomId);
  host.send('C2S_JOIN', { playerToken: hostToken });
  const first = await host.take(SNAPSHOT);
  const bot = first.room.players.find(player => player.bot);
  assert.ok(bot?.ready);
  assert.equal(first.match, null);
  assert.equal(first.you.playerId, hostId);

  const guest = await app.connect(code.toLowerCase());
  guest.send('C2S_JOIN', { name: 'Sable' });
  const guestLobby = await guest.take(SNAPSHOT);
  const { playerId: guestId, playerToken: guestToken } = guestLobby.you;
  assert.notEqual(guestToken, hostToken);
  assert.equal(guestLobby.room.playerCount, 3);
  assert.equal(JSON.stringify(guestLobby.room).includes(hostToken), false);

  host.send('C2S_REMOVE_BOT', { playerId: bot.id });
  await guest.take(LOBBY, message => !message.room.players.some(player => player.bot));
  host.send('C2S_ADD_BOT');
  await guest.take(LOBBY, message => message.room.players.some(player => player.bot && player.id !== bot.id));
  host.send('C2S_START_MATCH');
  await host.take('S2C_ERROR', message => message.code === 'players_not_ready');
  guest.send('C2S_START_MATCH');
  await guest.take('S2C_ERROR', message => message.code === 'host_only');
  guest.send('C2S_SET_PLAYER', { civ: 'chinese', team: 2, color: '#F9A825' });
  await guest.take('S2C_ERROR', message => message.code === 'invalid_civ');
  const guestColor = guestLobby.room.players.find(player => player.id === guestId).color;
  host.send('C2S_SET_PLAYER', { civ: 'vikings', team: 1, color: guestColor });
  await host.take('S2C_ERROR', message => message.code === 'color_taken');
  host.send('C2S_SET_PLAYER', { civ: 'vikings', team: 1, color: '#C62828' });
  guest.send('C2S_SET_PLAYER', { civ: 'ottomans', team: 2, color: '#F9A825' });
  await host.take(LOBBY, message => message.room.players.some(player => player.civ === 'ottomans'));
  host.send('C2S_SET_READY', { ready: true });
  guest.send('C2S_SET_READY', { ready: true });
  await host.take(LOBBY, message => message.room.players.every(player => player.ready));
  host.send('C2S_START_MATCH');

  const [startedHost, startedGuest] = await Promise.all([host.take(SNAPSHOT), guest.take(SNAPSHOT)]);
  assert.equal(startedHost.room.status, 'in_game');
  assert.equal(startedHost.match.tick, 0);
  assert.deepEqual(startedHost.match, startedGuest.match);
  assert.deepEqual(startedHost.room, startedGuest.room);
  assert.equal(startedHost.room.players.find(player => player.id === hostId).resolvedCiv, 'vikings');
  assert.equal(startedHost.room.players.find(player => player.id === guestId).resolvedCiv, 'ottomans');
  assert.match(startedHost.room.players.find(player => player.bot).resolvedCiv, /^(teutons|vikings|ottomans|japanese)$/);
  assert.equal((await app.request('/api/lobbies')).body.rooms[0].joinable, false);

  const hostWorld = mirror(startedHost);
  const guestWorld = mirror(startedGuest);
  const hostScout = namedEntity(startedHost, hostId, 'scout');
  const guestScout = namedEntity(startedHost, guestId, 'scout');
  const guestVillager = namedEntity(startedHost, guestId, 'villager');
  const move = { kind: 'Move', unitIds: [hostScout.id], x: hostScout.x + 4, z: hostScout.z };
  const build = { kind: 'Build', builderId: guestVillager.id, building: 'house', x: guestVillager.x + 2, z: guestVillager.z + 4 };
  const attack = { kind: 'Attack', unitIds: [guestScout.id], targetId: hostScout.id };

  host.send('C2S_COMMAND', { sequence: 2, tick: 1, command: move });
  assert.equal((await host.take('S2C_ERROR', message => message.code === 'invalid_sequence')).nextSequence, 1);
  host.send('C2S_COMMAND', { sequence: 1, tick: 0, command: move });
  await host.take('S2C_ERROR', message => message.code === 'invalid_tick');

  const [firstHostDelta, firstGuestDelta] = await Promise.all([host.take(DELTA), guest.take(DELTA)]);
  assert.deepEqual(firstHostDelta, firstGuestDelta);
  hostWorld.apply(firstHostDelta);
  guestWorld.apply(firstGuestDelta);
  const buildTick = firstHostDelta.tick + 4;
  const moveTick = buildTick + 1;
  const attackTick = moveTick + 1;
  host.send('C2S_COMMAND', { sequence: 1, tick: moveTick, command: move });
  guest.send('C2S_COMMAND', { sequence: 1, tick: buildTick, command: build });
  guest.send('C2S_COMMAND', { sequence: 2, tick: buildTick - 1, command: attack });
  guest.send('C2S_COMMAND', { sequence: 2, tick: attackTick, command: attack });
  assert.equal((await host.take(ACK)).tick, moveTick);
  assert.equal((await guest.take(ACK, message => message.sequence === 1)).tick, buildTick);
  assert.equal((await guest.take('S2C_ERROR', message => message.code === 'invalid_tick')).nextSequence, 2);
  assert.equal((await guest.take(ACK, message => message.sequence === 2)).tick, attackTick);

  const outcomes = [];
  for (let tick = firstHostDelta.tick + 1; tick <= attackTick; tick++) {
    const [hostDelta, guestDelta] = await Promise.all([host.take(DELTA), guest.take(DELTA)]);
    assert.deepEqual(hostDelta, guestDelta);
    hostWorld.apply(hostDelta);
    guestWorld.apply(guestDelta);
    outcomes.push(...hostDelta.commands);
  }
  assert.deepEqual(outcomes, [
    { playerId: guestId, sequence: 1, tick: buildTick, command: build, result: 'ok' },
    { playerId: hostId, sequence: 1, tick: moveTick, command: move, result: 'ok' },
    { playerId: guestId, sequence: 2, tick: attackTick, command: attack, result: 'ok' },
  ]);
  assert.deepEqual(hostWorld.entities(), guestWorld.entities());
  assert.ok(hostWorld.entities().some(entity => entity.kind === 'house' && entity.ownerId === guestId));
  assert.ok(hostWorld.entities().find(entity => entity.id === hostScout.id).x > hostScout.x);
  assert.deepEqual(hostWorld.entities().find(entity => entity.id === guestScout.id).order,
    { kind: 'Attack', targetId: hostScout.id });

  const pendingTick = attackTick + 15;
  const queued = { ...build, building: 'farm', x: build.x + 3 };
  guest.send('C2S_COMMAND', { sequence: 3, tick: pendingTick, command: queued });
  assert.equal((await guest.take(ACK)).tick, pendingTick);
  const lost = once(guest.socket, 'close');
  guest.socket.terminate();
  await lost;
  await host.take(LOBBY, message => message.room.players.some(player =>
    player.id === guestId && player.connection === 'disconnected'));
  hostWorld.apply(await host.take(DELTA));

  const recovered = await app.connect(roomId);
  recovered.send('C2S_JOIN', { playerToken: guestToken });
  const restored = await recovered.take(SNAPSHOT);
  assert.equal(restored.match.width, startedGuest.match.width);
  assert.equal(restored.match.height, startedGuest.match.height);
  assert.ok(restored.match.tick > attackTick && restored.match.tick < pendingTick);
  assert.deepEqual(restored.room, (await host.take(LOBBY, message =>
    message.room.players.some(player => player.id === guestId && player.connection === 'connected')
    && message.room.status === 'in_game')).room);
  assert.deepEqual(restored.you, {
    playerId: guestId, playerToken: guestToken, nextSequence: 4, lastAcceptedTick: pendingTick,
  });
  assert.deepEqual(restored.match.pendingCommands, [
    { playerId: guestId, sequence: 3, tick: pendingTick, command: queued },
  ]);
  for (let tick = attackTick + 2; tick <= restored.match.tick; tick++) hostWorld.apply(await host.take(DELTA));
  assert.deepEqual(canonicalEntities(restored.match.entities), hostWorld.entities());

  recovered.send('C2S_COMMAND', { sequence: 3, tick: pendingTick, command: queued });
  assert.equal((await recovered.take('S2C_ERROR', message => message.code === 'invalid_sequence')).nextSequence, 4);
  const recoveredWorld = mirror(restored);
  for (let tick = restored.match.tick + 1; tick <= pendingTick; tick++) {
    const [hostDelta, recoveredDelta] = await Promise.all([host.take(DELTA), recovered.take(DELTA)]);
    assert.deepEqual(hostDelta, recoveredDelta);
    hostWorld.apply(hostDelta);
    recoveredWorld.apply(recoveredDelta);
    if (tick === pendingTick) {
      assert.deepEqual(recoveredDelta.commands, [
        { playerId: guestId, sequence: 3, tick, command: queued, result: 'ok' },
      ]);
    }
  }
  assert.deepEqual(recoveredWorld.entities(), hostWorld.entities());
  assert.equal(recoveredWorld.entities().filter(entity => entity.kind === 'farm').length, 1);
});

test('heartbeat detects a silent peer, grace preserves a seat, expiry promotes the guest', { timeout: 5000 }, async t => {
  let time = 0;
  const app = await fixture(t, { now: () => time, heartbeatMs: 35 });
  const { body: created } = await post(app, { hostName: 'Sleeping Host' });
  const host = await app.connect(created.room.roomId, { autoPong: false });
  const firstPing = once(host.socket, 'ping');
  host.send('C2S_JOIN', { playerToken: created.playerToken });
  await host.take(SNAPSHOT);
  const guest = await app.connect(created.room.roomId);
  guest.send('C2S_JOIN', { name: 'Awake Guest' });
  const { you: guestSeat } = await guest.take(SNAPSHOT);

  const [ping] = await firstPing;
  assert.equal(ping.length, 0);
  const disconnected = await guest.take(LOBBY, message => message.room.players.some(player =>
    player.id === created.playerId && player.connection === 'disconnected'));
  assert.equal(disconnected.room.hostId, created.playerId);

  time = 59_999;
  assert.equal((await app.request('/api/lobbies')).body.rooms[0].playerCount, 2);
  time = 60_000;
  assert.equal((await app.request('/api/lobbies')).body.rooms[0].hostName, 'Awake Guest');
  const expired = await guest.take(LOBBY, message => message.room.hostId === guestSeat.playerId);
  assert.equal(expired.room.players.length, 1);

  const returning = await app.connect(created.room.code);
  returning.send('C2S_JOIN', { playerToken: created.playerToken });
  await returning.take('S2C_ERROR', message => message.code === 'invalid_token');

  const replacement = await app.connect(created.room.roomId);
  const replaced = once(guest.socket, 'close');
  replacement.send('C2S_JOIN', { playerToken: guestSeat.playerToken });
  assert.equal((await replacement.take(SNAPSHOT)).you.playerId, guestSeat.playerId);
  assert.equal((await replaced)[0], 4001);
  const left = once(replacement.socket, 'close');
  replacement.send('C2S_LEAVE');
  assert.equal((await left)[0], 1000);
  assert.deepEqual((await app.request('/api/lobbies')).body, { rooms: [] });
});

test('HTTP and WebSocket reject bad input without changing the lobby', { timeout: 5000 }, async t => {
  const app = await fixture(t);
  const malformed = await app.request('/api/lobbies', { method: 'POST', body: '{' });
  assert.deepEqual(malformed, { status: 400, body: { error: 'invalid_json' } });
  const oversized = await app.request('/api/lobbies', { method: 'POST', body: ' '.repeat(4097) });
  assert.deepEqual(oversized, { status: 413, body: { error: 'body_too_large' } });
  assert.deepEqual(await post(app, { hostName: 'Ready', mapId: '__proto__' }),
    { status: 400, body: { error: 'invalid_map' } });
  assert.deepEqual(await post(app, { hostName: 'Ready', botCount: 4 }),
    { status: 400, body: { error: 'invalid_bot_count' } });
  assert.deepEqual(await app.request('/api/lobbies?code=42'), { status: 400, body: { error: 'invalid_code' } });
  assert.deepEqual((await app.request('/api/lobbies')).body, { rooms: [] });

  const { body: created } = await post(app, { hostName: 'Ready', botCount: 3 });
  const other = await app.connect(created.room.code);
  other.send('C2S_SET_READY', { ready: true });
  await other.take('S2C_ERROR', message => message.code === 'join_required');
  other.socket.send(Buffer.from('binary'));
  await other.take('S2C_ERROR', message => message.code === 'text_required');
  other.send('C2S_JOIN', { name: 'Guest' });
  await other.take('S2C_ERROR', message => message.code === 'room_full');

  const host = await app.connect(created.room.roomId);
  host.send('C2S_JOIN', { playerToken: created.playerToken });
  await host.take(SNAPSHOT);
  host.send('C2S_SET_PLAYER', { civ: 'japanese', color: '#C62828', team: 5 });
  await host.take('S2C_ERROR', message => message.code === 'invalid_team');
  host.send('C2S_SET_READY', { ready: 'true' });
  await host.take('S2C_ERROR', message => message.code === 'invalid_ready');
  host.send('C2S_COMMAND');
  await host.take('S2C_ERROR', message => message.code === 'match_not_started');
});


test('construction prices civilization perks and places an entire wall with a dispatched worker', () => {
  const room = {
    mapId: 'archipelago_river', gameSpeed: 'normal',
    players: new Map([['west', { id: 'west', team: 1, resolvedCiv: 'teutons' }]]),
  };
  const match = createMatch(room);
  const villager = [...match.entities.values()].find(entity => entity.kind === 'villager');
  const stock = match.seats.west.stock;
  const balance = stock.Wood;
  function issue(order) {
    const command = parseCommand(order, match);
    assert.ok(command);
    match.pending.set(match.tick + 1, [{ playerId: 'west', command }]);
    return advanceMatch(match).commands[0].result;
  }
  const farm = { kind: 'Build', builderId: villager.id, building: 'farm', x: villager.x + 2, z: villager.z + 4 };
  assert.equal(issue(farm), 'ok');
  assert.equal(stock.Wood, balance - 39);
  assert.deepEqual(villager.order, { kind: 'BuildSite', x: farm.x, z: farm.z });

  const wall = { ...farm, building: 'wooden_wall_segment', x: farm.x + 2, z: farm.z + 2, start: { x: farm.x, z: farm.z + 2 } };
  assert.equal(issue(wall), 'ok');
  assert.equal(stock.Wood, balance - 48);
  const structureCount = match.entities.size;
  assert.equal(issue({ ...wall, x: wall.x + 2 }), 'invalid_placement');
  assert.equal(match.entities.size, structureCount);
  assert.equal(stock.Wood, balance - 48);
  assert.equal(issue({ ...farm, building: 'teuton_tower' }), 'build_locked');
  assert.equal(issue({ kind: 'Upgrade' }), 'ok');
  for (let i = 0; i < 250; i++) advanceMatch(match);
  assert.equal(match.seats.west.tier, 2);
  assert.equal(issue({ ...farm, building: 'teuton_tower', x: farm.x + 1, z: farm.z + 5 }), 'ok');
});

test('coastal shipyards and remote outposts use terrain and team territory', () => {
  const players = new Map([
    ['west', { id: 'west', team: 1, resolvedCiv: 'teutons' }],
    ['east', { id: 'east', team: 2, resolvedCiv: 'teutons' }],
  ]);
  const match = createMatch({ mapId: 'archipelago_river', gameSpeed: 'normal', players });
  const builder = [...match.entities.values()].find(entity => entity.kind === 'villager' && entity.ownerId === 'west');
  function issue(building, x, z) {
    const command = parseCommand({ kind: 'Build', builderId: builder.id, building, x, z }, match);
    assert.ok(command);
    match.pending.set(match.tick + 1, [{ playerId: 'west', command }]);
    return advanceMatch(match).commands[0].result;
  }

  assert.equal(issue('shipyard', 36, 55), 'invalid_placement');
  assert.equal(issue('house', 55, 18), 'invalid_placement');
  assert.equal(issue('storage', 150, 55), 'invalid_placement');
  assert.equal(issue('storage', 51, 18), 'ok');
  Object.assign(builder, { x: 55, z: 18 });
  assert.equal(issue('house', 55, 18), 'ok');
  assert.ok(Math.round(builder.x) !== 55 || Math.round(builder.z) !== 18);
  assert.equal(issue('shipyard', 53, 98), 'ok');
});
