extends RefCounted

# Travel per cycle, then vertical, roll and pitch amplitudes.
const INFANTRY := Vector4(0.82, 0.16, 0.14, 0.08)
const CAVALRY := Vector4(1.65, 0.32, 0.12, 0.23)
const SIEGE := Vector4(1.24, 0.09, 0.11, 0.13)
const SHIP := Vector4(4.00, 0.10, 0.06, 0.06)
const COIL_TIME := 0.12
const WORK_PERIOD := 0.46

var work_impact := false
var footstep := false
var striking := false
var flash := false
var engaged := false
var draw := 0.0
var _kind: String
var _work_kind := ""

var _profile := INFANTRY
var _phase := 0.0
var _stride := 0.0
var _work_phase := 0.0
var _work := 0.0
var _stance := 0.0
var _clock := 0.0
var _action := ""
var _action_time := 0.0
var _hit := 0.0
var _naval: bool
var _base_scale := Vector3.ONE


func _init(tags: Array, base_scale := Vector3.ONE, phase_offset := 0.0, kind := "") -> void:
	_kind = kind
	_base_scale = base_scale
	_clock = phase_offset
	_naval = "Ship" in tags or "Naval" in tags
	if _naval:
		_profile = SHIP
	elif "LightCavalry" in tags or "HeavyCavalry" in tags:
		_profile = CAVALRY
	elif "SiegeWeapon" in tags:
		_profile = SIEGE


func strike(recoil: bool) -> void:
	_action = "recoil" if recoil else "melee"
	_action_time = 0.0


func release() -> void:
	_action = "release"
	_action_time = 0.0


func flinch() -> void:
	_hit = 0.22


func pose(model: Node3D, travel: float, speed: float, work_kind: String, deployed: float, delta: float) -> void:
	work_impact = false
	footstep = false
	striking = false
	if delta <= 0.0:
		return
	var blend := 1.0 - exp(-delta * 16.0)
	_stride = lerpf(_stride, clampf(travel / (speed * delta), 0.0, 1.0), blend)
	var working := not work_kind.is_empty()
	if working and work_kind != _work_kind:
		_work_phase = 0.0
		_work_kind = work_kind
	_work = lerpf(_work, float(working), blend)
	_stance = lerpf(_stance, float(engaged), blend)
	_clock += delta
	var step := _phase + travel * TAU / _profile.x
	footstep = not _naval and _stride > 0.35 and step >= TAU
	_phase = fposmod(step, TAU)
	var period: float = {"mine": 0.58, "harvest": 0.58, "fish": 0.76, "hammer": 0.39}.get(_work_kind, WORK_PERIOD)
	var work_time := _work_phase + delta
	var contact := period * 0.56
	work_impact = working and (work_time >= contact and _work_phase < contact
		or work_time >= period + contact)
	_work_phase = fposmod(work_time, period)
	var swing := _work_phase / period
	var chop := _work * _beat(swing, 0.0, -0.56, 0.70, 0.37, 0.56)
	var hop := sin(_phase) if _naval else absf(sin(_phase))
	var offset := Vector3.UP * hop * _profile.y * _stride
	var pitch := sin(_phase * 2.0) * _profile.w * _stride
	var roll := cos(_phase) * _profile.z * _stride
	var twist := 0.0
	var squash := 0.0
	match _work_kind:
		"harvest":
			var sweep := sin(swing * TAU - PI * 0.62) * _work
			twist = sweep * 0.90
			roll = -sweep * 0.30
			pitch = pitch + _work * 0.22 + absf(sweep) * 0.22
			offset.x = sweep * 0.20
		"fish":
			var rock := sin(swing * TAU) * _work
			roll += rock * 0.25
			pitch -= rock * 0.14
			offset.y += rock * 0.22
		_:
			var weight := 1.30 if _work_kind == "mine" else 1.0
			pitch += chop * weight
			roll -= chop * 0.37
			twist -= chop * (0.30 if _work_kind == "hammer" else 0.63)
			offset.y += absf(chop) * 0.12
			offset.z += chop * 0.32
			squash += chop * 0.15
	if _kind == "great_turkish_bombard":
		pitch -= 0.19 * deployed - 0.37 * sin(PI * deployed)
		offset.y += 0.16 * sin(PI * deployed) - 0.12 * deployed
	offset.y += (1.0 + sin(_clock * 10.0)) * 0.045 * _stance
	roll += sin(_clock * 7.0) * 0.13 * _stance
	pitch -= draw * 0.38
	offset.z -= draw * 0.32

	if not _action.is_empty():
		var t := _action_time
		_action_time += delta
		match _action:
			"melee":
				striking = t <= COIL_TIME and _action_time > COIL_TIME
				var ram := _kind in ["battering_ram", "ironclad_ram"]
				var force := _beat(t / 0.42, 0.0, -0.65 if ram else -0.35, 1.0, 0.19, COIL_TIME / 0.42)
				offset.z += force * (0.68 if ram else 0.72)
				offset.y += maxf(0.0, force) * (0.38 if _profile == CAVALRY else 0.18)
				pitch += force * (-0.63 if _profile == CAVALRY else 0.43)
				twist += force * (0.10 if _profile == SIEGE else 0.75)
				squash += force * 0.23 - 0.15 * sin(clampf((t - 0.18) / 0.24, 0.0, 1.0) * PI)
			"release":
				var snap := _beat(t / 0.29, -0.65, -1.0, 1.0, 0.09, 0.24)
				offset.z += snap * 0.42
				pitch += snap * 0.42
				twist += snap * 0.30
			"recoil":
				var kick := pow(1.0 - clampf(t / 0.42, 0.0, 1.0), 2.0)
				if _kind == "catapult":
					var heave := _beat(t / 0.42, 0.65, 1.0, -0.40, 0.12, 0.40)
					offset.z -= heave * 0.48
					offset.y += maxf(0.0, heave) * 0.25
					pitch -= heave * 0.50
				else:
					offset.z -= kick * (0.46 if _kind == "great_turkish_bombard" else 0.63)
					offset.y += kick * 0.22
					pitch -= kick * 0.54
		if _action_time >= 0.42:
			_action = ""

	var reaction := pow(_hit / 0.22, 2.0)
	offset.z -= reaction * 0.34
	pitch -= reaction * 0.49
	roll += reaction * 0.21
	flash = _hit > 0.105
	_hit = maxf(0.0, _hit - delta)
	# Yaw is supplied by the view each frame. Keep animation twist separate.
	model.position = offset.rotated(Vector3.UP, model.rotation.y)
	model.rotation = Vector3(pitch, model.rotation.y + twist, roll)
	model.scale = _base_scale * Vector3(1.0 + squash * 0.5, 1.0 - squash, 1.0 + squash * 0.5)


func _beat(t: float, start: float, coil: float, impact: float, windup: float, contact: float) -> float:
	if t < windup:
		return lerpf(start, coil, smoothstep(0.0, windup, t))
	if t < contact:
		return lerpf(coil, impact, smoothstep(windup, contact, t))
	return lerpf(impact, 0.0, smoothstep(contact, 1.0, t))
