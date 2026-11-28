extends RefCounted

const Roster := preload("roster.gd")
const IDS := ["teutons", "vikings", "ottomans", "japanese"]
const UPGRADES := {
	1: {"cost": {"Food": 120, "Gold": 80}, "ticks": 250},
	2: {"cost": {"Food": 200, "Metal": 150, "Gold": 150}, "ticks": 350},
}
const TIERS := {
	"swordsman": 2, "crossbowman": 2, "stable": 2, "light_cavalry": 2,
	"market": 2, "siege_workshop": 2, "battering_ram": 2, "war_galley": 2,
	"transport_ship": 2, "heavy_knight": 3, "catapult": 3,
}

static var _configs := {}


static func config(id: String) -> Dictionary:
	if not IDS.has(id):
		return {}
	if not _configs.has(id):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/civs/" + id + ".json"))
		assert(parsed is Dictionary and parsed.civ_id == id, "Invalid civilization file: " + id)
		_configs[id] = parsed
	return _configs[id]


static func definition(kind: String, civ: Dictionary, tier: int) -> Dictionary:
	if kind in civ.get("disabled_units", []) or kind in civ.get("disabled_buildings", []):
		return {}
	var uniques: Dictionary = civ.get("unique_units", {})
	var buildings: Dictionary = civ.get("unique_buildings", {})
	var spec: Dictionary = buildings.get(kind, uniques.get(kind, Roster.definition(kind))).duplicate(true)
	if spec.is_empty():
		return spec
	spec.tier = int(spec.get("tier", 2 if kind.begins_with("stone_wall_") else TIERS.get(kind, 1)))
	if spec.has("trains"):
		for unit in uniques:
			if uniques[unit].producer == kind:
				spec.trains.append(unit)
	var producer: String = spec.get("producer", "")
	if producer.is_empty() and spec.has("speed"):
		for building in Roster.BUILDINGS:
			if kind in Roster.BUILDINGS[building].get("trains", []):
				producer = building
				break
	for rule in civ.get("modifiers", []):
		if tier < rule.get("tier", 1) or rule.stat in spec.get("includes_civ_bonus", []):
			continue
		var matches: bool = kind in rule.get("kinds", []) or producer in rule.get("producers", [])
		for tag in rule.get("tags", []):
			matches = matches or tag in spec.get("tags", [])
		if matches:
			_apply(spec, rule.stat, rule.factor)
	return spec


static func _apply(spec: Dictionary, path: String, factor: float) -> void:
	var parts := path.split(".")
	var section: Dictionary = spec.get(parts[0], {}) if parts.size() == 2 else spec
	var key := parts[-1]
	if section.has(key):
		var value: float = section[key] * factor
		section[key] = roundi(snappedf(value, 0.000001)) if key in ["hp", "ticks", "unboard_ticks", "Wood"] else snappedf(value, 0.000001)
