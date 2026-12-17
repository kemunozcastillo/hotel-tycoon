class_name BathroomFinder
extends RefCounted
## Qué baños puede usar el huésped de cada dormitorio (funciones puras sobre las habitaciones).
##
## Solo cuentan los baños operativos (tipo Baño con inodoro y lavabo utilizables). Según adónde dan
## sus puertas, un baño es:
##   - privado de un dormitorio: todas sus puertas dan a ese dormitorio. Solo lo usa su huésped.
##   - público: al menos una puerta da a algo que no es un dormitorio (vestíbulo, pasillo, otra
##     habitación o el exterior). Lo puede usar cualquiera.
##   - entre dormitorios: todas sus puertas dan a dormitorios, pero a más de uno. Lo comparten los
##     huéspedes de esos dormitorios.
## Un huésped con baño privado usa solo el suyo; si no, los públicos y los que estén entre su
## dormitorio y otro.

const BATHROOM_TYPE: StringName = &"bathroom"
const TOILET_FURNITURE: StringName = &"toilet"
const SINK_FURNITURE: StringName = &"sink"

enum Kind { NONE, PRIVATE, PUBLIC, BETWEEN_BEDROOMS }


## Qué clase de baño es (NONE si no es un baño operativo).
static func kind_of(bath: Room, rooms: RoomRegistry) -> Kind:
	if not is_operational_bath(bath, rooms):
		return Kind.NONE
	var bedrooms: Dictionary = {}
	for other: Room in _rooms_behind_doors(bath, rooms):
		if other == null or other.type_id != GuestRegistry.BEDROOM_TYPE:
			return Kind.PUBLIC
		bedrooms[other.id] = true
	if bedrooms.is_empty():
		return Kind.PUBLIC # sin puertas no sería operativo; por si acaso, no es de nadie
	return Kind.PRIVATE if bedrooms.size() == 1 else Kind.BETWEEN_BEDROOMS


## true si la habitación es un baño operativo.
static func is_operational_bath(room: Room, rooms: RoomRegistry) -> bool:
	return room != null and room.type_id == BATHROOM_TYPE and rooms.get_status(room).is_operational()


## true si en ese nivel hay algún baño operativo.
static func has_operational_bath(rooms: RoomRegistry, level: int) -> bool:
	for room: Room in rooms.get_rooms(level):
		if is_operational_bath(room, rooms):
			return true
	return false


## Los dormitorios a los que da alguna puerta del baño, sin repetir y por id.
static func bedrooms_of(bath: Room, rooms: RoomRegistry) -> Array[Room]:
	var by_id: Dictionary = {}
	for other: Room in _rooms_behind_doors(bath, rooms):
		if other != null and other.type_id == GuestRegistry.BEDROOM_TYPE:
			by_id[other.id] = other
	var ids: Array = by_id.keys()
	ids.sort()
	var result: Array[Room] = []
	for id: int in ids:
		result.append(by_id[id] as Room)
	return result


## El baño privado del dormitorio (el de id más bajo si tiene varios), o null.
static func private_bath_of(bedroom: Room, rooms: RoomRegistry) -> Room:
	for bath: Room in _baths_next_to(bedroom, rooms):
		if kind_of(bath, rooms) == Kind.PRIVATE:
			return bath
	return null


## Los baños que puede usar el huésped del dormitorio, por id: su privado si lo tiene; si no, los
## públicos (de cualquier planta) y los que están entre su dormitorio y otro.
static func usable_baths_for(bedroom: Room, rooms: RoomRegistry) -> Array[Room]:
	var result: Array[Room] = []
	var own: Room = private_bath_of(bedroom, rooms)
	if own != null:
		result.append(own)
		return result
	var next_to: Array[Room] = _baths_next_to(bedroom, rooms)
	for bath: Room in _all_baths(rooms):
		match kind_of(bath, rooms):
			Kind.PUBLIC:
				result.append(bath)
			Kind.BETWEEN_BEDROOMS:
				if next_to.has(bath):
					result.append(bath)
	result.sort_custom(func(a: Room, b: Room) -> bool: return a.id < b.id)
	return result


## true si hay algún baño operativo en cualquier planta.
static func has_operational_bath_anywhere(rooms: RoomRegistry) -> bool:
	for room: Room in _all_baths(rooms):
		if is_operational_bath(room, rooms):
			return true
	return false


## Las habitaciones de tipo baño de todas las plantas (de abajo arriba y por id).
static func _all_baths(rooms: RoomRegistry) -> Array[Room]:
	var result: Array[Room] = []
	for level: int in rooms.get_levels():
		for room: Room in rooms.get_rooms(level):
			if room.type_id == BATHROOM_TYPE:
				result.append(room)
	return result


## Adónde va el huésped a usar el inodoro: el primer punto de uso abierto del primer inodoro
## utilizable (`GuestRegistry.NO_CELL` si no hay).
static func toilet_use_cell(bath: Room, grid: GridMap2D) -> Vector2i:
	return RoomFurniture.first_open_spot(bath, grid, TOILET_FURNITURE).cell


## Adónde va a lavarse las manos: el primer punto de uso abierto del primer lavabo utilizable
## (`GuestRegistry.NO_CELL` si no hay).
static func sink_use_cell(bath: Room, grid: GridMap2D) -> Vector2i:
	return RoomFurniture.first_open_spot(bath, grid, SINK_FURNITURE).cell


## Para cada puerta de la habitación, la habitación del otro lado (null = exterior o suelo sin
## cerrar).
static func _rooms_behind_doors(room: Room, rooms: RoomRegistry) -> Array[Room]:
	var result: Array[Room] = []
	for door: Edge in room.doors:
		for cell: Vector2i in door.cells():
			if not room.contains(cell):
				result.append(rooms.get_room_at(cell, room.level))
	return result


## Los baños (operativos o no) a los que da alguna puerta del dormitorio, por id.
static func _baths_next_to(bedroom: Room, rooms: RoomRegistry) -> Array[Room]:
	var by_id: Dictionary = {}
	for other: Room in _rooms_behind_doors(bedroom, rooms):
		if other != null and other.type_id == BATHROOM_TYPE:
			by_id[other.id] = other
	var ids: Array = by_id.keys()
	ids.sort()
	var result: Array[Room] = []
	for id: int in ids:
		result.append(by_id[id] as Room)
	return result
