class_name FurnitureRecipe
extends RefCounted
## Cómo se dibuja un tipo de mueble: una lista de cajas en coordenadas del mueble **sin girar**
## (x, y en celdas dentro del marco ancho x alto del tipo; z en píxeles sobre el suelo), cada una con
## su color, más un dibujo opcional de detalles (`decorate`).
##
## Para dibujar, las cajas se giran con la misma regla que la huella de `FurnitureType` (un cuarto de
## vuelta lleva el punto (u, v) de un marco ancho x alto a (alto - v, u)), se trasladan al origen y se
## **parten por celdas**: cada nodo de celda de `FurnitureLayer` (los que se ordenan por Y con paredes
## y agentes) dibuja solo sus trozos, de atrás adelante.

## Lados de un trozo (en coordenadas de la cuadrícula): oeste (-x), este (+x), norte (-y), sur (+y).
const SIDE_WEST: int = 1
const SIDE_EAST: int = 2
const SIDE_NORTH: int = 4
const SIDE_SOUTH: int = 8
const EPSILON: float = 0.0001

## Una caja de la receta, en coordenadas del mueble sin girar.
class Box:
	var min_corner: Vector3
	var max_corner: Vector3
	var color: Color

	func _init(p_min: Vector3, p_max: Vector3, p_color: Color) -> void:
		min_corner = p_min
		max_corner = p_max
		color = p_color


## El trozo de una caja que cae en una celda, en coordenadas de esa celda (x, y en 0..1) y con los
## lados que son cortes (no bordes de verdad de la caja: no llevan contorno).
class Piece:
	var min_corner: Vector3
	var max_corner: Vector3
	var color: Color
	var cut_sides: int = 0

	func _init(p_min: Vector3, p_max: Vector3, p_color: Color, p_cut_sides: int) -> void:
		min_corner = p_min
		max_corner = p_max
		color = p_color
		cut_sides = p_cut_sides


var boxes: Array[Box] = []
## Detalles opcionales que no son cajas (las hojas de una planta...). Se llama tras las cajas de cada
## celda con (lienzo: CanvasItem, vértice superior de la celda: Vector2, celda sin girar: Vector2i,
## giro: int).
var decorate: Callable = Callable()


## Añade una caja (en coordenadas sin girar) y devuelve la receta, para encadenar.
func add(min_corner: Vector3, max_corner: Vector3, color: Color) -> FurnitureRecipe:
	boxes.append(Box.new(min_corner, max_corner, color))
	return self


## La receta de un tipo sin receta propia: una caja del tamaño de su huella, de su altura y su color
## (plana si no bloquea el paso y apenas tiene altura, como una alfombra).
static func default_for(type: FurnitureType) -> FurnitureRecipe:
	var height: float = maxf(float(type.height), 1.0)
	return FurnitureRecipe.new().add(Vector3.ZERO, Vector3(type.size.x, type.size.y, height), type.color)


## Gira una caja `rotation` cuartos de vuelta dentro de un marco `size` (sin girar). Devuelve
## [esquina mínima, esquina máxima] en el marco girado; la altura no cambia.
static func rotate_box(box_min: Vector3, box_max: Vector3, size: Vector2i, rotation: int) -> Array[Vector3]:
	var a := Vector2(box_min.x, box_min.y)
	var b := Vector2(box_max.x, box_max.y)
	var frame := Vector2(size)
	for _i in range(posmod(rotation, 4)):
		a = Vector2(frame.y - a.y, a.x)
		b = Vector2(frame.y - b.y, b.x)
		frame = Vector2(frame.y, frame.x)
	return [Vector3(minf(a.x, b.x), minf(a.y, b.y), box_min.z), Vector3(maxf(a.x, b.x), maxf(a.y, b.y), box_max.z)]


## La celda sin girar (relativa al origen) que corresponde a `offset` (relativo al origen) en el marco
## girado: la inversa de `FurnitureType.rotate_offset`.
static func unrotated_offset(offset: Vector2i, size: Vector2i, rotation: int) -> Vector2i:
	for y in range(size.y):
		for x in range(size.x):
			if FurnitureType.rotate_offset(Vector2i(x, y), size, rotation) == offset:
				return Vector2i(x, y)
	return offset


## Los trozos de las cajas que caen en `cell` para un mueble con su origen en `origin`, girado
## `rotation`, en el orden en que hay que dibujarlos.
func pieces_for_cell(origin: Vector2i, rotation: int, size: Vector2i, cell: Vector2i) -> Array[Piece]:
	var pieces: Array[Piece] = []
	var shift := Vector3(origin.x - cell.x, origin.y - cell.y, 0.0)
	for box: Box in boxes:
		var turned: Array[Vector3] = rotate_box(box.min_corner, box.max_corner, size, rotation)
		var low: Vector3 = turned[0] + shift
		var high: Vector3 = turned[1] + shift
		var clipped_low := Vector3(maxf(low.x, 0.0), maxf(low.y, 0.0), low.z)
		var clipped_high := Vector3(minf(high.x, 1.0), minf(high.y, 1.0), high.z)
		if clipped_high.x - clipped_low.x <= EPSILON or clipped_high.y - clipped_low.y <= EPSILON:
			continue
		var cuts: int = 0
		if clipped_low.x > low.x + EPSILON:
			cuts |= SIDE_WEST
		if clipped_high.x < high.x - EPSILON:
			cuts |= SIDE_EAST
		if clipped_low.y > low.y + EPSILON:
			cuts |= SIDE_NORTH
		if clipped_high.y < high.y - EPSILON:
			cuts |= SIDE_SOUTH
		pieces.append(Piece.new(clipped_low, clipped_high, box.color, cuts))
	return _back_to_front(pieces)


## Ordena los trozos de una celda para pintarlos de atrás adelante: si dos se solapan en planta, va
## antes el de más abajo (lo que está encima se apoya en él); si no, el que está más al fondo (menor
## x + y de su centro). Con pocos trozos basta un orden topológico sencillo.
static func _back_to_front(pieces: Array[Piece]) -> Array[Piece]:
	var pending: Array[Piece] = pieces.duplicate()
	var ordered: Array[Piece] = []
	while not pending.is_empty():
		var chosen: int = 0
		for i in range(pending.size()):
			var blocked: bool = false
			for j in range(pending.size()):
				if i != j and _goes_before(pending[j], pending[i]):
					blocked = true
					break
			if not blocked:
				chosen = i
				break
		ordered.append(pending[chosen])
		pending.remove_at(chosen)
	return ordered


static func _goes_before(a: Piece, b: Piece) -> bool:
	var overlap_x: bool = a.min_corner.x < b.max_corner.x - EPSILON and b.min_corner.x < a.max_corner.x - EPSILON
	var overlap_y: bool = a.min_corner.y < b.max_corner.y - EPSILON and b.min_corner.y < a.max_corner.y - EPSILON
	if overlap_x and overlap_y:
		if not is_equal_approx(a.min_corner.z, b.min_corner.z):
			return a.min_corner.z < b.min_corner.z
		return a.max_corner.z < b.max_corner.z
	var depth_a: float = a.min_corner.x + a.max_corner.x + a.min_corner.y + a.max_corner.y
	var depth_b: float = b.min_corner.x + b.max_corner.x + b.min_corner.y + b.max_corner.y
	return depth_a < depth_b - EPSILON
