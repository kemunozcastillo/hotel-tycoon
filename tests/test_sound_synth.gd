extends TestCase
## Pruebas de SoundSynth: duración, pico, determinismo, silencio y conversión a PCM / AudioStreamWAV.


func _voice(wave: SoundSynth.Wave, start: float, attack: float, decay: float, gain: float = 1.0,
		freq: float = 440.0) -> SoundSynth.Voice:
	return SoundSynth.Voice.make(wave, freq, freq, start, attack, decay, gain)


func test_render_length_matches_longest_voice() -> void:
	var voices: Array[SoundSynth.Voice] = [
		_voice(SoundSynth.Wave.SINE, 0.0, 0.01, 0.09),
		_voice(SoundSynth.Wave.TRIANGLE, 0.05, 0.05, 0.15),
	]
	var samples: PackedFloat32Array = SoundSynth.render(voices)
	assert_eq(samples.size(), int(ceil(0.25 * SoundSynth.MIX_RATE)))


func test_render_never_exceeds_peak() -> void:
	var voices: Array[SoundSynth.Voice] = []
	for i in 5:
		voices.append(_voice(SoundSynth.Wave.SINE, 0.0, 0.001, 0.2, 1.0, 220.0))
	var samples: PackedFloat32Array = SoundSynth.render(voices)
	var peak: float = 0.0
	for sample: float in samples:
		peak = maxf(peak, absf(sample))
	assert_true(peak <= SoundSynth.PEAK + 0.000001, "pico %f" % peak)
	assert_true(peak > 0.5, "sigue sonando fuerte tras normalizar")


func test_render_is_deterministic() -> void:
	var voices: Array[SoundSynth.Voice] = [_voice(SoundSynth.Wave.NOISE, 0.0, 0.0, 0.05)]
	var first: PackedFloat32Array = SoundSynth.render(voices, 7)
	var again: PackedFloat32Array = SoundSynth.render(voices, 7)
	var other: PackedFloat32Array = SoundSynth.render(voices, 8)
	assert_eq(first, again, "misma semilla, mismas muestras")
	assert_true(first != other, "otra semilla, otro ruido")


func test_silent_before_start() -> void:
	var voices: Array[SoundSynth.Voice] = [_voice(SoundSynth.Wave.SQUARE, 0.1, 0.01, 0.1)]
	var samples: PackedFloat32Array = SoundSynth.render(voices)
	assert_eq(samples[0], 0.0)
	assert_eq(samples[int(0.05 * SoundSynth.MIX_RATE)], 0.0)


func test_empty_voices_gives_empty() -> void:
	var voices: Array[SoundSynth.Voice] = []
	assert_eq(SoundSynth.render(voices).size(), 0)


func test_pcm16_bytes() -> void:
	var bytes: PackedByteArray = SoundSynth.to_pcm16(PackedFloat32Array([0.0, 1.0, -1.0, 2.0]))
	assert_eq(bytes.size(), 8)
	assert_eq(bytes.decode_s16(0), 0)
	assert_eq(bytes.decode_s16(2), 32767)
	assert_eq(bytes.decode_s16(4), -32767)
	assert_eq(bytes.decode_s16(6), 32767, "se recorta a ±1")


func test_to_stream_format() -> void:
	var voices: Array[SoundSynth.Voice] = [_voice(SoundSynth.Wave.SINE, 0.0, 0.01, 0.1)]
	var samples: PackedFloat32Array = SoundSynth.render(voices)
	var stream: AudioStreamWAV = SoundSynth.to_stream(samples)
	assert_eq(stream.format, AudioStreamWAV.FORMAT_16_BITS)
	assert_eq(stream.mix_rate, SoundSynth.MIX_RATE)
	assert_false(stream.stereo)
	assert_eq(stream.data.size(), 2 * samples.size())
