extends RefCounted

const ASSET_DIR := "res://assets/audio/voices/"
const UNIT_BANKS := {
	"peasant": "peasant",
	"spearman": "infantry", "swordsman": "infantry",
	"archer": "ranged", "crossbowman": "ranged", "janissary": "ranged", "yumi_archer": "ranged",
	"light_cavalry": "cavalry", "heavy_knight": "cavalry",
	"battering_ram": "siege", "catapult": "siege", "ironclad_ram": "siege",
	"war_galley": "naval", "fishing_boat": "naval", "transport_ship": "naval",
	"teutonic_knight": "teutonic_knight", "huskarl": "huskarl", "viking_longboat": "viking_longboat",
	"great_turkish_bombard": "great_turkish_bombard", "samurai": "samurai",
}

# Each speaker records readiness, assent and attack. Where a speaker has no
# dedicated line, use their own general assent and readiness for that order.
const EXTRA_LINES := {
	"peasant": ["move", "gather", "build", "hold"],
	"infantry": ["move", "hold", "board"],
	"ranged": ["move", "hold"],
	"cavalry": ["move", "hold"],
	"siege": ["move", "hold"],
	"naval": ["move", "hold", "board", "gather"],
	"huskarl": ["move"],
	"viking_longboat": ["move", "board"],
	"great_turkish_bombard": ["deploy", "pack"],
}


static func clips(bank: String, intent: String) -> PackedStringArray:
	var line: String = {
		"attack_move": "attack", "repair": "build",
	}.get(intent, intent)
	if line not in ["select", "attack"] and line not in EXTRA_LINES.get(bank, []):
		line = "assent"
	var alternate := "select" if line == "assent" else "assent"
	return [ASSET_DIR + bank + "_" + line + ".ogg", ASSET_DIR + bank + "_" + alternate + ".ogg"]
