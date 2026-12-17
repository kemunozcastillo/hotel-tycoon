class_name PauseMenu
extends CanvasLayer
## Menú de pausa: Volver al juego, Guardar (elige ranura), Opciones y Menú principal. Se abre con Esc cuando
## Esc no tiene otro uso (sin arrastre en curso ni herramienta elegida). Mientras está abierto el
## árbol está en pausa (el reloj no avanza y la construcción no recibe el ratón); este nodo sigue
## funcionando porque su `process_mode` es ALWAYS.

const START_MENU_SCENE_PATH: String = "res://ui/start_menu.tscn"
const LAYER: int = 10

var _game: HotelGame
var _main_box: VBoxContainer
var _resume_button: Button
var _save_button: Button
var _menu_button: Button
var _message: Label
var _picker: SlotPicker
var _options_button: Button
var _options: OptionsBox


func setup(game: HotelGame) -> void:
	_game = game
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false

	# Velo que oscurece el juego y se queda con el ratón.
	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var panel: PanelContainer = MenuStyle.centered_panel()
	add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 14)
	panel.add_child(content)
	content.add_child(MenuStyle.label("Pausa", MenuStyle.HEADING_FONT_SIZE + 6))

	_main_box = VBoxContainer.new()
	_main_box.add_theme_constant_override("separation", 10)
	content.add_child(_main_box)
	_resume_button = MenuStyle.button("Volver al juego")
	_resume_button.pressed.connect(close)
	_main_box.add_child(_resume_button)
	_save_button = MenuStyle.button("Guardar")
	_save_button.pressed.connect(open_save_picker)
	_main_box.add_child(_save_button)
	_options_button = MenuStyle.button("Opciones")
	_options_button.pressed.connect(open_options)
	_main_box.add_child(_options_button)
	_menu_button = MenuStyle.button("Menú principal")
	_menu_button.pressed.connect(go_to_main_menu)
	_main_box.add_child(_menu_button)
	_main_box.add_child(MenuStyle.label("Lo que no esté guardado se pierde al salir al menú."))

	_options = OptionsBox.new()
	_options.visible = false
	content.add_child(_options)
	_options.setup(AudioSettings.current(), DisplaySettings.current())
	_options.back_pressed.connect(_show_main)

	_picker = SlotPicker.new()
	_picker.visible = false
	_picker.slot_chosen.connect(_on_slot_chosen)
	_picker.back_pressed.connect(_show_main)
	content.add_child(_picker)

	_message = MenuStyle.message_label()
	content.add_child(_message)


func is_open() -> bool:
	return visible


func open() -> void:
	visible = true
	get_tree().paused = true
	MenuStyle.show_message(_message, "")
	_show_main()


func close() -> void:
	visible = false
	get_tree().paused = false


## Abre el menú directamente en la lista de ranuras para guardar.
func open_save_picker() -> void:
	if not visible:
		open()
	MenuStyle.show_message(_message, "")
	_picker.directory = _game.save_directory
	_picker.open(SlotPicker.Purpose.SAVE, _game.current_slot)
	_main_box.visible = false
	_picker.visible = true


## Vuelve a la pantalla de inicio (con la misma carpeta de partidas que la partida).
func go_to_main_menu() -> void:
	var menu: StartMenu = (load(START_MENU_SCENE_PATH) as PackedScene).instantiate() as StartMenu
	menu.save_directory = _game.save_directory
	get_tree().paused = false
	get_tree().change_scene_to_node(menu)


func get_resume_button() -> Button:
	return _resume_button


func get_save_button() -> Button:
	return _save_button


func get_options_button() -> Button:
	return _options_button


func get_options_box() -> OptionsBox:
	return _options


## Muestra las opciones (sonido, pantalla y cámara) en el mismo panel; «Volver» o Esc regresan.
func open_options() -> void:
	MenuStyle.show_message(_message, "")
	_main_box.visible = false
	_picker.visible = false
	_options.visible = true


func get_menu_button() -> Button:
	return _menu_button


func get_picker() -> SlotPicker:
	return _picker


func get_message() -> String:
	return _message.text if _message.visible else ""


func _show_main() -> void:
	_picker.visible = false
	_options.visible = false
	_main_box.visible = true


func _on_slot_chosen(slot: StringName) -> void:
	_show_main()
	if _game.save_game(slot):
		_game.current_slot = slot
		MenuStyle.show_message(_message, "Guardado en la Ranura %d" % SaveSlots.number_of(slot))
	else:
		MenuStyle.show_message(_message, "No se pudo guardar")


## Esc: con el menú abierto vuelve atrás (o al juego); cerrado, lo abre si Esc no tiene otro uso
## en la construcción (BuildController marca el evento como usado cuando cancela algo).
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if visible:
		if _picker.visible and _picker.is_confirming():
			_picker.cancel_confirmation()
		elif _picker.visible or _options.visible:
			_show_main()
		else:
			close()
	elif _game.shortcuts_panel != null and _game.shortcuts_panel.is_open():
		_game.shortcuts_panel.set_open(false) # Esc cierra antes la ventana de atajos
	elif not _game.build_controller.has_cancelable_action():
		open()
	else:
		return
	get_viewport().set_input_as_handled()
