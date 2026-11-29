extends CanvasLayer

const Audio := preload("res://audio/sfx.gd")
const Catalog := preload("res://data/roster.gd")
const Civs := preload("res://data/civilizations.gd")
const Ring := preload("queue_ring.gd")
const World := preload("res://sim/world.gd")
const CivHudTheme := preload("civ_hud_theme.gd")
const Minimap := preload("battle_minimap.gd")
const TITLE_FONT := preload("res://assets/fonts/PlayfairDisplay.ttf")
const UI_FONT := preload("res://assets/fonts/DMSans.ttf")
const INK := Color("#f5eddb")
const MUTED := Color("#c2c7c8")
const GOLD := Color("#d4af37")
const AMBER := Color("#ebc879")
const PANEL := Color("#161a22cc")
const DARK_INK := Color("#38261b")
const RAIL_WIDTH := 82.0
const RAIL_GAP := 9.0
const TIERS := ["I", "II", "III"]

class BuildingStrip extends ScrollContainer:
	const TOUCH_SLOP := 10.0
	const FRICTION := 8.0

	var cards: HBoxContainer
	var _finger := -1
	var _origin: Vector2
	var _start_scroll := 0.0
	var _dragging := false
	var _speed := 0.0
	var _last_motion := 0
	var _emulated_press := false

	func _ready() -> void:
		set_process(false)

	func _input(event: InputEvent) -> void:
		if not is_visible_in_tree():
			return
		if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
			# The pinned Godot version also turns a touch into a mouse drag.
			if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
				if event.pressed:
					_emulated_press = _over_cards(event.position)
				if _emulated_press:
					get_viewport().set_input_as_handled()
					_emulated_press = event.pressed
			elif _emulated_press:
				get_viewport().set_input_as_handled()
			return
		if event is InputEventScreenTouch:
			if event.pressed and _over_cards(event.position):
				if _finger == -1:
					_finger = event.index
					_origin = event.position
					_start_scroll = get_h_scroll_bar().value
					_dragging = false
					_speed = 0.0
					set_process(false)
				get_viewport().set_input_as_handled()
			elif not event.pressed and event.index == _finger:
				_finger = -1
				get_viewport().set_input_as_handled()
				if event.canceled:
					return
				if _dragging:
					set_process(absf(_speed) > 40.0 and Time.get_ticks_msec() - _last_motion < 100)
				elif _origin.distance_to(event.position) < TOUCH_SLOP and _over_cards(event.position):
					for card: Button in cards.get_children():
						var rect := card.get_global_rect()
						if rect.has_point(_origin) and rect.has_point(event.position):
							card.pressed.emit()
							break
		elif event is InputEventScreenDrag and event.index == _finger:
			var travel: Vector2 = event.position - _origin
			_dragging = _dragging or travel.length() >= TOUCH_SLOP
			if _dragging:
				get_h_scroll_bar().value = _start_scroll - travel.x
				_speed = clampf(-event.velocity.x, -2300.0, 2300.0)
				_last_motion = Time.get_ticks_msec()
			get_viewport().set_input_as_handled()

	func _over_cards(point: Vector2) -> bool:
		var scrollbar := get_h_scroll_bar()
		return get_global_rect().has_point(point) \
			and (not scrollbar.visible or not scrollbar.get_global_rect().has_point(point))

	func _process(delta: float) -> void:
		var scrollbar := get_h_scroll_bar()
		var before := scrollbar.value
		var decay := exp(-FRICTION * delta)
		scrollbar.value += _speed * (1.0 - decay) / FRICTION
		_speed *= decay
		if absf(_speed) < 8.0 or is_equal_approx(before, scrollbar.value):
			set_process(false)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
			_finger = -1
			_emulated_press = false
			set_process(false)


