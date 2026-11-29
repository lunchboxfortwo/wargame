extends Control

const Camera := preload("res://camera/diorama_camera.gd")
const INSET := 11.0
const WATER := Color("#254453")
const LAND_LOW := Color("#92a46a")
const LAND_HIGH := Color("#526f46")

var game
var _terrain: ImageTexture
var _bounds := Rect2()
var _yaw := INF
var _dragging := false
var _finger := -1


func _ready() -> void:
	custom_minimum_size = Vector2(174, 174)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	tooltip_text = "Jump to a location"
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(true)


func _process(_delta: float) -> void:
	if game.camera._home_yaw != _yaw:
		_yaw = game.camera._home_yaw
		_bake_terrain()
	queue_redraw()


func _draw() -> void:
	if not _terrain:
		return
	draw_style_box(get_meta("frame"), Rect2(Vector2.ZERO, size))
	var plot := _plot()
	draw_texture_rect(_terrain, plot, false)
	for actor in game.world.actors.values():
		if actor.faction < 0 or actor.hp <= 0 or actor.carrier != 0:
			continue
		var point := _to_plot(actor.position)
		if not plot.has_point(point):
			continue
		var radius := 2.9 if actor.kind == "keep" else (1.6 if actor.is_unit() else 1.1)
		draw_circle(point, radius + 0.9, Color("#161f27"), true, -1, true)
		draw_circle(point, radius, game.map.models.colors[actor.faction].lightened(0.18), true, -1, true)
	var screen := get_viewport().get_visible_rect()
	var corners := _corners(screen)
	var outline := PackedVector2Array()
	for point in corners:
		var camera = game.camera
		var origin: Vector3 = camera.project_ray_origin(point)
		var ray: Vector3 = camera.project_ray_normal(point)
		origin += ray * ((1.8 - origin.y) / ray.y)
		outline.append(_to_plot(Vector2(origin.x, origin.z)))
	for i in outline.size():
		var segment := _clip_segment(outline[i], outline[(i + 1) % outline.size()], plot)
		if segment.size() == 2:
			draw_line(segment[0], segment[1], Color("#fff0bc"), 1.7, true)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and _finger < 0:
			_finger = event.index
			jump(event.position)
		elif not event.pressed and event.index == _finger:
			_finger = -1
		accept_event()
	elif event is InputEventScreenDrag and event.index == _finger:
		jump(event.position)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		if _dragging:
			jump(event.position)
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		jump(event.position)
		accept_event()


func jump(point: Vector2) -> void:
	if not _terrain:
		return
	var plot := _plot()
	var uv := ((point - plot.position) / plot.size).clamp(Vector2.ZERO, Vector2.ONE)
	game.camera.focus_at((_bounds.position + uv * _bounds.size).rotated(-_yaw))


func _plot() -> Rect2:
	var area := Rect2(Vector2.ONE * INSET, size - Vector2.ONE * INSET * 2.0)
	var scale := minf(area.size.x / _bounds.size.x, area.size.y / _bounds.size.y)
	var extent := _bounds.size * scale
	return Rect2(area.get_center() - extent * 0.5, extent)


func _to_plot(point: Vector2) -> Vector2:
	var plot := _plot()
	return plot.position + (point.rotated(_yaw) - _bounds.position) / _bounds.size * plot.size


func _bake_terrain() -> void:
	var edges := _corners(Camera.BOUNDS)
	_bounds = Rect2(edges[0].rotated(_yaw), Vector2.ZERO)
	for point in edges:
		_bounds = _bounds.expand(point.rotated(_yaw))
	var image := Image.create(110, 110, false, Image.FORMAT_RGB8)
	for y in image.get_height():
		for x in image.get_width():
			var uv := Vector2(x, y) / Vector2(image.get_size() - Vector2i.ONE)
			var point := (_bounds.position + uv * _bounds.size).rotated(-_yaw)
			var height: float = game.map.ground_height(point)
			var color := WATER
			if height >= 0.15:
				color = LAND_LOW.lerp(LAND_HIGH, clampf(height / 6.0, 0, 1))
				if height < 0.7:
					color = Color("#d1bc8b")
			image.set_pixel(x, y, color)
	_terrain = ImageTexture.create_from_image(image)


func _corners(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y),
		rect.end, Vector2(rect.position.x, rect.end.y)])


func _clip_segment(a: Vector2, b: Vector2, plot: Rect2) -> PackedVector2Array:
	var result := PackedVector2Array()
	if plot.has_point(a):
		result.append(a)
	if plot.has_point(b):
		result.append(b)
	var edges := _corners(plot)
	for i in edges.size():
		if result.size() == 2:
			break
		var hit: Variant = Geometry2D.segment_intersects_segment(a, b, edges[i], edges[(i + 1) % edges.size()])
		if hit != null and not hit in result:
			result.append(hit)
	return result
