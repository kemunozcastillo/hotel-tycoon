extends TestCase
## Pruebas de SoundSettingsBox: muestra los ajustes y guarda cada cambio (en user://test_settings,
## nunca en los ajustes del jugador).

const DIR: String = "user://test_settings"


func _clean() -> void:
	var path: String = DIR.path_join(AudioSettings.FILE_NAME)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	if DirAccess.dir_exists_absolute(DIR):
		DirAccess.remove_absolute(DIR)


func _box(settings: AudioSettings) -> SoundSettingsBox:
	var box := SoundSettingsBox.new()
	box.setup(settings)
	return box


## Mueve una barra como el jugador. Fuera del árbol (la suite corre sin él) una barra no emite
## `value_changed`, así que se emite a mano como lo haría el motor.
func _drag(slider: HSlider, value: float) -> void:
	slider.value = value
	slider.value_changed.emit(slider.value)


func test_box_shows_settings() -> void:
	_clean()
	var settings := AudioSettings.load_from(DIR)
	settings.music_volume = 0.25
	settings.effects_volume = 0.8
	settings.muted = true
	var box := _box(settings)
	assert_near(box.get_music_slider().value, 25.0)
	assert_near(box.get_effects_slider().value, 80.0)
	assert_true(box.get_mute_check().button_pressed)
	assert_near(box.get_music_slider().step, 5.0)
	assert_near(box.get_music_slider().max_value, 100.0)
	box.free()
	_clean()


func test_slider_change_saves() -> void:
	_clean()
	var settings := AudioSettings.load_from(DIR)
	var box := _box(settings)
	_drag(box.get_music_slider(), 60.0)
	_drag(box.get_effects_slider(), 15.0)
	assert_near(settings.music_volume, 0.6)
	var loaded := AudioSettings.load_from(DIR)
	assert_near(loaded.music_volume, 0.6)
	assert_near(loaded.effects_volume, 0.15)
	box.free()
	_clean()
	AudioSettings.load_from(DIR).apply() # deja los canales como por defecto


func test_mute_toggle_saves() -> void:
	_clean()
	var settings := AudioSettings.load_from(DIR)
	var box := _box(settings)
	box.get_mute_check().button_pressed = true
	assert_true(settings.muted)
	assert_true(AudioSettings.load_from(DIR).muted)
	assert_true(AudioServer.is_bus_mute(AudioServer.get_bus_index(AudioBuses.MUSIC)), "se aplica al momento")
	box.get_mute_check().button_pressed = false
	assert_false(AudioSettings.load_from(DIR).muted)
	box.free()
	_clean()
