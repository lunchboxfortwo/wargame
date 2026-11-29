extends RefCounted

const World := preload("world.gd")
const Actor := preload("actor.gd")
const AI := preload("ai/skirmish_ai.gd")
const Sites := preload("strategic_sites.gd")
const STARTING_STOCK := {"Food": 215, "Wood": 215, "Metal": 125, "Gold": 125}
const FROSTFJORD_STOCK := {"Food": 215, "Wood": 270, "Metal": 125, "Gold": 125}
const BANDITS := 2


static func keep_position(map_id: String, faction: int) -> Vector2:
	var side := 1 if faction == 0 else -1
	match map_id:
		"archipelago_river":
			return Vector2(-57, -8) if faction == 0 else Vector2(57, 9)
		"twin_castles":
			return Vector2(-58, -5) * side
		_:
			return Vector2(-58, -8) * side


static func seed(world: World, map_id: String, civs: Array, difficulty: int, both_ai := false) -> void:
	for faction in civs.size():
		var frostfjord := map_id == "frostfjord_crossing"
		world.add_faction(faction, FROSTFJORD_STOCK if frostfjord else STARTING_STOCK, civs[faction])
		var side := 1 if faction == 0 else -1
		var keep_at := keep_position(map_id, faction)
		_base(world, faction, keep_at, side, frostfjord)
		if map_id == "twin_castles":
			_fortify_plateau(world, faction, Vector2i(keep_at), side)
		if not frostfjord:
			add_resource_clusters(world, keep_at, side)
		else:
			world.add_source("gold_ore", keep_at + Vector2(-4, -7) * side, "Gold", 1600)
			world.add_source("metal_ore", keep_at + Vector2(7, 9) * side, "Metal", 1600)
		if faction == 1 or both_ai:
			world.controllers.append(AI.new(faction, 1 - faction, difficulty, keep_at, side))
	_add_expansions(world, map_id)
	match map_id:
		"archipelago_river":
			_fish(world, [Vector2(-20, 24), Vector2(20, -20), Vector2(-10, 35), Vector2(10, -34)])
		"frostfjord_crossing":
			for crossing: int in Sites.ICE_CROSSINGS:
				for x in [-8, -5, -3, 3, 5, 8]:
					world.add_source("pine_tree", Vector2(x, crossing + 2 * signi(x)), "Wood", 650)
			_fish(world, [Vector2(-9, -36), Vector2(9, 37), Vector2(0, -53), Vector2(0, 53)])
		"three_beacons":
			for label: String in Sites.BEACONS:
				world.add_beacon(label, Sites.BEACONS[label])
			for at in [Vector2(-20, -26), Vector2(20, 25), Vector2(-24, 18), Vector2(24, -20)]:
				world.add_source("oak_tree", at, "Wood", 550)
			_fish(world, [Vector2(-8, 43), Vector2(15, 51), Vector2(-15, 57)])
		"citadel_of_the_sun":
			_seed_citadel(world)


static func _add_expansions(world: World, map_id: String) -> void:
	for side in [-1, 1]:
		var bank := 37 if map_id in ["archipelago_river", "twin_castles"] else 23
		for entry in [
			["gold_ore", Vector2(bank, 11), "Gold", 1800],
			["metal_ore", Vector2(bank + 2, -13), "Metal", 1800],
			["pine_tree", Vector2(bank + 1, 16), "Wood", 1000],
			["oak_tree", Vector2(bank + 3, 18), "Wood", 1000],
		]:
			var at: Vector2 = entry[1] * side
			if map_id == "frostfjord_crossing":
				if entry[2] == "Wood":
					at = Vector2(19, at.y * side - 14) * side
			if world.grid.traversable(Vector2i(at), false, true):
				world.add_source(entry[0], at, entry[2], entry[3])


