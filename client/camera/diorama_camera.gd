extends Camera3D

signal tapped(point: Vector2)
signal drag_started(point: Vector2)
signal drag_updated(point: Vector2)
signal drag_finished(point: Vector2, canceled: bool)
signal selection_mode_changed

const TAP_SLOP := 11.0
const HOLD_MS := 360

const Grid := preload("res://sim/grid.gd")
const BOUNDS := Rect2(Vector2(Grid.BOUNDS.position) - Vector2(0.5, 0.5), Vector2(Grid.BOUNDS.size))
const MIN_SPAN := 17.0
const MAX_SPAN := float(Grid.BOUNDS.size.x) * 1.10
const OVERVIEW_SPAN := float(Grid.BOUNDS.size.y)
const OVERVIEW_YAW := -PI / 2.0
const PITCH := deg_to_rad(53.0)
const INERTIA_FALLOFF := 5.5
const MAX_PAN_SPEED := 100.0
const MOTION_RESPONSE := 17.0

@export var twist_enabled := true

var _touches := {}
var _pair := PackedInt32Array()
var _focused := Vector2.ZERO
var _target := Vector2.ZERO
var _span := OVERVIEW_SPAN
var _target_span := OVERVIEW_SPAN
var _yaw := OVERVIEW_YAW
var _target_yaw := OVERVIEW_YAW
var _home_yaw := OVERVIEW_YAW
var _velocity := Vector2.ZERO
var _last_drag_ms := 0
var _mouse_pan := false
var _mouse_left := false
var _start := Vector2.ZERO
var _is_drag := false
var _capture := false
var _multitouch := false
var placement_mode := false
var select_once := false
var _pressed_at := 0

static func zoom_span(span: float, old_distance: float, new_distance: float, max_span := MAX_SPAN) -> float:
	if old_distance <= 1.0 or new_distance <= 1.0:
		return clampf(span, MIN_SPAN, max_span)
	return clampf(span * old_distance / new_distance, MIN_SPAN, max_span)

static func clamp_focus(focus: Vector2, span: float, aspect: float, yaw: float) -> Vector2:
	var half_width := span * aspect * 0.5
	var half_depth := span / sin(PITCH) * 0.5
	var footprint := Vector2(
		absf(cos(yaw)) * half_width + absf(sin(yaw)) * half_depth,
		absf(sin(yaw)) * half_width + absf(cos(yaw)) * half_depth
	)
	# Keep part of the view over the map while letting a portrait view reach every edge.
	var corner_margin := minf(half_width, half_depth) * 0.70
	var padding := (footprint * 0.42).min(BOUNDS.size * 0.22).min(Vector2.ONE * corner_margin)
	return focus.clamp(BOUNDS.position + padding, BOUNDS.end - padding)

func _ready() -> void:
	far = 480.0
	_span = _overview_span()
	_target_span = _span
	_apply_pose()

static func opening_yaw(home: Vector2, enemy: Vector2) -> float:
	var south := home - enemy
	return atan2(south.x, south.y) if south.length_squared() > 0.001 else OVERVIEW_YAW


func frame_match(home: Vector2, enemy: Vector2) -> void:
	_home_yaw = opening_yaw(home, enemy)
	var span := clampf(home.distance_to(enemy) * sin(PITCH) / 0.56 + 5.0, 56.0, MAX_SPAN)
	frame(home.lerp(enemy, 0.36), span, true)


func frame(point: Vector2, span: float, instant := false) -> void:
	_target_yaw = _home_yaw
	_target_span = clampf(span, MIN_SPAN, _max_span())
	focus_at(point)
	if instant:
		_focused = _target
		_span = _target_span
		_yaw = _target_yaw
		_apply_pose()


func focus_at(point: Vector2) -> void:
	_target = clamp_focus(point, _target_span, get_viewport().get_visible_rect().size.aspect(), _target_yaw)
	_velocity = Vector2.ZERO


func set_select_once(armed: bool) -> void:
	if select_once != armed:
		select_once = armed
		selection_mode_changed.emit()


func _overview_span() -> float:
	var aspect := get_viewport().get_visible_rect().size.aspect()
	return overview_span(aspect, _home_yaw)


func _max_span() -> float:
	return maxf(MAX_SPAN, _overview_span())


static func overview_span(aspect: float, yaw: float) -> float:
	var across := absf(cos(yaw)) * BOUNDS.size.x + absf(sin(yaw)) * BOUNDS.size.y
	var depth := absf(sin(yaw)) * BOUNDS.size.x + absf(cos(yaw)) * BOUNDS.size.y
	return maxf(across / aspect, depth * sin(PITCH)) * 1.04


func show_overview() -> void:
	frame(Vector2.ZERO, _overview_span())


func show_ford() -> void:
	frame(Vector2(0.0, 2.0), 29.0)


func _process(delta: float) -> void:
	if _touches.is_empty() and not _mouse_pan:
		var decay := exp(-INERTIA_FALLOFF * delta)
		_target += _velocity * ((1.0 - decay) / INERTIA_FALLOFF)
		_velocity *= decay
	var visible_size := get_viewport().get_visible_rect().size
	_target = clamp_focus(_target, _target_span, visible_size.aspect(), _target_yaw)
	var weight := 1.0 - exp(-MOTION_RESPONSE * delta)
	_focused = _focused.lerp(_target, weight)
	_span = lerpf(_span, _target_span, weight)
	_yaw = lerp_angle(_yaw, _target_yaw, weight)
	_apply_pose()

func _apply_pose() -> void:
	size = _span
	var focus := Vector3(_focused.x, 1.8, _focused.y)
	var offset := Vector3(sin(_yaw) * cos(PITCH), sin(PITCH), cos(_yaw) * cos(PITCH))
	position = focus + offset * maxf(140.0, _span * 0.45)
	look_at(focus)

