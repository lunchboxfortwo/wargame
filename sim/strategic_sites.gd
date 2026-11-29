extends RefCounted

const ICE_CROSSINGS := [-20, 0, 20]
const BEACONS := {
	"North Ridge": Vector2(0, -33),
	"Center Ruins": Vector2(0, 0),
	"South Harbor": Vector2(0, 28),
}
const CITADEL_CORNERS := [
	Vector2i(-7, -14), Vector2i(7, -14), Vector2i(14, -7), Vector2i(14, 7),
	Vector2i(7, 14), Vector2i(-7, 14), Vector2i(-14, 7), Vector2i(-14, -7),
]
const CITADEL_GATES := [Vector2i(0, -14), Vector2i(14, 0), Vector2i(0, 14), Vector2i(-14, 0)]

const LANES := {
	"archipelago_river": [-22, 2, 23],
	"twin_castles": [-25, 1, 25],
	"frostfjord_crossing": ICE_CROSSINGS,
	"three_beacons": [-33, 0, 28],
	"citadel_of_the_sun": [-30, 0, 30],
}

# The first two sites on each side are the natural and third. Center sites are contested.
const EXPANSIONS := {
	"archipelago_river": [Vector2(33, 6), Vector2(42, 28), Vector2(26, -18)],
	"twin_castles": [Vector2(33, -10), Vector2(43, 28), Vector2(24, -24)],
	"frostfjord_crossing": [Vector2(31, 5), Vector2(44, 29), Vector2(23, -19)],
	"three_beacons": [Vector2(32, 3), Vector2(43, 27), Vector2(14, -28)],
	"citadel_of_the_sun": [Vector2(33, 5), Vector2(49, 39), Vector2(36, -39)],
}


static func expansions(map_id: String, direction: int) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for point: Vector2 in EXPANSIONS.get(map_id, []):
		result.append(-point * direction)
	return result
