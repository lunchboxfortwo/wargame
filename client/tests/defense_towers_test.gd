extends SceneTree

const World := preload("res://sim/world.gd")
const Grid := preload("res://sim/grid.gd")
const AI := preload("res://sim/ai/skirmish_ai.gd")
const Actor := preload("res://sim/actor.gd")
const Launcher := preload("res://game/launcher.tscn")
const STOCK := {"Food": 500, "Wood": 500, "Metal": 500, "Gold": 500}
const TOWERS := {
	"teutons": ["teuton_tower", 2, 1100, 6, {"Wood": 55, "Gold": 35}, 10.5, 14.0],
	"vikings": ["viking_tower", 1, 650, 6, {"Wood": 45, "Gold": 10}, 9.0, 12.0],
	"ottomans": ["ottoman_tower", 3, 1000, 5, {"Wood": 40, "Metal": 40, "Gold": 40}, 10.5, 34.0],
	"japanese": ["japanese_tower", 2, 820, 6, {"Wood": 55, "Gold": 25}, 9.8, 9.5],
}

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for civ: String in TOWERS:
		_placement(civ)
		_ai(civ)
	_combat()
	_hud_and_models()
	if failures == 0:
		print("Defense tower checks passed for all civilizations.")
	quit(1 if failures else 0)


func _placement(civ: String) -> void:
	var expected: Array = TOWERS[civ]
	var kind: String = expected[0]
	var world := World.new(func(cell: Vector2i, naval: bool, placement: bool) -> bool:
		return not naval and (not placement or (cell != Vector2i(7, 7) and cell.x != 11)),
		func(cell: Vector2i) -> bool: return cell == Vector2i(7, 11))
	world.add_faction(0, STOCK, civ)
	world.add_faction(1, STOCK, "vikings" if civ != "vikings" else "teutons")
	world.spawn("keep", 0, Vector2.ZERO)
	var spec := world.definition(0, kind)
	_check(world.defense_tower(0) == kind and world.definition(1, kind).is_empty(),
		"Civilization ownership for " + kind)
	if spec.is_empty():
		return
	_check(spec.hp == expected[2] and spec.limit == expected[3] and spec.cost.size() == expected[4].size()
		and spec.radius == 1 and spec.tags == ["Building", "Tower"] and spec.tower
		and is_equal_approx(spec.attack.range, expected[5]) and is_equal_approx(spec.attack.cooldown, expected[6]),
		"Definition for " + kind)
	for resource in expected[4]:
		_check(spec.cost.get(resource) == expected[4][resource], "Build menu cost for " + kind)
	var site := Vector2i(6, 0)
	for tier in [1, 2, 3]:
		world.factions[0].tier = tier
		world.factions[0].definitions.clear()
		_check(world.available(0, kind) == (tier >= expected[1])
			and world.preview(0, kind, site, site).valid == (tier >= expected[1]),
			"Castle Tier gate for " + kind)
	_check(not world.preview(0, kind, Vector2i(4, 0), Vector2i(4, 0)).valid,
		kind + " covered a Keep spawn tile")
	_check(not world.preview(0, kind, Vector2i(6, 6), Vector2i(6, 6)).valid,
		kind + " covered a blocked slope")
	_check(not world.preview(0, kind, Vector2i(10, 0), Vector2i(10, 0)).valid,
		kind + " covered a walkable ford that disallows placement")
	_check(world.preview(0, kind, Vector2i(6, 10), Vector2i(6, 10)).tiles[0].reason == "Ramp passage",
		kind + " covered the sloping road")
	var original_stock := world.stock(0).duplicate()
	_check(world.build(0, kind, Vector2i(6, 8), site), "Could not build " + kind)
	var tower = world.grid.occupied.get(site)
	if not tower:
		return
	for resource in spec.cost:
		_check(world.stock(0)[resource] == original_stock[resource] - spec.cost[resource],
			"Construction cost for " + kind)
	for cell in Grid.footprint(site, 1):
		_check(world.grid.occupied.get(cell) == tower, "Incomplete tower footprint")
	_check(not tower.is_wall() and world.wall_at(site) == null, kind + " became a rampart")
	var worker := world.spawn("peasant", 0, Vector2(6, -2))
	tower.hp -= 50
	world.order_units(0, [worker.id], "repair", tower.position, tower.id)
	world.step()
	_check(tower.hp == spec.hp - 40, "Peasant could not repair " + kind)
	var sites := [Vector2i(6, -4), Vector2i(6, -8), Vector2i(6, -12),
		Vector2i(-6, 0), Vector2i(-6, 4), Vector2i(-6, 8)]
	for index in expected[3] - 1:
		_check(world.build(0, kind, sites[index], sites[index]), "Limit applied too soon for " + kind)
	var extra: Vector2i = sites[expected[3] - 1]
	var plan := world.preview(0, kind, extra, extra)
	_check(not plan.valid and plan.tiles[0].reason == "Building limit reached", "Missing limit for " + kind)


