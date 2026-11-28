extends SceneTree

const Sfx := preload("res://audio/sfx.gd")
const Prefs := preload("res://net/preferences.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var path := "user://audio_test_%d.cfg" % OS.get_process_id()
	var valid := Prefs.save_online("Harbor", "https://example.invalid", path) == OK
	valid = valid and not Prefs.load_values(path).muted
	valid = valid and Prefs.save_muted(true, path) == OK
	var muted := Prefs.load_values(path)
	valid = valid and muted.muted and muted.nickname == "Harbor" and muted.server == "https://example.invalid"
	valid = valid and Prefs.save_muted(false, path) == OK and not Prefs.load_values(path).muted
	DirAccess.remove_absolute(path)
	if not valid:
		push_error("Audio mute preference did not survive a config reload.")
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
	print("Audio checks passed (deterministic PCM streams, headless playback calls, mute persistence).")
	quit()
