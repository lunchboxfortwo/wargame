extends CanvasLayer

signal offline_requested
signal match_requested(session)

const UI := preload("online_controls.gd")
const Hud := preload("map_hud.gd")
const Audio := preload("res://audio/sfx.gd")
const Prefs := preload("res://net/preferences.gd")
const Directory := preload("res://net/lobby_directory.gd")
const Session := preload("res://net/online_session.gd")

const CIVS := ["teutons", "vikings", "ottomans", "japanese", "random"]
const CIV_LABELS := ["Teutons", "Vikings", "Turks/Ottomans", "Japanese", "Random"]
const MAPS := ["archipelago_river", "twin_castles"]
const SPEEDS := ["normal", "fast"]
const COLOR_NAMES := ["Crimson", "Azure", "Forest", "Amber"]

var session: Session
var _page := ""
var _base := ""
var _busy := false
var _refreshing := false
var _refresh_at := 0
var _directory_revision := 0
var _listed: Array = []
var _notice := ""
var _height := 56.0
var _shade: ColorRect
var _panel: PanelContainer
var _body: VBoxContainer
var _status: Label
var _back: Button
var _create_button: Button
var _nickname: LineEdit
var _server: LineEdit
var _code: LineEdit
var _room_list: VBoxContainer
var _roster: VBoxContainer
var _ready_options: HBoxContainer
var _actions: HBoxContainer
var _roster_signature: Array = []


func _ready() -> void:
	get_viewport().size_changed.connect(_layout)
	show_browser()


func _process(_delta: float) -> void:
	if _page == "browser" and not _busy and not _refreshing and not _base.is_empty() 			and Time.get_ticks_msec() >= _refresh_at:
		_refresh()


func show_browser() -> void:
	_page = "browser"
	_busy = false
	var prefs := Prefs.load_values()
	_open("Online Lobbies", "Offline Skirmish", _go_offline)
	var split := UI.row(_body, 20)
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var directory := UI.column(split)
	directory.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var identity := UI.row(directory)
	_nickname = _field(identity, "Nickname", prefs.nickname, 24)
	_server = _field(identity, "Lobby server URL", prefs.server)
	_nickname.focus_exited.connect(_save_identity)
	_server.focus_exited.connect(_connect_server)
	_server.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_URL
	_server.text_submitted.connect(func(_value): _connect_server())
	var list_header := UI.row(directory)
	var room_heading := UI.label(list_header, "Open Rooms", 24, Hud.INK, true)
	room_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.button(list_header, "Refresh", _connect_server, _height, 100.0)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	directory.add_child(scroll)
	_room_list = UI.column(scroll, 6)
	_room_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var card := UI.panel(split, 14, 14)
	card.custom_minimum_size.x = 278
	var shortcuts := UI.column(card, 12)
	UI.label(shortcuts, "Join by Code", 23, Hud.INK, true)
	var join := UI.row(shortcuts, 6)
	_code = _field(join, "Room code", "", 4)
	_code.placeholder_text = "ABCD"
	_code.text_submitted.connect(func(_value): _quick_join())
	var join_button := UI.button(join, "Join", _quick_join, _height, 75.0)
	join_button.size_flags_vertical = Control.SIZE_SHRINK_END
	UI.label(shortcuts, "Host a Room", 23, Hud.INK, true)
	UI.button(shortcuts, "Create Lobby", _show_create, _height, 0.0, true)
	_fill_rooms([])
	_connect_server()
	_layout()


func _show_create() -> void:
	if _busy:
		return
	_save_identity()
	if _nickname.text.strip_edges().is_empty():
		_show_notice(UI.error_caption("invalid_name"))
		return
	_connect_server()
	_page = "create"
	_open("Create Lobby", "Back to Lobbies", show_browser)
	var fields := UI.row(_body)
	var map := _field_options(fields, "Map", ["Archipelago River", "Twin Castles"])
	var speed := _field_options(fields, "Speed", ["Normal", "Fast"])
	var bots := _field_options(fields, "Bots", ["0", "1", "2", "3"])
	_create_button = UI.button(_body, "Create Open Room", func():
		_create_room(MAPS[map.selected], SPEEDS[speed.selected], bots.selected), _height, 0.0, true)
	_layout()


