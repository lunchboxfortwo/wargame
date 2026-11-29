import CATALOG from "./buildings.json" with { type: "json" };

const MAP_WIDTH = 201;
const MAP_HEIGHT = 131;

export const MAPS = {
  archipelago_river: { name: 'Archipelago River', width: MAP_WIDTH, height: MAP_HEIGHT },
  twin_castles: { name: 'Twin Castles', width: MAP_WIDTH, height: MAP_HEIGHT },
  frostfjord_crossing: { name: 'Frostfjord Crossing', width: MAP_WIDTH, height: MAP_HEIGHT },
  three_beacons: { name: 'Three Beacons', width: MAP_WIDTH, height: MAP_HEIGHT },
  citadel_of_the_sun: { name: 'Citadel of the Sun', width: MAP_WIDTH, height: MAP_HEIGHT },
};

const STATS = {
  keep: { hp: 1000 },
  villager: { hp: 100, speed: 3, damage: 7 },
  scout: { hp: 200, speed: 4.8, damage: 14 },
  house: { hp: 250 },
  farm: { hp: 250 },
};

// Online has no gathering, so each seat starts with a construction stockpile.
const STARTING_STOCK = { Food: 400, Wood: 400, Metal: 400, Gold: 400 };

const BUILDINGS = new Set(Object.values(CATALOG.civs).flatMap(tiers =>
  tiers.flatMap(tier => Object.keys(tier))));

function buildingSpec(match, ownerId, kind) {
  const seat = match.seats[ownerId];
  return seat && CATALOG.civs[seat.civ][seat.tier - 1][kind];
}

function spawn(match, ownerId, kind, x, z, facing) {
  const hp = (STATS[kind] ?? buildingSpec(match, ownerId, kind)).hp;
  const entity = {
    id: String(match.nextEntityId++),
    ownerId,
    kind,
    x,
    z,
    hp,
    maxHp: hp,
    order: null,
    nextAttackTick: 0,
  };
  if (facing) entity.facing = facing;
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
    seats: Object.create(null),
    buildSites: new Map(),
  };

  for (const [index, player] of [...room.players.values()].entries()) {
    match.teams.set(player.id, player.team);
    match.seats[player.id] = { civ: player.resolvedCiv, stock: { ...STARTING_STOCK }, tier: 1, upgradeEnd: 0 };
    if (player.bot) match.bots.push(player.id);
    const x = Math.floor(map.width / 2) + (index % 2 === 0 ? -58 : 58);
    const z = Math.floor(map.height / 2) + (index < 2 ? -10 : 10);
    const inward = x < map.width / 2 ? 1 : -1;
    spawn(match, player.id, 'keep', x, z);
    spawn(match, player.id, 'villager', x + 2 * inward, z);
    spawn(match, player.id, 'scout', x + 4 * inward, z);
  }

  return match;
}

function isPoint(value, match) {
  return value && Number.isFinite(value.x) && Number.isFinite(value.z)
    && value.x >= 0 && value.x < match.width && value.z >= 0 && value.z < match.height;
}

function isEntityId(id) {
  return typeof id === 'string' && /^[1-9][0-9]{0,11}$/.test(id);
}