class OrderGlyph extends Control:
	var order: String

	func _draw() -> void:
		draw_set_transform(size * 0.5)
		match order:
			"Attack-Move":
				draw_colored_polygon(PackedVector2Array([
					Vector2(-6, 9), Vector2(-10, 5), Vector2(7, -12), Vector2(14, -14), Vector2(12, -7),
				]), INK)
				draw_line(Vector2(-13, 2), Vector2(-2, 13), INK, 3.0, true)
				draw_line(Vector2(-8, 8), Vector2(-13, 13), INK, 3.0, true)
			"Hold":
				var shield := PackedVector2Array([
					Vector2(-12, -11), Vector2(12, -11), Vector2(11, 3), Vector2(6, 10),
					Vector2(0, 14), Vector2(-6, 10), Vector2(-11, 3), Vector2(-12, -11),
				])
				draw_polyline(shield, INK, 3.0, true)
				draw_line(Vector2(0, -6), Vector2(0, 7), INK, 2.0, true)
			"Stop":
				draw_rect(Rect2(-10, -10, 20, 20), INK)

var game
var _top: PanelContainer
var _rail: VBoxContainer
var _order_buttons: Array[Button] = []
var _minimap: Minimap
var _skin: CivHudTheme
var _info: PanelContainer
var _online_status: Label
var _retry: Button
var _shortcuts: PanelContainer
var _filters: HBoxContainer
var _squad_buttons: Array[Button] = []
var _filter_types := []
var _squad_counts: Array[Label] = []
var _context: PanelContainer
var _body: VBoxContainer
var _select_button: Button
var _build_button: Button
var _confirm: Button
var _chain_button: Button
var _idle_button: Button
var _idle_count: Label
var _attack_button: Button
var _numbers := {}
var _pop: Label
var _upgrade: Button
var _deploy: Button
var _unload: Button
var _market_buys := {}
var _title: Label
var _detail: Label
var _build_notice: Label
var _build_notice_timer: Timer
var _ring: Ring
var _layout_key := ""
var _build_tab := "Econ"
var _wall_material := "wooden"
var _target_height := 56.0
var _beacon_panel: PanelContainer
var _beacon_dots: Array[Label] = []
var _beacon_timer: Label


func _ready() -> void:
	_target_height = _touch_height()
	var state: Dictionary = game.world.factions[game._controlled_faction()]
	_skin = CivHudTheme.new(state.civ_id)
	_top = _panel("tab")
	var stats := _row(_top, 6)
	for resource: String in Catalog.RESOURCES + ["Pop"]:
		var stat := _column(stats, 0)
		stat.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var value := _row(stat, 3)
		value.alignment = BoxContainer.ALIGNMENT_CENTER
		_picture(value, _skin.icon(resource), Vector2(27, 27))
		var number := _label(value, "0", 23, INK)
		number.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var caption := _label(stat, resource, 13, MUTED)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if resource == "Pop":
			_pop = number
		else:
			_numbers[resource] = number
	_upgrade = _button(stats, "Tier I", game.upgrade, 94.0)
	_upgrade.name = "CastleTier"
	_upgrade.add_theme_font_size_override("font_size", 17)

	_minimap = Minimap.new()
	_minimap.game = game
	_minimap.set_meta("frame", _skin.style("frame"))
	add_child(_minimap)
	_open_info()
	if not game.world.beacons.is_empty():
		_open_beacon_panel()

	_rail = VBoxContainer.new()
	_rail.name = "HotButtons"
	_rail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rail.add_theme_constant_override("separation", 5)
	add_child(_rail)
	if not game.online:
		for order in ["Attack-Move", "Hold", "Stop"]:
			var button := _medallion(order, game.squad_order.bind(order))
			button.hide()
			_order_buttons.append(button)
			if order == "Attack-Move":
				_attack_button = button
	_select_button = _medallion("Select", game.toggle_select)
	_build_button = _medallion("Build", game.toggle_build)
	_idle_button = _medallion("Idle", game.select_idle)
	_idle_count = _badge(_idle_button, true)
	_medallion("Army", game.select_army)
	_medallion("Keep", game.select_keep)

	_context = _panel("frame")
	_build_notice_timer = Timer.new()
	_build_notice_timer.one_shot = true
	_build_notice_timer.wait_time = 3.5
	_build_notice_timer.timeout.connect(_reset_build_notice)
	add_child(_build_notice_timer)
	_shortcuts = _panel("tab")
	var chips := _row(_shortcuts, 5)
	for index in 2:
		var squad := _button(chips, str(index + 1), game.select_squad.bind(index), 48.0)
		squad.tooltip_text = "Select squad %d. Right-click or tap + to assign the current army selection." % (index + 1)
		squad.gui_input.connect(_squad_input.bind(index))
		_squad_buttons.append(squad)
		_squad_counts.append(_badge(squad))
		_button(chips, "+", game.save_squad.bind(index), 36.0).tooltip_text = "Assign selection to squad %d" % (index + 1)
	var scroller := ScrollContainer.new()
	scroller.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroller.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	chips.add_child(scroller)
	_filters = _row(scroller, 5)
	get_viewport().size_changed.connect(_resize)
	game.camera.selection_mode_changed.connect(refresh)
	refresh()