func _create_room(map_id: String, speed: String, bot_count: int) -> void:
	if _busy:
		return
	if _base.is_empty():
		_show_notice("Set the lobby server URL in the browser.")
		return
	_set_creation_busy(true)
	_show_notice("Creating room…")
	var response := await Directory.create_room(self, _base, {
		"hostName": Prefs.load_values().nickname, "mapId": map_id,
		"gameSpeed": speed, "botCount": bot_count,
	})
	if _page != "create":
		_busy = false
		return
	if response.has("error"):
		_set_creation_busy(false)
		_show_notice(UI.error_caption(response.error))
	else:
		_join(response.room.roomId, response.playerToken)


func _set_creation_busy(busy: bool) -> void:
	_busy = busy
	_back.disabled = busy
	_create_button.disabled = busy


func _connect_server() -> void:
	if _page != "browser" or _busy:
		return
	var base := Directory.server_url(_server.text)
	if base != _base:
		_directory_revision += 1
		_refreshing = false
		_base = base
		_fill_rooms([])
		_show_notice("")
	_save_identity()
	if _base.is_empty():
		_show_notice(UI.error_caption("invalid_url"))
	elif not _refreshing:
		_show_notice("Checking lobby server…")
		_refresh()


func _save_identity() -> void:
	var url := Directory.server_url(_server.text)
	var nickname := _nickname.text.strip_edges()
	if not url.is_empty() and not nickname.is_empty():
		Prefs.save_online(nickname, url)


func _refresh() -> void:
	_refreshing = true
	var revision := _directory_revision
	var base := _base
	var health := await Directory.health(self, base)
	var response := health if health.has("error") else await Directory.list_rooms(self, base)
	if revision != _directory_revision:
		return
	_refreshing = false
	_refresh_at = Time.get_ticks_msec() + 3000
	if _page != "browser" or _busy:
		return
	if response.has("error"):
		_fill_rooms([])
		_show_notice(UI.error_caption(response.error))
	else:
		_fill_rooms(response.get("rooms", []))
		if _notice in ["", "Checking lobby server…", UI.error_caption("server_unreachable")]:
			_show_notice("Connected to lobby server")


func _fill_rooms(rooms: Array) -> void:
	var open_rooms := rooms.filter(func(room: Dictionary) -> bool: return room.joinable)
	if _room_list.get_child_count() > 0 and open_rooms == _listed:
		return
	_listed = open_rooms
	_clear(_room_list)
	for room: Dictionary in open_rooms:
		var card := UI.panel(_room_list, 12, 4)
		var entry := UI.row(card)
		var details := UI.column(entry, 0)
		details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UI.label(details, "%s  ·  %s" % [room.code, room.hostName], 19)
		UI.label(details, "%s  ·  %s  ·  %d/%d seats" % [
			room.mapName, String(room.gameSpeed).capitalize(), room.playerCount, room.maxPlayers], 14, Hud.MUTED)
		UI.button(entry, "Join", _join.bind(room.roomId), _height, 86.0, true)
	if open_rooms.is_empty():
		UI.label(_room_list, "No open rooms", 17, Hud.MUTED)


func _quick_join() -> void:
	if _busy:
		return
	var code := _code.text.strip_edges().to_upper()
	var letters := code.to_utf8_buffer()
	if letters.size() != 4 or Array(letters).any(func(letter: int): return letter < 65 or letter > 90):
		_show_notice(UI.error_caption("invalid_code"))
		return
	_connect_server()
	if _base.is_empty():
		return
	var revision := _directory_revision
	_busy = true
	var response := await Directory.list_rooms(self, _base, code)
	_busy = false
	if _page != "browser" or revision != _directory_revision:
		return
	var rooms: Array = response.get("rooms", [])
	if response.has("error"):
		_show_notice(UI.error_caption(response.error))
	elif rooms.is_empty():
		_show_notice("No room found for " + code + ".")
	elif not rooms[0].joinable:
		_show_notice(UI.error_caption("room_full" if rooms[0].status == "waiting" else "match_in_progress"))
	else:
		_join(rooms[0].roomId)


