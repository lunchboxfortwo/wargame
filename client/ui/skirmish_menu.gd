extends CanvasLayer

const Audio := preload("res://audio/sfx.gd")
const Civs := preload("res://data/civilizations.gd")
const Hud := preload("map_hud.gd")
const Maps := preload("res://maps/map_catalog.gd")

var launcher
var _shade: ColorRect
var _panel: PanelContainer
var _body: VBoxContainer
var _groups := {}
var _summaries := {}
var _settings: Dictionary
var _map_choices: GridContainer
var _panel_width := 0
var _scroll: ScrollContainer


func _ready() -> void:
	_shade = ColorRect.new()
	_shade.color = Color("#10151ab3")
	add_child(_shade)
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_viewport().size_changed.connect(_position_panel)


func show_setup(settings: Dictionary) -> void:
	_settings = settings
	_open_panel(680)
	_setup_header()
	var opposing := _column(_body, 14)
	for seat in ["player", "opponent"]:
		var column := _column(opposing, 8)
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_label(column, "PLAYER CIVILIZATION" if seat == "player" else "AI CIVILIZATION", 14, Hud.AMBER)
		var cards := GridContainer.new()
		cards.columns = 4
		cards.add_theme_constant_override("h_separation", 7)
		cards.add_theme_constant_override("v_separation", 7)
		column.add_child(cards)
		for id: String in Civs.IDS:
			var civ: Dictionary = Civs.config(id)
			_choice(cards, "Ottomans" if id == "ottomans" else civ.name, seat, id)
		_summaries[seat] = _label(column, "", 14, Hud.MUTED)
	_separator()
	var maps := _column(_body, 7)
	_label(maps, "MAP", 14, Hud.AMBER)
	_map_choices = GridContainer.new()
	_map_choices.add_theme_constant_override("h_separation", 7)
	_map_choices.add_theme_constant_override("v_separation", 7)
	maps.add_child(_map_choices)
	for id: String in Maps.NAMES:
		_choice(_map_choices, Maps.NAMES[id], "map", id)
	_separator()
	var actions := _column(_body, 9)
	var levels := _column(actions, 7)
	_label(levels, "DIFFICULTY", 14, Hud.AMBER)
	var difficulty := _row(levels, 7)
	for index in 3:
		_choice(difficulty, ["Easy", "Normal", "Hard"][index], "difficulty", index)
	var launch := _button(actions, "Start Match", launcher.start_match, true)
	launch.set_meta("height", 60.0)
	launch.size_flags_vertical = Control.SIZE_SHRINK_END
	_update_choices()
	_position_panel()


func _setup_header() -> void:
	var header := _row(_body, 8)
	var crest := TextureRect.new()
	crest.texture = preload("res://assets/wargame-icon.png")
	crest.custom_minimum_size = Vector2(56, 56)
	crest.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	crest.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	crest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	crest.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(crest)
	var heading := _label(header, "Skirmish Setup", 39, Hud.INK, Hud.TITLE_FONT)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var navigation := _row(_body, 7)
	var audio := _button(navigation, "Audio On", Callable())
	Audio.toggle_button(audio)
	_button(navigation, "Online Lobbies", launcher.show_online)


func show_result(result: int) -> void:
	_open_panel(466)
	var title := "Victory" if result == 0 else ("Draw" if result == -2 else "Defeat")
	var detail := "The enemy Keep has fallen." if result == 0 else (
		"Both Keeps have fallen." if result == -2 else "Your Keep has fallen.")
	if launcher.arena.skirmish.world.beacon_victory:
		detail = "You held all three Watch-Beacons." if result == 0 else "The enemy held all three Watch-Beacons."
	_heading(title, detail)
	_separator()
	var actions := _row(_body, 9)
	_button(actions, "Setup", launcher.show_setup)
	_button(actions, "Play Again", launcher.start_match, true)
	_position_panel()


func hide_menu() -> void:
	_shade.hide()
	if _panel:
		_panel.hide()


