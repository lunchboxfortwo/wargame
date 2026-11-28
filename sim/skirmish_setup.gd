extends RefCounted

const World := preload("world.gd")
const Actor := preload("actor.gd")
const AI := preload("ai/skirmish_ai.gd")
const STARTING_STOCK := {"Food": 215, "Wood": 215, "Metal": 125, "Gold": 125}


static func seed(world: World, map_id: String, civs: Array, difficulty: int, both_ai := false) -> void:
	for faction in civs.size():
		world.add_faction(faction, STARTING_STOCK, civs[faction])
		var side := 1 if faction == 0 else -1
		var keep_at := Vector2(-34, -5) * side
		if map_id == "twin_castles":
			keep_at = Vector2(-35, -3) * side
		_base(world, faction, keep_at, side)
		if map_id == "twin_castles":
			_fortify_plateau(world, faction, Vector2i(keep_at), side)
		add_resource_clusters(world, keep_at, side)
		if faction == 1 or both_ai:
			world.controllers.append(AI.new(faction, 1 - faction, difficulty, keep_at, side))
	if map_id == "archipelago_river":
		for at in [Vector2(-17, 15), Vector2(16, -11), Vector2(-6, 18), Vector2(5, -16)]:
			if world.grid.traversable(Vector2i(at), true):
				world.add_source("fish_shoal", at, "Food", 1400)


static func _base(world: World, faction: int, center: Vector2, side: int) -> void:
	for entry in [
		["keep", Vector2.ZERO], ["house", Vector2(-7, 2)], ["wheat_farm", Vector2(-4, 6)],
		["barracks", Vector2(7, -1)], ["shooting_range", Vector2(0, -7)],
	]:
		var at: Vector2 = center + entry[1] * side
		world.spawn(entry[0], faction, at)

	var sources: Array[Actor] = [
		world.add_source("oak_tree", center + Vector2(-11, 1) * side, "Wood", 1400),
		world.add_source("gold_ore", center + Vector2(-7, -4) * side, "Gold", 1000),
		world.add_source("metal_ore", center + Vector2(5, 7) * side, "Metal", 1000),
		world.add_source("pine_tree", center + Vector2(-9, 7) * side, "Wood", 1250),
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
	var front := center + Vector2i(10 * side, 0)
	for z in [-6, -5, -4, -3, 3, 4, 5, 6]:
		var tile := front + Vector2i(0, z * side)
		if world.grid.traversable(tile) and not world.grid.occupied.has(tile):
			world.spawn("wooden_wall_tower" if abs(z) == 6 else "wooden_wall_segment",
				faction, Vector2(tile), Vector2.RIGHT)
