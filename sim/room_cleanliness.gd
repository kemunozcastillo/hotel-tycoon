class_name RoomCleanliness
extends RefCounted
## Qué dormitorios están sucios. Solo guarda la marca por id de habitación (estable): las reglas de
## cuándo se ensucian y quién limpia viven fuera. Una habitación sin marca está limpia.

## Una habitación se ensució, se limpió o se olvidó.
signal cleanliness_changed

var _dirty: Dictionary = {} # id de habitación -> true


func is_dirty(room_id: int) -> bool:
	return _dirty.has(room_id)


func mark_dirty(room_id: int) -> void:
	if _dirty.has(room_id):
		return
	_dirty[room_id] = true
	cleanliness_changed.emit()


func mark_clean(room_id: int) -> void:
	if _dirty.erase(room_id):
		cleanliness_changed.emit()


## Borra la marca de una habitación que ya no existe.
func forget(room_id: int) -> void:
	mark_clean(room_id)


## Ids de las habitaciones sucias, ordenados (para que el reparto sea determinista).
func get_dirty_ids() -> Array[int]:
	var ids: Array[int] = []
	for id: int in _dirty.keys():
		ids.append(id)
	ids.sort()
	return ids


# --- Guardar y cargar ----------------------------------------------------------------------

## Los ids de las habitaciones sucias, ordenados.
func serialize() -> Dictionary:
	var ids: Array = []
	for id: int in get_dirty_ids():
		ids.append(id)
	return {"dirty": ids}


## Sustituye las marcas por las guardadas (las habitaciones ya deben estar restauradas). Un id
## repetido es un error; uno de una habitación que ya no existe se descarta con un aviso. No emite
## señales: se usa sobre un estado recién creado.
func restore(data: Dictionary, reader: SaveReader, rooms: RoomRegistry) -> void:
	_dirty.clear()
	var ids: Array = reader.read_array(data, "dirty", "limpieza")
	for i in range(ids.size()):
		var where: String = "limpieza.dirty[%d]" % i
		var errors_before: int = reader.errors.size()
		var room_id: int = reader.as_int(ids[i], where, 1)
		if reader.errors.size() != errors_before:
			continue
		if _dirty.has(room_id):
			reader.fail("%s: la habitación %d está repetida" % [where, room_id])
		elif rooms.get_room(room_id) == null:
			reader.warn("%s: la habitación %d ya no existe; se olvida que estaba sucia" % [where, room_id])
		else:
			_dirty[room_id] = true
