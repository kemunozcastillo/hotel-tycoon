class_name ElevatorLayer
extends Node2D
## Dibuja los huecos de ascensor de una planta: una caja del color del modelo con su puerta (abierta
## si la cabina está parada en esta planta con las puertas abiertas) y una luz encima cuando la cabina
## está en esta planta. Un nodo por hueco, colgado del nodo con ordenación por Y de la planta (como los
## muebles). Solo lee el mapa y las cabinas; se rehace con `elevator_changed` y se redibuja con
## `cabin_changed`.

## Alto de la caja del hueco y de su puerta (píxeles).
const SHAFT_HEIGHT: float = 44.0
const DOOR_HEIGHT: float = 32.0
## Margen de la caja dentro de la celda.
const INSET: float = 0.06
## Como los muebles: el nodo queda un poco por detrás del centro de la celda.
const SORT_OFFSET: float = 1.0

var _grid: GridMap2D
var _elevators: ElevatorSystem
var _entities_root: Node2D
var _level: int = 0
var _nodes: Dictionary = {} # celda (Vector2i) -> Node2D


func setup(grid: GridMap2D, elevators: ElevatorSystem, entities_root: Node2D, level: int) -> void:
	_grid = grid
	_elevators = elevators
	_entities_root = entities_root
	_level = level
	grid.elevator_changed.connect(_on_elevator_changed)
	elevators.cabin_changed.connect(_on_cabin_changed)
	_reload()


func get_shaft_count() -> int:
	return _nodes.size()


## El nodo del hueco de esa celda, o null.
func get_shaft_node(cell: Vector2i) -> Node2D:
	return _nodes.get(cell) as Node2D


func _on_elevator_changed(_elevator_id: int) -> void:
	_reload()


func _on_cabin_changed(_elevator_id: int) -> void:
	for node: Node2D in _nodes.values():
		node.queue_redraw()


func _reload() -> void:
	for node: Node2D in _nodes.values():
		_entities_root.remove_child(node)
		node.free()
	_nodes.clear()
	for elevator: Elevator in _grid.get_elevators():
		if not elevator.serves(_level):
			continue
		var node := Node2D.new()
		node.position = IsoProjection.grid_to_world(Vector2(elevator.cell) + Vector2(0.5, 0.5)) - Vector2(0.0, SORT_OFFSET)
		node.draw.connect(_draw_shaft.bind(node, elevator.id))
		_entities_root.add_child(node)
		_nodes[elevator.cell] = node


func _draw_shaft(node: Node2D, elevator_id: int) -> void:
	var elevator: Elevator = _grid.get_elevator_by_id(elevator_id)
	if elevator == null:
		return
	var style: ArtStyle = ArtStyle.current()
	var top := Vector2(0.0, SORT_OFFSET - IsoProjection.HALF_H)
	IsoBox.draw(node, top, Vector3(INSET, INSET, 0.0), Vector3(1.0 - INSET, 1.0 - INSET, SHAFT_HEIGHT),
			elevator.type.color, style.outline)
	var cabin: ElevatorCabin = _elevators.cabin_of(elevator_id)
	var here: bool = cabin != null and is_equal_approx(cabin.position, float(_level))
	var door_color: Color = style.stairwell if here and cabin.doors_open() else style.elevator_door
	# La puerta solo se ve si da a una de las dos caras de delante (+y o +x).
	if elevator.rotation == 0:
		_draw_door(node, top, true, door_color, style.elevator_frame)
	elif elevator.rotation == 3:
		_draw_door(node, top, false, door_color, style.elevator_frame)
	if here:
		IsoBox.draw(node, top, Vector3(0.4, 0.4, SHAFT_HEIGHT), Vector3(0.6, 0.6, SHAFT_HEIGHT + 4.0),
				style.elevator_light, style.outline)


## La puerta en la cara sur (+y) o en la este (+x) de la caja, con su marco.
func _draw_door(node: Node2D, top: Vector2, south: bool, color: Color, frame: Color) -> void:
	var face: float = 1.0 - INSET
	var corners: Array[Vector2] = []
	for spec: Vector2 in [Vector2(0.28, 0.0), Vector2(0.72, 0.0), Vector2(0.72, DOOR_HEIGHT), Vector2(0.28, DOOR_HEIGHT)]:
		if south:
			corners.append(IsoBox.point(top, spec.x, face, spec.y))
		else:
			corners.append(IsoBox.point(top, face, spec.x, spec.y))
	var polygon := PackedVector2Array(corners)
	node.draw_colored_polygon(polygon, color)
	polygon.append(corners[0])
	node.draw_polyline(polygon, frame, 1.5)
