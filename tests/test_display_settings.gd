extends TestCase
## Pruebas de DisplaySettings (pantalla completa, escala de la interfaz y velocidad de la cámara), en
## user://test_settings: nunca los ajustes del jugador.

const DIR: String = "user://test_settings"


func _clean() -> void:
	var path: String = DIR.path_join(DisplaySettings.FILE_NAME)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	if DirAccess.dir_exists_absolute(DIR):
		DirAccess.remove_absolute(DIR)


func _write(text: String) -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var file := FileAccess.open(DIR.path_join(DisplaySettings.FILE_NAME), FileAccess.WRITE)
	file.store_string(text)
	file.close()


func test_defaults() -> void:
	_clean()
	var settings := DisplaySettings.load_from(DIR)
	assert_false(settings.fullscreen)
	assert_near(settings.ui_scale, 1.0)
	assert_near(settings.camera_speed, 1.0)
	assert_eq(settings.directory, DIR)
	assert_eq(DisplaySettings.UI_SCALES, [0.8, 0.9, 1.0, 1.1, 1.2] as Array[float])
	assert_eq(DisplaySettings.CAMERA_SPEEDS, [0.5, 1.0, 1.5, 2.0] as Array[float])


func test_save_and_load_roundtrip() -> void:
	_clean()
	var settings := DisplaySettings.load_from(DIR)
	settings.fullscreen = true
	settings.ui_scale = 0.9
	settings.camera_speed = 2.0
	assert_eq(settings.save(), OK)
	var loaded := DisplaySettings.load_from(DIR)
	assert_true(loaded.fullscreen)
	assert_near(loaded.ui_scale, 0.9)
	assert_near(loaded.camera_speed, 2.0)
	_clean()


func test_load_rounds_to_allowed_values() -> void:
	_write("[display]\nui_scale=1.17\ncamera_speed=1.3\n")
	var settings := DisplaySettings.load_from(DIR)
	assert_near(settings.ui_scale, 1.2)
	assert_near(settings.camera_speed, 1.5)
	_clean()


func test_bad_values_fall_back() -> void:
	_write("[display]\nfullscreen=\"sí\"\nui_scale=\"grande\"\ncamera_speed=nan\n")
	var settings := DisplaySettings.load_from(DIR)
	assert_false(settings.fullscreen)
	assert_near(settings.ui_scale, 1.0)
	assert_near(settings.camera_speed, 1.0)
	_clean()


func test_nearest() -> void:
	assert_near(DisplaySettings.nearest(0.1, DisplaySettings.UI_SCALES), 0.8)
	assert_near(DisplaySettings.nearest(5.0, DisplaySettings.UI_SCALES), 1.2)
	assert_near(DisplaySettings.nearest(1.04, DisplaySettings.UI_SCALES), 1.0)


func test_camera_scale_keeps_world_size() -> void:
	var camera := IsoCamera.new()
	camera.zoom = Vector2(2.0, 2.0)
	camera.set_ui_scale(1.2)
	assert_near(camera.zoom.x * 1.2, 2.0, "el mapa se ve igual de grande")
	assert_near(camera.get_player_zoom(), 2.0)
	camera.set_ui_scale(0.8)
	assert_near(camera.zoom.x * 0.8, 2.0)
	camera.speed_factor = 2.0
	assert_near(camera.move_speed(), IsoCamera.MOVE_SPEED * 2.0)
	camera.free()
