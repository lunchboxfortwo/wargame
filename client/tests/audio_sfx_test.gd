extends SceneTree

const Sfx := preload("res://audio/sfx.gd")
const Prefs := preload("res://net/preferences.gd")
const Catalog := preload("res://data/roster.gd")
const Civs := preload("res://data/civilizations.gd")
const Map := preload("res://maps/archipelago_river.tscn")
const OnlineMatch := preload("res://game/online_match.gd")

class TestSession extends "res://net/online_session.gd":
	func _send(_message: Dictionary) -> bool:
		return true

var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var path := "user://audio_test_%d.cfg" % OS.get_process_id()
	var valid := Prefs.save_online("Harbor", "https://example.invalid", path) == OK
	valid = valid and not Prefs.load_values(path).muted and Prefs.load_values(path).music_enabled
	valid = valid and Prefs.save_muted(true, path) == OK
	valid = valid and Prefs.save_music_enabled(false, path) == OK
	var muted := Prefs.load_values(path)
	valid = valid and muted.muted and not muted.music_enabled and muted.nickname == "Harbor" and muted.server == "https://example.invalid"
	valid = valid and Prefs.save_muted(false, path) == OK and Prefs.save_music_enabled(true, path) == OK
	valid = valid and not Prefs.load_values(path).muted and Prefs.load_values(path).music_enabled
	DirAccess.remove_absolute(path)
	if not valid:
		push_error("Audio preferences did not survive a config reload.")
		quit(1)
		return

	var sounds := {}
	for effect: String in Sfx.EFFECTS:
		var stream := Sfx.synthesize(effect)
		var sample_data := stream.data
		var peak := 0
		for index in range(0, sample_data.size(), 2):
			peak = maxi(peak, absi(sample_data.decode_s16(index)))
		if stream.format != AudioStreamWAV.FORMAT_16_BITS or stream.mix_rate != Sfx.RATE or stream.stereo 				or stream.get_length() < 0.05 or peak < 1000 or peak >= 32000 				or sample_data != Sfx.synthesize(effect).data or sample_data in sounds.values():
			push_error("Invalid or duplicate procedural audio: " + effect)
			quit(1)
			return
		sounds[effect] = sample_data
		Sfx.play(effect)
	if not await _music():
		quit(1)
		return
	await create_timer(0.08).timeout
	Sfx.play_music("")
	_voice_assets()
	if _failures == 0:
		if not Sfx._service()._voice_player:
			Sfx._service()._open_voice_player()
		await _voice_playback()
		await _skirmish_voices()
		await _online_voices()
		Sfx._service()._voice_player.stream = null
	await create_timer(0.08).timeout
	if _failures == 0:
		print("Audio checks passed (effects, music, voice banks, mute and match input).")
	quit(1 if _failures else 0)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)


func _voice_assets() -> void:
	var kinds := Catalog.UNITS.keys()
	for civ: String in Civs.IDS:
		kinds.append_array(Civs.config(civ).unique_units.keys())
	var checked := {}
	for kind: String in kinds:
		var bank: String = Sfx.Voices.UNIT_BANKS.get(kind, "")
		_check(not bank.is_empty(), "Missing voice bank for " + kind)
		if bank.is_empty():
			continue
		for intent in ["select", "move", "attack", "attack_move", "gather", "build", "repair", "hold", "board", "deploy", "pack"]:
			var clips := Sfx.Voices.clips(bank, intent)
			_check(clips[0] != clips[1], "Missing voice variation for %s/%s" % [kind, intent])
			for clip in clips:
				if checked.has(clip):
					continue
				checked[clip] = true
				var stream := load(clip) as AudioStreamOggVorbis
				_check(stream != null and stream.get_length() > 0.12 and stream.get_length() < 1.3,
					"Missing or invalid voice clip " + clip)
	for kind in ["teutonic_knight", "huskarl", "viking_longboat", "great_turkish_bombard", "samurai"]:
		_check(Sfx.Voices.UNIT_BANKS.get(kind) == kind, "Missing signature voice for " + kind)


func _voice_playback() -> void:
	var audio := Sfx._service()
	var player: AudioStreamPlayer = audio._voice_player
	var had_preferences := FileAccess.file_exists(Prefs.PATH)
	var saved_muted: bool = Prefs.load_values().muted
	Sfx.play_voice("archer", "select")
	var first: AudioStream = player.stream
	_check(first != null and player.playing and player.max_polyphony == 1, "Voice did not start on the single voice player.")
	await create_timer(0.08).timeout
	player.stop()
	Sfx.play_voice("archer", "select")
	_check(player.stream == first and not player.playing and audio._voice_ready_at > Time.get_ticks_msec(),
		"Voice replayed during cooldown.")
	audio._voice_ready_at = 0
	Sfx.play_voice("archer", "select")
	var second: AudioStream = player.stream
	_check(second != first and player.playing, "Voice repeated the previous clip.")
	audio._voice_ready_at = 0
	Sfx.play_voice("peasant", "move")
	_check(player.stream == second and player.playing, "A new bark interrupted a line still playing.")
	await create_timer(0.08).timeout
	audio._toggle()
	Sfx.play_voice("peasant", "move")
	_check(audio.muted and player.stream == second and not player.playing, "Audio Off did not stop and suppress voice playback.")
	if had_preferences:
		Prefs.save_muted(saved_muted)
	else:
		DirAccess.remove_absolute(Prefs.PATH)
	audio.muted = false
	_clear_voice()


