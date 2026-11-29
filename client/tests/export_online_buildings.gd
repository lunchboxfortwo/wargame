extends SceneTree

const Grid := preload("res://sim/grid.gd")
const MAPS := [
	preload("res://maps/archipelago_river.gd"), preload("res://maps/twin_castles.gd"),
	preload("res://maps/frostfjord_crossing.gd"), preload("res://maps/three_beacons.gd"),
	preload("res://maps/citadel_of_the_sun.gd"),
]
const Civs := preload("res://data/civilizations.gd")
const Catalog := preload("res://data/roster.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or args[0] not in ["--write", "--check"]:
		printerr("Pass --write or --check followed by the server catalog path.")
		quit(1)
		return
	var civilizations := {}
	for id: String in Civs.IDS:
		var civ := Civs.config(id)
		var kinds: Array = Catalog.BUILDINGS.keys() + Catalog.WALLS.keys() + civ.unique_buildings.keys()
		var tiers := []
		for tier in [1, 2, 3]:
			var roster := {}
			for kind: String in kinds:
				var spec := Civs.definition(kind, civ, tier)
				if not spec.has("cost") or spec.tier > tier:
					continue
				var entry := {"hp": spec.hp, "cost": spec.cost, "limit": spec.get("limit", 999),
					"radius": spec.get("radius", 0), "pop": spec.get("pop", 0)}
				if spec.get("territory", false):
					entry.territory = true
				if spec.get("tower", false):
					entry.attack = spec.attack
				roster["farm" if kind == "wheat_farm" else kind] = entry
			tiers.append(roster)
		civilizations[id] = tiers
	var output := JSON.stringify({"civs": civilizations, "upgrades": Civs.UPGRADES, "terrain": _terrain()}, "  ") + "\n"
	if args[0] == "--check":
		if FileAccess.get_file_as_string(args[1]) != output:
			printerr("The online building catalog is out of date.")
			quit(1)
			return
	else:
		var file := FileAccess.open(args[1], FileAccess.WRITE)
		if not file or not file.store_string(output):
			printerr("Could not write the online building catalog.")
			quit(1)
			return
	quit()

# Each cell encodes land placement, coastal placement, water travel, ramp and land travel.
func _terrain() -> Dictionary:
	var maps := {}
	for script in MAPS:
		var map = script.new()
		if map.map_id in ["archipelago_river", "twin_castles"]:
			map._islands = map._make_islands()
		var flags := PackedByteArray()
		for z in range(Grid.BOUNDS.position.y, Grid.BOUNDS.end.y):
			for x in range(Grid.BOUNDS.position.x, Grid.BOUNDS.end.x):
				var cell := Vector2i(x, z)
				var value := int(map.walkable(cell, false, true))
				value |= int(map.walkable(cell, true, true)) << 1
				value |= int(map.walkable(cell, true, false)) << 2
				value |= int(map.tower_ramp(cell)) << 3
				value |= int(map.walkable(cell, false, false)) << 4
				flags.append(value)
		maps[map.map_id] = Marshalls.raw_to_base64(flags.compress(FileAccess.COMPRESSION_DEFLATE))
		map.free()
	return maps