func _join(room_id: String, token := "") -> void:
	if is_instance_valid(session):
		return
	if _page == "browser":
		if _busy:
			return
		_save_identity()
		if _nickname.text.strip_edges().is_empty():
			_show_notice(UI.error_caption("invalid_name"))
			return
	session = Session.new()
	add_child(session)
	session.connection_changed.connect(_update_connection)
	session.room_changed.connect(_room_changed)
	session.snapshot_received.connect(_snapshot)
	session.failed.connect(_session_failed)
	_busy = true
	session.join(_base, room_id, Prefs.load_values().nickname, token)


func _snapshot() -> void:
	if session.tick >= 0:
		var entering := session
		_disconnect_session_signals(entering)
		session = null
		_page = "match"
		_shade.hide()
		match_requested.emit(entering)
	elif _page != "ready":
		_show_ready()


func _room_changed() -> void:
	if _page == "ready":
		_fill_ready()


func _show_ready() -> void:
	_busy = false
	_page = "ready"
	_open("Room " + session.room.code, "Leave Room", _leave_room)
	var split := UI.row(_body, 20)
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var roster_card := UI.panel(split, 12, 8)
	roster_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var roster_column := UI.column(roster_card, 6)
	UI.label(roster_column, "Players", 23, Hud.INK, true)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	roster_column.add_child(scroll)
	_roster = UI.column(scroll, 6)
	_roster.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var settings := UI.panel(split, 14, 12)
	settings.custom_minimum_size.x = 390
	var own := UI.column(settings)
	UI.label(own, "Your Faction", 23, Hud.INK, true)
	_ready_options = UI.row(own, 7)
	_actions = UI.row(own, 7)
	UI.label(own, session.room.mapName + "  ·  " + String(session.room.gameSpeed).capitalize(), 16, Hud.MUTED)
	_roster_signature = []
	_fill_ready()
	_layout()


func _fill_ready() -> void:
	var players: Array = session.room.players
	var signature := [players, session.room.hostId, session.status]
	if signature == _roster_signature:
		return
	_roster_signature = signature
	_clear(_roster)
	_clear(_ready_options)
	_clear(_actions)
	var me := session.player()
	var host: bool = me.id == session.room.hostId
	var connected := session.status == "connected"
	var can_start := connected
	var taken := []
	for seat: Dictionary in players:
		can_start = can_start and (seat.bot or (seat.connection == "connected" and seat.ready))
		if seat.id != me.id:
			taken.append(seat.color)
		var line := UI.row(_roster, 8)
		line.custom_minimum_size.y = _height
		var swatch := ColorRect.new()
		swatch.color = Color(seat.color)
		swatch.custom_minimum_size.x = 5
		line.add_child(swatch)
		var name_block := UI.column(line, 0)
		name_block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var role := " · You" if seat.id == me.id else ""
		role += " · Host" if seat.id == session.room.hostId else (" · Bot" if seat.bot else "")
		UI.label(name_block, seat.name + role, 17)
		UI.label(name_block, "%s  ·  Team %d" % [CIV_LABELS[CIVS.find(seat.civ)], seat.team], 14, Hud.MUTED)
		var readiness := "Ready" if seat.ready else "Not ready"
		var connection := "AI" if seat.bot else String(seat.connection).capitalize()
		var state := UI.label(line, connection + " · " + readiness, 14, Hud.AMBER if seat.ready else Hud.MUTED)
		state.custom_minimum_size.x = 150
		state.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		if host and seat.bot:
			var remove := UI.button(line, "Remove", session.remove_bot.bind(seat.id), _height, 79.0)
			remove.disabled = not connected
	var civ := _field_options(_ready_options, "Civilization", CIV_LABELS)
	var team := _field_options(_ready_options, "Team", ["1", "2", "3", "4"])
	var color := _field_options(_ready_options, "Color", COLOR_NAMES)
	civ.select(CIVS.find(me.civ))
	team.select(int(me.team) - 1)
	color.select(Session.COLORS.find(me.color))
	for index in Session.COLORS.size():
		color.set_item_disabled(index, Session.COLORS[index] in taken)
	for picker: OptionButton in [civ, team, color]:
		picker.disabled = not connected
		picker.item_selected.connect(func(_index):
			session.change_player(CIVS[civ.selected], team.selected + 1, Session.COLORS[color.selected])
		)
	var ready := UI.button(_actions, "Unready" if me.ready else "Ready", session.set_player_ready.bind(not me.ready), _height)
	ready.disabled = not connected
	ready.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if host:
		var add := UI.button(_actions, "Add Bot", session.add_bot, _height)
		add.disabled = not connected or players.size() >= int(session.room.maxPlayers)
		var start := UI.button(_actions, "Start Match", session.start_match, _height, 0.0, true)
		start.disabled = not can_start
	if session.status == "failed":
		UI.button(_actions, "Reconnect", session.reconnect, _height)
	_update_connection()


