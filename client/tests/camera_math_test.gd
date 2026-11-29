extends SceneTree

const CameraController := preload("res://camera/diorama_camera.gd")
var failures := 0

func _initialize() -> void:
	check(CameraController.zoom_span(60.0, 100.0, 200.0) == 30.0, "spread zooms in")
	check(CameraController.zoom_span(30.0, 200.0, 100.0) == 60.0, "pinch zooms out")
	check(CameraController.zoom_span(60.0, 20.0, 1000.0) == CameraController.MIN_SPAN, "near limit")
	check(CameraController.zoom_span(60.0, 1000.0, 20.0) == CameraController.MAX_SPAN, "far limit")
	check(CameraController.zoom_span(60.0, 100.0, 0.0) == 60.0, "coincident fingers")
	for aspect in [9.0 / 16.0, 9.0 / 20.0, 16.0 / 9.0, 20.0 / 9.0]:
		for yaw in [0.0, PI / 4.0, PI / 2.0]:
			var focus := Vector2(900.0, -900.0)
			var near_focus := CameraController.clamp_focus(focus, 20.0, aspect, yaw)
			var far_focus := CameraController.clamp_focus(focus, 65.0, aspect, yaw)
			check(CameraController.BOUNDS.has_point(near_focus), "near focus stays inside the map")
			check(CameraController.BOUNDS.has_point(far_focus), "far focus stays inside the map")
			check(far_focus.length() <= near_focus.length(), "wider view leaves more edge margin")
			check(CameraController.clamp_focus(near_focus, 20.0, aspect, yaw) == near_focus,
				"clamp is idempotent")
			check(CameraController.clamp_focus(Vector2.ZERO, 65.0, aspect, yaw) == Vector2.ZERO,
				"center of the map is unchanged")
	for side in [-1, 1]:
		var home := Vector2(34 * side, 5 * side)
		var enemy := -home
		var yaw := CameraController.opening_yaw(home, enemy)
		check(home.rotated(yaw).y > enemy.rotated(yaw).y, "local Keep is south on either side")
		var near := CameraController.clamp_focus(home * 4.0, 17.0, 9.0 / 16.0, yaw)
		var far := CameraController.clamp_focus(enemy * 4.0, 17.0, 9.0 / 16.0, yaw)
		check((near - home).dot(home) > 0 and (far - enemy).dot(enemy) > 0, "portrait pan reaches past either Keep")
	if failures == 0:
		print("Camera zoom and bounds tests passed.")
	quit(1 if failures else 0)

func check(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", description)
