export const MAPS = {
  archipelago_river: { name: 'Archipelago River', width: 96, height: 64 },
  twin_castles: { name: 'Twin Castles', width: 80, height: 80 },
  frostfjord_crossing: { name: 'Frostfjord Crossing', width: 96, height: 76 },
  three_beacons: { name: 'Three Beacons', width: 96, height: 76 },
  citadel_of_the_sun: { name: 'Citadel of the Sun', width: 96, height: 76 },
};

const STATS = {
  keep: { hp: 1000 },
  villager: { hp: 100, speed: 3, damage: 7 },
  scout: { hp: 200, speed: 4.8, damage: 14 },
  house: { hp: 250 },
  farm: { hp: 250 },
};

function spawn(match, ownerId, kind, x, z) {
  const entity = {
    id: String(match.nextEntityId++),
    ownerId,
    kind,
    x,
    z,
    hp: STATS[kind].hp,
    maxHp: STATS[kind].hp,
    order: null,
    nextAttackTick: 0,
  };
  match.entities.set(entity.id, entity);
  return entity;
}

export function createMatch(room) {
  const map = MAPS[room.mapId];
  const match = {
    tick: 0,
    width: map.width,
    height: map.height,
    speed: room.gameSpeed === 'fast' ? 1.5 : 1,
    teams: new Map(),
    bots: [],
    entities: new Map(),
    nextEntityId: 1,
    pending: new Map(),
  };

  for (const [index, player] of [...room.players.values()].entries()) {
    match.teams.set(player.id, player.team);
    if (player.bot) match.bots.push(player.id);
    const x = index % 2 === 0 ? 12 : map.width - 12;
    const z = index < 2 ? 12 : map.height - 12;
    const inward = x < map.width / 2 ? 1 : -1;
    spawn(match, player.id, 'keep', x, z);
    spawn(match, player.id, 'villager', x + 2 * inward, z);
    spawn(match, player.id, 'scout', x + 4 * inward, z);
  }

  return match;
}

function isPoint(value, match) {
  return value && Number.isFinite(value.x) && Number.isFinite(value.z)
    && value.x >= 0 && value.x <= match.width && value.z >= 0 && value.z <= match.height;
}

function isEntityId(id) {
  return typeof id === 'string' && /^[1-9][0-9]{0,11}$/.test(id);
}

export function parseCommand(value, match) {
  if (!value || typeof value !== 'object') return null;
  if (value.kind === 'Build') {
    if (!isEntityId(value.builderId) || !['house', 'farm'].includes(value.building)
      || !isPoint(value, match) || !Number.isInteger(value.x) || !Number.isInteger(value.z)) return null;
    return { kind: 'Build', builderId: value.builderId, building: value.building, x: value.x, z: value.z };
  }

  if (!Array.isArray(value.unitIds) || value.unitIds.length < 1 || value.unitIds.length > 16
    || !value.unitIds.every(isEntityId) || new Set(value.unitIds).size !== value.unitIds.length) return null;
  if (value.kind === 'Move' && isPoint(value, match)) {
    return { kind: 'Move', unitIds: value.unitIds, x: value.x, z: value.z };
  }
  if (value.kind === 'Attack' && isEntityId(value.targetId)) {
    return { kind: 'Attack', unitIds: value.unitIds, targetId: value.targetId };
  }
  return null;
}

function distance(a, b) {
  return Math.hypot(a.x - b.x, a.z - b.z);
}

function enemy(match, ownerId, entity) {
  return entity && match.teams.get(ownerId) !== match.teams.get(entity.ownerId);
}