func _open_panel(width: int) -> void:
	if _panel:
		_shade.remove_child(_panel)
		_panel.queue_free()
	_groups.clear()
	_summaries.clear()
	_map_choices = null
	_shade.show()
	_panel = PanelContainer.new()
	_panel_width = width
	var style := _style(Hud.PANEL, Hud.GOLD, 10)
	style.content_margin_left = 26
	style.content_margin_right = 26
	style.content_margin_top = 20
	style.content_margin_bottom = 22
	style.shadow_color = Color("#0b0d13a6")
	style.shadow_size = 13
	style.shadow_offset = Vector2(0, 6)
	_panel.add_theme_stylebox_override("panel", style)
	_shade.add_child(_panel)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_panel.add_child(_scroll)
	_body = _column(_scroll, 14)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _position_panel() -> void:
	if not _panel:
		return
	var safe := Hud.safe_area(get_viewport(), get_window())
	if _map_choices:
		_map_choices.columns = 2
	for button: Button in _body.find_children("*", "Button", true, false):
		button.custom_minimum_size.y = maxf(button.get_meta("height", 56.0), Hud.touch_height(get_viewport(), get_window()))
	var width := minf(_panel_width, safe.size.x - 28)
	var height := minf(_body.get_combined_minimum_size().y + 42, safe.size.y - 28)
	_panel.size = Vector2(width, height)
	_panel.position = (safe.get_center() - _panel.size * 0.5).round()


func _heading(title: String, detail := "") -> void:
	var heading := _column(_body, 2)
	_label(heading, title, 43, Hud.INK, Hud.TITLE_FONT)
	if not detail.is_empty():
		_label(heading, detail, 17, Hud.MUTED)


func _separator() -> void:
	var line := ColorRect.new()
	line.color = Color("#d4af3762")
	line.custom_minimum_size.y = 1.0
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.add_child(line)


func _choice(parent: Container, title: String, group: String, value: Variant) -> void:
	var button := _button(parent, title, _choose.bind(group, value))
	button.set_meta("value", value)
	if not _groups.has(group):
		_groups[group] = []
	_groups[group].append(button)


func _choose(group: String, value: Variant) -> void:
	if _settings[group] == value:
		return
	_settings[group] = value
	_update_choices()
	if group == "map":
		launcher.preview_map()


func _update_choices() -> void:
	for seat in _summaries:
		_summaries[seat].text = Civs.config(_settings[seat]).description
	for group in _groups:
		for button: Button in _groups[group]:
			var active: bool = _settings[group] == button.get_meta("value")
			button.add_theme_stylebox_override("normal", _style(
				Color("#3c3025") if active else Color("#262e38"),
				Hud.AMBER if active else Color("#9b875caa"), 5))
			button.add_theme_color_override("font_color", Hud.AMBER if active else Hud.INK)


func _button(parent: Container, caption: String, action: Callable, primary := false) -> Button:
	var button := Button.new()
	button.text = caption
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.custom_minimum_size.y = 56
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", Hud.UI_FONT)
	button.add_theme_font_size_override("font_size", 17)
	button.add_theme_color_override("font_color", Color("#211b11") if primary else Hud.INK)
	button.add_theme_color_override("font_hover_color", Color("#211b11") if primary else Hud.INK)
	button.add_theme_color_override("font_pressed_color", Color("#211b11"))
	button.add_theme_stylebox_override("normal", _style(Hud.AMBER if primary else Color("#262e38"), Hud.GOLD, 5))
	button.add_theme_stylebox_override("hover", _style(Color("#f5d99c") if primary else Color("#414449"), Hud.AMBER, 5))
	button.add_theme_stylebox_override("pressed", _style(Hud.AMBER, Hud.AMBER, 5))
	var focus := _style(Color.TRANSPARENT, Hud.AMBER, 5)
	focus.set_border_width_all(2)
	button.add_theme_stylebox_override("focus", focus)
	if action.is_valid():
		button.pressed.connect(Audio.play.bind("tap"))
		button.pressed.connect(action)
	parent.add_child(button)
	return button


func _style(color: Color, border: Color, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	style.content_margin_left = 10
	style.content_margin_right = 10
	return style


func _label(parent: Container, caption: String, size: int, color: Color, font := Hud.UI_FONT) -> Label:
	var label := Label.new()
	label.text = caption
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _row(parent: Container, gap: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", gap)
	parent.add_child(row)
	return row


func _column(parent: Container, gap: int) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", gap)
	parent.add_child(column)
	return column
