class_name SoundSynth
extends RefCounted
## Síntesis de efectos por código (funciones puras): una receta es una lista de voces y cada voz es
## una onda con un barrido de frecuencia y una envolvente (ataque lineal, caída exponencial). El
## resultado son muestras mono en -1..1 que se convierten a PCM de 16 bits y a un AudioStreamWAV.

## Muestras por segundo: de sobra para efectos cortos y la mitad de memoria que 44 100.
const MIX_RATE: int = 22050
## Pico máximo tras mezclar las voces (deja margen para no saturar).
const PEAK: float = 0.9
## Lo rápido que cae la envolvente: a los `decay` segundos queda en exp(-5) ≈ 0,7 %.
const DECAY_RATE: float = 5.0

enum Wave { SINE, TRIANGLE, SQUARE, NOISE }


## Una voz de la receta. Los tiempos van en segundos.
class Voice extends RefCounted:
	var wave: SoundSynth.Wave = SoundSynth.Wave.SINE
	var freq_start: float = 440.0
	## Frecuencia al final de la voz (barrido lineal desde `freq_start`).
	var freq_end: float = 440.0
	var start: float = 0.0
	var attack: float = 0.0
	var decay: float = 0.1
	var gain: float = 1.0

	static func make(a_wave: SoundSynth.Wave, a_freq_start: float, a_freq_end: float, a_start: float,
			an_attack: float, a_decay: float, a_gain: float) -> SoundSynth.Voice:
		var voice := SoundSynth.Voice.new()
		voice.wave = a_wave
		voice.freq_start = a_freq_start
		voice.freq_end = a_freq_end
		voice.start = a_start
		voice.attack = an_attack
		voice.decay = a_decay
		voice.gain = a_gain
		return voice

	func end_time() -> float:
		return start + attack + decay


## Mezcla las voces. La duración es la de la voz que acaba más tarde; si el pico pasa de PEAK se
## escala todo. El ruido sale de un generador sembrado, así que la misma receta suena igual.
static func render(voices: Array[SoundSynth.Voice], seed: int = 1) -> PackedFloat32Array:
	var samples := PackedFloat32Array()
	var length: float = 0.0
	for voice in voices:
		length = maxf(length, voice.end_time())
	if voices.is_empty() or length <= 0.0:
		return samples
	samples.resize(int(ceil(length * MIX_RATE)))
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	for voice in voices:
		_add_voice(samples, voice, rng)
	var peak: float = 0.0
	for sample: float in samples:
		peak = maxf(peak, absf(sample))
	if peak > PEAK:
		var scale: float = PEAK / peak
		for i in samples.size():
			samples[i] *= scale
	return samples


## Muestras a PCM de 16 bits con signo, little endian (lo que espera AudioStreamWAV).
static func to_pcm16(samples: PackedFloat32Array) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(round(clampf(samples[i], -1.0, 1.0) * 32767.0)))
	return bytes


static func to_stream(samples: PackedFloat32Array) -> AudioStreamWAV:
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = MIX_RATE
	stream.stereo = false
	stream.data = to_pcm16(samples)
	return stream


static func _add_voice(samples: PackedFloat32Array, voice: SoundSynth.Voice, rng: RandomNumberGenerator) -> void:
	var first: int = int(voice.start * MIX_RATE)
	var duration: float = voice.attack + voice.decay
	var count: int = int(ceil(duration * MIX_RATE))
	var phase: float = 0.0
	for n in count:
		var index: int = first + n
		if index >= samples.size():
			break
		var t: float = float(n) / MIX_RATE
		var envelope: float
		if t < voice.attack:
			envelope = t / voice.attack
		else:
			envelope = exp(-DECAY_RATE * (t - voice.attack) / maxf(voice.decay, 0.0001))
		var progress: float = t / maxf(duration, 0.0001)
		var freq: float = lerpf(voice.freq_start, voice.freq_end, progress)
		phase = fmod(phase + freq / MIX_RATE, 1.0)
		samples[index] += _wave_value(voice.wave, phase, rng) * envelope * voice.gain


static func _wave_value(wave: SoundSynth.Wave, phase: float, rng: RandomNumberGenerator) -> float:
	match wave:
		SoundSynth.Wave.TRIANGLE:
			return 1.0 - 4.0 * absf(phase - 0.5)
		SoundSynth.Wave.SQUARE:
			# Cuadrada suavizada (menos áspera): la tangente hiperbólica de un seno amplificado.
			return tanh(4.0 * sin(TAU * phase))
		SoundSynth.Wave.NOISE:
			return rng.randf_range(-1.0, 1.0)
		_:
			return sin(TAU * phase)
