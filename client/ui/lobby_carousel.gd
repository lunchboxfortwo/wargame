extends ScrollContainer

var _emulated_press_inside := false
var _finger := -1
var _origin := Vector2.ZERO
var _initial_scroll := 0
var _dragged := false


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		_finger = -1
		_emulated_press_inside = false
		return
	if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
		if event is InputEventMouseButton:
			if event.button_index != MOUSE_BUTTON_LEFT:
				return
			if event.pressed:
				_emulated_press_inside = get_global_rect().has_point(event.position)
		if _emulated_press_inside:
			get_viewport().set_input_as_handled()
		if event is InputEventMouseButton and not event.pressed:
			_emulated_press_inside = false
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			if _finger >= 0 or not get_global_rect().has_point(event.position):
				return
			_finger = event.index
			_origin = event.position
			_initial_scroll = scroll_horizontal
			_dragged = false
		elif event.index == _finger:
			_finger = -1
			if not _dragged and not event.canceled and get_global_rect().has_point(event.position):
				for card: Button in get_child(0).get_children():
					if card.get_global_rect().has_point(event.position):
						card.pressed.emit()
						break
		else:
			return
	elif event is InputEventScreenDrag and event.index == _finger:
		var distance: Vector2 = event.position - _origin
		if distance.length() >= 8:
			_dragged = true
		if _dragged:
			scroll_horizontal = _initial_scroll - roundi(distance.x)
	else:
		return
	get_viewport().set_input_as_handled()
