extends ColorRect

const UI := preload("online_controls.gd")
const Hud := preload("map_hud.gd")
const Audio := preload("res://audio/sfx.gd")
const Prefs := preload("res://net/preferences.gd")
const Directory := preload("res://net/lobby_directory.gd")
const Maps := preload("res://maps/map_catalog.gd")
const TAGS := {
	"archipelago_river": "River crossing · Naval",
	"twin_castles": "Stone bridge · Siege",
	"frostfjord_crossing": "Arctic fjord · Timber",
	"three_beacons": "Beacon control · Flanks",
	"citadel_of_the_sun": "Fortress · Central vault",
}
const BRASS := Color("#af90538a")

var height: float
var frame: PanelContainer
var header: VBoxContainer
var body: VBoxContainer
var footer: VBoxContainer
var subtitle: Label
var modal: ColorRect
var nickname: LineEdit
var server: LineEdit
var settings_sheet: VBoxContainer
var settings_error: Label
var on_save: Callable


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color = Color.TRANSPARENT
	var tint := Gradient.new()
	tint.offsets = PackedFloat32Array([0, 0.17, 0.45, 0.76, 1])
	tint.colors = PackedColorArray([Color("#101517f4"), Color("#10151755"), Color("#10151700"), Color("#10151744"), Color("#101517e8")])
	var texture := GradientTexture2D.new()
	texture.gradient = tint
	texture.fill_to = Vector2.DOWN
	var scrim := TextureRect.new()
	scrim.texture = texture
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scrim)
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame = PanelContainer.new()
	frame.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	add_child(frame)
	var stack := UI.column(frame, 12)
	header = UI.column(stack, 4)
	var scroll := ScrollContainer.new()
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(scroll)
	body = UI.column(scroll, 12)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.alignment = BoxContainer.ALIGNMENT_END
	footer = UI.column(stack, 4)
	get_viewport().size_changed.connect(layout)
	layout()


func layout() -> void:
	var safe := Hud.safe_area(get_viewport(), get_window()).grow(-18)
	frame.size = Vector2(minf(760, safe.size.x), safe.size.y)
	frame.position = (safe.get_center() - frame.size / 2).round()
	height = Hud.touch_height(get_viewport(), get_window())
	theme = UI.theme_for(height)
	UI.resize_targets(self, height)


func heading(title: String, detail: String, settings := false, broodwar := Callable()) -> void:
	var bar := UI.row(header)
	picture(bar, preload("res://assets/wargame-icon.png"), Vector2(62, 66))
	var titles := UI.column(bar, 0)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.label(titles, title, 36, Hud.INK, true)
	subtitle = UI.label(titles, detail, 16, Hud.AMBER)
	Audio.toggle_button(UI.button(bar, "Audio On", Callable(), height))
	if broodwar.is_valid():
		var action := UI.button(bar, "Brood War", broodwar, height)
		action.add_theme_color_override("font_color", Hud.AMBER)
	if settings:
		var gear := UI.button(bar, "⚙", open_settings, height)
		gear.tooltip_text = "Settings"
		build_settings()


func navigation(online: bool, switch_mode: Callable, quick: Callable) -> void:
	var tabs := UI.row(header, 3)
	for entry in ["Skirmish", "Online", "Quick Play"]:
		var active: bool = entry == ("Online" if online else "Skirmish")
		var action := quick if entry == "Quick Play" else switch_mode
		var caption: String = "Online Lobbies" if entry == "Online" and not online else entry
		var tab := UI.button(tabs, caption, Callable() if active else action, height)
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if caption != entry:
			UI.face(tab, entry)
		if active:
			tab.disabled = true
			tab.add_theme_stylebox_override("disabled", UI.style(Color("#493b29ed"), Hud.GOLD, 6, 4))
			tab.add_theme_color_override("font_disabled_color", Hud.AMBER)


static func picture(parent: Control, texture: Texture2D, extent: Vector2) -> TextureRect:
	var art := TextureRect.new()
	art.texture = texture
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.custom_minimum_size = extent
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(art)
	return art


static func section(parent: Container, title: String, detail := "") -> VBoxContainer:
	var content := UI.column(UI.panel(parent), 8)
	var line := UI.row(content)
	UI.label(line, title, 26, Hud.INK, true).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if detail != "":
		UI.label(line, detail, 15, Hud.AMBER).text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	return content


func make_sheet(title: String, close_action: Callable) -> VBoxContainer:
	if not modal:
		modal = ColorRect.new()
		modal.color = Color("#080c10c9")
		add_child(modal)
		modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		modal.hide()
	var center := CenterContainer.new()
	modal.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := UI.panel(center)
	panel.custom_minimum_size.x = minf(frame.size.x - 20, 626)
	var sheet := UI.column(panel, 10)
	var bar := UI.row(sheet)
	UI.label(bar, title, 30, Hud.INK, true).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.button(bar, "Close", close_action, height)
	center.hide()
	return sheet


func reveal(sheet: Control) -> void:
	for child in modal.get_children():
		child.visible = child == sheet.get_parent().get_parent()
	frame.hide()
	modal.show()


func dismiss() -> void:
	modal.hide()
	frame.show()


func build_settings() -> void:
	settings_sheet = make_sheet("Settings", cancel_settings)
	var prefs := Prefs.load_values()
	nickname = field(settings_sheet, "Nickname", prefs.nickname, 24)
	server = field(settings_sheet, "Lobby server URL", prefs.server)
	server.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_URL
	settings_error = UI.label(settings_sheet, "", 16, Hud.AMBER)
	UI.button(settings_sheet, "Save settings", save_settings, height, 0, true)
	server.text_submitted.connect(func(_value): save_settings())


func field(parent: Container, caption: String, value: String, limit := 0) -> LineEdit:
	UI.label(parent, caption, 16, Hud.MUTED)
	var input := LineEdit.new()
	input.max_length = limit
	input.text = value
	UI.target(input, height)
	parent.add_child(input)
	return input


func open_settings() -> void:
	reveal(settings_sheet)


func prompt_server(hint: String) -> void:
	settings_error.text = hint
	open_settings()
	server.grab_focus()


func cancel_settings() -> void:
	var prefs := Prefs.load_values()
	nickname.text = prefs.nickname
	server.text = prefs.server
	settings_error.text = ""
	dismiss()


func valid_identity() -> bool:
	var issue := ""
	if nickname.text.strip_edges().is_empty():
		issue = "invalid_name"
	elif Directory.server_url(server.text).is_empty():
		issue = "invalid_url"
	settings_error.text = UI.error_caption(issue) if issue else ""
	if issue:
		open_settings()
	return issue.is_empty()


func save_settings() -> void:
	if valid_identity():
		Prefs.save_online(nickname.text.strip_edges(), Directory.server_url(server.text))
		dismiss()
		if on_save.is_valid():
			on_save.call()
