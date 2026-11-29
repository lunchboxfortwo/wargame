extends CanvasLayer

signal offline_requested
signal match_requested(session)

const UI := preload("online_controls.gd")
const Hud := preload("map_hud.gd")
const Audio := preload("res://audio/sfx.gd")
const Prefs := preload("res://net/preferences.gd")
const Directory := preload("res://net/lobby_directory.gd")
const Session := preload("res://net/online_session.gd")
const Maps := preload("res://maps/map_catalog.gd")

const Stage := preload("lobby_stage.gd")
const CivSkin := preload("civ_hud_theme.gd")
const Civs := preload("res://data/civilizations.gd")

const CIVS := ["teutons", "vikings", "ottomans", "japanese", "random"]
const CIV_LABELS := ["Teutons", "Vikings", "Turks/Ottomans", "Japanese", "Random"]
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
var _shade: Stage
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
var _ready_options: VBoxContainer
var _actions: HFlowContainer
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
	_open("WARGAME", "Skirmish", _go_offline)
	_nickname = _shade.nickname
	_server = _shade.server
	_shade.on_save = _connect_server
	var shortcuts := Stage.section(_body, "Join by room code", "4 letters")
	var join := UI.row(shortcuts)
	_code = LineEdit.new()
	_code.max_length = 4
	_code.placeholder_text = "Room code"
	_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.target(_code, _height)
	join.add_child(_code)
	_code.text_submitted.connect(func(_value): _quick_join())
	UI.button(join, "Join", _quick_join, _height, 100, true)
	var directory := Stage.section(_body, "Open rooms")
	var refresh := UI.button(directory.get_child(0), "Refresh", _connect_server, _height)
	refresh.tooltip_text = "Refresh open rooms"
	_room_list = UI.column(directory, 6)
	var host := UI.button(_shade.footer, "Create Lobby", _show_create, _height, 0, true)
	UI.face(host, "HOST OPEN ROOM").add_theme_color_override("font_color", Color("#251d11"))
	_fill_rooms([])
	_connect_server()
	_layout()


func _show_create() -> void:
	if _busy:
		return
	_save_identity()
	if not _shade.valid_identity():
		return
	_connect_server()
	_page = "create"
	_open("Create Lobby", "Back to Lobbies", show_browser)
	var fields := Stage.section(_body, "Room configuration")
	var map := _field_options(fields, "Map", Maps.NAMES.values())
	var hero := Stage.picture(fields, _map_texture(Maps.NAMES.keys()[map.selected]), Vector2(0, 138))
	hero.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	map.item_selected.connect(func(index):
		var id: String = Maps.NAMES.keys()[index]
		hero.texture = _map_texture(id)
		get_parent().settings.map = id
		get_parent().preview_map())
	map.select(Maps.NAMES.keys().find(get_parent().settings.map))
	hero.texture = _map_texture(get_parent().settings.map)
	var speed := _field_options(fields, "Game speed", ["Normal", "Fast"])
	var bots := _field_options(fields, "Bots", ["0", "1", "2", "3"])
	_create_button = UI.button(_shade.footer, "Create Open Room", func():
		_create_room(Maps.NAMES.keys()[map.selected], SPEEDS[speed.selected], bots.selected), _height, 0.0, true)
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
		var preview := Stage.picture(entry, _map_texture(room.mapId), Vector2(104, 68))
		preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		var details := UI.column(entry, 0)
		details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UI.label(details, "%s  ·  %s" % [room.code, room.hostName], 19)
		UI.label(details, "%s  ·  %d/%d seats" % [room.mapName, room.playerCount, room.maxPlayers], 16, Hud.MUTED)
		var badge := UI.panel(entry, 6, 3)
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		UI.label(badge, String(room.gameSpeed).capitalize(), 14, Hud.AMBER).text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		UI.button(entry, "Join", _join.bind(room.roomId), _height, 86.0, true)
	if open_rooms.is_empty():
		UI.label(_room_list, "No open rooms", 17, Hud.MUTED)


