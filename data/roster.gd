extends RefCounted

const RESOURCES := ["Food", "Wood", "Metal", "Gold"]
const TAGS := [
	"Worker", "LightWarrior", "HeavyWarrior", "LightShooter", "HeavyShooter",
	"LightCavalry", "HeavyCavalry", "SiegeWeapon", "Bomb", "Naval", "Ship",
	"SeaBuilding", "Building", "Wall", "Fence", "Organic", "Animal",
]
const MARKET := {"Food": [8, 4], "Wood": [6, 4], "Metal": [13, 6]}
const UNITS := {
	"peasant": {
		"name": "Peasant", "hp": 100, "speed": 3.0, "pop": 1, "cost": {"Food": 15}, "ticks": 50,
		"tags": ["Worker", "Organic"], "attack": {"base": 7, "range": 1.2, "cooldown": 10},
	},
	"spearman": {
		"name": "Spearman", "hp": 180, "speed": 3.5, "pop": 1, "cost": {"Wood": 20, "Gold": 5},
		"ticks": 70, "tags": ["LightWarrior", "Organic"], "attack": {"base": 20, "range": 1.6,
			"cooldown": 11, "bonus": {"LightCavalry": 20, "HeavyCavalry": 20, "Building": -10}},
	},
	"swordsman": {
		"name": "Swordsman", "hp": 250, "speed": 3.0, "pop": 1, "cost": {"Metal": 10, "Gold": 10},
		"ticks": 70, "tags": ["HeavyWarrior", "Organic"], "attack": {"base": 25, "range": 1.3,
			"cooldown": 10, "bonus": {"Building": -10}},
	},
	"archer": {
		"name": "Archer", "hp": 150, "speed": 3.0, "pop": 1, "cost": {"Food": 10, "Wood": 15},
		"ticks": 70, "tags": ["LightShooter", "Organic"], "attack": {"base": 8, "range": 8.0,
			"cooldown": 13, "projectile": 16.0, "bonus": {"LightWarrior": 3, "LightShooter": 3, "Building": -5}},
	},
	"crossbowman": {
		"name": "Crossbowman", "hp": 200, "speed": 3.0, "pop": 1, "cost": {"Food": 25, "Metal": 5},
		"ticks": 100, "tags": ["HeavyShooter", "Organic"], "attack": {"base": 12, "range": 8.0,
			"cooldown": 15, "projectile": 25.0, "bonus": {"HeavyWarrior": 15, "LightCavalry": 15, "Building": -7}},
	},
	"light_cavalry": {
		"name": "Light Cavalry", "hp": 200, "speed": 4.8, "pop": 2, "cost": {"Food": 20, "Wood": 15},
		"ticks": 100, "tags": ["LightCavalry", "Organic"], "attack": {"base": 14, "range": 1.5,
			"cooldown": 11, "bonus": {"Worker": 10, "SiegeWeapon": 10, "Building": -6}},
	},
	"heavy_knight": {
		"name": "Heavy Knight", "hp": 350, "speed": 5.0, "pop": 2, "cost": {"Food": 25, "Gold": 15},
		"ticks": 150, "tags": ["HeavyCavalry", "Organic"], "attack": {"base": 30, "range": 1.7,
			"cooldown": 14, "bonus": {"LightShooter": 30, "HeavyShooter": 30, "SiegeWeapon": 40, "Building": -25}},
	},
	"battering_ram": {
		"name": "Battering Ram", "hp": 1200, "speed": 1.5, "pop": 3, "cost": {"Wood": 40, "Gold": 20},
		"ticks": 150, "tags": ["SiegeWeapon"], "resistance": {"arrow": 0.55, "tower": 0.55}, "attack": {"base": 5, "range": 1.5,
			"cooldown": 18, "damage_type": "siege", "bonus": {"Building": 55}},
	},
	"catapult": {
		"name": "Catapult", "hp": 300, "speed": 2.0, "pop": 3, "cost": {"Wood": 45, "Gold": 25},
		"ticks": 200, "tags": ["SiegeWeapon"], "attack": {"base": 8, "range": 12.0, "cooldown": 23,
			"projectile": 9.0, "arc": 3.0, "splash": 1.5, "damage_type": "siege",
			"bonus": {"Building": 35, "Worker": 10, "LightWarrior": 10, "LightShooter": 10}},
	},
	"war_galley": {
		"name": "War Galley", "hp": 600, "speed": 3.0, "pop": 2, "cost": {"Wood": 45, "Gold": 20},
		"ticks": 200, "tags": ["Naval", "Ship"], "attack": {"base": 18, "range": 9.0, "cooldown": 18,
			"projectile": 12.0, "arc": 1.1, "splash": 1.0, "effect": "Burning", "bonus": {"Ship": 12}},
	},
	"fishing_boat": {
		"name": "Fishing Boat", "hp": 200, "speed": 2.6, "pop": 1, "cost": {"Wood": 25},
		"ticks": 100, "tags": ["Naval", "Ship"], "gather_rate": 1.0,
	},
	"transport_ship": {
		"name": "Transport Ship", "hp": 700, "speed": 2.5, "pop": 2,
		"cost": {"Wood": 40, "Gold": 15}, "ticks": 150, "tags": ["Naval", "Ship"],
		"capacity": 12, "unboard_ticks": 10,
	},
}
const BUILDINGS := {
	"keep": {"name": "Keep", "hp": 1600, "pop": 10, "drop_off": true, "radius": 2,
		"trains": ["peasant"]},
	"house": {"name": "House", "hp": 250, "pop": 10, "limit": 50, "cost": {"Wood": 40}, "radius": 1},
	"wheat_farm": {"name": "Farm", "hp": 250, "limit": 4, "cost": {"Wood": 55}, "radius": 1},
	"barracks": {"name": "Barracks", "hp": 650, "cost": {"Wood": 120, "Metal": 30}, "radius": 1,
		"trains": ["spearman", "swordsman"]},
	"shooting_range": {"name": "Shooting Range", "hp": 520, "cost": {"Wood": 120, "Metal": 20}, "radius": 1,
		"trains": ["archer", "crossbowman"]},
	"stable": {"name": "Stable", "hp": 600, "cost": {"Wood": 130, "Gold": 45}, "radius": 1,
		"trains": ["light_cavalry", "heavy_knight"]},
	"siege_workshop": {"name": "Siege Workshop", "hp": 720, "cost": {"Wood": 160, "Metal": 65}, "radius": 1,
		"trains": ["battering_ram", "catapult"]},
	"shipyard": {"name": "Shipyard", "hp": 550, "cost": {"Wood": 95, "Metal": 30}, "radius": 1,
		"trains": ["fishing_boat", "war_galley", "transport_ship"]},
	"storage": {"name": "Outpost", "hp": 850, "cost": {"Wood": 140, "Metal": 35}, "radius": 1,
		"storage": 250, "drop_off": true, "territory": true},
	"market": {"name": "Market", "hp": 450, "cost": {"Wood": 110, "Gold": 35}, "radius": 1},
}
const WALLS := {
	"wooden_wall_segment": {"hp": 2000, "cost": {"Wood": 3}},
	"wooden_wall_corner": {"hp": 2000, "cost": {"Wood": 3}},
	"wooden_wall_gate": {"hp": 2000, "cost": {"Wood": 20}, "gate": true},
	"wooden_wall_tower": {"hp": 2000, "cost": {"Wood": 20}, "tower": true, "attack": {"base": 8, "range": 8.0, "cooldown": 13, "projectile": 18.0, "damage_type": "tower"}},
	"wooden_wall_stairs": {"hp": 2000, "cost": {"Wood": 10}, "stairs": true},
	"stone_wall_segment": {"hp": 2500, "cost": {"Gold": 1}},
	"stone_wall_corner": {"hp": 2500, "cost": {"Gold": 1}},
	"stone_wall_gate": {"hp": 2500, "cost": {"Gold": 20}, "gate": true},
	"stone_wall_tower": {"hp": 2500, "cost": {"Gold": 20}, "tower": true, "attack": {"base": 8, "range": 8.0, "cooldown": 13, "projectile": 18.0, "damage_type": "tower"}},
	"stone_wall_stairs": {"hp": 2000, "cost": {"Wood": 10}, "stairs": true},
}


static func definition(kind: String) -> Dictionary:
	if UNITS.has(kind):
		return UNITS[kind]
	if WALLS.has(kind):
		return WALLS[kind]
	return BUILDINGS.get(kind, {})


static func caption(kind: String) -> String:
	if kind.ends_with("_wall_segment"):
		return kind.get_slice("_", 0).capitalize() + " Wall"
	return definition(kind).get("name", kind.replace("_", " ").capitalize())
