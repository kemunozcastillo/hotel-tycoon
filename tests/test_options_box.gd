extends TestCase
## Pruebas de OptionsBox (sonido, pantalla y cámara): cada cambio se guarda al momento, en
## user://test_settings (nunca los ajustes del jugador).

const DIR: String = "user://test_settings"


func _clean() -> void:
	var path: String = DIR.path_join(DisplaySettings.FILE_NAME)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	if DirAccess.dir_exists_absolute(DIR):
		DirAccess.remove_absolute(DIR)


func _box() -> OptionsBox:
	var box := OptionsBox.new()
	box.setup(AudioSettings.load_from(DIR), DisplaySettings.load_from(DIR), false)
	return box


func test_box_shows_settings() -> void:
	_clean()
	var box: OptionsBox = _box()
	assert_true(box.get_sound_box() != null)
	assert_false(box.get_fullscreen_check().button_pressed)
	assert_true(box.get_scale_button(1.0).button_pressed)
	assert_true(box.get_speed_button(1.0).button_pressed)
	box.free()


func test_options_box_saves_on_change() -> void:
	_clean()
	var box: OptionsBox = _box()
	box.get_scale_button(1.1).button_pressed = true
	box.get_speed_button(1.5).button_pressed = true
	box.get_fullscreen_check().button_pressed = true
	var loaded := DisplaySettings.load_from(DIR)
	assert_near(loaded.ui_scale, 1.1)
	assert_near(loaded.camera_speed, 1.5)
	assert_true(loaded.fullscreen)
	box.free()
	_clean()


func test_back_signal() -> void:
	var box: OptionsBox = _box()
	var backs: Array[int] = [0]
	box.back_pressed.connect(func() -> void: backs[0] += 1)
	box.get_back_button().pressed.emit()
	assert_eq(backs[0], 1)
	box.free()
