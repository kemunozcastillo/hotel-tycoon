class_name EffectsPlayer
extends Node
## Reproduce los efectos: un grupo de SoundLimiter.MAX_VOICES reproductores en el canal Efectos.
## Las peticiones del fotograma pasan por SoundLimiter y cada efecto que sale va a la voz que diga
## `SoundLimiter.pick_voice` (una libre o la de menos prioridad). `played` guarda lo último que sonó
## (para las comprobaciones con ventana).

const LOG_SIZE: int = 64

## Lo último que sonó: {"id": StringName, "frame": int} (fotograma de proceso).
var played: Array[Dictionary] = []

var _style: SoundStyle
var _limiter: SoundLimiter
var _players: Array[AudioStreamPlayer] = []
var _priorities: Array[int] = [] # prioridad de lo que suena en cada voz


func _init() -> void:
	_style = SoundStyle.current()
	_limiter = SoundLimiter.new(_style, Time.get_ticks_usec())
	for i in SoundLimiter.MAX_VOICES:
		var player := AudioStreamPlayer.new()
		player.bus = AudioBuses.EFFECTS
		add_child(player)
		_players.append(player)
		_priorities.append(-1)


func play(id: StringName, pitch: float = 1.0) -> void:
	_limiter.request(id, pitch)


## Lo que sonó desde ese fotograma (incluido).
func played_since(frame: int) -> Array[StringName]:
	var result: Array[StringName] = []
	for entry in played:
		if int(entry["frame"]) >= frame:
			result.append(entry["id"])
	return result


func _process(_delta: float) -> void:
	# Un sonido nuevo por fotograma hasta tenerlos todos (generarlos de golpe paraba el menú unos
	# 0,4 s); el que se pida antes de tiempo se genera al pedirlo.
	_style.warm_up_next()
	var plays: Array[SoundLimiter.Play] = _limiter.flush(Time.get_ticks_msec() / 1000.0)
	if plays.is_empty():
		return
	var busy: Array[int] = []
	for i in _players.size():
		busy.append(_priorities[i] if _players[i].playing else -1)
	for play in plays:
		var voice: int = SoundLimiter.pick_voice(busy, play.priority)
		if voice < 0:
			continue
		var player: AudioStreamPlayer = _players[voice]
		player.stream = _style.stream(play.id)
		player.pitch_scale = play.pitch
		player.volume_db = play.volume_db
		player.play()
		busy[voice] = play.priority
		_priorities[voice] = play.priority
		played.append({"id": play.id, "frame": Engine.get_process_frames()})
		if played.size() > LOG_SIZE:
			played.pop_front()
