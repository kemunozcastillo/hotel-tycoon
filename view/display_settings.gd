class_name DisplaySettings
extends RefCounted
## Ajustes de pantalla del jugador: pantalla completa, escala de la interfaz y velocidad de la cámara.
## Se guardan en la sección `display` de `user://settings.cfg`, junto a los de sonido (AudioSettings)
## y aparte de las partidas. Lo que falta o no vale vuelve al valor por defecto; un número que no es
## uno de los permitidos se lleva al más cercano.

signal changed

const FILE_NAME: String = AudioSettings.FILE_NAME
const DEFAULT_DIR: String = "user://"
const SECTION: String = "display"
const UI_SCALES: Array[float] = [0.8, 0.9, 1.0, 1.1, 1.2]
const CAMERA_SPEEDS: Array[float] = [0.5, 1.0, 1.5, 2.0]
## Nombres de las velocidades de la cámara, en el orden de CAMERA_SPEEDS.
const CAMERA_SPEED_NAMES: Array[String] = ["Lenta", "Normal", "Rápida", "Muy rápida"]

static var _current: DisplaySettings = null

var fullscreen: bool = false
var ui_scale: float = 1.0
var camera_speed: float = 1.0
## Carpeta del archivo (los tests y las comprobaciones usan otra para no tocar los del jugador).
var directory: String = DEFAULT_DIR


## Los ajustes del jugador (se leen la primera vez que se piden).
static func current() -> DisplaySettings:
	if _current == null:
		_current = load_from(DEFAULT_DIR)
	return _current


## Cambia los ajustes que devuelve `current()` (las comprobaciones con ventana usan unos de prueba
## para no leer ni escribir los del jugador).
static func set_current(settings: DisplaySettings) -> void:
	_current = settings


static func load_from(a_directory: String = DEFAULT_DIR) -> DisplaySettings:
	var settings := DisplaySettings.new()
	settings.directory = a_directory
	var config := ConfigFile.new()
	if config.load(a_directory.path_join(FILE_NAME)) != OK:
		return settings
	var a_fullscreen: Variant = config.get_value(SECTION, "fullscreen", false)
	settings.fullscreen = a_fullscreen if a_fullscreen is bool else false
	settings.ui_scale = _allowed(config.get_value(SECTION, "ui_scale", 1.0), UI_SCALES, 1.0)
	settings.camera_speed = _allowed(config.get_value(SECTION, "camera_speed", 1.0), CAMERA_SPEEDS, 1.0)
	return settings


## Guarda solo la sección de pantalla (la de sonido se conserva).
func save() -> Error:
	if not DirAccess.dir_exists_absolute(directory):
		var made: Error = DirAccess.make_dir_recursive_absolute(directory)
		if made != OK:
			return made
	var config := ConfigFile.new()
	config.load(directory.path_join(FILE_NAME))
	config.set_value(SECTION, "fullscreen", fullscreen)
	config.set_value(SECTION, "ui_scale", ui_scale)
	config.set_value(SECTION, "camera_speed", camera_speed)
	return config.save(directory.path_join(FILE_NAME))


## Aplica la pantalla completa y la escala a la ventana. La cámara (zoom y velocidad) la ajusta quien
## la tiene, escuchando `changed`.
func apply(window: Window) -> void:
	if window == null:
		return
	var wanted: Window.Mode = Window.MODE_FULLSCREEN if fullscreen else Window.MODE_WINDOWED
	var is_full: bool = window.mode == Window.MODE_FULLSCREEN or window.mode == Window.MODE_EXCLUSIVE_FULLSCREEN
	if is_full != fullscreen:
		window.mode = wanted
	window.content_scale_factor = ui_scale


## El valor permitido más cercano a `value`.
static func nearest(value: float, allowed: Array[float]) -> float:
	var best: float = allowed[0]
	for option: float in allowed:
		if absf(option - value) < absf(best - value):
			best = option
	return best


static func _allowed(value: Variant, allowed: Array[float], fallback: float) -> float:
	if (value is float or value is int) and not is_nan(float(value)) and not is_inf(float(value)):
		return nearest(float(value), allowed)
	return fallback
