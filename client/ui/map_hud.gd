extends CanvasLayer

const Audio := preload("res://audio/sfx.gd")
const Catalog := preload("res://data/roster.gd")
const Civs := preload("res://data/civilizations.gd")
const Ring := preload("queue_ring.gd")
const World := preload("res://sim/world.gd")
const TITLE_FONT := preload("res://assets/fonts/PlayfairDisplay.ttf")
const UI_FONT := preload("res://assets/fonts/DMSans.ttf")
const INK := Color("#f5eddb")
const MUTED := Color("#c2c7c8")
const GOLD := Color("#d4af37")
const AMBER := Color("#ebc879")
const PANEL := Color("#161a22cc")
const RESOURCE_COLORS := [Color("#e9bd79"), Color("#a6cd8f"), Color("#adc3d4"), Color("#ecc764")]

var game
var _top: PanelContainer
var _thumb: HBoxContainer
var _context: PanelContainer
var _body: VBoxContainer
var _pan_button: Button
var _idle_button: Button
var _idle_count: Label
var _attack_button: Button
var _numbers := {}
var _pop: Label
var _tier: Label
var _upgrade: Button
var _deploy: Button
var _unload: Button
var _market_buys := {}
var _title: Label
var _detail: Label
var _ring: Ring
var _layout_key := ""
var _build_tab := "Civic"
var _wall_material := "wooden"
var _target_height := 56.0
var _beacon_panel: PanelContainer
var _beacon_dots: Array[Label] = []
var _beacon_timer: Label


func _ready() -> void:
	_target_height = _touch_height()
	_top = _panel()
	var stats := _row(_top, 16)
	var map_identity := _column(stats, 0)
	_label(map_identity, game.map.map_name, 25, INK, TITLE_FONT)
	_label(map_identity, "WARGAME", 12, AMBER)
	_divider(stats)
	for i in Catalog.RESOURCES.size():
		var name: String = Catalog.RESOURCES[i]
		var stat := _column(stats, 1)
		stat.custom_minimum_size.x = 68.0
		_label(stat, name.to_upper(), 12, RESOURCE_COLORS[i])
		_numbers[name] = _label(stat, "0", 23, INK)
	_divider(stats)
	var population := _column(stats)
	population.custom_minimum_size.x = 62
	_label(population, "POP", 12, MUTED)
	_pop = _label(population, "0/0", 23, INK)
	var tier := _column(stats)
	_label(tier, "CASTLE TIER", 12, AMBER)
	_tier = _label(tier, "I", 23, INK, TITLE_FONT)
	_upgrade = _button(stats, "Upgrade", game.upgrade, 164.0)
	_upgrade.add_theme_font_size_override("font_size", 14)
	_upgrade.visible = not game.settings.is_empty()
	if not game.world.beacons.is_empty():
		_open_beacon_panel()

	_thumb = HBoxContainer.new()
	_thumb.add_theme_constant_override("separation", 6)
	add_child(_thumb)
	_pan_button = _button(_thumb, "Pan", game.toggle_pan, 64.0)
	_idle_button = _button(_thumb, "Idle Worker", game.select_idle, 128.0)
	_idle_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var badge := PanelContainer.new()
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_theme_stylebox_override("panel", _style(Color("#332b20"), AMBER, 5))
	_idle_button.add_child(badge)
	badge.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	badge.offset_left = -31
	badge.offset_right = -7
	badge.offset_top = -12
	badge.offset_bottom = 12
	_idle_count = _label(badge, "0", 13, AMBER)
	_idle_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_button(_thumb, "Select Army", game.select_army, 110.0)
	Audio.toggle_button(_button(_thumb, "Audio On", Callable(), 104.0))

	_context = _panel()
	_context.custom_minimum_size.x = 364
	get_viewport().size_changed.connect(_resize)
	refresh()


