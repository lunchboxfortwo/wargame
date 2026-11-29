extends Node

signal mute_changed(caption: String)
signal music_changed(caption: String)

const Prefs := preload("res://net/preferences.gd")
const Music := preload("music.gd")
const Voices := preload("voices.gd")
const VOICE_COOLDOWN_MS := 850
const VOICE_VOLUME_DB := -4.0
const RATE := 22050
const EFFECTS := {
	"tap": [0.07, 780.0, 420.0, 0.16],
	"order": [0.16, 480.0, 780.0, 0.07],
	"build": [0.23, 270.0, 140.0, 0.53],
	"melee": [0.18, 910.0, 250.0, 0.68],
	"bow": [0.25, 470.0, 170.0, 0.60],
	"bombard": [0.69, 105.0, 39.0, 0.63],
	"longboat": [0.55, 164.0, 146.0, 0.06],
	"tier": [0.70, 392.0, 392.0, 0.02],
	"victory": [0.96, 523.25, 523.25, 0.02],
	"defeat": [0.88, 329.63, 329.63, 0.03],
}
const MELODIES := {
	"tier": [1.0, 1.25, 1.5, 2.0],
	"victory": [1.0, 1.25, 1.5, 1.25, 2.0],
	"defeat": [1.0, 0.89, 0.75, 0.67],
}

var muted := false
var music_enabled := true
var _players := {}
var _last_played := {}
var _voice_player: AudioStreamPlayer
var _voice_ready_at := 0
var _last_voice := ""
var _voice_history := {}
var _music_player: AudioStreamPlayer
var _music_job: Thread
var _tracks := {}
var _track := ""


func _ready() -> void:
	var prefs := Prefs.load_values()
	muted = prefs.muted
	music_enabled = prefs.music_enabled
	if DisplayServer.get_name() != "headless":
		_open_voice_player()
	_music_player = AudioStreamPlayer.new()
	_music_player.volume_db = Music.VOLUME_DB
	add_child(_music_player)
	set_process(false)


func _open_voice_player() -> void:
	_voice_player = AudioStreamPlayer.new()
	_voice_player.volume_db = VOICE_VOLUME_DB
	add_child(_voice_player)


func _process(_delta: float) -> void:
	if not _music_job.is_alive():
		_tracks = _music_job.wait_to_finish()
		_music_job = null
		set_process(false)
		_sync_music()


func _exit_tree() -> void:
	if _music_job:
		_music_job.wait_to_finish()


static func _service() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("WargameAudio") if tree else null


static func play(effect: String) -> void:
	var service := _service()
	if service:
		service._play(effect)


static func play_voice(kind: String, intent: String) -> void:
	var service := _service()
	if service and service.is_node_ready():
		service._play_voice(kind, intent)


func _play_voice(kind: String, intent: String) -> void:
	var now := Time.get_ticks_msec()
	if not _voice_player or muted or now < _voice_ready_at or _voice_player.playing:
		return
	var bank: String = Voices.UNIT_BANKS.get(kind, "")
	if bank.is_empty():
		return
	var clips := Voices.clips(bank, intent)
	var clip := clips[0]
	if clip == _last_voice or (clips[1] != _last_voice and clip == _voice_history.get(clips[0])):
		clip = clips[1]
	var stream := ResourceLoader.load(clip, "AudioStream") as AudioStream
	if not stream:
		return
	_voice_ready_at = now + VOICE_COOLDOWN_MS
	_last_voice = clip
	_voice_history[clips[0]] = clip
	_voice_player.stream = stream
	_voice_player.play()


static func toggle_button(button: Button) -> void:
	var service := _service()
	if not service:
		return
	button.text = "Audio Off" if service.muted else "Audio On"
	service.mute_changed.connect(button.set_text)
	button.pressed.connect(service._toggle)


static func music_button(button: Button) -> void:
	var service := _service()
	if not service:
		return
	button.text = "Music On" if service.music_enabled else "Music Off"
	service.music_changed.connect(button.set_text)
	button.pressed.connect(service._toggle_music)


static func play_music(track: String) -> void:
	var service := _service()
	if service and service.is_inside_tree():
		service._set_music(track)


func _set_music(track: String) -> void:
	_track = track
	_sync_music()


func _sync_music() -> void:
	if muted or not music_enabled or _track.is_empty():
		_music_player.stop()
		return
	var stream: AudioStreamWAV = _tracks.get(_track)
	if stream:
		if _music_player.stream != stream:
			_music_player.stream = stream
		if not _music_player.playing:
			_music_player.play()
	elif not _music_job and DisplayServer.get_name() != "headless":
		var job := Thread.new()
		if job.start(func(): return {"menu": Music.synthesize(false), "battle": Music.synthesize(true)}) == OK:
			_music_job = job
			set_process(true)


func _toggle_music() -> void:
	music_enabled = not music_enabled
	Prefs.save_music_enabled(music_enabled)
	_sync_music()
	music_changed.emit("Music On" if music_enabled else "Music Off")


func _toggle() -> void:
	muted = not muted
	Prefs.save_muted(muted)
	if muted:
		if _voice_player:
			_voice_player.stop()
		for player in _players.values():
			player.stop()
	else:
		_play("tap")
	_sync_music()
	mute_changed.emit("Audio Off" if muted else "Audio On")


func _play(effect: String) -> void:
	if muted or DisplayServer.get_name() == "headless" or not EFFECTS.has(effect):
		return
	var now := Time.get_ticks_msec()
	if now - int(_last_played.get(effect, -1000)) < 75:
		return
	_last_played[effect] = now
	var player: AudioStreamPlayer = _players.get(effect)
	if not player:
		player = AudioStreamPlayer.new()
		player.stream = synthesize(effect)
		player.max_polyphony = 2
		_players[effect] = player
		add_child(player)
	player.play()


static func synthesize(effect: String) -> AudioStreamWAV:
	var spec: Array = EFFECTS[effect]
	var notes: Array = MELODIES.get(effect, [1.0])
	var length := roundi(float(spec[0]) * RATE)
	var samples := PackedByteArray()
	samples.resize(length * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5179
	var phase := 0.0
	var filtered_noise := 0.0
	for i in length:
		var progress := float(i) / length
		var note_position := progress * notes.size()
		var frequency := lerpf(spec[1], spec[2], progress) * float(notes[int(note_position)])
		phase += TAU * frequency / RATE
		filtered_noise = lerpf(filtered_noise, rng.randf_range(-1.0, 1.0), 0.18 if effect == "bombard" else 0.56)
		var tone := sin(phase) + 0.26 * sin(phase * 2.0) + 0.11 * sin(phase * 3.01)
		var envelope := smoothstep(0.0, 0.027, progress) * pow(1.0 - progress, 1.3)
		if notes.size() > 1:
			var beat := fposmod(note_position, 1.0)
			envelope = smoothstep(0.0, 0.05, beat) * (1.0 - smoothstep(0.58, 1.0, beat))
		elif effect == "build":
			envelope *= 0.24 + 0.76 * exp(-6.0 * fposmod(progress * 2.0, 1.0))
		var sample := lerpf(tone, filtered_noise * 1.5, spec[3]) * envelope
		samples.encode_s16(i * 2, roundi(sample * 14000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = samples
	return stream
