class_name HotelAudio
extends Node
## El audio que vive mientras dura el programa: la música, las voces de los efectos y los clics de
## los botones. Se cuelga de la raíz del árbol (no de una escena), así que la música sigue al pasar
## del menú de inicio a la partida y al volver. `ensure` lo crea la primera vez y después devuelve el
## mismo; no hace falta autoload. Funciona con el árbol en pausa (menú de pausa): entonces baja la
## música.

const NODE_NAME: String = "HotelAudio"

static var _instance: HotelAudio = null

var _music: MusicPlayer
var _effects: EffectsPlayer


## El audio del programa: lo crea y lo cuelga de la raíz si aún no existe.
static func ensure(tree: SceneTree) -> HotelAudio:
	if is_instance_valid(_instance):
		return _instance
	var audio := HotelAudio.new()
	_instance = audio
	# Diferido: puede llamarse desde el _ready de una escena, con la raíz ocupada añadiendo hijos.
	tree.root.add_child.call_deferred(audio)
	return audio


func _init() -> void:
	name = NODE_NAME
	process_mode = Node.PROCESS_MODE_ALWAYS
	AudioBuses.ensure()
	_music = MusicPlayer.new()
	add_child(_music)
	_effects = EffectsPlayer.new()
	add_child(_effects)


func _ready() -> void:
	AudioSettings.current().apply()
	get_tree().node_added.connect(_on_node_added)
	_hook_buttons_in(get_tree().root)
	_music.start()


func play_effect(id: StringName, pitch: float = 1.0) -> void:
	_effects.play(id, pitch)


func get_music() -> MusicPlayer:
	return _music


func get_effects() -> EffectsPlayer:
	return _effects


func _process(_delta: float) -> void:
	_music.set_ducked(get_tree().paused)


func _on_node_added(node: Node) -> void:
	if node is BaseButton:
		_hook_button(node as BaseButton)


func _hook_buttons_in(node: Node) -> void:
	if node is BaseButton:
		_hook_button(node as BaseButton)
	for child in node.get_children():
		_hook_buttons_in(child)


func _hook_button(button: BaseButton) -> void:
	if not button.pressed.is_connected(_on_button_pressed):
		button.pressed.connect(_on_button_pressed)


func _on_button_pressed() -> void:
	play_effect(SoundStyle.CLICK)
