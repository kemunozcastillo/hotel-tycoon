class_name PilesLayer
extends Node2D
## Muestra los montones de piezas (`PiecePiles`) que esperan al operario: un `Node2D` por celda con
## montón, con unas cajas apiladas (más cajas cuantas más piezas, con un tope). Los nodos cuelgan del
## nodo con ordenación por Y (`LevelView.get_entities_root()`), así que las paredes de delante los
## tapan y los agentes que pasan por delante también. Solo lee los montones y se rehace con
## `piles_changed`.

## Cuántas piezas representa cada caja del montón.
const PIECES_PER_CRATE: int = 10
const MAX_CRATES: int = 3
## Medio ancho y medio alto del rombo de arriba de una caja, y su altura (en píxeles, escala 1).
const CRATE_HALF_WIDTH: float = 8.0
const CRATE_HALF_DEPTH: float = 4.0
const CRATE_HEIGHT: float = 6.0
## El nodo queda un poco por detrás del centro de la celda: un agente sobre la misma celda se
## ordena delante del montón.
const SORT_OFFSET: float = 1.0

var _piles: PiecePiles
var _entities_root: Node2D
var _level: int = 0
var _nodes: Dictionary = {} # celda (Vector2i) -> Node2D


func setup(piles: PiecePiles, entities_root: Node2D, level: int) -> void:
	_piles = piles
	_entities_root = entities_root
	_level = level
	piles.piles_changed.connect(_reload)
	_reload()


func get_pile_count() -> int:
	return _nodes.size()


## El nodo del montón de una celda, o null si no hay montón.
func get_pile_node(cell: Vector2i) -> Node2D:
	return _nodes.get(cell) as Node2D


## Cuántas cajas se dibujan para `count` piezas (al menos una, como mucho MAX_CRATES).
static func crate_count(count: int) -> int:
	return clampi(ceili(float(count) / PIECES_PER_CRATE), 1, MAX_CRATES)


## Punto del mundo en el centro de la cara de arriba de la caja más alta del montón de una celda con
## `count` piezas (para comprobar el dibujo por píxeles).
static func top_face_point(cell: Vector2i, count: int) -> Vector2:
	var center: Vector2 = IsoProjection.grid_to_world(Vector2(cell) + Vector2(0.5, 0.5))
	return center + Vector2(0.0, -CRATE_HEIGHT * crate_count(count))


## Dibuja una caja sobre `canvas` con su base (el centro del rombo de abajo) en `base`, con los colores
## del estilo activo: tablas en las caras (una junta a media altura y dos en la tapa, lejos del
## centro, que queda del color de la tapa) y listones oscuros en las esquinas de delante. La usan
## los montones y el operario que lleva piezas.
static func draw_crate(canvas: CanvasItem, base: Vector2, scale_factor: float = 1.0) -> void:
	var style: ArtStyle = ArtStyle.current()
	var w: float = CRATE_HALF_WIDTH * scale_factor
	var d: float = CRATE_HALF_DEPTH * scale_factor
	var h: float = CRATE_HEIGHT * scale_factor
	var top: Vector2 = base - Vector2(0.0, h)
	var left_face := PackedVector2Array([top + Vector2(-w, 0), top + Vector2(0, d), base + Vector2(0, d), base + Vector2(-w, 0)])
	var right_face := PackedVector2Array([top + Vector2(0, d), top + Vector2(w, 0), base + Vector2(w, 0), base + Vector2(0, d)])
	var top_face := PackedVector2Array([top + Vector2(-w, 0), top + Vector2(0, -d), top + Vector2(w, 0), top + Vector2(0, d)])
	canvas.draw_colored_polygon(left_face, style.crate_left)
	canvas.draw_colored_polygon(right_face, style.crate_right)
	canvas.draw_colored_polygon(top_face, style.crate_top)
	var seam: Color = Color(style.crate_outline, 0.45)
	# Junta a media altura en las caras de delante.
	var mid: Vector2 = Vector2(0.0, -h * 0.5)
	canvas.draw_line(base + mid + Vector2(-w, 0), base + mid + Vector2(0, d), seam, 1.0)
	canvas.draw_line(base + mid + Vector2(0, d), base + mid + Vector2(w, 0), seam, 1.0)
	# Tablas de la tapa: dos juntas paralelas a un lado, a un tercio y dos tercios.
	for f: float in [1.0 / 3.0, 2.0 / 3.0]:
		var from: Vector2 = top + Vector2(-w, 0).lerp(Vector2(0, -d), f)
		var to: Vector2 = top + Vector2(0, d).lerp(Vector2(w, 0), f)
		canvas.draw_line(from, to, seam, 1.0)
	# Listón de la esquina de delante.
	canvas.draw_line(top + Vector2(0, d), base + Vector2(0, d), style.crate_outline, 1.0)
	for face: PackedVector2Array in [left_face, right_face, top_face]:
		var outline: PackedVector2Array = face.duplicate()
		outline.append(face[0])
		canvas.draw_polyline(outline, style.crate_outline, 1.0)


static func _node_position(cell: Vector2i) -> Vector2:
	return IsoProjection.grid_to_world(Vector2(cell) + Vector2(0.5, 0.5)) - Vector2(0.0, SORT_OFFSET)


## Crea los nodos de los montones nuevos, quita los de los vaciados y redibuja el resto (pueden
## haber cambiado de tamaño).
func _reload() -> void:
	var present: Dictionary = {}
	for cell: Vector2i in _piles.get_cells(_level):
		present[cell] = true
		var node: Node2D = _nodes.get(cell) as Node2D
		if node == null:
			node = Node2D.new()
			node.position = _node_position(cell)
			node.draw.connect(_draw_pile.bind(node, cell))
			_entities_root.add_child(node)
			_nodes[cell] = node
		node.queue_redraw()
	for cell: Vector2i in _nodes.keys():
		if not present.has(cell):
			var gone: Node2D = _nodes[cell]
			_nodes.erase(cell)
			_entities_root.remove_child(gone)
			gone.free()


func _draw_pile(node: Node2D, cell: Vector2i) -> void:
	var crates: int = crate_count(_piles.count_at(cell, _level))
	for i in range(crates):
		draw_crate(node, Vector2(0.0, SORT_OFFSET - CRATE_HEIGHT * i))
