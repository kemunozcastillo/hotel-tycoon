class_name SoundStyle
extends RefCounted
## El estilo sonoro: qué receta, volumen, pausa mínima y prioridad tiene cada efecto (como ArtStyle
## con el arte). Los AudioStreamWAV se generan la primera vez que se piden y se guardan.
## Para añadir un efecto: una constante con su id y una entrada en `classic()`.

const PLACE_FLOOR: StringName = &"place_floor"
const PLACE_WALL: StringName = &"place_wall"
const PLACE_DOOR: StringName = &"place_door"
const PLACE_FURNITURE: StringName = &"place_furniture"
const REMOVE: StringName = &"remove"
const REMOVE_BIG: StringName = &"remove_big"
const ERROR: StringName = &"error"
const CASH: StringName = &"cash"
const COINS: StringName = &"coins"
const GUEST_ARRIVED: StringName = &"guest_arrived"
const DESK_BELL: StringName = &"desk_bell"
const GUEST_LEFT: StringName = &"guest_left"
const GOOD_REVIEW: StringName = &"good_review"
const BAD_REVIEW: StringName = &"bad_review"
const HIRED: StringName = &"hired"
const SPEED: StringName = &"speed"
const PAUSE: StringName = &"pause"
const CLICK: StringName = &"click"
## Para la sesión de objetivos: se piden con `GameAudio.play_event`.
const STAR_EARNED: StringName = &"star_earned"
const GOAL_COMPLETED: StringName = &"goal_completed"

## Pausa mínima por defecto entre dos veces el mismo efecto (segundos).
const DEFAULT_COOLDOWN: float = 0.06
## Pausa mínima de lo que se repite al arrastrar (construir, quitar, vender): como mucho 10 por
## segundo, para que pintar o derribar arrastrando no suene a ametralladora.
const BRUSH_COOLDOWN: float = 0.1
const BRUSH_IDS: Array[StringName] = [PLACE_FLOOR, PLACE_WALL, PLACE_DOOR, PLACE_FURNITURE, REMOVE, COINS]
## Lo que puede durar un efecto corriente (los largos son `remove_big` y `goal_completed`).
const MAX_SHORT_SECONDS: float = 0.6
## Cuántas peticiones de `remove` en un fotograma lo convierten en `remove_big`.
const BIG_DEMOLISH_COUNT: int = 12

const SINE := SoundSynth.Wave.SINE
const TRIANGLE := SoundSynth.Wave.TRIANGLE
const SQUARE := SoundSynth.Wave.SQUARE
const NOISE := SoundSynth.Wave.NOISE


## Un efecto: su receta y cómo se reproduce.
class Effect extends RefCounted:
	var id: StringName
	var voices: Array[SoundSynth.Voice] = []
	var volume_db: float = 0.0
	var cooldown: float = SoundStyle.DEFAULT_COOLDOWN
	## 0..10: con todas las voces ocupadas, un efecto solo entra si tiene más prioridad.
	var priority: int = 5
	## Si llega `upgrade_count` veces o más en un fotograma, suena este otro (vacío = ninguno).
	var upgrade_id: StringName = &""
	var upgrade_count: int = 0


static var _current: SoundStyle = null

var _effects: Dictionary = {} # id -> Effect (en orden de alta)
var _streams: Dictionary = {} # id -> AudioStreamWAV


static func current() -> SoundStyle:
	if _current == null:
		_current = classic()
	return _current


