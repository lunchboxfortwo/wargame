extends RefCounted

const ICE_CROSSINGS := [-20, 20]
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
