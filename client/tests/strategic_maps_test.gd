extends SceneTree

const Launcher := preload("res://game/launcher.gd")
const World := preload("res://sim/world.gd")
const Grid := preload("res://sim/grid.gd")
const Actor := preload("res://sim/actor.gd")
const Setup := preload("res://sim/skirmish_setup.gd")
const Sites := preload("res://sim/strategic_sites.gd")
const IDS := ["frostfjord_crossing", "three_beacons", "citadel_of_the_sun"]

var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for id: String in IDS:
		var map = Launcher.MAP_SCENES[id].instantiate()
		root.add_child(map)
		map.skirmish.set_process(false)
		var world: World = map.skirmish.world
		_check(map.map_id == id and map.get_node_or_null("Terrain") != null, "Scene failed to load for " + id)
		_check((map.skirmish.hud._beacon_panel != null) == (id == "three_beacons"), "Beacon HUD appeared on the wrong map.")
		_check_start(map, world)
		match id:
			"frostfjord_crossing":
				_check_frostfjord(world)
			"three_beacons":
				_check_beacons(map, world)
			"citadel_of_the_sun":
				_check_citadel(map, world)
		_soak(map)
		map.free()
		await process_frame
	if _failures == 0:
		print("Strategic maps passed terrain, economy, objectives, neutral garrison and AI checks.")
	quit(1 if _failures else 0)


func _check_start(map, world: World) -> void:
	for actor: Actor in world.actors.values():
		var as_water := actor.is_naval() or actor.kind == "fish_shoal"
		var radius := 0 if actor.is_unit() else int(actor.radius())
		for at in Grid.footprint(actor.cell, radius):
			_check(world.grid.traversable(at, as_water), "%s is stranded at %s on %s." % [actor.kind, at, map.map_name])
			var crossing_pine: bool = map.map_id == "frostfjord_crossing" and actor.kind == "pine_tree" and abs(at.x) < 10
			if not actor.is_unit() and not as_water and not crossing_pine:
				_check(world.grid.traversable(at, false, true), "%s starts on unbuildable terrain at %s." % [actor.kind, at])
	for faction in 2:
		var worker: Actor = _find(world, "peasant", faction)
		var enemy: Actor = _find(world, "keep", 1 - faction)
		_check(not world.grid.path(worker, enemy.position, enemy.radius() + 1.0).is_empty(),
			"%s cannot reach the opposite Keep from faction %d." % [map.map_name, faction])


func _check_frostfjord(world: World) -> void:
	for side in [-1, 1]:
		var supplies := {"Wood": 0, "Gold": 0, "Metal": 0}
		for actor: Actor in world.actors.values():
			if side * actor.position.x > 20 and actor.resource in supplies:
				supplies[actor.resource] += actor.supply
		_check(supplies.Wood <= 350 and supplies.Gold >= 3500 and supplies.Metal >= 3500,
			"Frostfjord home economy did not favor ore over scarce wood.")
	for z: int in Sites.ICE_CROSSINGS:
		var center := Vector2i(0, z)
		_check(world.grid.traversable(center) and not world.grid.traversable(center, true)
			and not world.grid.traversable(center, false, true), "Ice should carry troops and block ships and construction.")
		var pines := 0
		var scout := world.spawn("spearman", 0, Vector2(-18, z))
		for actor: Actor in world.actors.values():
			if actor.kind == "pine_tree" and absf(actor.position.x) < 10 and absf(actor.position.y - z) <= 3:
				pines += 1
				_check(not world.grid.path(scout, actor.position, 1.15).is_empty(), "Crossing pine could not be reached.")
		_check(pines >= 4, "Ice crossing was missing its contested pines.")
		var route := world.grid.path(scout, Vector2(18, z), 0.0)
		_check(Array(route).any(func(point: Vector2) -> bool: return point.x == 0 and absf(point.y - z) < 3),
			"Land units did not cross the chosen ice bridge.")
		world._remove(scout)
	for z in [-27, 27]:
		var boat := world.spawn("fishing_boat", 0, Vector2(0, z))
		_check(not world.grid.path(boat, Vector2(0, z + signi(z) * 8), 0.0).is_empty(),
			"Outer fjord had no naval path.")
		world._remove(boat)
	_check(_has_shipyard_site(world) and _find(world, "fish_shoal", -1) != null, "Frostfjord lacked a naval economy.")


