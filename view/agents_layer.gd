class_name AgentsLayer
extends Node2D
## Mantiene un AgentView por cada agente (los crea y quita según las señales del registro), marca
## el agente seleccionado y dibuja su ruta. Los AgentView viven en el nodo de entidades de la planta
## de su agente (para ordenarse por Y con las paredes de esa planta, y verse u ocultarse con ella) y
## se cambian de nodo al cambiar de planta; el trazo de la ruta lo dibuja esta capa, por encima del
## suelo (solo los tramos de la planta actual).

const PATH_COLOR: Color = Color(1.0, 0.92, 0.4, 0.8)
const DESTINATION_COLOR: Color = Color(1.0, 0.92, 0.4, 0.3)

var _registry: AgentRegistry
var _guests: GuestRegistry
var _staff: StaffRegistry
var _entities_root: Node2D
## Nodo de entidades de cada planta (nivel -> Node2D). Sin él, todos van a `_entities_root`.
var _roots: Dictionary = {}
var _grid: GridMap2D
var _level: int = 0
var _views: Dictionary = {} # id -> AgentView
var _selected_id: int = 0


func setup(registry: AgentRegistry, guests: GuestRegistry, staff: StaffRegistry, entities_root: Node2D, grid: GridMap2D = null, level: int = 0) -> void:
	_grid = grid
	_level = level
	_registry = registry
	_guests = guests
	_staff = staff
	_entities_root = entities_root
	z_index = 8
	registry.agent_added.connect(_on_agent_added)
	registry.agent_removed.connect(_on_agent_removed)
	registry.agent_state_changed.connect(_on_agent_state_changed)
	for agent: Agent in registry.get_agents():
		_add_view(agent)


## Como `setup`, con un nodo de entidades por planta: cada agente cuelga del de la suya.
func setup_levels(registry: AgentRegistry, guests: GuestRegistry, staff: StaffRegistry, roots: Dictionary,
		grid: GridMap2D, current_level: int = 0) -> void:
	_roots = roots
	setup(registry, guests, staff, roots.get(current_level, roots.values()[0]) as Node2D, grid, current_level)


## La planta cuyas rutas se dibujan.
func set_current_level(level: int) -> void:
	_level = level
	queue_redraw()


func get_view_count() -> int:
	return _views.size()


func get_view(id: int) -> AgentView:
	return _views.get(id) as AgentView


## Marca un agente como seleccionado (0 = ninguno).
func set_selected(id: int) -> void:
	if _selected_id == id:
		return
	var previous: AgentView = _views.get(_selected_id) as AgentView
	if previous != null:
		previous.selected = false
	_selected_id = id
	var current: AgentView = _views.get(id) as AgentView
	if current != null:
		current.selected = true
	queue_redraw()


func _process(_delta: float) -> void:
	# El trazo parte de la posición del agente, que cambia cada fotograma.
	if _selected_id != 0:
		queue_redraw()


func _draw() -> void:
	var agent: Agent = _registry.get_agent(_selected_id)
	if agent == null or agent.path.is_empty():
		return
	var points := PackedVector2Array([IsoProjection.grid_to_world(agent.position)])
	for i in range(agent.path.size()):
		if not _roots.is_empty() and agent.path_levels[i] != _level:
			break # el resto va por otra planta
		points.append(IsoProjection.grid_to_world(Vector2(agent.path[i]) + Vector2(0.5, 0.5)))
	if points.size() > 1:
		draw_polyline(points, PATH_COLOR, 2.0)
	if _roots.is_empty() or agent.destination_level == _level:
		draw_colored_polygon(IsoProjection.cell_diamond(agent.destination), DESTINATION_COLOR)


func _on_agent_added(agent: Agent) -> void:
	_add_view(agent)


func _add_view(agent: Agent) -> void:
	var view := AgentView.new()
	_root_for(agent).add_child(view)
	view.setup(agent, _guests, _staff, _grid, _level)
	view.selected = agent.id == _selected_id
	_views[agent.id] = view


func _on_agent_removed(agent: Agent) -> void:
	var view: AgentView = _views.get(agent.id) as AgentView
	if view != null:
		view.queue_free()
		_views.erase(agent.id)
	if agent.id == _selected_id:
		_selected_id = 0
	queue_redraw()


func _on_agent_state_changed(agent: Agent) -> void:
	var view: AgentView = _views.get(agent.id) as AgentView
	if view != null:
		var root: Node2D = _root_for(agent)
		if view.get_parent() != root:
			view.reparent(root, false)
	queue_redraw()


func _root_for(agent: Agent) -> Node2D:
	return _roots.get(agent.level, _entities_root) as Node2D