func _clear_voice() -> void:
	var audio := Sfx._service()
	audio._voice_player.stop()
	audio._voice_ready_at = 0
	audio._last_voice = ""
	audio._voice_history.clear()


func _expect_voice(kind: String, intent: String) -> void:
	var audio := Sfx._service()
	var clips := Sfx.Voices.clips(Sfx.Voices.UNIT_BANKS[kind], intent)
	_check(audio._voice_player.playing and audio._last_voice == clips[0], "Expected a voice bark for %s/%s." % [kind, intent])
	# Let the audio thread mix the stream before stopping it for the next check.
	await create_timer(0.08).timeout
	_clear_voice()


func _skirmish_voices() -> void:
	var map := Map.instantiate()
	root.add_child(map)
	var game = map.skirmish
	game.set_process(false)
	_check(Sfx._service()._last_voice.is_empty(), "Skirmish startup selected a speaker before player input.")
	game.select_idle()
	await _expect_voice("peasant", "select")
	game.select_army()
	var lead: String = game.primary_actor().kind
	await _expect_voice(lead, "select")
	game.squad_order("Hold")
	await _expect_voice(lead, "hold")
	game._select([])
	game.arm_placement("wooden_wall_segment")
	game._preview_start = Vector2i(-60, 1)
	game._preview_end = Vector2i(-58, 1)
	game._update_plan()
	_check(Sfx._service()._last_voice.is_empty(), "Previewing a building dispatched a voice bark.")
	game.confirm_placement()
	await _expect_voice("peasant", "build")
	map.free()


func _online_voices() -> void:
	var map := Map.instantiate()
	map.preview_only = true
	root.add_child(map)
	var session := TestSession.new()
	map.add_child(session)
	session.status = "connected"
	session.tick = 0
	session.bounds = Vector2(192, 140)
	session.player_id = "host"
	session.room = {"code": "VOICE", "gameSpeed": "normal", "players": [
		{"id": "host", "color": session.COLORS[0], "team": 0, "resolvedCiv": "teutons"},
		{"id": "guest", "color": session.COLORS[1], "team": 1, "resolvedCiv": "vikings"},
	]}
	for entry in [[1, "host", "keep", 38, 65], [2, "host", "villager", 46, 65],
			[3, "host", "scout", 48, 70], [4, "guest", "keep", 154, 75], [5, "guest", "scout", 57, 70]]:
		session.entities[str(entry[0])] = {"id": str(entry[0]), "ownerId": entry[1], "kind": entry[2],
			"x": entry[3], "z": entry[4], "hp": 100, "maxHp": 100, "nextAttackTick": 0, "order": null}
	var game := OnlineMatch.new()
	game.map = map
	game.camera = map._camera
	game.session = session
	map.add_child(game)
	game.set_process(false)
	session.set_process(false)
	game.camera.frame(game.world.actors[3].position, 32.0, true)
	_check(Sfx._service()._last_voice.is_empty(), "Online snapshot played a voice bark.")
	game._tap(game.screen_center(3))
	await _expect_voice("light_cavalry", "select")
	var open_ground: Vector2 = game.camera.unproject_position(map.ground_position(Vector2(-48, 8)))
	game._tap(open_ground)
	_check(not session._queue.is_empty() and session._queue.back().kind == "Move", "Online Move was not submitted.")
	await _expect_voice("light_cavalry", "move")
	game._tap(game.screen_center(5))
	_check(not session._queue.is_empty() and session._queue.back().kind == "Attack", "Online Attack was not submitted.")
	await _expect_voice("light_cavalry", "attack")
	game.placement_kind = "house"
	game._preview_end = Vector2i(-56, 4)
	_check(game._commit_placement() and session._queue.back().kind == "Build", "Online Build was not submitted.")
	await _expect_voice("peasant", "build")
	map.free()


func _music() -> bool:
	var menu := Sfx.Music.synthesize(false)
	var battle := Sfx.Music.synthesize(true)
	for stream in [menu, battle]:
		var pcm: PackedByteArray = stream.data
		var peak := 0
		for index in range(0, pcm.size(), 2):
			peak = maxi(peak, absi(pcm.decode_s16(index)))
		var seam := absi(pcm.decode_s16(0) - pcm.decode_s16(pcm.size() - 2))
		if stream.loop_mode != AudioStreamWAV.LOOP_FORWARD or stream.loop_begin != 0 \
				or stream.loop_end != pcm.size() / 2 or stream.mix_rate != Sfx.Music.RATE \
				or stream.get_length() < 16.0 or stream.get_length() > 24.0 \
				or peak < 3000 or peak >= 30000 or seam > 350:
			push_error("Music must have audible, unclipped PCM and a seamless full-length loop.")
			return false
	var service := Sfx._service()
	service._tracks = {"menu": menu, "battle": battle}
	service.muted = false
	service.music_enabled = true
	Sfx.play_music("menu")
	var player: AudioStreamPlayer = service._music_player
	var valid := menu.data != battle.data and player.stream == menu and player.playing
	await create_timer(0.08).timeout
	Sfx.play_music("battle")
	valid = valid and player.stream == battle and player.playing
	await create_timer(0.08).timeout
	service.muted = true
	service._sync_music()
	valid = valid and not player.playing
	Sfx.play_music("menu")
	service.muted = false
	service.music_enabled = false
	service._sync_music()
	valid = valid and not player.playing
	service.music_enabled = true
	service._sync_music()
	valid = valid and player.stream == menu and player.playing
	if not valid:
		push_error("Music did not switch or respect the audio preferences.")
	return valid
