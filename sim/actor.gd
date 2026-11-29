extends RefCounted

var id: int
var kind: String
var faction: int
var position: Vector2
var facing := Vector2.DOWN
var definition: Dictionary
var hp: int
var max_hp: int
var tags: Array
var cell := Vector2i.ZERO
var gate_open := false
var rampart := false

var order := "idle"
var destination := Vector2.ZERO
var target := 0
var route := PackedVector2Array()
var route_goal := Vector2i(9999, 9999)
var route_revision := -1
var route_retry := 0

var source := 0
var drop_off := 0
var resource := ""
var supply := 0
var carry := 0
var work_ticks := 0
var build_sites: Array[int] = []

var attack_state := "idle"
var cooldown := 0.0
var gather_progress := 0.0
var repair_at := 0
var repair_cost := {}
var deploy_state := "packed"
var deploy_end := 0
var carrier := 0
var passengers: Array[int] = []
var unload_at := 0
var effects := {}
var queue: Array[Dictionary] = []


func is_unit() -> bool:
	return definition.has("speed")


func is_wall() -> bool:
	return tags.has("Wall")


func is_naval() -> bool:
	return tags.has("Ship")


func radius() -> float:
	return float(definition.get("radius", 0.46 if is_unit() else 0.5))