func _quick_join() -> void:
	if _busy:
		return
	if not _shade.valid_identity():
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
		if not _shade.valid_identity():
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
	var split := UI.column(_body, 14)
	var roster_card := UI.panel(split, 12, 8)
	roster_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var roster_column := UI.column(roster_card, 6)
	UI.label(roster_column, "Team roster", 23, Hud.INK, true)
	_roster = UI.column(roster_column, 6)
	_roster.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var settings := UI.panel(split, 14, 12)
	var own := UI.column(settings)
	UI.label(own, "Your loadout", 23, Hud.INK, true)
	_ready_options = UI.column(own, 7)
	_actions = HFlowContainer.new()
	_actions.add_theme_constant_override("h_separation", 7)
	_shade.footer.add_child(_actions)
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
		var skin := CivSkin.new(seat.civ)
		var portrait := skin.model(Civs.config(seat.civ).keep) if seat.civ in Civs.IDS else preload("res://assets/wargame-icon.png")
		Stage.picture(line, portrait, Vector2(62, 60))
		var name_block := UI.column(line, 0)
		name_block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var role := " · You" if seat.id == me.id else ""
		role += " · Host" if seat.id == session.room.hostId else (" · Bot" if seat.bot else "")
		UI.label(name_block, seat.name + role, 17)
		UI.label(name_block, "%s  ·  Team %d" % [CIV_LABELS[CIVS.find(seat.civ)], seat.team], 14, Hud.MUTED)
		var readiness := "Bot" if seat.bot else ("Ready" if seat.ready else "Picking")
		if not seat.bot and seat.connection != "connected":
			readiness = String(seat.connection).capitalize()
		var pill := UI.panel(line, 9, 2)
		pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		UI.label(pill, readiness, 15, Hud.AMBER).text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		if host and seat.bot:
			var remove := UI.button(line, "Remove", session.remove_bot.bind(seat.id), _height, 79.0)
			remove.disabled = not connected
	for unused in range(players.size(), int(session.room.maxPlayers)):
		UI.label(_roster, "Open seat", 16, Hud.MUTED)
	var crests := UI.row(_ready_options, 5)
	for id: String in CIVS:
		var chip := UI.button(crests, "?" if id == "random" else "", session.change_player.bind(id, me.team, me.color), _height)
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chip.disabled = not connected
		chip.tooltip_text = id.capitalize()
		if id != "random":
			chip.icon = CivSkin.new(id).texture("crest")
			chip.expand_icon = true
			chip.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_mark_selected(chip, id == me.civ)
	var teams := UI.row(_ready_options, 5)
	UI.label(teams, "Team", 16).custom_minimum_size.x = 58
	for team in range(1, 5):
		var chip := UI.button(teams, str(team), session.change_player.bind(me.civ, team, me.color), _height)
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chip.disabled = not connected
		_mark_selected(chip, team == me.team)
	var colors := UI.row(_ready_options, 5)
	UI.label(colors, "Color", 16).custom_minimum_size.x = 58
	for i in Session.COLORS.size():
		var color: String = Session.COLORS[i]
		var chip := UI.button(colors, COLOR_NAMES[i], session.change_player.bind(me.civ, me.team, color), _height)
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chip.disabled = not connected or color in taken
		_mark_selected(chip, color == me.color)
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
	_shade = Stage.new()
	add_child(_shade)
	_height = _shade.height
	_panel = _shade.frame
	_body = _shade.body
	_shade.heading(title, "Online lobbies", _page == "browser")
	_status = _shade.subtitle
	if _page == "browser":
		_shade.navigation(true, back, _quick_play)
	else:
		_back = UI.button(_shade.header, back_caption, back, _height)


func _quick_play() -> void:
	if _busy:
		return
	var launcher = get_parent()
	_go_offline()
	launcher.menu.quick_play()


func _map_texture(id: String) -> Texture2D:
	return load("res://assets/ui/maps/%s.png" % id) if id in Maps.NAMES else null


func _mark_selected(chip: Button, active: bool) -> void:
	if active:
		chip.add_theme_stylebox_override("normal", UI.style(Color("#51412d"), Hud.AMBER, 8, 4))


func _show_notice(caption: String) -> void:
	_notice = caption
	_status.text = caption
	if caption == "Connected to lobby server":
		_status.text = "●  Server live  ·  " + _nickname.text.strip_edges()
		_status.add_theme_color_override("font_color", Color("#b8e5af"))
	else:
		_status.add_theme_color_override("font_color", Hud.AMBER)


func _layout() -> void:
	if _shade:
		_shade.layout()
		_height = _shade.height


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
