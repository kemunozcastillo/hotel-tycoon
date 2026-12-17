class_name SoundLimiter
extends RefCounted
## Decide qué efectos suenan (lógica pura): junta las peticiones de un fotograma (un efecto suena una
## sola vez aunque se pida cien veces; si se pide muchas, puede cambiar por su versión grande),
## respeta la pausa mínima de cada efecto, varía un poco el tono y deja pasar como mucho MAX_VOICES,
## los de más prioridad primero. `pick_voice` dice qué voz usar cuando están todas ocupadas.

## Voces a la vez (el grupo de reproductores de EffectsPlayer tiene este tamaño).
const MAX_VOICES: int = 8
## Variación del tono: ±4 %, para que el mismo efecto repetido no suene idéntico.
const PITCH_JITTER: float = 0.04


## Un efecto que debe sonar ya.
class Play extends RefCounted:
	var id: StringName
	var pitch: float = 1.0
	var volume_db: float = 0.0
	var priority: int = 0


var _style: SoundStyle
var _rng := RandomNumberGenerator.new()
var _pending_order: Array[StringName] = [] # ids en el orden de su primera petición
var _pending_count: Dictionary = {} # id -> peticiones en este fotograma
var _pending_pitch: Dictionary = {} # id -> tono de la primera petición
var _last_played: Dictionary = {} # id -> segundos de la última vez
var _warned: Dictionary = {} # ids desconocidos ya avisados


func _init(style: SoundStyle, seed: int = 1) -> void:
	_style = style
	_rng.seed = seed


## Pide un efecto para este fotograma. Un id desconocido se ignora (con un aviso la primera vez).
func request(id: StringName, pitch: float = 1.0) -> void:
	if _style.effect(id) == null:
		if not _warned.has(id):
			_warned[id] = true
			push_warning("Efecto de sonido desconocido: %s" % id)
		return
	if _pending_count.has(id):
		_pending_count[id] += 1
		return
	_pending_order.append(id)
	_pending_count[id] = 1
	_pending_pitch[id] = pitch


## Lo que debe sonar ahora (`now` en segundos), por prioridad descendente y como mucho MAX_VOICES.
## Vacía lo pedido: lo que no suena (pausa mínima o sin hueco) se pierde, no se retrasa.
func flush(now: float) -> Array[SoundLimiter.Play]:
	var plays: Array[SoundLimiter.Play] = []
	for id in _pending_order:
		var effect: SoundStyle.Effect = _style.effect(id)
		var count: int = _pending_count[id]
		if not effect.upgrade_id.is_empty() and count >= effect.upgrade_count:
			var upgraded: SoundStyle.Effect = _style.effect(effect.upgrade_id)
			if upgraded != null:
				effect = upgraded
		if _last_played.has(effect.id) and now - float(_last_played[effect.id]) < effect.cooldown:
			continue
		var play := Play.new()
		play.id = effect.id
		play.pitch = float(_pending_pitch[id]) * (1.0 + _rng.randf_range(-PITCH_JITTER, PITCH_JITTER))
		play.volume_db = effect.volume_db
		play.priority = effect.priority
		plays.append(play)
	_pending_order.clear()
	_pending_count.clear()
	_pending_pitch.clear()
	# Orden estable por prioridad: a igual prioridad, el que se pidió antes.
	var ordered: Array[SoundLimiter.Play] = []
	for play in plays:
		var at: int = ordered.size()
		while at > 0 and ordered[at - 1].priority < play.priority:
			at -= 1
		ordered.insert(at, play)
	if ordered.size() > MAX_VOICES:
		ordered.resize(MAX_VOICES)
	for play in ordered:
		_last_played[play.id] = now
	return ordered


## Qué voz usar para un efecto de esa prioridad: la primera libre (-1 en `busy_priorities`); si no
## hay, la de menor prioridad estrictamente menor (la primera si empatan); si no, -1 (no suena).
static func pick_voice(busy_priorities: Array[int], priority: int) -> int:
	var lowest: int = -1
	for i in busy_priorities.size():
		if busy_priorities[i] < 0:
			return i
		if busy_priorities[i] < priority and (lowest < 0 or busy_priorities[i] < busy_priorities[lowest]):
			lowest = i
	return lowest