func _check_beacons(map, world: World) -> void:
	_check(world.beacons.size() == 3, "Three Beacons did not seed all stations.")
	_check(_has_shipyard_site(world) and _find(world, "fish_shoal", -1) != null, "The southern bay lacked a naval economy.")
	var harbor := world.spawn("fishing_boat", 0, Vector2(-8, 43))
	_check(not world.grid.path(harbor, Vector2(15, 55), 0.0).is_empty(), "Ships could not navigate the southern bay.")
	world._remove(harbor)
	world.controllers.clear()
	map.skirmish._select([])
	for actor: Actor in world.actors.values():
		if actor.is_unit():
			world._remove(actor)
	var worker := world.spawn("peasant", 0, Vector2(-26, 0))
	for beacon in world.beacons:
		_check(not world.grid.path(worker, beacon.position, 0.0).is_empty(), "No path to " + beacon.name)
		_check(not world.grid.traversable(Vector2i(beacon.position), false, true), "Construction can cover a beacon.")
	_check_beacon_height(map)
	world._remove(worker)
	var north: Dictionary = world.beacons[0]
	var claimant := world.spawn("peasant", 0, north.position)
	_steps(world, 20)
	var intruder := world.spawn("peasant", 1, north.position + Vector2(3, 0))
	_steps(world, 60)
	_check(north.contested and north.owner == -1 and is_equal_approx(north.capture_progress, 0.5),
		"A contested capture failed to pause.")
	world._remove(intruder)
	_steps(world, 20)
	_check(north.owner == 0, "Uncontested capture did not complete after forty ticks.")
	var gold: int = world.stock(0).Gold
	_steps(world, 9)
	_check(world.stock(0).Gold == gold, "A beacon paid before a full second of ownership.")
	_steps(world, 1)
	_check(world.stock(0).Gold == gold + 2, "One beacon did not pay two Gold per second.")
	for beacon in world.beacons.slice(1):
		world.spawn("peasant", 0, beacon.position)
	_steps(world, World.BEACON_CAPTURE_TICKS)
	map.skirmish.hud.refresh()
	_check(world.beacon_hold_owner == 0 and world.beacon_hold_ticks == 1800
		and map.skirmish.hud._beacon_timer.text == "Victory in 03:00", "Holding all stations did not start a visible three-minute timer.")
	gold = world.stock(0).Gold
	_steps(world, 10)
	_check(world.stock(0).Gold == gold + 6, "The three stations did not pay their income independently.")
	world._remove(claimant)
	intruder = world.spawn("peasant", 1, north.position)
	_steps(world, World.BEACON_CAPTURE_TICKS)
	_check(north.owner == -1 and world.beacon_hold_owner == -1 and world.beacon_hold_ticks == 0,
		"Losing a beacon did not reset the hold timer.")
	_steps(world, World.BEACON_CAPTURE_TICKS)
	_check(north.owner == 1, "The enemy did not claim the neutralized station.")
	world._remove(intruder)
	world.spawn("peasant", 0, north.position)
	_steps(world, World.BEACON_CAPTURE_TICKS * 2)
	_steps(world, World.BEACON_HOLD_TICKS - 1)
	_check(world.match_result == -1 and world.beacon_hold_ticks == 1, "The rebuilt countdown ended early.")
	world.step()
	_check(world.match_result == 0 and world.beacon_victory, "Holding all three did not win at zero.")


func _check_beacon_height(map) -> void:
	var north: float = map.ground_height(Sites.BEACONS["North Ridge"])
	var center: float = map.ground_height(Sites.BEACONS["Center Ruins"])
	var south: float = map.ground_height(Sites.BEACONS["South Harbor"])
	_check(north > center + 1.0 and center > south + 1.0, "The ridge, ruins and harbor were missing distinct elevations.")


