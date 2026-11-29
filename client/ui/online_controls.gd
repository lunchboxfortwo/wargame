extends RefCounted

const Hud := preload("map_hud.gd")
const Audio := preload("res://audio/sfx.gd")


static func theme_for(target: float) -> Theme:
	var theme := Theme.new()
	theme.default_font = Hud.UI_FONT
	theme.default_font_size = 17
	for control in ["Button", "OptionButton", "LineEdit", "PopupMenu"]:
		theme.set_color("font_color", control, Hud.INK)
		theme.set_color("font_hover_color", control, Hud.INK)
		theme.set_color("font_disabled_color", control, Hud.MUTED.darkened(0.24))
	for control in ["Button", "OptionButton", "LineEdit"]:
		theme.set_stylebox("normal", control, style(Color("#252c36"), Color("#9b875c"), 10, 5))
		theme.set_stylebox("focus", control, style(Color.TRANSPARENT, Hud.AMBER, 10, 5))
		theme.set_stylebox("hover", control, style(Color("#3c4149"), Hud.GOLD, 10, 5))
		theme.set_stylebox("disabled", control, style(Color("#161a22"), Color("#596167"), 10, 5))
		theme.set_stylebox("pressed", control, style(Color("#51412d"), Hud.AMBER, 10, 5))
		theme.set_color("font_pressed_color", control, Hud.INK)
	theme.set_stylebox("panel", "PopupMenu", style(Color("#20262e"), Hud.GOLD, 10, 5))
	theme.set_stylebox("hover", "PopupMenu", style(Color("#51412d"), Hud.AMBER, 10, 5))
	theme.set_constant("v_separation", "PopupMenu", maxi(36, ceili(target) - 19))
	return theme


static func style(fill: Color, border: Color, padding: float, vertical: float) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(1)
	box.set_corner_radius_all(7)
	box.content_margin_left = padding
	box.content_margin_right = padding
	box.content_margin_top = vertical
	box.content_margin_bottom = vertical
	return box


static func panel(parent: Node, padding := 18.0, vertical := 14.0) -> PanelContainer:
	var control := PanelContainer.new()
	control.add_theme_stylebox_override("panel", style(Color("#12191ee0"), Color("#b59a6396"), padding, vertical))
	parent.add_child(control)
	return control


static func column(parent: Node, gap := 10) -> VBoxContainer:
	var control := VBoxContainer.new()
	control.add_theme_constant_override("separation", gap)
	parent.add_child(control)
	return control


static func row(parent: Node, gap := 10) -> HBoxContainer:
	var control := HBoxContainer.new()
	control.add_theme_constant_override("separation", gap)
	parent.add_child(control)
	return control


static func label(parent: Node, caption: String, size := 17, tint := Hud.INK, title := false) -> Label:
	var control := Label.new()
	control.text = caption
	control.add_theme_font_size_override("font_size", size)
	control.add_theme_color_override("font_color", tint)
	control.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if title:
		control.add_theme_font_override("font", Hud.TITLE_FONT)
	parent.add_child(control)
	return control


static func target(control: Control, height: float, width := 0.0) -> void:
	control.set_meta("min_width", width)
	control.custom_minimum_size = Vector2(maxf(width, height), maxf(height, control.get_meta("min_height", 0.0)))


static func resize_targets(root: Node, height: float) -> void:
	for control: Control in root.find_children("*", "Control", true, false):
		if control.has_meta("min_width"):
			target(control, height, control.get_meta("min_width"))


static func button(parent: Node, caption: String, action: Callable, height: float, width := 0.0, primary := false) -> Button:
	var control := Button.new()
	control.text = caption
	target(control, height, width)
	if primary:
		var gold := gold_style()
		var hover := gold.duplicate() as StyleBoxTexture
		hover.modulate_color = Color(1.05, 1.05, 1.05)
		var held := gold.duplicate() as StyleBoxTexture
		held.modulate_color = Color("#ead6b9")
		control.add_theme_stylebox_override("normal", gold)
		control.add_theme_stylebox_override("hover", hover)
		control.add_theme_stylebox_override("pressed", held)
		control.add_theme_stylebox_override("hover_pressed", held)
		for state in ["font_color", "font_focus_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
			control.add_theme_color_override(state, Color("#211b11"))
	if action.is_valid():
		control.pressed.connect(Audio.play.bind("tap"))
		control.pressed.connect(action)
	parent.add_child(control)
	return control


static func status_caption(status: String) -> String:
	return {
		"idle": "Offline", "connecting": "Connecting…", "connected": "Connected",
		"reconnecting": "Reconnecting…", "leaving": "Leaving…", "failed": "Disconnected",
	}.get(status, status)


static func error_caption(code: String) -> String:
	return {
		"invalid_url": "Enter a valid HTTP or HTTPS server URL.",
		"server_unreachable": "Could not reach the lobby server.",
		"invalid_response": "The server sent an unreadable response.",
		"room_full": "This room is full.",
		"room_not_found": "This room has closed.",
		"match_in_progress": "This match has already started.",
		"invalid_name": "Use a nickname between 1 and 24 characters.",
		"invalid_code": "Enter a four-letter room code.",
		"invalid_token": "Your seat expired. Return to the lobby browser.",
		"reconnect_expired": "Could not reconnect to your room.",
		"players_not_ready": "All players must be connected and ready.",
		"color_taken": "Another player took that color.",
		"invalid_placement": "Build on clear ground near your keep.",
		"invalid_builder": "Select one of your villagers to build.",
		"invalid_units": "Those units are no longer available.",
		"invalid_target": "That enemy is no longer available.",
		"build_limit": "You reached the limit for that building.",
		"build_locked": "Unlock this building at a higher Castle Tier.",
		"insufficient_resources": "Insufficient resources.",
		"upgrade_unavailable": "Castle Tier upgrade unavailable.",
	}.get(code, "Server rejected the request (%s)." % code)


# Keep the action caption available to accessibility and automation.
static func face(button_node: Button, caption: String) -> Label:
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		button_node.add_theme_color_override(state, Color.TRANSPARENT)
	var text := label(button_node, caption, 20)
	text.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button_node.accessibility_name = caption
	return text


static func gold_style() -> StyleBoxTexture:
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0, 0.38, 0.95, 1])
	ramp.colors = PackedColorArray([Color("#ffe4a4"), Color("#f2c575"), Color("#d6a051"), Color("#90703c")])
	var texture := GradientTexture2D.new()
	texture.gradient = ramp
	texture.fill_to = Vector2(0.15, 1)
	var box := StyleBoxTexture.new()
	box.texture = texture
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		box.set_content_margin(side, 8)
	return box