func refresh() -> void:
	var world = game.world
	if _beacon_panel:
		_refresh_beacons()
	for resource in Catalog.RESOURCES:
		_numbers[resource].text = str(world.stock(0)[resource])
	var counts: Vector3i = world.population(0)
	_pop.text = "%d/%d" % [counts.x, counts.y]
	var state: Dictionary = world.factions[0]
	_tier.text = ["I", "II", "III"][clampi(state.tier - 1, 0, 2)]
	var upgrade: Dictionary = Civs.UPGRADES.get(state.tier, {})
	_upgrade.visible = not game.settings.is_empty() and not upgrade.is_empty()
	if not upgrade.is_empty():
		var remaining := maxi(0, state.upgrade_end - world.tick)
		_upgrade.disabled = remaining > 0 or not world.can_pay(0, upgrade.cost)
		_upgrade.text = "Upgrading · %ds" % ceili(remaining * 0.1) if remaining > 0 else (
			"Upgrade to %s
%s" % ["II" if state.tier == 1 else "III", _cost(upgrade.cost)])
	_style_button(_pan_button, game.camera.pan_mode)
	if _attack_button:
		_style_button(_attack_button, game.attack_mode)
	var idle: int = world.idle_workers(0).size()
	_idle_count.text = str(idle)
	_idle_button.disabled = idle == 0

	var selected = game.primary_actor()
	var screen: String = game.menu
	var details: String = selected.kind if selected else ""
	var key := "%s/%s/%s/%s/%s/%s/%d" % [
		screen, details, _build_tab, _wall_material, game.placement_kind, game.has_worker(), state.tier]
	if key != _layout_key:
		_layout_key = key
		_rebuild(screen, selected)

	if screen == "placement":
		_title.text = Catalog.caption(game.placement_kind)
		if game.plan.is_empty():
			_detail.text = "Drag across the map" if Catalog.WALLS.has(game.placement_kind) else "Tap a build tile"
			_detail.add_theme_color_override("font_color", MUTED)
		else:
			_detail.text = _cost(game.plan.cost) + "   ·   " + _placement_status()
			_detail.add_theme_color_override("font_color", AMBER if game.plan.valid else Color("#ffb29f"))
	elif screen.is_empty():
		if selected:
			var count: int = game.selected.size()
			var same: bool = game.selection_is_same_kind()
			var title := _caption(selected.kind)
			_title.text = title if count == 1 else (
				"%d × %s" % [count, title] if same else "%d units selected" % count
			)
			if _ring:
				_update_queue(selected)
			elif _deploy and game.selection_is_same_kind():
				var transition: bool = selected.deploy_state in ["deploying", "packing"]
				var remains := maxi(0, selected.deploy_end - world.tick)
				_deploy.disabled = transition
				_deploy.text = "Pack" if selected.deploy_state == "deployed" else "Deploy"
				_detail.text = "%s · %.1fs" % [selected.deploy_state.capitalize(), remains * 0.1] if transition else selected.deploy_state.capitalize()
			elif _unload:
				var cargo := 0
				for id in selected.passengers:
					if world.actors.has(id):
						cargo += int(world.actors[id].definition.pop)
				_unload.disabled = not world.can_unload(selected)
				var cargo_label := "%d / %d cargo" % [cargo, selected.definition.capacity]
				if game.boarding_ship != 0:
					_detail.text = "Tap friendly troops to board at the shore"
				elif selected.unload_at > 0:
					_detail.text = cargo_label + " · Unloading"
				elif cargo > 0 and _unload.disabled:
					_detail.text = cargo_label + " · Move closer to an open shore"
				else:
					_detail.text = cargo_label + " · Board and unload by the shore"
			elif selected.is_unit():
				_detail.text = ("Tap ground to move · Tap an enemy to attack" if selected.kind != "peasant"
					else "Tap a resource to gather · Tap ground to move")
			elif selected.kind == "market":
				_detail.text = "Exchange bundles of 10 resources"
				for resource in _market_buys:
					var prices: Vector2i = world.market_prices(0, resource)
					_market_buys[resource].text = "Buy %s\n%d Gold" % [resource, prices.x]
		else:
			_title.text = "No selection"
			_detail.text = "Tap a unit or a building to give orders"
	position_controls()


func _open_beacon_panel() -> void:
	_beacon_panel = _panel()
	_beacon_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := _row(_beacon_panel, 13)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for beacon: Dictionary in game.world.beacons:
		var station := _row(row, 4)
		station.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_beacon_dots.append(_label(station, "●", 14, AMBER))
		_label(station, beacon.name, 14, INK)
	_beacon_timer = _label(row, "", 14, AMBER)


func _refresh_beacons() -> void:
	var world = game.world
	for index in _beacon_dots.size():
		var beacon: Dictionary = world.beacons[index]
		var dot := _beacon_dots[index]
		dot.text = "◌" if beacon.contested else "●"
		var color: Color = MUTED if beacon.owner < 0 else game.map.models.colors[beacon.owner].lightened(0.30)
		dot.add_theme_color_override("font_color", color)
	_beacon_timer.visible = world.beacon_hold_owner >= 0
	if _beacon_timer.visible:
		var seconds := ceili(world.beacon_hold_ticks * World.TICK_SECONDS)
		var caption := "Victory in" if world.beacon_hold_owner == 0 else "Defeat in"
		_beacon_timer.text = "%s %02d:%02d" % [caption, floori(seconds / 60.0), seconds % 60]


func _rebuild(screen: String, selected) -> void:
	if _body:
		_context.remove_child(_body)
		_body.queue_free()
	_ring = null
	_attack_button = null
	_deploy = null
	_unload = null
	_market_buys.clear()
	_body = _column(_context, 7)
	var header := _row(_body, 10)
	var heading := _column(header, 0)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title = _label(heading, "", 24, INK, TITLE_FONT)
	_detail = _label(heading, "", 15, MUTED)
	if not screen.is_empty():
		_button(header, "Back", game.back, 64.0)

	match screen:
		"build":
			_title.text = "Build"
			var tabs := _row(_body, 5)
			for tab in ["Civic", "Military", "Walls"]:
				_button(tabs, tab, _set_tab.bind(tab), 72.0, _build_tab == tab)
			_buildings()
		"walls":
			_title.text = "Drag-Line Walls"
			_detail.text = "Pick a piece, then draw across the map"
			var styles := _row(_body, 5)
			for material in ["wooden", "stone"]:
				_button(styles, material.capitalize(), _set_wall_material.bind(material), 80.0, _wall_material == material)
			var grid := _grid(_body, 3)
			for part in ["segment", "corner", "gate", "tower", "stairs"]:
				var kind := "%s_wall_%s" % [_wall_material, part]
				var name: String = "Wall" if part == "segment" else part.capitalize()
				_build_choice(grid, kind, name)
		"placement":
			pass
		_:
			_selection_actions(selected)
	position_controls()


func _selection_actions(actor) -> void:
	if not actor:
		return
	if actor.is_unit():
		var orders := _row(_body, 5)
		_attack_button = _button(orders, "Attack-Move", game.squad_order.bind("Attack-Move"), 116.0, game.attack_mode)
		for caption in ["Hold", "Stop"]:
			_button(orders, caption, game.squad_order.bind(caption), 75.0)
		if actor.definition.has("deploy_ticks"):
			_deploy = _button(orders, "Deploy", game.toggle_deploy, 75.0)
		if actor.definition.has("capacity"):
			var cargo := _row(_body)
			_button(cargo, "Board", game.arm_boarding, 88.0)
			_unload = _button(cargo, "Unload", game.unload, 88.0)
		if game.has_worker():
			var builders := _row(_body, 5)
			_button(builders, "Build Menu", game.open_menu.bind("build"), 114.0)
			_button(builders, "Drag-Line Walls", game.open_menu.bind("walls"), 142.0)
	elif actor.kind == "market":
		var market := _grid(_body, 3)
		for resource in ["Food", "Wood", "Metal"]:
			var rate: Vector2i = game.world.market_prices(0, resource)
			_market_buys[resource] = _choice(market, "Buy " + resource, {"Gold": rate.x}, game.exchange.bind(resource, true))
		for resource in ["Food", "Wood", "Metal"]:
			_choice(market, "Sell " + resource, {resource: 10}, game.exchange.bind(resource, false))
	else:
		var trains: Array = game.world.training_options(actor)
		if trains.is_empty():
			return
		_ring = Ring.new()
		_detail.get_parent().get_parent().add_child(_ring)
		_ring.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var roster := _grid(_body, 3)
		for kind in trains:
			_choice(roster, _caption(kind), game.world.definition(0, kind).cost, game.train.bind(kind))


func _update_queue(actor) -> void:
	var entries: Array = actor.queue
	_ring.visible = not entries.is_empty()
	if entries.is_empty():
		_detail.text = "Training queue empty"
		return
	var next: Dictionary = entries.front()
	var duration: int = game.world.definition(0, next.kind).ticks
	_ring.progress = 1.0 - float(next.remaining) / duration
	_detail.text = "%s · %d queued" % [_caption(next.kind), entries.size()]


func _buildings() -> void:
	if _build_tab == "Walls":
		_button(_body, "Choose Wall Pieces", game.open_menu.bind("walls"), 160.0)
		return
	var grid := _grid(_body, 3)
	var kinds := ["house", "wheat_farm", "storage", "market"] if _build_tab == "Civic" else [
		"barracks", "shooting_range", "stable", "siege_workshop", "shipyard"]
	if _build_tab == "Military":
		var tower: String = game.world.defense_tower(0)
		if not tower.is_empty():
			kinds.append(tower)
	for kind in kinds:
		_build_choice(grid, kind, _caption(kind))


func _caption(kind: String) -> String:
	return game.world.definition(0, kind).get("name", Catalog.caption(kind))


func _build_choice(grid: Container, kind: String, caption: String) -> void:
	var spec: Dictionary = game.world.definition(0, kind)
	if spec.is_empty():
		return
	var button := _choice(grid, caption, spec.cost, game.arm_placement.bind(kind))
	var locked: bool = not game.world.available(0, kind)
	if spec.get("tower", false) and not Catalog.WALLS.has(kind):
		button.text += "\nCastle Tier %s" % ["I", "II", "III"][spec.tier - 1]
		button.disabled = locked
	elif locked:
		button.text = caption + ("
Castle Tier %s" % ["I", "II", "III"][spec.tier - 1])
		button.disabled = true


func _set_tab(value: String) -> void:
	_build_tab = value
	refresh()


func _set_wall_material(value: String) -> void:
	_wall_material = value
	refresh()


func _placement_status() -> String:
	var tiles: Array = game.plan.tiles
	if game.plan.valid:
		return "%d %s" % [tiles.size(), "tile" if tiles.size() == 1 else "tiles"]
	for tile in tiles:
		if not tile.valid:
			return tile.reason
	return "Unavailable"


func _cost(cost: Dictionary) -> String:
	var labels := PackedStringArray()
	for name in Catalog.RESOURCES:
		if cost.has(name):
			labels.append("%d %s" % [cost[name], name])
	return " + ".join(labels)


func _choice(container: Container, caption: String, cost: Dictionary, action: Callable) -> Button:
	var button := _button(container, caption + "\n" + _cost(cost), action, 113.0)
	button.add_theme_font_size_override("font_size", 14)
	return button


func _touch_height() -> float:
	return touch_height(get_viewport(), get_window())


static func touch_height(view: Viewport, window: Window) -> float:
	if not OS.has_feature("android"):
		return 56.0
	var physical := float(maxi(1, window.size.y))
	var canvas := view.get_visible_rect().size.y
	return maxf(56.0, 56.0 * DisplayServer.screen_get_dpi() / 160.0 * canvas / physical)


func _resize() -> void:
	_target_height = _touch_height()
	for button in find_children("*", "Button", true, false):
		button.custom_minimum_size = Vector2(maxf(button.get_meta("min_width"), _target_height), _target_height)
	position_controls()


static func safe_area(view: Viewport, window: Window) -> Rect2:
	var canvas := view.get_visible_rect().size
	var safe := Rect2(Vector2.ZERO, canvas)
	if OS.has_feature("android"):
		var physical := Vector2(window.size)
		var display := Rect2(DisplayServer.get_display_safe_area())
		display.position -= Vector2(window.position)
		var clipped := display.intersection(Rect2(Vector2.ZERO, physical))
		if clipped.has_area():
			safe = Rect2(clipped.position * canvas / physical, clipped.size * canvas / physical)
	return safe


func position_controls() -> void:
	var safe := safe_area(get_viewport(), get_window())
	var margin := 16.0
	_top.reset_size()
	_top.position = safe.position + Vector2(margin, margin)
	if _beacon_panel:
		_beacon_panel.reset_size()
		_beacon_panel.position = _top.position + Vector2(0, _top.size.y + 7)
	_thumb.reset_size()
	_thumb.position = Vector2(safe.position.x + margin, safe.end.y - _thumb.size.y - margin)
	_context.reset_size()
	_context.position = safe.end - _context.size - Vector2(margin, margin)


func _panel() -> PanelContainer:
	var panel := PanelContainer.new()
	var style := _style(PANEL, GOLD, 8)
	style.content_margin_left = 13
	style.content_margin_right = 13
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	style.shadow_color = Color("#13150e3b")
	style.shadow_size = 5
	style.shadow_offset = Vector2(0, 2)
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)
	return panel


func _divider(container: Container) -> void:
	var line := ColorRect.new()
	line.color = Color("#d4af374d")
	line.custom_minimum_size.x = 1.0
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.add_child(line)


func _row(parent: Node, spacing := 5) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", spacing)
	parent.add_child(row)
	return row


func _column(parent: Node, spacing := 3) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", spacing)
	parent.add_child(column)
	return column


func _grid(parent: Node, columns: int) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = columns
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 5)
	parent.add_child(grid)
	return grid