func _open_info() -> void:
	_info = _panel("tab")
	var content := _column(_info, 5)
	_label(content, game.map.map_name, 21, INK, TITLE_FONT)
	if game.online:
		_online_status = _label(content, "", 15, AMBER)
		_retry = _button(content, "Reconnect", game.session.reconnect, 90)
	var settings := _row(content, 5)
	Audio.toggle_button(_button(settings, "Audio On", Callable(), 105.0))
	Audio.music_button(_button(settings, "Music On", Callable(), 105.0))
	if game.online:
		_button(settings, "Leave", func(): game.leave_requested.emit(), 70.0)


func _squad_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		game.save_squad(index)
		_squad_buttons[index].accept_event()


func _refresh_filters() -> void:
	var kinds: Array = game.unit_types()
	if kinds != _filter_types:
		for child in _filters.get_children():
			_filters.remove_child(child)
			child.queue_free()
		_filter_types = kinds
		for kind: String in kinds:
			var button := _button(_filters, _caption(kind), game.filter_units.bind(kind), 65.0)
			button.icon = _skin.model(kind)
			button.add_theme_constant_override("icon_max_width", 28)
	for index in 2:
		var count: int = game.squad_ids(index).size()
		_squad_counts[index].get_parent().visible = count > 0
		_squad_counts[index].text = str(count)


func refresh() -> void:
	if not _context:
		return
	var world = game.world
	var faction: int = game._controlled_faction()
	if _beacon_panel:
		_refresh_beacons()
	for resource in Catalog.RESOURCES:
		_numbers[resource].text = str(world.stock(faction)[resource]) if not game.online or game.has_stock() else "—"
	var counts: Vector3i = world.population(faction)
	var state: Dictionary = world.factions[faction]
	_pop.text = "%d/%d" % [counts.x, counts.y]
	var tier: String = TIERS[clampi(state.tier - 1, 0, TIERS.size() - 1)]
	var upgrade: Dictionary = Civs.UPGRADES.get(state.tier, {})
	var can_upgrade: bool = (game.has_stock() and game.is_playing() if game.online else not game.settings.is_empty()) and not upgrade.is_empty()
	_upgrade.disabled = not can_upgrade or state.upgrade_end > world.tick or not world.can_pay(faction, upgrade.get("cost", {}))
	_upgrade.text = "Tier " + tier
	_upgrade.tooltip_text = ""
	if can_upgrade:
		var remaining := maxi(0, state.upgrade_end - world.tick)
		_upgrade.text = "Tier %s  ↑" % tier if remaining == 0 else "%ds" % ceili(remaining * World.TICK_SECONDS)
		_upgrade.tooltip_text = "Upgrade Castle Tier · " + _cost(upgrade.cost)
	if game.online:
		_online_status.text = game.online_status()
		_retry.visible = game.session.status == "failed"
		_select_button.disabled = not game.is_playing()
		_build_button.disabled = not game.is_playing()
	_style_medallion(_select_button, game.camera.select_once)
	_style_medallion(_build_button, not game.menu.is_empty())
	if _attack_button:
		_style_medallion(_attack_button, game.attack_mode)
	var idle: int = world.idle_workers(faction).size()
	_idle_count.text = str(idle)
	_idle_button.disabled = idle == 0
	_refresh_filters()

	var selected = game.primary_actor()
	var screen: String = game.menu
	for button in _order_buttons:
		button.visible = screen.is_empty() and selected != null and selected.is_unit()
	var details: String = selected.kind if selected else ""
	var key := "%s/%s/%s/%s/%s/%d" % [
		screen, details, _build_tab, _wall_material, game.placement_kind, state.tier]
	if key != _layout_key:
		_layout_key = key
		_rebuild(screen, selected)

	if screen == "placement":
		_title.text = _caption(game.placement_kind)
		_confirm.disabled = not game.plan.get("valid", false)
		_style_button(_chain_button, game.chain)
		if game.plan.is_empty():
			var spec: Dictionary = world.definition(faction, game.placement_kind)
			var cost := _cost(spec.get("cost", {}))
			var instruction := "Drag a wall line" if Catalog.WALLS.has(game.placement_kind) else "Tap or drag to position"
			_detail.text = cost + "   ·   " + instruction if not cost.is_empty() else instruction
			_detail.add_theme_color_override("font_color", MUTED)
		else:
			var cost := _cost(game.plan.cost)
			_detail.text = _placement_status() if cost.is_empty() else cost + "   ·   " + _placement_status()
			_detail.add_theme_color_override("font_color", AMBER if game.plan.valid else Color("#ffb29f"))
	elif screen.is_empty():
		if selected:
			var count: int = game.selected.size()
			var same: bool = game.selection_is_same_kind()
			var title := _caption(selected.kind)
			_title.text = title if count == 1 else (
				"%d × %s" % [count, title] if same else "%d units selected" % count
			)
			if game.online:
				_detail.text = "%d/%d HP" % [selected.hp, selected.max_hp]
			elif _ring:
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
					var prices: Vector2i = world.market_prices(faction, resource)
					_market_buys[resource].text = "Buy %s\n%d Gold" % [resource, prices.x]
		else:
			_title.text = "No selection"
			_detail.text = ""
	_context.visible = selected != null or not screen.is_empty()
	position_controls()