static func _base(world: World, faction: int, center: Vector2, side: int, frostfjord: bool) -> void:
	for entry in [
		["keep", Vector2.ZERO], ["house", Vector2(-7, 2)], ["wheat_farm", Vector2(-4, 6)],
		["barracks", Vector2(7, -1)], ["shooting_range", Vector2(0, -7)],
	]:
		var at: Vector2 = center + entry[1] * side
		world.spawn(entry[0], faction, at)

	var sources: Array[Actor] = [
		world.add_source("pine_tree" if frostfjord else "oak_tree", center + Vector2(-11, 1) * side,
			"Wood", 160 if frostfjord else 1400),
		world.add_source("gold_ore", center + Vector2(-7, -4) * side, "Gold", 2000 if frostfjord else 1000),
		world.add_source("metal_ore", center + Vector2(5, 7) * side, "Metal", 2000 if frostfjord else 1000),
		world.add_source("pine_tree", center + Vector2(-9, 7) * side, "Wood", 160 if frostfjord else 1250),
	]
	var farm: Actor = world.grid.occupied[Vector2i(center + Vector2(-4, 6) * side)]
	sources.append(farm)
	for index in 6:
		var at := center + Vector2(-2 + index, 3) * side
		var worker := world.spawn("peasant", faction, at)
		if index < sources.size():
			var source := sources[index]
			world.order_units(faction, [worker.id], "gather", source.position, source.id)
	for offset in [Vector2(6, 3), Vector2(8, 3)]:
		world.spawn("spearman", faction, center + offset * side)
	world.spawn("archer", faction, center + Vector2(9, 5) * side)


static func _fish(world: World, points: Array) -> void:
	for at: Vector2 in points:
		if world.grid.traversable(Vector2i(at), true):
			world.add_source("fish_shoal", at, "Food", 1400)


static func _seed_citadel(world: World) -> void:
	world.add_faction(BANDITS, {}, "", false)
	for index in Sites.CITADEL_CORNERS.size():
		var at: Vector2i = Sites.CITADEL_CORNERS[index]
		var end: Vector2i = Sites.CITADEL_CORNERS[(index + 1) % Sites.CITADEL_CORNERS.size()]
		var step := (end - at).sign()
		var facing := Vector2(-step.y, step.x).normalized()
		while at != end:
			var kind := "stone_wall_segment"
			if at in Sites.CITADEL_GATES:
				kind = "stone_wall_gate"
			elif at in [Sites.CITADEL_CORNERS[0], Sites.CITADEL_CORNERS[4]]:
				kind = "stone_wall_tower"
			world.spawn(kind, BANDITS, Vector2(at), facing)
			at += step
	for at in [Vector2(-7, -3), Vector2(7, 3), Vector2(3, -6), Vector2(-3, 6)]:
		var archer := world.spawn("archer", BANDITS, (at * 1.4).round())
		world.order_units(BANDITS, [archer.id], "hold")
	for at in [Vector2(-9, 0), Vector2(9, 0)]:
		var spear := world.spawn("spearman", BANDITS, (at * 1.4).round())
		world.order_units(BANDITS, [spear.id], "hold")
	for at in [Vector2(-3, -2), Vector2(3, 2)]:
		world.add_source("gold_ore", at, "Gold", 2400)
	for at in [Vector2(-3, 2), Vector2(3, -2)]:
		world.add_source("metal_ore", at, "Metal", 2400)


static func add_resource_clusters(world: World, center: Vector2, side: int) -> void:
	for entry in [
		["pine_tree", Vector2(-11, -5), "Wood", 550],
		["oak_tree", Vector2(-10, -8), "Wood", 500],
		["pine_tree", Vector2(-12, 5), "Wood", 550],
		["pine_tree", Vector2(-12, 8), "Wood", 550],
		["gold_ore", Vector2(-4, -7), "Gold", 450],
		["metal_ore", Vector2(7, 9), "Metal", 450],
	]:
		var cell := Vector2i(center + Vector2(entry[1]) * side)
		if world.grid.traversable(cell, false, true) and not world.grid.occupied.has(cell) and not world._unit_at(cell):
			world.add_source(entry[0], Vector2(cell), entry[2], entry[3])


static func _fortify_plateau(world: World, faction: int, center: Vector2i, side: int) -> void:
	var front := center + Vector2i(15 * side, 0)
	for z in [-6, -5, -4, -3, 3, 4, 5, 6]:
		var tile := front + Vector2i(0, z * side)
		if world.grid.traversable(tile) and not world.grid.occupied.has(tile):
			world.spawn("wooden_wall_tower" if abs(z) == 6 else "wooden_wall_segment",
				faction, Vector2(tile), Vector2.RIGHT)
