extends TestCase
## Pruebas de AudioSettings (user://test_settings, nunca los ajustes del jugador) y AudioBuses.

const DIR: String = "user://test_settings"


func _clean() -> void:
	var path: String = DIR.path_join(AudioSettings.FILE_NAME)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	if DirAccess.dir_exists_absolute(DIR):
		DirAccess.remove_absolute(DIR)


func _write(text: String) -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var file := FileAccess.open(DIR.path_join(AudioSettings.FILE_NAME), FileAccess.WRITE)
	file.store_string(text)
	file.close()


func test_defaults_without_file() -> void:
	_clean()
	var settings := AudioSettings.load_from(DIR)
	assert_near(settings.music_volume, 0.4)
	assert_near(settings.effects_volume, 0.7)
	assert_false(settings.muted)
	assert_eq(settings.directory, DIR)


func test_save_and_load_roundtrip() -> void:
	_clean()
	var settings := AudioSettings.load_from(DIR)
	settings.music_volume = 0.25
	settings.effects_volume = 1.0
	settings.muted = true
	assert_eq(settings.save(), OK)
	var loaded := AudioSettings.load_from(DIR)
	assert_near(loaded.music_volume, 0.25)
	assert_near(loaded.effects_volume, 1.0)
	assert_true(loaded.muted)
	_clean()


func test_bad_values_fall_back() -> void:
	_clean()
	_write("[audio]\nmusic_volume=\"alto\"\neffects_volume=7\nmuted=3\n")
	var settings := AudioSettings.load_from(DIR)
	assert_near(settings.music_volume, 0.4, "texto: por defecto")
	assert_near(settings.effects_volume, 1.0, "fuera de rango: recortado")
	assert_false(settings.muted, "no es bool: por defecto")
	_clean()


func test_negative_clamped() -> void:
	_clean()
	_write("[audio]\nmusic_volume=-1.0\neffects_volume=0.5\n")
	var settings := AudioSettings.load_from(DIR)
	assert_near(settings.music_volume, 0.0)
	assert_near(settings.effects_volume, 0.5)
	_clean()


func test_nan_falls_back() -> void:
	_clean()
	_write("[audio]\nmusic_volume=nan\neffects_volume=nan\n")
	var settings := AudioSettings.load_from(DIR)
	assert_false(is_nan(settings.music_volume) or is_nan(settings.effects_volume), "nunca NaN")
	assert_near(settings.music_volume, 0.4, "NaN: por defecto")
	assert_near(settings.effects_volume, 0.7, "NaN: por defecto")
	_clean()


func test_unreadable_file() -> void:
	_clean()
	_write("esto no es un archivo de ajustes [[[ = =")
	var settings := AudioSettings.load_from(DIR)
	assert_near(settings.music_volume, 0.4)
	assert_near(settings.effects_volume, 0.7)
	assert_false(settings.muted)
	_clean()


func test_buses_created_once() -> void:
	AudioBuses.ensure()
	AudioBuses.ensure()
	var music: int = 0
	var effects: int = 0
	for i in AudioServer.bus_count:
		if AudioServer.get_bus_name(i) == AudioBuses.MUSIC:
			music += 1
		if AudioServer.get_bus_name(i) == AudioBuses.EFFECTS:
			effects += 1
	assert_eq(music, 1)
	assert_eq(effects, 1)
	assert_eq(AudioServer.get_bus_send(AudioServer.get_bus_index(AudioBuses.MUSIC)), &"Master")
	assert_eq(AudioServer.get_bus_send(AudioServer.get_bus_index(AudioBuses.EFFECTS)), &"Master")


func test_apply_sets_buses() -> void:
	_clean()
	var settings := AudioSettings.load_from(DIR)
	settings.music_volume = 0.5
	settings.effects_volume = 0.5
	settings.apply()
	var music: int = AudioServer.get_bus_index(AudioBuses.MUSIC)
	var effects: int = AudioServer.get_bus_index(AudioBuses.EFFECTS)
	assert_near(AudioServer.get_bus_volume_db(music), linear_to_db(0.5), "", 0.01)
	assert_false(AudioServer.is_bus_mute(music))
	settings.muted = true
	settings.apply()
	assert_true(AudioServer.is_bus_mute(music))
	assert_true(AudioServer.is_bus_mute(effects))
	assert_false(AudioServer.is_bus_mute(0), "el silencio no toca Master")
	settings.muted = false
	settings.apply()
	assert_false(AudioServer.is_bus_mute(effects))


func test_zero_volume_mutes_without_inf() -> void:
	_clean()
	var settings := AudioSettings.load_from(DIR)
	settings.music_volume = 0.0
	settings.apply()
	var music: int = AudioServer.get_bus_index(AudioBuses.MUSIC)
	assert_true(AudioServer.is_bus_mute(music))
	assert_true(is_finite(AudioServer.get_bus_volume_db(music)))
	settings.music_volume = AudioSettings.DEFAULT_MUSIC
	settings.apply()
	assert_false(AudioServer.is_bus_mute(music))


func test_saving_audio_keeps_display_section() -> void:
	_clean()
	var display := DisplaySettings.load_from(DIR)
	display.ui_scale = 1.2
	assert_eq(display.save(), OK)
	var audio := AudioSettings.load_from(DIR)
	audio.music_volume = 0.1
	assert_eq(audio.save(), OK)
	assert_near(DisplaySettings.load_from(DIR).ui_scale, 1.2, "el sonido no borra la sección de pantalla")


func test_saving_display_keeps_audio_section() -> void:
	_clean()
	var audio := AudioSettings.load_from(DIR)
	audio.music_volume = 0.15
	audio.save()
	var display := DisplaySettings.load_from(DIR)
	display.fullscreen = true
	display.save()
	assert_near(AudioSettings.load_from(DIR).music_volume, 0.15, "la pantalla no borra la sección de sonido")
	_clean()