## El estilo de siempre: golpes de madera al construir, campanitas de hotel y clics suaves.
static func classic() -> SoundStyle:
	var style := SoundStyle.new()
	# Construir y quitar.
	style._add(PLACE_FLOOR, -8.0, 3, [
		_v(SINE, 220, 150, 0.0, 0.002, 0.09, 1.0), _v(NOISE, 0, 0, 0.0, 0.001, 0.02, 0.25)])
	style._add(PLACE_WALL, -6.0, 3, [
		_v(SINE, 160, 100, 0.0, 0.002, 0.14, 1.0), _v(TRIANGLE, 320, 200, 0.0, 0.002, 0.06, 0.4),
		_v(NOISE, 0, 0, 0.0, 0.001, 0.03, 0.35)])
	style._add(PLACE_DOOR, -8.0, 3, [
		_v(TRIANGLE, 900, 700, 0.0, 0.001, 0.03, 0.6), _v(TRIANGLE, 1400, 1200, 0.045, 0.001, 0.04, 0.5),
		_v(SINE, 200, 160, 0.0, 0.002, 0.06, 0.5)])
	style._add(PLACE_FURNITURE, -6.0, 3, [
		_v(SINE, 140, 90, 0.0, 0.003, 0.18, 1.0), _v(NOISE, 0, 0, 0.0, 0.002, 0.05, 0.3),
		_v(TRIANGLE, 280, 180, 0.0, 0.002, 0.08, 0.3)])
	var remove: Effect = style._add(REMOVE, -7.0, 3, [
		_v(NOISE, 0, 0, 0.0, 0.001, 0.12, 0.6), _v(SINE, 260, 110, 0.0, 0.002, 0.16, 0.8)])
	remove.upgrade_id = REMOVE_BIG
	remove.upgrade_count = BIG_DEMOLISH_COUNT
	style._add(REMOVE_BIG, -4.0, 4, [
		_v(NOISE, 0, 0, 0.0, 0.005, 0.5, 0.7), _v(SINE, 120, 50, 0.0, 0.005, 0.6, 1.0),
		_v(NOISE, 0, 0, 0.08, 0.005, 0.35, 0.4)])
	var error: Effect = style._add(ERROR, -10.0, 8, [
		_v(SQUARE, 150, 140, 0.0, 0.005, 0.12, 0.7), _v(SQUARE, 140, 130, 0.16, 0.005, 0.14, 0.7)])
	error.cooldown = 0.4
	# Dinero.
	style._add(CASH, -9.0, 5, [
		_v(SINE, 1568, 1568, 0.0, 0.002, 0.25, 0.6), _v(SINE, 2093, 2093, 0.07, 0.002, 0.35, 0.6),
		_v(SINE, 3136, 3136, 0.07, 0.002, 0.2, 0.2), _v(NOISE, 0, 0, 0.0, 0.001, 0.04, 0.2)])
	style._add(COINS, -12.0, 5, [
		_v(SINE, 2637, 2637, 0.0, 0.001, 0.12, 0.5), _v(SINE, 3520, 3520, 0.05, 0.001, 0.12, 0.45),
		_v(SINE, 2960, 2960, 0.1, 0.001, 0.15, 0.4)])
	# Huéspedes y notas.
	style._add(GUEST_ARRIVED, -12.0, 5, [
		_v(SINE, 659, 659, 0.0, 0.01, 0.3, 0.6), _v(SINE, 880, 880, 0.12, 0.01, 0.4, 0.6)])
	style._add(DESK_BELL, -8.0, 5, [
		_v(SINE, 1320, 1320, 0.0, 0.001, 0.5, 0.8), _v(SINE, 2640, 2640, 0.0, 0.001, 0.3, 0.3),
		_v(SINE, 3960, 3960, 0.0, 0.001, 0.15, 0.15)])
	style._add(GUEST_LEFT, -14.0, 4, [
		_v(SINE, 880, 880, 0.0, 0.01, 0.3, 0.5), _v(SINE, 659, 659, 0.12, 0.01, 0.4, 0.5)])
	style._add(GOOD_REVIEW, -10.0, 7, [
		_v(TRIANGLE, 784, 784, 0.0, 0.005, 0.2, 0.5), _v(TRIANGLE, 988, 988, 0.08, 0.005, 0.2, 0.5),
		_v(TRIANGLE, 1175, 1175, 0.16, 0.005, 0.3, 0.5), _v(SINE, 2349, 2349, 0.16, 0.005, 0.3, 0.2)])
	style._add(BAD_REVIEW, -9.0, 7, [
		_v(TRIANGLE, 494, 494, 0.0, 0.01, 0.25, 0.6), _v(TRIANGLE, 415, 392, 0.18, 0.01, 0.35, 0.6)])
	# Personal y reloj.
	style._add(HIRED, -12.0, 5, [
		_v(SINE, 523, 523, 0.0, 0.005, 0.3, 0.4), _v(SINE, 659, 659, 0.0, 0.005, 0.3, 0.4),
		_v(SINE, 784, 784, 0.0, 0.005, 0.3, 0.4), _v(SINE, 1047, 1047, 0.06, 0.005, 0.3, 0.3)])
	style._add(SPEED, -14.0, 2, [
		_v(TRIANGLE, 1200, 1200, 0.0, 0.001, 0.04, 0.6), _v(SINE, 2400, 2400, 0.0, 0.001, 0.02, 0.2)])
	style._add(PAUSE, -12.0, 2, [_v(TRIANGLE, 600, 300, 0.0, 0.002, 0.12, 0.6)])
	# Interfaz.
	style._add(CLICK, -16.0, 1, [
		_v(TRIANGLE, 1800, 1500, 0.0, 0.001, 0.025, 0.6), _v(NOISE, 0, 0, 0.0, 0.001, 0.008, 0.15)])
	# Objetivos (los conectará la sesión de objetivos).
	style._add(STAR_EARNED, -8.0, 7, [
		_v(SINE, 1047, 1047, 0.0, 0.002, 0.2, 0.5), _v(SINE, 1319, 1319, 0.06, 0.002, 0.2, 0.5),
		_v(SINE, 1568, 1568, 0.12, 0.002, 0.2, 0.5), _v(SINE, 2093, 2093, 0.18, 0.002, 0.35, 0.5)])
	style._add(GOAL_COMPLETED, -7.0, 7, [
		_v(TRIANGLE, 523, 523, 0.0, 0.005, 0.18, 0.5), _v(TRIANGLE, 659, 659, 0.15, 0.005, 0.18, 0.5),
		_v(TRIANGLE, 784, 784, 0.3, 0.005, 0.6, 0.6), _v(SINE, 1568, 1568, 0.3, 0.005, 0.5, 0.2)])
	for id in BRUSH_IDS:
		style.effect(id).cooldown = BRUSH_COOLDOWN
	return style