func _label(parent: Node, caption: String, font_size: int, tint: Color, font := UI_FONT) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
	return label


func _button(parent: Node, caption: String, action: Callable, min_width: float, active := false) -> Button:
	var button := Button.new()
	button.text = caption
	button.set_meta("min_width", min_width)
	button.custom_minimum_size = Vector2(maxf(min_width, _target_height), _target_height)
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", UI_FONT)
	button.add_theme_font_size_override("font_size", 16)
	button.add_theme_color_override("font_hover_color", INK)
	button.add_theme_color_override("font_pressed_color", Color("#241e12"))
	button.add_theme_color_override("font_disabled_color", Color("#b5b8b4"))
	button.add_theme_stylebox_override("disabled", _style(Color("#161a22bb"), Color("#9da09860"), 5))
	button.add_theme_stylebox_override("hover", _style(Color("#505044"), AMBER, 5))
	button.add_theme_stylebox_override("pressed", _style(AMBER, AMBER, 5))
	if action.is_valid():
		button.pressed.connect(Audio.play.bind("tap"))
		button.pressed.connect(action)
	_style_button(button, active)
	parent.add_child(button)
	return button


func _style_button(button: Button, active: bool) -> void:
	if button.has_meta("active") and button.get_meta("active") == active:
		return
	button.set_meta("active", active)
	button.add_theme_color_override("font_color", AMBER if active else INK)
	button.add_theme_stylebox_override("normal", _style(
		Color("#3c3025f0") if active else Color("#252c36f2"),
		AMBER if active else Color("#9b875caa"), 5))


func _style(color: Color, border: Color, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	style.content_margin_left = 7
	style.content_margin_right = 7
	return style
