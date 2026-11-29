extends SceneTree

const World := preload("res://sim/world.gd")
const Setup := preload("res://sim/skirmish_setup.gd")
const ARCHIPELAGO := preload("res://maps/archipelago_river.tscn")
const TWIN_CASTLES := preload("res://maps/twin_castles.tscn")
const TIME_LIMIT := 18000
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for scene in [ARCHIPELAGO, TWIN_CASTLES]:
		var map = scene.instantiate()
		map._islands = map._make_islands()
		for civs in [["ottomans", "teutons"], ["japanese", "vikings"]]:
			_soak(map, civs)
		map.free()
	quit(1 if failures else 0)


func _soak(map, civs: Array) -> void:
	var world := World.new(map.walkable, map.tower_ramp)
	Setup.seed(world, map.map_id, civs, 1, true)
	var deposits := [0, 0]
	var resources := [{}, {}]
	var snapshot := []
	var trained := [0, 0]
	var signature := [{}, {}]
	var walls_built := [false, false]
	var towers_built := [false, false]
	var expanded := [false, false]
	var construction := [{}, {}]
	var attacks := 0
	var damage := [false, false]
	var starting_population := [world.population(0).y, world.population(1).y]
	for i in TIME_LIMIT:
		world.step()
		for event in world.events:
			match event.type:
				"deposit":
					deposits[event.faction] += event.amount
					var totals: Dictionary = resources[event.faction]
					totals[event.resource] = totals.get(event.resource, 0) + event.amount
				"trained":
					trained[event.faction] += 1
					var unit = world.actors.get(event.id)
					if unit and unit.tags.has("Unique"):
						signature[event.faction][unit.kind] = true
				"launch", "melee":
					attacks += 1
		world.events.clear()
		if i % 40 == 0 or world.match_result != -1:
			for actor in world.actors.values():
				if not actor.position.is_finite() or not actor.facing.is_finite():
					_fail("Nonfinite pose for %s on %s." % [actor.kind, map.map_id])
					return
				if actor.faction >= 0 and not world.available(actor.faction, actor.kind):
					_fail("AI bypassed tech restrictions for " + actor.kind)
					return
				if actor.faction >= 0 and actor.is_wall():
					walls_built[actor.faction] = true
				if actor.faction >= 0 and actor.kind in ["barracks", "shooting_range", "storage", "shipyard"]:
					construction[actor.faction][actor.kind] = true
				if "Tower" in actor.tags:
					towers_built[actor.faction] = true
				if actor.kind == "keep" and actor.hp < actor.max_hp:
					damage[actor.faction] = true
			for faction in 2:
				expanded[faction] = expanded[faction] or world.population(faction).y > starting_population[faction]
		if world.tick in [700, 1450, 1900, 2500]:
			snapshot.append([world.tick, world.stock(0).duplicate(), world.stock(1).duplicate()])
		if world.match_result != -1:
			break
	var tiers := [world.factions[0].tier, world.factions[1].tier]
	var waves := [world.controllers[0].waves, world.controllers[1].waves]
	var description := "%s %s | ticks %d | tier %s | deposited %s | trained %s | uniques %s | waves %s | attacks %d | winner %d" % [
		map.map_id, civs, world.tick, tiers, deposits, trained, signature, waves, attacks, world.match_result]
	print(description)
	if deposits.min() < 100 or trained.min() < 10 or tiers.min() < 2 or tiers.max() < 3 or walls_built.has(false) or expanded.has(false):
		_fail("Missing economy, fortifications, production or castle upgrades. " + description
			+ "\n   Wallets: %s, deposits: %s, walls: %s, expansion: %s" % [snapshot, resources, walls_built, expanded])
	if signature[0].is_empty() or signature[1].is_empty() or waves.min() == 0 or attacks == 0:
		_fail("Missing civilization units or coordinated attacks. " + description)
	if towers_built.has(false):
		_fail("Missing civilization defense towers (built %s). " % [towers_built] + description)
	if construction.any(func(built: Dictionary) -> bool: return built.size() < 4):
		_fail("Missing production, Shipyard or Outpost construction. %s %s" % [description, construction])
	if not damage.has(true) or world.match_result == -1:
		_fail("No keep was defeated within the match limit. " + description)


func _fail(description: String) -> void:
	failures += 1
	push_error(description)
