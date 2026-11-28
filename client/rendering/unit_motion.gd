extends RefCounted

# Travel per cycle, then the vertical, roll, and pitch amplitudes.
const INFANTRY := Vector4(0.82, 0.16, 0.14, 0.08)
const CAVALRY := Vector4(1.65, 0.22, 0.08, 0.17)
const SIEGE := Vector4(1.24, 0.05, 0.05, 0.05)
const SHIP := Vector4(4.00, 0.10, 0.06, 0.06)

var _profile := INFANTRY
var _phase := 0.0
var _stride := 0.0
var _work_phase := 0.0
var _work := 0.0
var _action := 0.0
var _recoil := false
var _naval: bool


func _init(tags: Array) -> void:
	_naval = "Naval" in tags
	if _naval:
		_profile = SHIP
	elif "LightCavalry" in tags or "HeavyCavalry" in tags:
		_profile = CAVALRY
	elif "SiegeWeapon" in tags:
		_profile = SIEGE


func strike(recoil: bool) -> void:
	_action = 1.0
	_recoil = recoil


func pose(model: Node3D, travel: float, speed: float, working: bool, deployed: float, delta: float) -> void:
	if delta <= 0.0:
		return
	var blend := 1.0 - exp(-delta * 16.0)
	_stride = lerpf(_stride, clampf(travel / (speed * delta), 0.0, 1.0), blend)
	_work = lerpf(_work, 1.0 if working else 0.0, blend)
	_phase = fposmod(_phase + travel * TAU / _profile.x, TAU)
	_work_phase = fposmod(_work_phase + delta * TAU * 1.7, TAU)
	var chop := sin(_work_phase) * _work
	var hop := sin(_phase) if _naval else absf(sin(_phase))
	var action_amount := _action * _action
	var forward := Vector3(sin(model.rotation.y), 0.0, cos(model.rotation.y))
	model.position = Vector3.UP * (hop * _profile.y * _stride + absf(chop) * 0.04)
	model.position += forward * (action_amount * (-0.24 if _recoil else 0.23) + chop * 0.10)
	model.rotation.x = sin(_phase * 2.0) * _profile.w * _stride - 0.15 * deployed
	model.rotation.x += (0.14 if _recoil else -0.19) * action_amount - 0.20 * chop
	model.rotation.z = cos(_phase) * _profile.z * _stride + 0.10 * chop
	_action = move_toward(_action, 0.0, delta * 4.2)
