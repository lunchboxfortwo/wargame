extends RefCounted

const ICE_CROSSINGS := [-12, 12]
const BEACONS := {
	"North Ridge": Vector2(0, -20),
	"Center Ruins": Vector2(0, 0),
	"South Harbor": Vector2(0, 17),
}
const CITADEL_CORNERS := [
	Vector2i(-5, -10), Vector2i(5, -10), Vector2i(10, -5), Vector2i(10, 5),
	Vector2i(5, 10), Vector2i(-5, 10), Vector2i(-10, 5), Vector2i(-10, -5),
]
const CITADEL_GATES := [Vector2i(0, -10), Vector2i(10, 0), Vector2i(0, 10), Vector2i(-10, 0)]