func _open_beacon_panel() -> void:
	_beacon_panel = _panel("tab")
	_beacon_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var body := _column(_beacon_panel, 2)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for beacon: Dictionary in game.world.beacons:
		var station := _row(body, 6)
		station.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_beacon_dots.append(_label(station, "●", 14, AMBER))
		_label(station, beacon.name, 14, INK)
	_beacon_timer = _label(body, "", 14, AMBER)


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
	_build_notice = null
	_build_notice_timer.stop()
	_deploy = null
	_unload = null
	_market_buys.clear()
	_body = _column(_context, 7)
	_body.minimum_size_changed.connect(position_controls, CONNECT_DEFERRED)
	var header := _row(_body, 10)
	var heading := _column(header, 1)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title = _label(heading, "", 24, INK, TITLE_FONT)
	_detail = _label(heading, "", 15, MUTED)
	_detail.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	match screen:
		"build", "walls":
			header.hide()
			var civ: Dictionary = game.world.factions[game._controlled_faction()].civ
			var civ_name: String = civ.get("name", "Teutons")
			if civ_name == "Turks / Ottomans":
				civ_name = "Ottomans"
			var crown := _picture(_body, _skin.texture("header"), Vector2(1, 78))
			crown.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			crown.stretch_mode = TextureRect.STRETCH_SCALE
			var mark := _picture(crown, _skin.texture("crest"), Vector2(52, 52))
			mark.position = Vector2(56, 17)
			mark.size = Vector2(52, 52)
			var title := _label(crown, civ_name.to_upper() + "  ·  BUILD", 24, INK, TITLE_FONT)
			title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			title.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			title.offset_top = 21
			var tabs := _row(_body, 5)
			for tab in ["Econ", "Military", "Walls", "Towers"]:
				var active: bool = _build_tab == tab
				var button := _button(tabs, tab, _set_tab.bind(tab), 70.0, active)
				button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				if not active:
					button.add_theme_stylebox_override("normal", _skin.style("tab_inactive"))
					if _skin.pale_tabs:
						button.add_theme_color_override("font_color", DARK_INK)
			_buildings()
			_build_notice = _label(_body, "", 15, AMBER)
			_build_notice.name = "BuildNotice"
			_build_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_build_notice.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			_build_notice.custom_minimum_size.y = 22
			_reset_build_notice()
		"placement":
			_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			var controls := _row(_body, 6)
			_confirm = _button(controls, "✓", game.confirm_placement, 65.0, true)
			_confirm.name = "ConfirmBlueprint"
			_confirm.tooltip_text = "Confirm blueprint"
			var cancel := _button(controls, "✕", game.back, 65.0)
			cancel.name = "CancelBlueprint"
			cancel.tooltip_text = "Cancel blueprint"
			_chain_button = _button(controls, "Chain", game.toggle_chain, 110.0)
			_chain_button.tooltip_text = "Keep placing this blueprint after confirmation"
			for button in [_confirm, cancel, _chain_button]:
				button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_:
			if not game.online:
				_selection_actions(selected)
	position_controls()


