class_name LevelStack
extends Node2D
## Todas las plantas del hotel, una LevelView por nivel con sus capas (tinte de habitaciones, muebles,
## montones y huecos de ascensor), y los agentes. Se ve la planta actual y, atenuada y con las paredes
## bajas, la de debajo (como en Project Hospital); las demás se ocultan. Todas se dibujan en la misma
## posición de pantalla: bajo cada celda de la planta actual se ve la misma celda de la de debajo.
## Solo lee la simulación.

## Cambió la planta que se ve.
signal level_changed(level: int)
## Cambió el modo de visualización de las paredes (el de la planta actual).
signal wall_mode_changed(mode: WallViewMode.Mode)

var current_level: int = 0

var _state: GameState
var _wall_mode: WallViewMode.Mode = WallViewMode.default_mode()
var _views: Dictionary = {} # nivel -> LevelView
var _overlays: Dictionary = {} # nivel -> RoomOverlay
var _furniture: Dictionary = {} # nivel -> FurnitureLayer
var _piles: Dictionary = {} # nivel -> PilesLayer
var _elevators: Dictionary = {} # nivel -> ElevatorLayer
var _agents_layer: AgentsLayer
var _entrance_layer: EntranceLayer


func setup(state: GameState) -> void:
	_state = state
	var roots: Dictionary = {}
	for level: int in state.grid.get_levels():
		_add_level(level)
		roots[level] = get_entities_root(level)
	if _views.has(0):
		_entrance_layer = EntranceLayer.new()
		(_views[0] as LevelView).add_child(_entrance_layer)
		_entrance_layer.setup(state.entrances, state.grid, 0)
	_agents_layer = AgentsLayer.new()
	add_child(_agents_layer)
	_agents_layer.setup_levels(state.agents, state.guests, state.staff, roots, state.grid, 0)
	current_level = 0 if _views.has(0) else state.grid.get_levels()[0]
	_apply_visibility()


func _add_level(level: int) -> void:
	var view := LevelView.new()
	add_child(view)
	view.setup(_state.grid, level, _state.rooms)
	_views[level] = view
	var overlay := RoomOverlay.new()
	view.add_ground_overlay(overlay)
	overlay.setup(_state.rooms, level)
	_overlays[level] = overlay
	var furniture := FurnitureLayer.new()
	view.add_child(furniture)
	furniture.setup(_state.grid, view.get_entities_root(), level)
	_furniture[level] = furniture
	var piles := PilesLayer.new()
	view.add_child(piles)
	piles.setup(_state.piles, view.get_entities_root(), level)
	_piles[level] = piles
	var elevators := ElevatorLayer.new()
	view.add_child(elevators)
	elevators.setup(_state.grid, _state.elevators, view.get_entities_root(), level)
	_elevators[level] = elevators


## Las plantas que hay, de abajo arriba.
func get_levels() -> Array[int]:
	var levels: Array[int] = []
	for level: int in _views.keys():
		levels.append(level)
	levels.sort()
	return levels


## Cambia la planta que se ve (no hace nada si no existe).
func set_current_level(level: int) -> void:
	if not _views.has(level) or level == current_level:
		return
	current_level = level
	_apply_visibility()
	level_changed.emit(level)


func _apply_visibility() -> void:
	var style: ArtStyle = ArtStyle.current()
	for level: int in _views.keys():
		var view: LevelView = _views[level]
		view.visible = level == current_level or level == current_level - 1
		view.modulate = Color.WHITE if level == current_level else style.lower_level_modulate
		(_overlays[level] as RoomOverlay).visible = level == current_level
		if level == current_level:
			view.set_wall_mode(_wall_mode)
		elif level == current_level - 1:
			view.set_wall_mode(WallViewMode.Mode.LOW)
	if _agents_layer != null:
		_agents_layer.set_current_level(current_level)


func get_wall_mode() -> WallViewMode.Mode:
	return _wall_mode


## El modo de paredes elegido (se aplica a la planta actual).
func set_wall_mode(mode: WallViewMode.Mode) -> void:
	if mode == _wall_mode:
		return
	_wall_mode = mode
	(_views[current_level] as LevelView).set_wall_mode(mode)
	wall_mode_changed.emit(mode)


func get_level_view(level: int) -> LevelView:
	return _views.get(level) as LevelView


func get_entities_root(level: int) -> Node2D:
	var view: LevelView = get_level_view(level)
	return view.get_entities_root() if view != null else null


## El tinte de habitaciones de la planta actual.
func get_room_overlay() -> RoomOverlay:
	return _overlays.get(current_level) as RoomOverlay


func get_furniture_layer(level: int) -> FurnitureLayer:
	return _furniture.get(level) as FurnitureLayer


func get_piles_layer(level: int) -> PilesLayer:
	return _piles.get(level) as PilesLayer


func get_elevator_layer(level: int) -> ElevatorLayer:
	return _elevators.get(level) as ElevatorLayer


func get_agents_layer() -> AgentsLayer:
	return _agents_layer


func get_entrance_layer() -> EntranceLayer:
	return _entrance_layer
