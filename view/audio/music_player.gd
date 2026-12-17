class_name MusicPlayer
extends Node
## Música de fondo: las pistas de TRACKS una tras otra (se alternan), con un silencio de GAP_SECONDS
## entre ellas. Las pistas se importan sin bucle: al acabar una empieza la espera y luego la
## siguiente. Suena en el canal Música; con el juego en pausa (menú de pausa) baja PAUSE_DUCK_DB.
## Procedencia y licencia de las pistas: assets/music/CREDITS.md.

const TRACKS: Array[String] = [
	"res://assets/music/mocha_frapp.mp3",
	"res://assets/music/blue_intermission.ogg",
]
const GAP_SECONDS: float = 3.0
const PAUSE_DUCK_DB: float = -6.0

var _player: AudioStreamPlayer
var _gap: Timer
var _streams: Array[AudioStream] = []
var _index: int = -1


func _init() -> void:
	_player = AudioStreamPlayer.new()
	_player.bus = AudioBuses.MUSIC
	add_child(_player)
	_player.finished.connect(_on_track_finished)
	_gap = Timer.new()
	_gap.one_shot = true
	_gap.wait_time = GAP_SECONDS
	add_child(_gap)
	_gap.timeout.connect(_play_next)


## La pista que va después de `current` (-1 = ninguna todavía); -1 si no hay pistas.
static func next_index(current: int, count: int) -> int:
	if count <= 0:
		return -1
	return (current + 1) % count


## Carga las pistas (las que no cargan se saltan con un aviso) y empieza por la primera.
func start() -> void:
	_streams.clear()
	for path in TRACKS:
		var stream: AudioStream = load(path) as AudioStream if ResourceLoader.exists(path) else null
		if stream == null:
			push_warning("No se pudo cargar la música %s" % path)
			continue
		_streams.append(stream)
	_index = -1
	_play_next()


## true mientras suena una pista o espera para la siguiente.
func is_playing() -> bool:
	return _player.playing or not _gap.is_stopped()


func get_current_track() -> String:
	return _streams[_index].resource_path if _index >= 0 else ""


## Baja (o recupera) el volumen del reproductor, no el del canal (ese es del jugador).
func set_ducked(ducked: bool) -> void:
	_player.volume_db = PAUSE_DUCK_DB if ducked else 0.0


func _play_next() -> void:
	_index = next_index(_index, _streams.size())
	if _index < 0:
		return
	_player.stream = _streams[_index]
	_player.play()


func _on_track_finished() -> void:
	_gap.start()