func _selection_actions(actor) -> void:
	if not actor:
		return
	if actor.is_unit():
		if actor.definition.has("deploy_ticks"):
			_deploy = _button(_row(_body), "Deploy", game.toggle_deploy, 75.0)
		if actor.definition.has("capacity"):
			var cargo := _row(_body)
			_button(cargo, "Board", game.arm_boarding, 88.0)
			_unload = _button(cargo, "Unload", game.unload, 88.0)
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
		var roster := _grid(_body, 4)
		for kind: String in trains:
			_tile(roster, kind, _caption(kind), game.world.definition(0, kind), game.train.bind(kind), false)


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
	var faction: int = game._controlled_faction()
	var kinds: Array = []
	match _build_tab:
		"Econ":
			kinds = ["house", "wheat_farm", "storage", "market"]
		"Military":
			kinds = ["barracks", "shooting_range", "stable", "siege_workshop", "shipyard"]
		"Walls":
			var styles := _row(_body, 5)
			for material in ["wooden", "stone"]:
				var button := _button(styles, material.capitalize(), _set_wall_material.bind(material), 80.0, _wall_material == material)
				button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			for part in ["segment", "corner", "gate", "stairs"]:
				kinds.append("%s_wall_%s" % [_wall_material, part])
		"Towers":
			kinds = [game.world.defense_tower(faction), "wooden_wall_tower", "stone_wall_tower"]
	var scroller := BuildingStrip.new()
	scroller.name = "BuildingCards"
	scroller.mouse_filter = Control.MOUSE_FILTER_STOP
	scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroller.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body.add_child(scroller)
	var scrollbar := scroller.get_h_scroll_bar()
	var track := StyleBoxFlat.new()
	track.bg_color = Color("#54452f")
	track.set_corner_radius_all(3)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var handle := track.duplicate() as StyleBoxFlat
	handle.bg_color = AMBER
	scrollbar.add_theme_stylebox_override("scroll", track)
	for style in ["grabber", "grabber_highlight", "grabber_pressed"]:
		scrollbar.add_theme_stylebox_override(style, handle)
	var cards := _row(scroller, 8)
	cards.mouse_filter = Control.MOUSE_FILTER_PASS
	scroller.cards = cards
	for kind: String in kinds:
		var spec: Dictionary = game.world.definition(faction, kind)
		if spec.is_empty():
			continue
		var locked: bool = not game.world.available(faction, kind) or (game.online and not game.supports_building(kind))
		var card := _tile(cards, kind, _caption(kind), spec, _choose_building.bind(kind), locked, 150.0)
		card.mouse_filter = Control.MOUSE_FILTER_PASS
		if locked:
			card.gui_input.connect(_locked_card_mouse.bind(card))


func _locked_card_mouse(event: InputEvent, card: Button) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed \
			and Rect2(Vector2.ZERO, card.size).has_point(event.position):
		card.pressed.emit()


func _choose_building(kind: String) -> void:
	var faction: int = game._controlled_faction()
	var spec: Dictionary = game.world.definition(faction, kind)
	var message := ""
	if not game.world.available(faction, kind):
		message = "Requires Castle Tier " + TIERS[int(spec.get("tier", 1)) - 1]
	elif game.online and not game.supports_building(kind):
		message = "Available in skirmish only"
	elif not game.online or game.has_stock():
		var balances: Dictionary = game.world.stock(faction)
		var missing := {}
		for resource in spec.cost:
			var shortfall := int(spec.cost[resource] - balances[resource])
			if shortfall > 0:
				missing[resource] = shortfall
		if not missing.is_empty():
			message = "Need " + _cost(missing) + " more"
	if message.is_empty():
		game.arm_placement(kind)
	else:
		_build_notice.text = _caption(kind) + "   ·   " + message
		_build_notice.add_theme_color_override("font_color", Color("#ffb29f"))
		_build_notice_timer.start()