func _check_citadel(map, world: World) -> void:
	world.controllers.clear()
	_check(not world.factions[Setup.BANDITS].playable and not world.allied(0, Setup.BANDITS)
		and not world.allied(1, Setup.BANDITS), "Bandits must be hostile and non-playable.")
	var garrison: Array[Actor] = []
	var towers := 0
	var walls := 0
	var vault := {"Gold": 0, "Metal": 0}
	for actor: Actor in world.actors.values():
		if actor.faction == Setup.BANDITS:
			if actor.is_unit():
				garrison.append(actor)
			elif actor.is_wall() and not actor.definition.get("gate", false):
				walls += 1
				if actor.kind == "stone_wall_tower":
					towers += 1
		elif actor.position.length() < 6 and actor.resource in vault:
			vault[actor.resource] += actor.supply
	_check(towers == 2 and walls > 40 and garrison.size() == 6 and vault.Gold >= 4500 and vault.Metal >= 4500,
		"Citadel was missing walls, towers, troops or central ore.")
	_check(map.ground_height(Vector2.ZERO) > map.ground_height(Vector2(-36, 0)) + 4.0
		and not world.grid.traversable(Vector2i(17, 10)) and not world.grid.traversable(Vector2i(0, 29), true),
		"The raised citadel should have steep faces and no naval route.")
	for edge in [Vector2(-105, 0), Vector2(105, 0), Vector2(0, -70), Vector2(0, 70)]:
		_check(map.ground_height(edge) < 0.15, "Citadel terrain reaches the mesh boundary above water.")
	var worker := _find(world, "peasant", 0)
	_check(world.grid.path(worker, Vector2.ZERO, 0.0).is_empty(), "The unbreached walls did not enclose the vault.")
	for cell: Vector2i in Sites.CITADEL_GATES:
		var gate: Actor = world.grid.occupied.get(cell)
		_check(gate != null and gate.kind == "stone_wall_gate", "Citadel gate missing at %s." % cell)
		if not gate:
			continue
		_check(not world.grid.path(worker, gate.position, 1.5).is_empty(), "Unreachable gate approach at %s." % cell)
	var first_gate: Actor = world.grid.occupied[Sites.CITADEL_GATES[3]]
	for offset in [-1.5, -0.5, 0.5, 1.5]:
		var ram := world.spawn("battering_ram", 0, Vector2(-17, offset))
		world.order_units(0, [ram.id], "attack", first_gate.position, first_gate.id)
	_steps(world, 250)
	_check(not world.actors.has(first_gate.id) and not world.grid.path(worker, Vector2.ZERO, 0.0).is_empty(),
		"Siege attacks did not open a usable path to the vault.")
	for faction in 2:
		var at := Vector2(-15 if faction == 0 else 15, 0)
		var probe := world.spawn("peasant", faction, at)
		_steps(world, 20)
		_check(probe.hp < probe.max_hp, "The garrison ignored player %d." % faction)
		world._remove(probe)
	_find(world, "keep", 1).hp = 0
	world.step()
	_check(world.match_result == 0 and _find(world, "stone_wall_tower", Setup.BANDITS) != null,
		"Surviving Bandits blocked Keep victory.")
	var fresh := World.new(map.walkable)
	Setup.seed(fresh, map.map_id, ["teutons", "vikings"], 1)
	for actor: Actor in fresh.actors.values():
		if actor.faction == Setup.BANDITS:
			actor.hp = 0
	fresh.step()
	_check(fresh.match_result == -1, "Eliminating Bandits prematurely ended the match.")
	_find(fresh, "keep", 0).hp = 0
	fresh.step()
	_check(fresh.match_result == 1, "Losing the player Keep did not end the match.")


func _soak(map) -> void:
	var world := World.new(map.walkable, map.tower_ramp)
	Setup.seed(world, map.map_id, ["teutons", "vikings"], 1, true)
	var gathered := [0, 0]
	var wood := [0, 0]
	var trained := [0, 0]
	var attacks := 0
	var captured := false
	for index in 18000:
		world.step()
		for event in world.events:
			match event.type:
				"deposit":
					gathered[event.faction] += event.amount
					if event.resource == "Wood":
						wood[event.faction] += event.amount
				"trained":
					trained[event.faction] += 1
				"launch", "melee":
					attacks += 1
		world.events.clear()
		if index % 50 == 0:
			for actor: Actor in world.actors.values():
				if actor.is_unit() and not actor.rampart and actor.carrier == 0:
					_check(actor.position.is_finite() and world.grid.traversable(actor.cell, actor.is_naval()),
						"%s AI strayed off traversable terrain on %s." % [actor.kind, map.map_id])
			captured = captured or world.beacons.any(func(beacon: Dictionary) -> bool: return beacon.owner >= 0)
		if world.match_result != -1:
			break
	print("%s AI soak at tick %d, gathered %s, Wood %s, trained %s, attacks %d, result %d." %
		[map.map_id, world.tick, gathered, wood, trained, attacks, world.match_result])
	_check(gathered.min() >= 100 and wood.min() >= 35 and trained.min() >= 5 and attacks > 0
		and world.match_result != -1, "AI did not develop its economy, fight, and complete " + map.map_id)
	if map.map_id == "three_beacons":
		_check(captured, "The AI never captured a Watch-Beacon.")


func _has_shipyard_site(world: World) -> bool:
	for z in range(Grid.BOUNDS.position.y, Grid.BOUNDS.end.y):
		for x in range(Grid.BOUNDS.position.x, Grid.BOUNDS.end.x):
			if Grid.footprint(Vector2i(x, z), 1).all(func(cell: Vector2i) -> bool:
				return world.grid.traversable(cell, true, true)):
				return true
	return false


func _find(world: World, kind: String, faction: int) -> Actor:
	for actor: Actor in world.actors.values():
		if actor.kind == kind and actor.faction == faction:
			return actor
	return null


func _steps(world: World, count: int) -> void:
	for index in count:
		world.step()
		world.events.clear()


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)
