extends SceneTree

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
				if spec.get("tower", false):
					entry.attack = spec.attack
				roster["farm" if kind == "wheat_farm" else kind] = entry
			tiers.append(roster)
		civilizations[id] = tiers
	var output := JSON.stringify({"civs": civilizations, "upgrades": Civs.UPGRADES}, "  ") + "\n"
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
