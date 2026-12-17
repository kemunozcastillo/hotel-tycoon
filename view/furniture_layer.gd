class_name FurnitureLayer
extends Node2D
## Muestra los muebles colocados (`GridMap2D`): un `Node2D` por celda de la huella de cada mueble, que
## dibuja los trozos de la receta del mueble (`ArtStyle.furniture_recipe`, ver FurnitureRecipe) que
## caen en su celda. Los nodos cuelgan del nodo con ordenación por Y (`LevelView.get_entities_root()`),
## así que se ordenan con paredes y agentes. Solo lee los muebles y se rehace con `furniture_changed`.
## En su planta dibuja también el hueco de las escaleras que suben a ella desde la de debajo.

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
	var style: ArtStyle = ArtStyle.current()
	for item: PlacedFurniture in _grid.get_furniture_list(_level):
		var recipe: FurnitureRecipe = style.furniture_recipe(item.type)
		for cell: Vector2i in item.cells():
			var node := Node2D.new()
			node.position = _node_position(cell)
			var pieces: Array[FurnitureRecipe.Piece] = recipe.pieces_for_cell(item.origin, item.rotation, item.type.size, cell)
			var local_cell: Vector2i = FurnitureRecipe.unrotated_offset(cell - item.origin, item.type.size, item.rotation)
			node.draw.connect(_draw_piece.bind(node, pieces, recipe, local_cell, item.rotation, style.outline))
			_entities_root.add_child(node)
			_nodes[cell] = node
	var well: FurnitureRecipe = ClassicWarmFurniture.stairwell_recipe(style)
	for item: PlacedFurniture in _grid.get_upper_parts(_level):
		for cell: Vector2i in item.cells():
			var node := Node2D.new()
			node.position = _node_position(cell)
			var pieces: Array[FurnitureRecipe.Piece] = well.pieces_for_cell(item.origin, item.rotation, item.type.size, cell)
			var local_cell: Vector2i = FurnitureRecipe.unrotated_offset(cell - item.origin, item.type.size, item.rotation)
			node.draw.connect(_draw_piece.bind(node, pieces, well, local_cell, item.rotation, style.outline))
			_entities_root.add_child(node)
			_nodes[cell] = node


## Dibuja los trozos de una celda (de atrás adelante) y los detalles de la receta. El vértice
## superior de la celda queda medio rombo por encima del centro (y del punto del nodo, que está
## SORT_OFFSET por detrás).
func _draw_piece(node: Node2D, pieces: Array[FurnitureRecipe.Piece], recipe: FurnitureRecipe,
		local_cell: Vector2i, rotation: int, outline: Color) -> void:
	var cell_top := Vector2(0.0, SORT_OFFSET - IsoProjection.HALF_H)
	for piece: FurnitureRecipe.Piece in pieces:
		IsoBox.draw(node, cell_top, piece.min_corner, piece.max_corner, piece.color, outline, piece.cut_sides)
	if recipe.decorate.is_valid():
		recipe.decorate.call(node, cell_top, local_cell, rotation)
