extends RefCounted
## Planos fijos del hotel de las partidas simuladas (sobre el mapa de `GameState.new_hotel_game`,
## 32x32, acera en la fila 29). Solo calcula rectángulos, puertas y sitios de muebles: quien
## construye es la estrategia, con los comandos del jugador.
##
##   - Recepción de 6x5 (x 12..17, y 24..28) con una puerta al sur (a la acera) y otra al norte (al
##     pasillo); el mostrador en (16,26) sin girar (cliente en (16,27), recepcionista en (16,25)).
##   - Pasillo de suelo de 2 de ancho (x 14..15) que sube desde la recepción hasta y = 0.
##   - A cada lado del pasillo, ranuras de 3 filas (y = 21, 18, ..., 0): una habitación por ranura,
##     de `width` celdas de ancho, con la puerta en la fila del medio, al pasillo.
##   - Dos baños de 3x3 pegados a la recepción (oeste y este), con la puerta a ella.
##
## Coordenadas locales de una habitación de ranura: u va de la pared del fondo (0) a la del pasillo
## (width − 1) y v es la fila (0..2). Las del oeste y las del este son simétricas.

const RECEPTION_RECT: Rect2i = Rect2i(Vector2i(12, 24), Vector2i(6, 5))
const DESK_ORIGIN: Vector2i = Vector2i(16, 26)
const CORRIDOR_X: int = 14
const CORRIDOR_WIDTH: int = 2
const SLOT_HEIGHT: int = 3
const SLOTS_PER_SIDE: int = 8
const FIRST_SLOT_Y: int = 21
const BATH_WIDTH: int = 3

enum Side { WEST, EAST }


static func reception_doors() -> Array[Edge]:
	return [
		Edge.from_side(Vector2i(14, 28), Edge.Side.SOUTH),
		Edge.from_side(Vector2i(14, 24), Edge.Side.NORTH),
	]


## Las ranuras en el orden en que se ocupan: de la recepción hacia el norte, oeste y luego este.
## Cada una es [índice de fila, lado].
static func slot_order() -> Array[Vector2i]:
	var slots: Array[Vector2i] = []
	for row in range(SLOTS_PER_SIDE):
		slots.append(Vector2i(row, Side.WEST))
		slots.append(Vector2i(row, Side.EAST))
	return slots


static func slot_y(row: int) -> int:
	return FIRST_SLOT_Y - row * SLOT_HEIGHT


## El tramo de pasillo que da a una fila de ranuras.
static func corridor_rect(row: int) -> Rect2i:
	var top: int = slot_y(row)
	var bottom: int = RECEPTION_RECT.position.y - 1 if row == 0 else top + SLOT_HEIGHT - 1
	return Rect2i(Vector2i(CORRIDOR_X, top), Vector2i(CORRIDOR_WIDTH, bottom - top + 1))


## La celda del mundo de la celda local (u, v) de una habitación de ranura de ancho `width`.
static func to_world(row: int, side: int, width: int, local: Vector2i) -> Vector2i:
	var y: int = slot_y(row) + local.y
	if side == Side.WEST:
		return Vector2i(CORRIDOR_X - width + local.x, y)
	return Vector2i(CORRIDOR_X + CORRIDOR_WIDTH - 1 + width - local.x, y)


static func slot_rect(row: int, side: int, width: int) -> Rect2i:
	var a: Vector2i = to_world(row, side, width, Vector2i(0, 0))
	var b: Vector2i = to_world(row, side, width, Vector2i(width - 1, SLOT_HEIGHT - 1))
	var top_left := Vector2i(mini(a.x, b.x), mini(a.y, b.y))
	return Rect2i(top_left, Vector2i(width, SLOT_HEIGHT))


## La puerta de una habitación de ranura (fila del medio, al pasillo).
static func slot_door(row: int, side: int, width: int) -> Edge:
	var cell: Vector2i = to_world(row, side, width, Vector2i(width - 1, 1))
	return Edge.from_side(cell, Edge.Side.EAST if side == Side.WEST else Edge.Side.WEST)


## Baño junto a la recepción (lado oeste o este), 3x3 con la puerta a la recepción.
static func reception_bath_rect(side: int) -> Rect2i:
	var x: int = RECEPTION_RECT.position.x - BATH_WIDTH if side == Side.WEST else RECEPTION_RECT.end.x
	return Rect2i(Vector2i(x, 25), Vector2i(BATH_WIDTH, 3))


static func reception_bath_door(side: int) -> Edge:
	if side == Side.WEST:
		return Edge.from_side(Vector2i(RECEPTION_RECT.position.x, 26), Edge.Side.WEST)
	return Edge.from_side(Vector2i(RECEPTION_RECT.end.x - 1, 26), Edge.Side.EAST)


# --- Muebles -------------------------------------------------------------------------------------

## Los muebles de un dormitorio de ranura de ancho `width`, en coordenadas locales: [id, huella,
## puntos de uso]. La cama va siempre; los de confort solo si caben.
static func bedroom_furniture(width: int) -> Array:
	var items: Array = [
		[&"bed", [Vector2i(0, 0), Vector2i(0, 1)], [Vector2i(1, 0), Vector2i(1, 1)]],
		[&"nightstand", [Vector2i(0, 2)], []],
		[&"plant", [Vector2i(width - 1, 2)], []],
		[&"rug", [Vector2i(width - 2, 1)], []],
		[&"wardrobe", [Vector2i(width - 1, 0)], []],
	]
	if width >= 4:
		items.append([&"sofa", [Vector2i(1, 2), Vector2i(2, 2)], []])
	return items


## Los muebles de un baño de 3 de ancho con la puerta en la columna local 2, fila 1.
static func bath_furniture() -> Array:
	return [
		[&"toilet", [Vector2i(0, 0)], [Vector2i(0, 1)]],
		[&"sink", [Vector2i(1, 0)], [Vector2i(1, 1)]],
	]


## Busca el origen y el giro con los que `type` ocupa exactamente `footprint` y se usa desde
## `use_cells` (celdas del mundo). Devuelve [origen, giro] o [] si no hay ninguno.
static func furniture_site(type: FurnitureType, footprint: Array[Vector2i], use_cells: Array[Vector2i]) -> Array:
	var wanted_footprint: Array[Vector2i] = _sorted(footprint)
	var wanted_use: Array[Vector2i] = _sorted(use_cells)
	for origin: Vector2i in footprint:
		for rotation in range(4):
			if type.footprint(origin, rotation) != wanted_footprint:
				continue
			if not wanted_use.is_empty() and type.use_cells(origin, rotation) != wanted_use:
				continue
			return [origin, rotation]
	return []


static func _sorted(cells: Array[Vector2i]) -> Array[Vector2i]:
	var copy: Array[Vector2i] = cells.duplicate()
	copy.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	return copy
