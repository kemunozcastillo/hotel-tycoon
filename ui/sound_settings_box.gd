class_name SoundSettingsBox
extends VBoxContainer
## Ajustes de sonido en los menús (pausa e inicio): volumen de la música y de los efectos (0..100 %)
## y «Silencio». Cada cambio del jugador se aplica a los canales y se guarda al momento en el archivo
## de ajustes (AudioSettings), nunca en la partida.

const SLIDER_STEP: float = 5.0
const SLIDER_WIDTH: float = 200.0
const LABEL_WIDTH: float = 90.0

var _settings: AudioSettings
var _music_slider: HSlider
var _effects_slider: HSlider
var _mute_check: CheckBox


func setup(settings: AudioSettings) -> void:
	_settings = settings
	add_theme_constant_override("separation", 6)
	_music_slider = _add_slider_row("Música", settings.music_volume)
	_effects_slider = _add_slider_row("Efectos", settings.effects_volume)
	_mute_check = CheckBox.new()
	_mute_check.text = "Silencio"
	_mute_check.focus_mode = Control.FOCUS_NONE
	MenuStyle.style_check_box(_mute_check)
	_mute_check.set_pressed_no_signal(settings.muted)
	add_child(_mute_check)
	_music_slider.value_changed.connect(_on_music_changed)
	_effects_slider.value_changed.connect(_on_effects_changed)
	_mute_check.toggled.connect(_on_mute_toggled)


func get_music_slider() -> HSlider:
	return _music_slider


func get_effects_slider() -> HSlider:
	return _effects_slider


func get_mute_check() -> CheckBox:
	return _mute_check


func _add_slider_row(text: String, volume: float) -> HSlider:
	var row := HBoxContainer.new()
	add_child(row)
	var label: Label = MenuStyle.label(text)
	label.custom_minimum_size.x = LABEL_WIDTH
	row.add_child(label)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = SLIDER_STEP
	slider.custom_minimum_size.x = SLIDER_WIDTH
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.focus_mode = Control.FOCUS_NONE
	slider.set_value_no_signal(volume * 100.0)
	row.add_child(slider)
	return slider


func _on_music_changed(value: float) -> void:
	_settings.music_volume = value / 100.0
	_store()


func _on_effects_changed(value: float) -> void:
	_settings.effects_volume = value / 100.0
	_store()


func _on_mute_toggled(pressed: bool) -> void:
	_settings.muted = pressed
	_store()


func _store() -> void:
	_settings.apply()
	var error: Error = _settings.save()
	if error != OK:
		push_warning("No se pudieron guardar los ajustes de sonido (%s)" % error_string(error))
