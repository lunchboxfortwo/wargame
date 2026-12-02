extends CanvasLayer

const Stage := preload("lobby_stage.gd")
const UI := preload("online_controls.gd")
const Civs := preload("res://data/civilizations.gd")
const Maps := preload("res://maps/map_catalog.gd")
const Hud := preload("map_hud.gd")
const CivSkin := preload("civ_hud_theme.gd")
const UNIQUE := ["teutonic_knight", "viking_longboat", "great_turkish_bombard", "samurai"]

var launcher
var _shade: Stage
var _panel: PanelContainer
var _groups := {}
var _seats := {}
var _sheets := {}
var _settings: Dictionary
var _summary: Label


func _open() -> void:
	if _shade:
		remove_child(_shade)
		_shade.queue_free()
	_groups.clear()
	_seats.clear()
	_sheets.clear()
	_shade = Stage.new()
	add_child(_shade)
	_panel = _shade.frame


func show_setup(settings: Dictionary) -> void:
	_settings = settings
	_open()
	_shade.heading("WARGAME", "Skirmish setup", true, launcher.open_broodwar)
	_shade.navigation(false, launcher.show_online, quick_play)
	var maps := Stage.section(_shade.body, "Battlefield", "Swipe maps  →")
	var strip := preload("lobby_carousel.gd").new()
	strip.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	maps.add_child(strip)
	var cards := UI.row(strip, 8)
	for id: String in Maps.NAMES:
		var card := UI.button(cards, "", _choose.bind("map", id), _shade.height)
		card.set_meta("min_height", 144)
		UI.target(card, _shade.height, 235)
		card.mouse_filter = Control.MOUSE_FILTER_PASS
		var content := UI.column(card, 0)
		content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		content.offset_left = 6
		content.offset_right = -6
		content.offset_top = 5
		var art := Stage.picture(content, load("res://assets/ui/maps/%s.png" % id), Vector2(0, 83))
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		UI.label(content, Maps.NAMES[id], 20, Hud.INK, true)
		UI.label(content, Stage.TAGS[id], 14, Hud.AMBER)
		_passthrough(content)
		card.accessibility_name = Maps.NAMES[id]
		_track(card, "map", id)
		if id == settings.map:
			strip.ensure_control_visible.call_deferred(card)
	var versus := Stage.section(_shade.body, "Civilizations", "Tap to swap")
	var seats := UI.row(versus)
	for seat in ["player", "opponent"]:
		if seat == "opponent":
			UI.label(seats, "VS", 20, Hud.AMBER, true).text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		var btn := UI.button(seats, "", _pick.bind(seat), _shade.height)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.set_meta("min_height", 104)
		UI.target(btn, _shade.height)
		_seats[seat] = btn
		_build_picker(seat)
	var rules := Stage.section(_shade.body, "AI difficulty")
	var levels := UI.row(rules)
	for i in 3:
		var btn := UI.button(levels, ["Easy", "Normal", "Hard"][i], _choose.bind("difficulty", i), _shade.height)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_track(btn, "difficulty", i)
	var launch := UI.button(_shade.footer, "Start Match", launcher.start_match, _shade.height, 0, true)
	var face := UI.face(launch, "LAUNCH BATTLE")
	face.add_theme_color_override("font_color", Color("#251d11"))
	_summary = UI.label(_shade.footer, "", 16)
	_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_update()


func open_broodwar_settings(hint := "Enter the server URL for Brood War.") -> void:
	_shade.prompt_server(hint)