function execute(match, playerId, command, changed) {
  if (command.kind === 'Build') {
    const builder = match.entities.get(command.builderId);
    if (builder?.ownerId !== playerId || builder.kind !== 'villager') return 'invalid_builder';

    const entities = [...match.entities.values()];
    const nearKeep = entities.some(entity => entity.kind === 'keep' && entity.ownerId === playerId
      && distance(entity, command) <= 25);
    const occupied = entities.some(entity => distance(entity, command) < 1);
    if (!nearKeep || occupied) return 'invalid_placement';
    const built = entities.filter(entity => entity.ownerId === playerId && entity.kind === command.building).length;
    if (built >= (command.building === 'house' ? 50 : 4)) return 'build_limit';
    changed.add(spawn(match, playerId, command.building, command.x, command.z).id);
    return 'ok';
  }

  const units = command.unitIds.map(id => match.entities.get(id));
  if (units.some(unit => unit?.ownerId !== playerId || !STATS[unit.kind].speed)) return 'invalid_units';
  if (command.kind === 'Attack' && !enemy(match, playerId, match.entities.get(command.targetId))) {
    return 'invalid_target';
  }

  for (const unit of units) {
    unit.order = command.kind === 'Move'
      ? { kind: 'Move', x: command.x, z: command.z }
      : { kind: 'Attack', targetId: command.targetId };
    changed.add(unit.id);
  }
  return 'ok';
}

function move(unit, target, step) {
  const remaining = distance(unit, target);
  if (remaining <= step) {
    unit.x = target.x;
    unit.z = target.z;
    return true;
  }
  unit.x += (target.x - unit.x) * step / remaining;
  unit.z += (target.z - unit.z) * step / remaining;
  return false;
}

function orderBots(match, changed) {
  const entities = [...match.entities.values()];
  for (const playerId of match.bots) {
    const scout = entities.find(entity => entity.ownerId === playerId && entity.kind === 'scout');
    if (!scout || scout.order) continue;
    let target;
    for (const entity of entities) {
      if (enemy(match, playerId, entity) && (!target || distance(scout, entity) < distance(scout, target))) {
        target = entity;
      }
    }
    if (target) execute(match, playerId, { kind: 'Attack', unitIds: [scout.id], targetId: target.id }, changed);
  }
}

export function advanceMatch(match) {
  match.tick++;
  const changed = new Set();
  const removed = [];
  const queued = match.pending.get(match.tick) ?? [];
  match.pending.delete(match.tick);
  const commands = queued.map(entry => ({ ...entry, result: execute(match, entry.playerId, entry.command, changed) }));
  if (match.tick % 10 === 0) orderBots(match, changed);

  for (const entity of match.entities.values()) {
    if (!entity.order) continue;
    const stats = STATS[entity.kind];
    const step = stats.speed * match.speed / 10;
    if (entity.order.kind === 'Move') {
      if (move(entity, entity.order, step)) entity.order = null;
      changed.add(entity.id);
      continue;
    }

    const target = match.entities.get(entity.order.targetId);
    if (!target) {
      entity.order = null;
      changed.add(entity.id);
    } else if (distance(entity, target) > 1.5) {
      move(entity, target, step);
      changed.add(entity.id);
    } else if (match.tick >= entity.nextAttackTick) {
      entity.nextAttackTick = match.tick + Math.ceil(10 / match.speed);
      target.hp = Math.max(0, target.hp - stats.damage);
      changed.add(entity.id);
      changed.add(target.id);
      if (target.hp === 0) {
        match.entities.delete(target.id);
        removed.push(target.id);
      }
    }
  }

  return {
    type: 'S2C_DELTA_STATE',
    tick: match.tick,
    commands,
    upserts: [...changed].filter(id => match.entities.has(id)).map(id => match.entities.get(id)),
    removed,
  };
}

export function snapshotMatch(match, playerId) {
  if (!match) return null;
  const pendingCommands = [...match.pending.entries()].sort(([a], [b]) => a - b)
    .flatMap(([, entries]) => entries.filter(entry => entry.playerId === playerId));
  return {
    tick: match.tick,
    width: match.width,
    height: match.height,
    entities: [...match.entities.values()],
    pendingCommands,
  };
}
