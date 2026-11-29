extends SceneTree

const Sfx := preload("res://audio/sfx.gd")
const Prefs := preload("res://net/preferences.gd")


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
	Sfx.play_music("")
	await create_timer(0.08).timeout
	print("Audio checks passed (deterministic effects, looping menu and battle music, switching and persisted controls).")
	quit()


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