func _update_connection() -> void:
	if session:
		_show_notice(UI.status_caption(session.status))
		if _page == "ready" and not session.room.is_empty():
			_fill_ready()


func _session_failed(code: String) -> void:
	if _page != "ready":
		_disconnect_session_signals(session)
		session.leave()
		session = null
		if _page == "create":
			_set_creation_busy(false)
		else:
			_busy = false
	_show_notice(UI.error_caption(code))


func _leave_room() -> void:
	_disconnect_session_signals(session)
	session.leave()
	session = null
	show_browser()


func _disconnect_session_signals(previous: Session) -> void:
	previous.connection_changed.disconnect(_update_connection)
	previous.room_changed.disconnect(_room_changed)
	previous.snapshot_received.disconnect(_snapshot)
	previous.failed.disconnect(_session_failed)


func _go_offline() -> void:
	if is_instance_valid(session):
		_disconnect_session_signals(session)
		session.leave()
		session = null
	offline_requested.emit()


func _open(title: String, back_caption: String, back: Callable) -> void:
	if _shade:
		remove_child(_shade)
		_shade.queue_free()
	_notice = ""
	_height = Hud.touch_height(get_viewport(), get_window())
	_shade = ColorRect.new()
	_shade.color = Color("#10151a8c")
	_shade.theme = UI.theme_for(_height)
	add_child(_shade)
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel = UI.panel(_shade, 22, 17)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_panel.add_child(scroll)
	_body = UI.column(scroll, 13)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var header := UI.row(_body)
	if _page == "browser":
		var crest := TextureRect.new()
		crest.texture = preload("res://assets/wargame-icon.png")
		crest.custom_minimum_size = Vector2(56, 56)
		crest.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		crest.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		crest.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		crest.mouse_filter = Control.MOUSE_FILTER_IGNORE
		header.add_child(crest)
	var identity := UI.column(header, 1)
	identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.label(identity, title, 42, Hud.INK, true)
	_status = UI.label(identity, "", 16, Hud.AMBER)
	_status.custom_minimum_size.y = 24
	Audio.toggle_button(UI.button(header, "Audio On", Callable(), _height, 104.0))
	_back = UI.button(header, back_caption, back, _height, 145.0)
	var rule := ColorRect.new()
	rule.color = Color("#d4af3770")
	rule.custom_minimum_size.y = 1
	_body.add_child(rule)


func _show_notice(caption: String) -> void:
	_notice = caption
	_status.text = caption


func _layout() -> void:
	if not _panel:
		return
	var safe := Hud.safe_area(get_viewport(), get_window()).grow(-16)
	var height := Hud.touch_height(get_viewport(), get_window())
	if height != _height:
		_height = height
		_shade.theme = UI.theme_for(height)
		UI.resize_targets(_shade, height)
	var size := safe.size.min(Vector2(1000, 570 if _page != "create" else 340))
	_panel.size = size
	_panel.position = (safe.get_center() - size / 2).round()


func _field(parent: Node, caption: String, value: String, limit := 0) -> LineEdit:
	var field := UI.column(parent, 4)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.label(field, caption, 15, Hud.MUTED)
	var input := LineEdit.new()
	input.max_length = limit
	input.text = value
	UI.target(input, _height)
	field.add_child(input)
	return input


func _field_options(parent: Node, caption: String, labels: Array) -> OptionButton:
	var field := UI.column(parent, 4)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.label(field, caption, 15, Hud.MUTED)
	var option := OptionButton.new()
	for label: String in labels:
		option.add_item(label)
	option.fit_to_longest_item = true
	option.item_selected.connect(func(_index): Audio.play("tap"))
	UI.target(option, _height)
	field.add_child(option)
	return option


func _clear(container: Container) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