func _build_picker(seat: String) -> void:
	var sheet := _shade.make_sheet("Player civilization" if seat == "player" else "Rival civilization", _shade.dismiss)
	_sheets[seat] = sheet
	for id: String in Civs.IDS:
		var cfg := Civs.config(id)
		var skin := CivSkin.new(id)
		var tower: String = cfg.unique_buildings.keys()[0]
		var unit: String = UNIQUE[Civs.IDS.find(id)]
		var button := UI.button(sheet, "", _choose.bind(seat, id), _shade.height)
		button.set_meta("min_height", 112)
		UI.target(button, _shade.height)
		var column := UI.column(button, 2)
		column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		column.offset_left = 12
		column.offset_right = -12
		column.alignment = BoxContainer.ALIGNMENT_CENTER
		var row := UI.row(column, 5)
		Stage.picture(row, skin.texture("crest"), Vector2(38, 44))
		UI.label(row, _name(id), 24, Hud.INK, true).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for model: String in [cfg.keep, unit, tower]:
			Stage.picture(row, skin.model(model), Vector2(60, 54))
		UI.label(column, cfg.description, 16)
		var defense: Dictionary = cfg.unique_buildings[tower]
		UI.label(column, "%s  ·  %s  ·  %s range" % [cfg.unique_units[unit].name, defense.name, defense.attack.range], 15, Hud.AMBER)
		_passthrough(column)
		button.accessibility_name = _name(id)
		_track(button, seat, id)
	UI.button(sheet, "Random civilization", func(): _choose(seat, Civs.IDS.pick_random()), _shade.height)


func _pick(seat: String) -> void:
	_shade.reveal(_sheets[seat])


func _track(button: Button, group: String, value: Variant) -> void:
	button.set_meta("value", value)
	if not _groups.has(group):
		_groups[group] = []
	_groups[group].append(button)


func _choose(group: String, value: Variant) -> void:
	var changed: bool = _settings[group] != value
	_settings[group] = value
	if group in _sheets:
		_shade.dismiss()
	if group == "map" and changed:
		launcher.preview_map()
	_update()


func _update() -> void:
	for group in _groups:
		for btn: Button in _groups[group]:
			var active: bool = btn.get_meta("value") == _settings[group]
			btn.add_theme_stylebox_override("normal", UI.style(
				Color("#463826") if active else Color("#1b2429ca"),
				Hud.AMBER if active else Stage.BRASS, 6, 3))
	for seat in _seats:
		var btn: Button = _seats[seat]
		for child in btn.get_children():
			btn.remove_child(child)
			child.queue_free()
		var id: String = _settings[seat]
		var skin := CivSkin.new(id)
		var row := UI.row(btn, 2)
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		Stage.picture(row, skin.model(Civs.config(id).keep), Vector2(86, 90))
		var identity := UI.column(row, 0)
		identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		identity.alignment = BoxContainer.ALIGNMENT_CENTER
		var role := UI.row(identity, 4)
		Stage.picture(role, skin.texture("crest"), Vector2(25, 28))
		UI.label(role, "PLAYER" if seat == "player" else "RIVAL", 14, Hud.AMBER).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UI.label(identity, _name(id), 22, Hud.INK, true)
		btn.accessibility_name = seat + " · " + _name(id)
		_passthrough(row)
	_summary.text = "%s vs %s   ·   %s" % [_name(_settings.player), _name(_settings.opponent), Maps.NAMES[_settings.map]]


static func _name(id: String) -> String:
	return "Ottomans" if id == "ottomans" else Civs.config(id).name


static func _passthrough(control: Control) -> void:
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child: Control in control.find_children("*", "Control", true, false):
		child.mouse_filter = Control.MOUSE_FILTER_IGNORE


func quick_play() -> void:
	launcher.settings.opponent = Civs.IDS.pick_random()
	launcher.settings.map = Maps.NAMES.keys().pick_random()
	launcher.start_match()


func show_result(result: int) -> void:
	_open()
	var title := "Victory" if result == 0 else ("Draw" if result == -2 else "Defeat")
	var detail := "The enemy Keep has fallen." if result == 0 else (
		"Both Keeps have fallen." if result == -2 else "Your Keep has fallen.")
	if launcher.arena.skirmish.world.beacon_victory:
		detail = "You held all three Watch-Beacons." if result == 0 else "The enemy held all three Watch-Beacons."
	_shade.heading("WARGAME", "Battle result")
	var content := Stage.section(_shade.body, title)
	UI.label(content, detail, 20)
	var actions := UI.row(_shade.footer)
	for entry in [["Setup", launcher.show_setup], ["Play Again", launcher.start_match]]:
		UI.button(actions, entry[0], entry[1], _shade.height, 0, entry[0] == "Play Again").size_flags_horizontal = Control.SIZE_EXPAND_FILL


func hide_menu() -> void:
	_shade.hide()