func ids() -> Array[StringName]:
	var result: Array[StringName] = []
	for id: StringName in _effects:
		result.append(id)
	return result


## El efecto con ese id, o null si no existe.
func effect(id: StringName) -> SoundStyle.Effect:
	return _effects.get(id) as SoundStyle.Effect


## El sonido ya generado de un efecto (se genera la primera vez); null si no existe.
func stream(id: StringName) -> AudioStreamWAV:
	if _streams.has(id):
		return _streams[id]
	var an_effect: Effect = effect(id)
	if an_effect == null:
		return null
	var generated: AudioStreamWAV = SoundSynth.to_stream(SoundSynth.render(an_effect.voices, hash(id)))
	_streams[id] = generated
	return generated


## Cuántos sonidos están ya generados.
func generated_count() -> int:
	return _streams.size()


## Genera el siguiente sonido que falte (uno por llamada, para repartir el trabajo entre
## fotogramas). Devuelve false si ya estaban todos.
func warm_up_next() -> bool:
	for id: StringName in _effects:
		if not _streams.has(id):
			stream(id)
			return true
	return false


func _add(id: StringName, volume_db: float, priority: int, voices: Array) -> Effect:
	var an_effect := Effect.new()
	an_effect.id = id
	an_effect.volume_db = volume_db
	an_effect.priority = priority
	for voice: SoundSynth.Voice in voices:
		an_effect.voices.append(voice)
	_effects[id] = an_effect
	return an_effect


static func _v(wave: SoundSynth.Wave, freq_start: float, freq_end: float, start: float, attack: float,
		decay: float, gain: float) -> SoundSynth.Voice:
	return SoundSynth.Voice.make(wave, freq_start, freq_end, start, attack, decay, gain)