export function parseCommand(value, match) {
  if (!value || typeof value !== 'object') return null;
  if (value.kind === 'Upgrade') return { kind: 'Upgrade' };
  if (value.kind === 'Build') {
    if (!isEntityId(value.builderId) || !BUILDINGS.has(value.building)
      || !isPoint(value, match) || !Number.isInteger(value.x) || !Number.isInteger(value.z)) return null;
    const result = { kind: 'Build', builderId: value.builderId, building: value.building, x: value.x, z: value.z };
    if (value.start !== undefined) {
      if (!value.building.includes('_wall_') || !isPoint(value.start, match)
        || !Number.isInteger(value.start.x) || !Number.isInteger(value.start.z)
        || Math.abs(value.start.x - value.x) + Math.abs(value.start.z - value.z) > 47) return null;
      result.start = { x: value.start.x, z: value.start.z };
    }
    return result;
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

function canPay(seat, cost) {
  return Object.entries(cost).every(([resource, amount]) => seat.stock[resource] >= amount);
}

function spend(seat, cost) {
  for (const [resource, amount] of Object.entries(cost)) seat.stock[resource] -= amount;
}

function wallLine(start, end) {
  const width = Math.abs(end.x - start.x);
  const height = Math.abs(end.z - start.z);
  const xStep = Math.sign(end.x - start.x);
  const zStep = Math.sign(end.z - start.z);
  const cells = [{ ...start }];
  let x = 0;
  let z = 0;
  while (x < width || z < height) {
    if (z === height || (x < width && (1 + 2 * x) * height <= (1 + 2 * z) * width)) x++;
    else z++;
    cells.push({ x: start.x + x * xStep, z: start.z + z * zStep });
  }
  return cells;
}

function wallPiece(building, cells, index) {
  const before = cells[Math.max(0, index - 1)];
  const cell = cells[index];
  const after = cells[Math.min(cells.length - 1, index + 1)];
  let kind = building;
  let facing = [before.x === after.x && cells.length > 1 ? 1 : 0, before.x === after.x && cells.length > 1 ? 0 : 1];
  if (before.x !== after.x && before.z !== after.z && building.endsWith('_segment')) {
    kind = building.replace('_segment', '_corner');
  }
  if (kind.endsWith('_corner') && index > 0 && index + 1 < cells.length) {
    const x = before.x + after.x - 2 * cell.x;
    const z = before.z + after.z - 2 * cell.z;
    if (x !== 0 && z !== 0) facing = x === z ? [0, z] : [x, 0];
  }
  return { kind, facing };
}

function executeBuild(match, playerId, command, changed) {
  const builder = match.entities.get(command.builderId);
  if (builder?.ownerId !== playerId || builder.kind !== 'villager') return 'invalid_builder';

  const end = { x: command.x, z: command.z };
  const cells = command.start ? wallLine(command.start, end) : [end];
  const structures = [...match.entities.values()];
  const keep = structures.find(entity => entity.kind === 'keep' && entity.ownerId === playerId);
  const seat = match.seats[playerId];
  const costs = {};
  const pieces = [];
  const counts = new Map();
  for (const [index, cell] of cells.entries()) {
    const { kind, facing } = wallPiece(command.building, cells, index);
    const spec = buildingSpec(match, playerId, kind);
    if (!spec) return 'build_locked';
    if (!keep || distance(keep, cell) > 25
      || structures.some(entity => distance(entity, cell) < Math.max(1, spec.radius))) return 'invalid_placement';
    const built = counts.get(kind) ??
      structures.filter(entity => entity.ownerId === playerId && entity.kind === kind).length;
    if (built >= spec.limit) return 'build_limit';
    counts.set(kind, built + 1);
    for (const [resource, amount] of Object.entries(spec.cost)) {
      costs[resource] = (costs[resource] ?? 0) + amount;
    }
    pieces.push({ kind, facing, cell });
  }
  if (!canPay(seat, costs)) return 'insufficient_resources';
  spend(seat, costs);
  for (const piece of pieces) {
    changed.add(spawn(match, playerId, piece.kind, piece.cell.x, piece.cell.z,
      piece.kind.includes('_wall_') ? piece.facing : undefined).id);
  }
  const sites = match.buildSites.get(builder.id) ?? [];
  sites.push(cells[0]);
  match.buildSites.set(builder.id, sites);
  builder.order = { kind: 'BuildSite', ...sites[0] };
  changed.add(builder.id);
  return 'ok';
}

function execute(match, playerId, command, changed) {
  if (command.kind === 'Build') return executeBuild(match, playerId, command, changed);
  if (command.kind === 'Upgrade') {
    const seat = match.seats[playerId];
    const upgrade = CATALOG.upgrades[seat.tier];
    const keep = [...match.entities.values()].some(entity => entity.ownerId === playerId && entity.kind === 'keep');
    if (!upgrade || seat.upgradeEnd || !keep) return 'upgrade_unavailable';
    if (!canPay(seat, upgrade.cost)) return 'insufficient_resources';
    spend(seat, upgrade.cost);
    seat.upgradeEnd = match.tick + upgrade.ticks;
    return 'ok';
  }

  const units = command.unitIds.map(id => match.entities.get(id));
  if (units.some(unit => unit?.ownerId !== playerId || !STATS[unit.kind]?.speed)) return 'invalid_units';
  if (command.kind === 'Attack' && !enemy(match, playerId, match.entities.get(command.targetId))) {
    return 'invalid_target';
  }

  for (const unit of units) {
    match.buildSites.delete(unit.id);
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

function stepTower(match, tower, changed, removed) {
  const attack = buildingSpec(match, tower.ownerId, tower.kind)?.attack;
  if (!attack || match.tick < tower.nextAttackTick) return;
  let nearest;
  let range = attack.range;
  for (const candidate of match.entities.values()) {
    if (!enemy(match, tower.ownerId, candidate) || candidate.kind === 'keep') continue;
    const gap = distance(candidate, tower);
    if (gap < range) {
      nearest = candidate;
      range = gap;
    }
  }
  if (nearest) {
    tower.nextAttackTick = match.tick + Math.ceil(attack.cooldown / match.speed);
    hit(match, nearest, attack.base, changed, removed);
  }
}

function hit(match, target, damage, changed, removed) {
  target.hp = Math.max(0, target.hp - damage);
  changed.add(target.id);
  if (target.hp === 0) {
    match.entities.delete(target.id);
    match.buildSites.delete(target.id);
    removed.push(target.id);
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
  for (const seat of Object.values(match.seats)) {
    if (seat.upgradeEnd && seat.upgradeEnd <= match.tick) {
      seat.tier++;
      seat.upgradeEnd = 0;
    }
  }

  for (const entity of match.entities.values()) {
    if (!entity.order) {
      if (!STATS[entity.kind]?.speed) stepTower(match, entity, changed, removed);
      continue;
    }
    const stats = STATS[entity.kind];
    const step = stats.speed * match.speed / 10;
    if (entity.order.kind === 'BuildSite') {
      if (distance(entity, entity.order) <= 1.0 || move(entity, entity.order, step)) {
        const sites = match.buildSites.get(entity.id);
        sites.shift();
        entity.order = sites.length ? { kind: 'BuildSite', ...sites[0] } : null;
        if (!sites.length) match.buildSites.delete(entity.id);
      }
      changed.add(entity.id);
      continue;
    }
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
      hit(match, target, stats.damage, changed, removed);
      changed.add(entity.id);
    }
  }

  return {
    type: 'S2C_DELTA_STATE',
    tick: match.tick,
    commands,
    seats: match.seats,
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
    seats: match.seats,
    entities: [...match.entities.values()],
    pendingCommands,
  };
}