func _combat() -> void:
	var world := _duel("teutons")
	var tower := world.spawn("teuton_tower", 0, Vector2.ZERO)
	var swordsman := _target(world, "swordsman", Vector2(11.4, 0))
	_ticks(world, 8)
	_check(swordsman.hp == swordsman.max_hp, "Bastion attacked outside its range")
	swordsman.position.x = 10.5
	_ticks(world, 7)
	_check(tower.target == swordsman.id and swordsman.hp == swordsman.max_hp - 19, "Bastion anti-heavy bolt")
	for resistance in [["battering_ram", "", 7], ["ironclad_ram", "teutons", 5], ["huskarl", "vikings", 12]]:
		world = _duel("teutons", resistance[1])
		world.spawn("teuton_tower", 0, Vector2.ZERO)
		var target = _target(world, resistance[0], Vector2(5, 0))
		_ticks(world, 4)
		_check(target.max_hp - target.hp == resistance[2], "Tower resistance for " + target.kind)

	world = _duel("vikings")
	tower = world.spawn("viking_tower", 0, Vector2.ZERO)
	world.factions[0].civ = {}
	var ship := _target(world, "war_galley", Vector2(8, 0))
	_ticks(world, 5)
	_check(tower.target == ship.id and ship.hp == ship.max_hp - 21 and ship.effects.has("Burning"),
		"Watchtower anti-ship burning in a bare test world")

	world = _duel("ottomans")
	world.spawn("ottoman_tower", 0, Vector2.ZERO)
	var ram := _target(world, "battering_ram", Vector2(6, 0))
	var knight := _target(world, "heavy_knight", Vector2(6, 1))
	var outside := _target(world, "heavy_knight", Vector2(6, 2))
	world.add_faction(2, STOCK)
	world.ally(0, 2)
	var ally := world.spawn("peasant", 2, Vector2(5, 0))
	_ticks(world, 6)
	_check(ram.hp == ram.max_hp - 50 and knight.hp == knight.max_hp - 50
		and outside.hp == outside.max_hp and ally.hp == ally.max_hp, "Bombard gunpowder splash and friendly fire")

	world = _duel("japanese")
	world.spawn("japanese_tower", 0, Vector2.ZERO)
	var archer := _target(world, "archer", Vector2(8, 0))
	var launches := []
	for i in 30:
		world.step()
		for event in world.events:
			if event.type == "launch":
				launches.append(world.tick)
		world.events.clear()
	_check(launches == [1, 10, 20, 29] and archer.hp == archer.max_hp - 45, "Yagura fire cadence and counter")


func _duel(civ: String, enemy := "") -> World:
	var world := World.new()
	world.add_faction(0, STOCK, civ)
	world.add_faction(1, STOCK, enemy)
	return world


func _target(world: World, kind: String, at: Vector2) -> Actor:
	var unit := world.spawn(kind, 1, at)
	unit.order = "stop"
	return unit


func _ticks(world: World, count: int) -> void:
	for i in count:
		world.step()


func _ai(civ: String) -> void:
	var world := _duel(civ)
	var home := Vector2(25, 0)
	world.spawn("keep", 0, home)
	world.factions[0].tier = TOWERS[civ][1]
	world.controllers.append(AI.new(0, 1, 1, home, -1))
	_ticks(world, 40)
	var towers := world.actors.values().filter(func(actor): return actor.kind == TOWERS[civ][0])
	_check(towers.size() == 1 and towers[0].position.x < home.x and absf(towers[0].position.y) >= 6,
		"AI did not fortify its own perimeter as " + civ)


func _hud_and_models() -> void:
	var launcher = Launcher.instantiate()
	root.add_child(launcher)
	for civ: String in TOWERS:
		var kind: String = TOWERS[civ][0]
		launcher.settings = {"player": civ, "opponent": "teutons", "map": "twin_castles", "difficulty": 1}
		launcher.start_match()
		var game = launcher.arena.skirmish
		game.open_menu("build")
		game.hud._set_tab("Military")
		var spec: Dictionary = game.world.definition(0, kind)
		var buttons: Array[Node] = game.hud._body.find_children("*", "Button", true, false)
		var tower: Button = buttons.back()
		_check(tower.text.begins_with(spec.name + "\n") and tower.text.contains(game.hud._cost(spec.cost))
			and tower.text.contains("Castle Tier") and tower.disabled == (spec.tier != 1),
			"Military build choice for " + civ)
		game.world.factions[0].tier = spec.tier
		game.hud.refresh()
		tower = game.hud._body.find_children("*", "Button", true, false).back()
		_check(not tower.disabled and tower.get_parent().get_child_count() == 6, "Unlocked Military grid for " + civ)
		tower.pressed.emit()
		_check(game.placement_kind == kind and game.camera.placement_mode, "Build action did not arm " + kind)
		var model: Node3D = launcher.arena.models.make(kind, 0)
		_check(model.find_child("DamageFX", true, false) != null, "Missing damage socket for " + kind)
		var tinted := false
		var meshes := model.find_children("*", "MeshInstance3D", true, false)
		if model is MeshInstance3D:
			meshes.append(model)
		for mesh: MeshInstance3D in meshes:
			for surface in mesh.mesh.get_surface_count():
				tinted = tinted or mesh.get_surface_override_material(surface) != null
		_check(tinted, "Missing faction paint for " + kind)
		model.free()
	launcher.queue_free()


func _check(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		push_error(description)
