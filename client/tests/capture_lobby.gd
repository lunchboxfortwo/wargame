extends SceneTree

const Launcher := preload("res://game/launcher.tscn")


func _initialize() -> void:
	call_deferred("_capture")


func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or RenderingServer.get_current_rendering_method() != "mobile":
		push_error("Pass a capture directory and use the Mobile renderer.")
		quit(1)
		return
	if DirAccess.make_dir_recursive_absolute(args[0]) != OK:
		quit(1)
		return
	var launcher = Launcher.instantiate()
	root.add_child(launcher)
	for page in ["skirmish", "civilizations", "settings"]:
		if page == "civilizations":
			launcher.menu._pick("player")
		if page == "settings":
			launcher.menu._shade.open_settings()
		for frame in 4:
			await RenderingServer.frame_post_draw
		if root.get_texture().get_image().save_png(args[0].path_join(page + ".png")) != OK:
			quit(1)
			return
	quit()
