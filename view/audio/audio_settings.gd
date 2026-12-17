class_name AudioSettings
extends RefCounted
## Ajustes de sonido del jugador: volumen de música y de efectos (0..1) y silencio. Se guardan en
## `user://settings.cfg`, aparte de las partidas (no son parte de ninguna). Un valor que falta o no
## vale vuelve al de por defecto; un número fuera de 0..1 se recorta.

const FILE_NAME: String = "settings.cfg"
const DEFAULT_DIR: String = "user://"
const SECTION: String = "audio"
const DEFAULT_MUSIC: float = 0.4
const DEFAULT_EFFECTS: float = 0.7

static var _current: AudioSettings = null

var music_volume: float = DEFAULT_MUSIC
var effects_volume: float = DEFAULT_EFFECTS
var muted: bool = false
## Carpeta del archivo (los tests usan otra para no tocar los ajustes del jugador).
var directory: String = DEFAULT_DIR


## Los ajustes del jugador (se leen la primera vez que se piden).
static func current() -> AudioSettings:
	if _current == null:
		_current = load_from(DEFAULT_DIR)
	return _current


static func load_from(a_directory: String = DEFAULT_DIR) -> AudioSettings:
	var settings := AudioSettings.new()
	settings.directory = a_directory
	var config := ConfigFile.new()
	if config.load(a_directory.path_join(FILE_NAME)) != OK:
		return settings
	settings.music_volume = _volume(config.get_value(SECTION, "music_volume", DEFAULT_MUSIC), DEFAULT_MUSIC)
	settings.effects_volume = _volume(config.get_value(SECTION, "effects_volume", DEFAULT_EFFECTS), DEFAULT_EFFECTS)
	var a_muted: Variant = config.get_value(SECTION, "muted", false)
	settings.muted = a_muted if a_muted is bool else false
	return settings


func save() -> Error:
	if not DirAccess.dir_exists_absolute(directory):
		var made: Error = DirAccess.make_dir_recursive_absolute(directory)
		if made != OK:
			return made
	# Se lee lo que hay para cambiar solo la sección de sonido (en el mismo archivo van los ajustes de
	# pantalla, DisplaySettings).
	var config := ConfigFile.new()
	config.load(directory.path_join(FILE_NAME))
	config.set_value(SECTION, "music_volume", music_volume)
	config.set_value(SECTION, "effects_volume", effects_volume)
	config.set_value(SECTION, "muted", muted)
	return config.save(directory.path_join(FILE_NAME))


## Aplica los volúmenes a los canales (los crea si no existen).
func apply() -> void:
	AudioBuses.set_volume(AudioBuses.MUSIC, music_volume, muted)
	AudioBuses.set_volume(AudioBuses.EFFECTS, effects_volume, muted)


static func _volume(value: Variant, fallback: float) -> float:
	if (value is float or value is int) and not is_nan(float(value)):
		return clampf(float(value), 0.0, 1.0)
	return fallback