func _reset_build_notice() -> void:
	var faction: int = game._controlled_faction()
	_build_notice.text = game.world.factions[faction].civ.get("description", "")
	_build_notice.add_theme_color_override("font_color", AMBER)


func _caption(kind: String) -> String:
	return game.world.definition(game._controlled_faction(), kind).get("name", Catalog.caption(kind))


func _tile(grid: Container, kind: String, caption: String, spec: Dictionary, action: Callable,
		locked: bool, width := 122.0) -> Button:
	var button := _button(grid, "", action, width)
	button.name = kind
	button.text = caption
	button.add_theme_color_override("font_color", Color.TRANSPARENT)
	button.add_theme_color_override("font_hover_color", Color.TRANSPARENT)
	button.add_theme_color_override("font_pressed_color", Color.TRANSPARENT)
	button.add_theme_color_override("font_disabled_color", Color.TRANSPARENT)
	button.custom_minimum_size = Vector2(width, 145)
	button.set_meta("min_height", 145.0)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.disabled = locked
	button.tooltip_text = caption + " · " + _cost(spec.cost)
	if spec.get("tier", 1) > 1 or spec.get("tower", false):
		button.tooltip_text += " · Castle Tier %s" % TIERS[spec.get("tier", 1) - 1]
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	for state in ["normal", "hover", "pressed", "disabled"]:
		button.add_theme_stylebox_override(state, _skin.style("tile"))
	var content := _column(button, 0)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.offset_left = 7
	content.offset_right = -7
	content.offset_top = 9
	content.offset_bottom = -9
	var name := _label(content, caption, 15, DARK_INK)
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var image := _picture(content, _skin.model(kind), Vector2(40, 83))
	image.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if locked:
		image.modulate = Color(0.67, 0.64, 0.59, 0.82)
	var charges := _row(content, 3)
	charges.mouse_filter = Control.MOUSE_FILTER_IGNORE
	charges.alignment = BoxContainer.ALIGNMENT_CENTER
	if game.online and not game.supports_building(kind):
		_label(charges, "Skirmish only", 14, DARK_INK)
	else:
		for resource: String in Catalog.RESOURCES:
			if spec.cost.has(resource):
				var amount := _row(charges, 1)
				amount.mouse_filter = Control.MOUSE_FILTER_IGNORE
				_picture(amount, _skin.icon(resource), Vector2(14, 14))
				_label(amount, str(int(spec.cost[resource])), 14, DARK_INK)
	if locked and spec.get("tier", 1) > 1:
		var tier := _label(button, "Tier %s" % TIERS[spec.tier - 1], 11, DARK_INK)
		tier.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		tier.offset_left = -43
		tier.offset_right = -8
		tier.offset_top = 25
		tier.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var standard := Catalog.definition(kind)
	if standard.get("cost", {}).has("Wood") and spec.cost.get("Wood", 0) < standard.cost.Wood:
		var discount := roundi(100.0 * (1.0 - float(spec.cost.Wood) / float(standard.cost.Wood)))
		var perk := _label(button, "−%d%% Wood" % discount, 11, Color("#214f39"))
		perk.position = Vector2(9, 25)
	return button


func _set_tab(value: String) -> void:
	_build_tab = value
	refresh()


func _set_wall_material(value: String) -> void:
	_wall_material = value
	refresh()


func _placement_status() -> String:
	var tiles: Array = game.plan.tiles
	if game.plan.has("reason"):
		return game.plan.reason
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
	var canvas_to_screen := view.get_stretch_transform().get_scale().y
	if canvas_to_screen <= 0.0 or window.size.y <= 0:
		return 56.0
	return clampf(48.0 * DisplayServer.screen_get_dpi() / 160.0 / canvas_to_screen, 56.0, 86.0)


func _resize() -> void:
	_target_height = _touch_height()
	for button in find_children("*", "Button", true, false):
		button.custom_minimum_size = Vector2(button.get_meta("min_width"), maxf(button.get_meta("min_height", 0.0), _target_height))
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
			var inverse := view.get_stretch_transform().affine_inverse()
			safe = safe.intersection(inverse * clipped)
	return safe


