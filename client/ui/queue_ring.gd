extends Control

var progress := 0.0:
	set(value):
		progress = value
		queue_redraw()


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(34, 34)


func _draw() -> void:
	var center := size * 0.5
	draw_arc(center, 13.0, 0.0, TAU, 40, Color("#5a5e61"), 2.5, true)
	if progress > 0.0:
		draw_arc(center, 13.0, -PI * 0.5, -PI * 0.5 + progress * TAU, 40, Color("#ebc879"), 3.0, true)
