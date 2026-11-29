extends RefCounted

const RATE := 22050
const VOLUME_DB := -13.0
const BEATS_PER_BAR := 4
const MENU_HARMONY := [
	[38, 45, 53], [36, 43, 52], [43, 50, 59], [38, 45, 53],
	[41, 48, 57], [40, 47, 55], [43, 50, 59], [38, 45, 53],
]
const MENU_LUTE := [
	[62, 65, 69, 72, 69, 65, 64, 62], [60, 64, 67, 71, 67, 64, 62, 60],
	[59, 62, 67, 71, 74, 71, 69, 67], [62, 65, 69, 74, 72, 69, 65, 64],
	[65, 69, 72, 77, 76, 72, 69, 65], [64, 67, 71, 76, 74, 71, 67, 64],
	[67, 71, 74, 79, 74, 71, 69, 67], [65, 69, 74, 72, 69, 65, 64, 60],
]
const BATTLE_HARMONY := [
	[45, 52, 60], [45, 52, 60], [41, 48, 57], [43, 50, 59],
	[45, 52, 60], [48, 55, 64], [38, 45, 53], [43, 50, 59],
]
const BATTLE_LUTE := [
	[57, 57, 60, 64, 62, 60], [57, 57, 60, 67, 64, 60],
	[53, 53, 57, 60, 65, 60], [55, 55, 59, 62, 67, 62],
	[57, 57, 60, 64, 69, 67], [60, 60, 64, 67, 72, 67],
	[62, 62, 65, 69, 65, 64], [59, 59, 62, 67, 65, 62],
]

enum Voice { LUTE, BOW, HORN, DRUM }


static func synthesize(battle: bool) -> AudioStreamWAV:
	var beat := 0.57 if battle else 0.70
	var harmony := BATTLE_HARMONY if battle else MENU_HARMONY
	var melody := BATTLE_LUTE if battle else MENU_LUTE
	var mix := PackedFloat32Array()
	mix.resize(roundi(harmony.size() * BEATS_PER_BAR * beat * RATE))
	for measure in harmony.size():
		var start := measure * BEATS_PER_BAR * beat
		var chord: Array = harmony[measure]
		_note(mix, start, beat * 4.4, chord[0], 0.18, Voice.BOW)
		_note(mix, start + beat * 0.15, beat * 4.05, chord[1], 0.08, Voice.BOW)
		if battle:
			_note(mix, start + beat * 0.12, beat * 1.78, chord[1] + 12, 0.12, Voice.HORN)
			_note(mix, start + beat * 2.0, beat * 1.65, chord[2], 0.12, Voice.HORN)
			for hit in [0.0, 1.5, 2.0, 3.5]:
				var downbeat: bool = hit == 0.0 or hit == 2.0
				_note(mix, start + hit * beat, 0.24, 31 if downbeat else 41, 0.31 if downbeat else 0.14, Voice.DRUM)
			var rhythm := [0.0, 0.5, 1.0, 2.0, 2.75, 3.5]
			for index in rhythm.size():
				_note(mix, start + rhythm[index] * beat, 0.47, melody[measure][index], 0.31, Voice.LUTE)
		else:
			for index in melody[measure].size():
				var level := 0.24 if index % 2 == 0 else 0.16
				_note(mix, start + index * beat * 0.5, 0.86, melody[measure][index], level, Voice.LUTE)
			_note(mix, start + beat * 2.0, 1.12, chord[2] - 12, 0.15, Voice.LUTE)

	var pcm := PackedByteArray()
	pcm.resize(mix.size() * 2)
	for index in mix.size():
		pcm.encode_s16(index * 2, roundi(clampf(mix[index], -1.0, 1.0) * 30000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = mix.size()
	stream.data = pcm
	return stream


static func _note(mix: PackedFloat32Array, start: float, duration: float, pitch: int, level: float, voice: Voice) -> void:
	var offset := roundi(start * RATE)
	var length := roundi(duration * RATE)
	var phase_step := TAU * 440.0 * pow(2.0, (pitch - 69) / 12.0) / RATE
	var attack := 0.12 if voice in [Voice.BOW, Voice.HORN] else 0.007
	var release := 0.32 if voice in [Voice.BOW, Voice.HORN] else 0.08
	for index in length:
		var time := float(index) / RATE
		var phase := index * phase_step
		var envelope := smoothstep(0.0, attack, time) * smoothstep(0.0, release, duration - time)
		var tone: float
		match voice:
			Voice.LUTE:
				tone = sin(phase) + exp(-12.0 * time) * (0.34 * sin(phase * 2.0) + 0.20 * sin(phase * 3.0))
				envelope *= exp(-4.6 * time)
			Voice.BOW:
				var bow := phase + 0.10 * sin(TAU * 4.4 * time)
				tone = 0.76 * sin(bow) + 0.24 * sin(bow * 2.0) + 0.10 * sin(bow * 3.0)
			Voice.HORN:
				tone = 0.72 * sin(phase) + 0.28 * sin(phase * 2.0) + 0.12 * sin(phase * 3.0)
			Voice.DRUM:
				var strike := phase + 2.4 * (1.0 - exp(-38.0 * time))
				tone = sin(strike) + 0.30 * sin(strike * 2.73) * exp(-29.0 * time)
				envelope *= exp(-19.0 * time)
		# Let notes that cross the end of the score decay into the first bar.
		var frame := (offset + index) % mix.size()
		mix[frame] += tone * envelope * level
