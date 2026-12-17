class_name StartMenu
extends Control
## Pantalla de inicio (escena principal del juego): Continuar, Nueva partida, Cargar partida,
## Opciones y Salir. Al arrancar aplica los ajustes de pantalla del jugador. Se construye por código. Una partida se carga y se valida aquí, antes de cambiar de
## escena: si el archivo está roto se avisa y no se sale del menú.

const GAME_SCENE_PATH: String = "res://view/main.tscn"
const BACKGROUND_COLOR: Color = Color(0.09, 0.10, 0.12)

## Dónde están las partidas (las pruebas lo cambian para no tocar las del jugador).
var save_directory: String = SaveGame.SAVE_DIR

var _main_box: VBoxContainer
var _continue_button: Button
var _new_button: Button
var _load_button: Button
var _quit_button: Button
var _message: Label
var _picker: SlotPicker
var _options_button: Button
var _options: OptionsBox
var _continue_slot: StringName = &""


func _ready() -> void:
	RenderingServer.set_default_clear_color(BACKGROUND_COLOR)
	DisplaySettings.current().apply(get_window()) # pantalla completa y escala, desde el arranque
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var panel: PanelContainer = MenuStyle.centered_panel()
	add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 16)
	panel.add_child(content)
	content.add_child(MenuStyle.label("Hotel Tycoon", MenuStyle.TITLE_FONT_SIZE))

	_main_box = VBoxContainer.new()
	_main_box.add_theme_constant_override("separation", 10)
	content.add_child(_main_box)
	_continue_button = MenuStyle.button("Continuar")
	_continue_button.pressed.connect(_on_continue_pressed)
	_main_box.add_child(_continue_button)
	_new_button = MenuStyle.button("Nueva partida")
	_new_button.pressed.connect(_open_picker.bind(SlotPicker.Purpose.NEW_GAME))
	_main_box.add_child(_new_button)
	_load_button = MenuStyle.button("Cargar partida")
	_load_button.pressed.connect(_open_picker.bind(SlotPicker.Purpose.LOAD))
	_main_box.add_child(_load_button)
	_options_button = MenuStyle.button("Opciones")
	_options_button.pressed.connect(open_options)
	_main_box.add_child(_options_button)
	_quit_button = MenuStyle.button("Salir")
	_quit_button.pressed.connect(func() -> void: get_tree().quit())
	_main_box.add_child(_quit_button)
	HotelAudio.ensure(get_tree()) # la música empieza ya en el menú

	_picker = SlotPicker.new()
	_picker.visible = false
	_picker.slot_chosen.connect(_on_slot_chosen)
	_picker.back_pressed.connect(_show_main)
	content.add_child(_picker)

	_options = OptionsBox.new()
	_options.visible = false
	content.add_child(_options)
	_options.setup(AudioSettings.current(), DisplaySettings.current())
	_options.back_pressed.connect(_show_main)

	_message = MenuStyle.message_label()
	content.add_child(_message)
	refresh()


## Vuelve a leer las ranuras (Continuar y Cargar dependen de si hay partidas).
func refresh() -> void:
	var infos: Array[SaveSlots.SlotInfo] = SaveSlots.list_all(save_directory)
	_continue_slot = SaveSlots.most_recent(infos)
	var continue_info: SaveSlots.SlotInfo = null
	for info: SaveSlots.SlotInfo in infos:
		if info.id == _continue_slot:
			continue_info = info
	_continue_button.text = SaveSlotTexts.continue_text(continue_info)
	_continue_button.disabled = _continue_slot.is_empty()
	_load_button.disabled = _continue_slot.is_empty()


func get_continue_button() -> Button:
	return _continue_button


func get_new_button() -> Button:
	return _new_button


func get_load_button() -> Button:
	return _load_button


func get_picker() -> SlotPicker:
	return _picker


func get_message() -> String:
	return _message.text if _message.visible else ""


## Empieza una partida nueva que se guardará en `slot`.
func start_new_game(slot: StringName) -> void:
	_enter_game(slot, null)


## Carga `slot` y, si es válida, entra en la partida. Devuelve false (y avisa) si no se pudo.
func load_and_play(slot: StringName) -> bool:
	# Las mismas reglas que la partida real (`GameState.new_hotel_game`); sin las de personal, la
	# partida cargada dejaría de exigir recepcionista, limpieza y operario, y sin las de huéspedes,
	# nadie iría al baño ni contaría la reputación.
	var result: SaveGame.LoadResult = SaveGame.load_slot(slot, EconomyRules.load_default(), null, save_directory,
			StaffRules.load_default(), null, GuestRules.load_default())
	if not result.is_ok():
		_show_main()
		MenuStyle.show_message(_message, "No se pudo cargar: %s" % result.errors[0])
		refresh()
		return false
	# El autoguardado no es de ninguna ranura: F5 pedirá elegir una.
	# Los avisos de la carga (partida de una versión anterior...) se ven al entrar en la partida.
	_enter_game(&"" if slot == SaveGame.AUTO_SLOT else slot, result.state,
			SaveSlotTexts.load_warnings_text(result.warnings))
	return true


func _enter_game(slot: StringName, loaded_state: GameState, notice: String = "") -> void:
	var game: HotelGame = (load(GAME_SCENE_PATH) as PackedScene).instantiate() as HotelGame
	game.save_directory = save_directory
	game.current_slot = slot
	game.initial_state = loaded_state
	game.initial_notice = notice
	get_tree().change_scene_to_node(game)


func _on_continue_pressed() -> void:
	if not _continue_slot.is_empty():
		load_and_play(_continue_slot)


func _open_picker(purpose: SlotPicker.Purpose) -> void:
	MenuStyle.show_message(_message, "")
	_picker.directory = save_directory
	_picker.open(purpose)
	_main_box.visible = false
	_picker.visible = true


func get_options_button() -> Button:
	return _options_button


func get_options_box() -> OptionsBox:
	return _options


## Muestra las opciones (sonido, pantalla y cámara); «Volver» o Esc regresan.
func open_options() -> void:
	MenuStyle.show_message(_message, "")
	_main_box.visible = false
	_picker.visible = false
	_options.visible = true


func _show_main() -> void:
	_picker.visible = false
	_options.visible = false
	_main_box.visible = true


func _on_slot_chosen(slot: StringName) -> void:
	if _picker.purpose == SlotPicker.Purpose.NEW_GAME:
		start_new_game(slot)
	else:
		load_and_play(slot)


## Esc dentro de la lista de ranuras o de las opciones vuelve atrás (o cancela la confirmación).
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel") or not (_picker.visible or _options.visible):
		return
	if _picker.visible and _picker.is_confirming():
		_picker.cancel_confirmation()
	else:
		_show_main()
	get_viewport().set_input_as_handled()
