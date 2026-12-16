class_name PieceKinds
extends RefCounted
## Los tipos de pieza que pueden guardarse, venderse y llevarse: los tres básicos (suelo, pared,
## puerta, `BuildItem.Kind`) y uno por cada tipo de mueble del catálogo (tipo = BASE_COUNT + índice
## del mueble). Así el inventario, los montones y los presupuestos no dependen de un número fijo.

const BASE_COUNT: int = 3

var _rules: EconomyRules
var _furniture: FurnitureCatalog


func _init(rules: EconomyRules, furniture: FurnitureCatalog = null) -> void:
	_rules = rules
	_furniture = furniture


## Cuántos tipos de pieza hay.
func count() -> int:
	return BASE_COUNT + (_furniture.count() if _furniture != null else 0)


## Cuántas casillas tiene un recuento por tipo y estado (ver `Inventory.stock_index`).
func slot_count() -> int:
	return count() * BuildItem.CONDITION_COUNT


func furniture_kind(type: FurnitureType) -> int:
	return BASE_COUNT + type.index


## El tipo de mueble de una pieza (null si es suelo, pared o puerta).
func furniture_type_of(kind: int) -> FurnitureType:
	if _furniture == null or kind < BASE_COUNT:
		return null
	return _furniture.get_by_index(kind - BASE_COUNT)


## Precio de una pieza nueva.
func price_of(kind: int) -> int:
	var type: FurnitureType = furniture_type_of(kind)
	if type != null:
		return 0 if _rules.furniture_free else type.price
	return _rules.price_of(kind as BuildItem.Kind)


## Lo que se obtiene al vender una pieza en ese estado.
func sale_value(kind: int, condition: BuildItem.Condition) -> int:
	return _rules.sale_value_of_price(price_of(kind), condition)


func id_of(kind: int) -> StringName:
	var type: FurnitureType = furniture_type_of(kind)
	if type != null:
		return type.id
	match kind:
		BuildItem.Kind.WALL:
			return &"wall"
		BuildItem.Kind.DOOR:
			return &"door"
		_:
			return &"floor"


## El tipo con ese id (-1 si no existe).
func kind_of_id(id: StringName) -> int:
	for kind in range(count()):
		if id_of(kind) == id:
			return kind
	return -1


## Los ids de todos los tipos, en orden (para guardar la partida).
func palette() -> Array[String]:
	var ids: Array[String] = []
	for kind in range(count()):
		ids.append(str(id_of(kind)))
	return ids


## Traduce un recuento guardado (una cifra por tipo de pieza de la paleta del archivo y por estado)
## a las casillas actuales (`Inventory.stock_index`) con `reader.piece_remap` (vacío = el orden
## actual). Debe tener exactamente tamaño de paleta x estados cifras, de 0 a `BuildItem.MAX_STOCK`;
## si no, anota el error y devuelve todo a cero. Las cifras de tipos que ya no existen se descartan
## (el aviso lo dio quien leyó la paleta).
func remap_counts(raw: Array, reader: SaveReader, where: String) -> PackedInt32Array:
	var counts := PackedInt32Array()
	counts.resize(slot_count())
	var remap: PackedInt32Array = reader.piece_remap
	if remap.is_empty():
		for kind in range(count()):
			remap.append(kind)
	var expected: int = remap.size() * BuildItem.CONDITION_COUNT
	if raw.size() != expected:
		reader.fail("%s debe tener %d cifras" % [where, expected])
		return counts
	for saved_kind in range(remap.size()):
		for condition in range(BuildItem.CONDITION_COUNT):
			var slot: int = Inventory.stock_index(saved_kind, condition as BuildItem.Condition)
			var amount: int = reader.as_int(raw[slot], "%s[%d]" % [where, slot], 0, BuildItem.MAX_STOCK)
			var kind: int = remap[saved_kind]
			if kind >= 0:
				counts[Inventory.stock_index(kind, condition as BuildItem.Condition)] = amount
	return counts


## true si algún recuento guardado tiene una cifra positiva (antes de traducirlo con la paleta): así
## se distingue lo que estaba vacío de lo que solo tenía piezas de tipos que ya no existen.
static func has_pieces(raw: Array) -> bool:
	for amount: Variant in raw:
		if (typeof(amount) == TYPE_INT or typeof(amount) == TYPE_FLOAT) and float(amount) > 0.0:
			return true
	return false


func label(kind: int) -> String:
	var type: FurnitureType = furniture_type_of(kind)
	if type != null:
		return type.display_name
	match kind:
		BuildItem.Kind.WALL:
			return "Pared"
		BuildItem.Kind.DOOR:
			return "Puerta"
		_:
			return "Suelo"


func label_plural(kind: int) -> String:
	var type: FurnitureType = furniture_type_of(kind)
	if type != null:
		return type.plural
	match kind:
		BuildItem.Kind.WALL:
			return "Paredes"
		BuildItem.Kind.DOOR:
			return "Puertas"
		_:
			return "Suelos"


## "1 suelo", "6 suelos", "1 pared", "10 paredes", "2 camas"...
func describe_count(kind: int, amount: int) -> String:
	var word: String = label(kind) if amount == 1 else label_plural(kind)
	return "%d %s" % [amount, word.to_lower()]


## Género gramatical (suelo es masculino; pared y puerta, femenino).
func is_feminine(kind: int) -> bool:
	var type: FurnitureType = furniture_type_of(kind)
	if type != null:
		return type.feminine
	return kind != BuildItem.Kind.FLOOR