func position_controls() -> void:
	var safe := safe_area(get_viewport(), get_window()).grow(-10)
	_top.size = Vector2(safe.size.x, 0)
	_top.position = safe.position
	_minimap.size = _minimap.custom_minimum_size
	_minimap.position = Vector2(safe.end.x - _minimap.size.x, _top.position.y + _top.size.y + 8)
	_info.reset_size()
	_info.position = Vector2(safe.position.x, _minimap.position.y)
	if _beacon_panel:
		_beacon_panel.reset_size()
		_beacon_panel.position = _info.position + Vector2(0, _info.size.y + 6)
	_rail.size = Vector2(RAIL_WIDTH, 0)
	_rail.position = Vector2(safe.end.x - RAIL_WIDTH,
		maxf(_minimap.get_rect().end.y + RAIL_GAP, safe.end.y - _rail.size.y))
	var panel_width := safe.size.x - RAIL_WIDTH - RAIL_GAP
	_context.size = Vector2(panel_width, 0)
	_context.position = Vector2(safe.position.x, safe.end.y - _context.size.y)
	_shortcuts.size = Vector2(panel_width, 0)
	var bottom := _context.position.y if _context.visible else safe.end.y
	_shortcuts.position = Vector2(safe.position.x, bottom - _shortcuts.size.y - 3)
	_shortcuts.visible = not _filter_types.is_empty() and game.menu != "placement"


func _panel(texture: String) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _skin.style(texture))
	add_child(panel)
	return panel


func _picture(parent: Node, texture: Texture2D, minimum: Vector2) -> TextureRect:
	var picture := TextureRect.new()
	picture.texture = texture
	picture.custom_minimum_size = minimum
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(picture)
	return picture


func _medallion(caption: String, action: Callable) -> Button:
	var button := _button(_rail, "", action, RAIL_WIDTH)
	button.name = caption
	button.accessibility_name = caption
	button.tooltip_text = caption
	button.custom_minimum_size.y = maxf(72.0, _target_height)
	button.set_meta("min_height", 72.0)
	for state in ["normal", "hover", "pressed", "disabled"]:
		button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	var disc := _picture(button, _skin.texture("rail"), Vector2.ZERO)
	disc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	button.set_meta("medallion", disc)
	if caption in ["Attack-Move", "Hold", "Stop"]:
		var glyph := OrderGlyph.new()
		glyph.order = caption
		glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
		disc.add_child(glyph)
		glyph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	else:
		var symbol := _picture(disc, _skin.icon(caption), Vector2.ZERO)
		symbol.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		symbol.offset_left = -21
		symbol.offset_top = -21
		symbol.offset_right = 21
		symbol.offset_bottom = 21
	return button


func _style_medallion(button: Button, active: bool) -> void:
	var disc: TextureRect = button.get_meta("medallion")
	disc.texture = _skin.texture("rail_active" if active else "rail")


func _badge(button: Button, compact := false) -> Label:
	var badge := PanelContainer.new()
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if compact:
		var pill := StyleBoxFlat.new()
		pill.bg_color = Color("#201710")
		pill.border_color = AMBER
		pill.set_border_width_all(1)
		pill.set_corner_radius_all(8)
		pill.content_margin_left = 4
		pill.content_margin_right = 4
		badge.add_theme_stylebox_override("panel", pill)
	else:
		badge.add_theme_stylebox_override("panel", _skin.style("active"))
	button.add_child(badge)
	badge.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	badge.offset_left = -27 if compact else -36
	badge.offset_right = -5 if compact else -4
	badge.offset_top = 5 if compact else 2
	var label := _label(badge, "0", 14, INK)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label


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
	button.custom_minimum_size = Vector2(min_width, _target_height)
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", UI_FONT)
	button.add_theme_font_size_override("font_size", 16)
	button.add_theme_color_override("font_hover_color", INK)
	button.add_theme_color_override("font_pressed_color", INK)
	button.add_theme_color_override("font_disabled_color", Color("#b5b8b4"))
	button.add_theme_stylebox_override("disabled", _skin.style("tab"))
	button.add_theme_stylebox_override("hover", _skin.style("active"))
	button.add_theme_stylebox_override("pressed", _skin.style("active"))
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
	button.add_theme_stylebox_override("normal", _skin.style("active" if active else "tab"))
