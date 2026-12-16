class_name FurnitureLayer
extends Node2D
## Muestra los muebles colocados (`GridMap2D`): un `Node2D` por celda de la huella de cada mueble, con
## la parte de la caja isométrica que le toca (cara de arriba elevada la altura del tipo y las dos
## caras de delante). Los nodos cuelgan del nodo con ordenación por Y (`LevelView.get_entities_root()`),
## así que se ordenan con paredes y agentes. Solo lee los muebles y se rehace con `furniture_changed`.

const PILLOW_COLOR: Color = Color(0.96, 0.96, 0.92)
const LEAF_COLOR: Color = Color(0.2, 0.62, 0.25)
const LEAF_DARK_COLOR: Color = Color(0.12, 0.42, 0.18)
const OUTLINE_COLOR: Color = Color(0.1, 0.08, 0.06, 0.8)
## Sombreado de las caras laterales respecto al color del tipo.
const LEFT_SHADE: float = 0.72
const RIGHT_SHADE: float = 0.85
## El nodo queda un poco por detrás del centro de la celda: un agente sobre la misma celda se
## ordena delante del mueble.
const SORT_OFFSET: float = 1.0

var _grid: GridMap2D
var _entities_root: Node2D
var _level: int = 0
var _nodes: Dictionary = {} # celda (Vector2i) -> Node2D


func setup(grid: GridMap2D, entities_root: Node2D, level: int) -> void:
	_grid = grid
	_entities_root = entities_root
	_level = level
	grid.furniture_changed.connect(_on_furniture_changed)
	_reload()


func get_piece_count() -> int:
	return _nodes.size()


## El nodo de la celda de un mueble, o null si no hay.
func get_piece_node(cell: Vector2i) -> Node2D:
	return _nodes.get(cell) as Node2D


## Punto del mundo en el centro de la cara de arriba de un trozo de `type` en `cell` (para comprobar
## el dibujo por píxeles).
static func top_point(cell: Vector2i, type: FurnitureType) -> Vector2:
	var center: Vector2 = IsoProjection.grid_to_world(Vector2(cell) + Vector2(0.5, 0.5))
	return center - Vector2(0.0, float(type.height))


static func _node_position(cell: Vector2i) -> Vector2:
	return IsoProjection.grid_to_world(Vector2(cell) + Vector2(0.5, 0.5)) - Vector2(0.0, SORT_OFFSET)


func _on_furniture_changed(_item: PlacedFurniture, _level_changed: int) -> void:
	_reload()


## Rehace los nodos: quita los de antes y crea uno por celda de cada mueble del nivel.
func _reload() -> void:
	for node: Node2D in _nodes.values():
		_entities_root.remove_child(node)
		node.free()
	_nodes.clear()
	for item: PlacedFurniture in _grid.get_furniture_list(_level):
		var pillow_cell: Vector2i = _pillow_cell(item)
		for cell: Vector2i in item.cells():
			var node := Node2D.new()
			node.position = _node_position(cell)
			node.draw.connect(_draw_piece.bind(node, item.type, cell == pillow_cell))
			_entities_root.add_child(node)
			_nodes[cell] = node


## La celda de la huella más cercana al origen (donde va la almohada de la cama).
static func _pillow_cell(item: PlacedFurniture) -> Vector2i:
	var best: Vector2i = item.origin
	var best_distance: int = 1 << 30
	for cell: Vector2i in item.cells():
		var distance: int = absi(cell.x - item.origin.x) + absi(cell.y - item.origin.y)
		if distance < best_distance:
			best_distance = distance
			best = cell
	return best


func _draw_piece(node: Node2D, type: FurnitureType, pillow: bool) -> void:
	var hw: float = IsoProjection.HALF_W
	var hh: float = IsoProjection.HALF_H
	var base := Vector2(0.0, SORT_OFFSET) # centro de la celda, en el suelo
	var lift: float = 0.0 if not type.blocks and type.height <= 1 else float(type.height)
	var top: Vector2 = base - Vector2(0.0, lift)
	var top_face := PackedVector2Array([top + Vector2(0, -hh), top + Vector2(hw, 0), top + Vector2(0, hh), top + Vector2(-hw, 0)])
	if lift > 0.0:
		var left_face := PackedVector2Array([top + Vector2(-hw, 0), top + Vector2(0, hh), base + Vector2(0, hh), base + Vector2(-hw, 0)])
		var right_face := PackedVector2Array([top + Vector2(0, hh), top + Vector2(hw, 0), base + Vector2(hw, 0), base + Vector2(0, hh)])
		node.draw_colored_polygon(left_face, type.color.darkened(1.0 - LEFT_SHADE))
		node.draw_colored_polygon(right_face, type.color.darkened(1.0 - RIGHT_SHADE))
		node.draw_polyline(PackedVector2Array([base + Vector2(-hw, 0), base + Vector2(0, hh), base + Vector2(hw, 0)]), OUTLINE_COLOR, 1.0)
	node.draw_colored_polygon(top_face, type.color)
	match type.id:
		&"bed":
			if pillow:
				node.draw_colored_polygon(_ellipse(top + Vector2(0, -hh * 0.35), Vector2(14, 5)), PILLOW_COLOR)
		&"plant":
			for blob: Vector3 in [Vector3(-6, -4, 7), Vector3(6, -6, 7), Vector3(0, -12, 8)]:
				node.draw_colored_polygon(_ellipse(top + Vector2(blob.x, blob.y), Vector2(blob.z, blob.z * 0.8)), LEAF_COLOR)
			node.draw_colored_polygon(_ellipse(top + Vector2(0, -6), Vector2(4, 3)), LEAF_DARK_COLOR)


static func _ellipse(center: Vector2, radius: Vector2) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in range(14):
		var angle: float = TAU * float(i) / 14.0
		points.append(center + Vector2(cos(angle) * radius.x, sin(angle) * radius.y))
	return points