func _input(event: InputEvent) -> void:
	# Only presses admitted by _unhandled_input own a map gesture.
	# The HUD keeps its own touch drags, even when they leave the tray.
	if event is InputEventScreenTouch and not event.pressed and _touches.has(event.index):
		if _touches.size() == 1 and not _multitouch:
			_finish(event.position, event.canceled)
		_touches.erase(event.index)
		if _touches.is_empty():
			_pair.clear()
			_multitouch = false
			if event.canceled or Time.get_ticks_msec() - _last_drag_ms > 95:
				_velocity = Vector2.ZERO
		elif _pair.has(event.index):
			_refresh_pair()
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and _touches.has(event.index):
		var previous: Vector2 = _touches[event.index]
		var old_pair := _pair_positions()
		_touches[event.index] = event.position
		if _pair.size() > 1 and _pair.has(event.index):
			_pinch(old_pair, _pair_positions())
		elif not _multitouch:
			_drag(event.position, event.position - previous, true)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event.button_index == MOUSE_BUTTON_RIGHT and not event.pressed and _mouse_pan:
			_mouse_pan = false
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_LEFT and not event.pressed and _mouse_left:
			_mouse_left = false
			_finish(event.position, false)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION:
		if _mouse_left:
			_drag(event.position, event.relative, false)
			get_viewport().set_input_as_handled()
		elif _mouse_pan:
			_pan(event.relative, false)
			get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed:
		if _touches.is_empty():
			_begin(event.position)
		else:
			_cancel_capture(event.position)
			_multitouch = true
			_is_drag = true
			set_select_once(false)
		_touches[event.index] = event.position
		if _pair.size() < 2:
			_refresh_pair()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION and _touches.is_empty():
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if event.pressed and not _mouse_pan:
					_mouse_left = true
					_begin(event.position)
			MOUSE_BUTTON_RIGHT:
				if event.pressed and not _mouse_left:
					_mouse_pan = true
					_velocity = Vector2.ZERO
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed and not _capture:
					var factor := 1.14 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.14
					_target_span = zoom_span(_target_span, 100.0, 100.0 * factor, _max_span())


func _begin(point: Vector2) -> void:
	_start = point
	_velocity = Vector2.ZERO
	_pressed_at = Time.get_ticks_msec()
	_last_drag_ms = _pressed_at
	_is_drag = false
	_capture = placement_mode
	if _capture:
		drag_started.emit(point)


func _drag(point: Vector2, relative: Vector2, touch: bool) -> void:
	if _capture:
		drag_updated.emit(point)
	elif _is_drag:
		_pan(relative, true)
	elif point.distance_to(_start) > TAP_SLOP:
		_is_drag = true
		if touch and not select_once and Time.get_ticks_msec() - _pressed_at < HOLD_MS:
			_pan(point - _start, true)
		else:
			_capture = true
			set_select_once(false)
			drag_started.emit(_start)
			drag_updated.emit(point)


func _finish(point: Vector2, canceled: bool) -> void:
	if _capture:
		_capture = false
		drag_finished.emit(point, canceled)
	elif not _is_drag and not canceled and point.distance_to(_start) <= TAP_SLOP:
		set_select_once(false)
		tapped.emit(point)


func _cancel_capture(point: Vector2) -> void:
	if _capture:
		_capture = false
		drag_finished.emit(point, true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_cancel_capture(_start)
		set_select_once(false)
		_touches.clear()
		_pair.clear()
		_multitouch = false
		_velocity = Vector2.ZERO
		_mouse_pan = false
		_mouse_left = false


func _refresh_pair() -> void:
	_pair = PackedInt32Array(_touches.keys().slice(0, 2))
	_velocity = Vector2.ZERO
	_last_drag_ms = Time.get_ticks_msec()

func _pair_positions() -> PackedVector2Array:
	var positions := PackedVector2Array()
	for index in _pair:
		positions.append(_touches[index])
	return positions

func _pan(pixels: Vector2, coast: bool) -> void:
	var movement := _ground_offset(pixels, _span, _yaw)
	_target -= movement
	if coast:
		var now := Time.get_ticks_msec()
		var seconds := clampf(float(now - _last_drag_ms) * 0.001, 0.008, 0.070)
		_velocity = _velocity.lerp((-movement / seconds).limit_length(MAX_PAN_SPEED), 0.55)
		_last_drag_ms = now

func _pinch(previous: PackedVector2Array, current_pair: PackedVector2Array) -> void:
	var old_axis := previous[1] - previous[0]
	var new_axis := current_pair[1] - current_pair[0]
	var old_span := _target_span
	var old_yaw := _target_yaw
	_target_span = zoom_span(old_span, old_axis.length(), new_axis.length(), _max_span())
	if twist_enabled and minf(old_axis.length(), new_axis.length()) > 28.0:
		_target_yaw = wrapf(old_yaw + old_axis.angle_to(new_axis), -PI, PI)
	var screen_center := get_viewport().get_visible_rect().size * 0.5
	var old_center := (previous[0] + previous[1]) * 0.5 - screen_center
	var new_center := (current_pair[0] + current_pair[1]) * 0.5 - screen_center
	_target += _ground_offset(old_center, old_span, old_yaw) - _ground_offset(
		new_center, _target_span, _target_yaw
	)

func _ground_offset(pixels: Vector2, span: float, yaw: float) -> Vector2:
	var scale_per_pixel := span / get_viewport().get_visible_rect().size.y
	return Vector2(pixels.x, pixels.y / sin(PITCH)).rotated(-yaw) * scale_per_pixel
