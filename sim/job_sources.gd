class_name JobSources
extends RefCounted
## Crea y quita las tareas del tablón a partir del estado del hotel:
## - Mostradores: una tarea `DESK` por cada recepción operativa, detrás de su mostrador
##   (`GuestRegistry.desk_staff_cell`), con prioridad 1 si tiene huéspedes esperando a ser atendidos
##   y 0 si no (van por demanda).
## - Limpieza: una tarea `CLEAN` por cada dormitorio operativo sucio, junto a su cama (el mismo
##   `GuestRegistry.bed_use_cell` al que va el huésped). Un dormitorio sucio que pierde el tipo o deja
##   de estar operativo sigue sucio, pero su tarea desaparece hasta que vuelve a ser un dormitorio
##   operativo.
## - Montones: una tarea `HAUL` por cada montón (que nunca está vacío: `PiecePiles` quita los que se
##   vacían), en su celda, con la clave del montón (`PiecePiles.key`) como referencia y prioridad 0
##   (solo cuenta la distancia).
##
## Es perezoso: las señales de las habitaciones, de los huéspedes y de la limpieza, y los cambios del
## mapa (`grid.revision`), solo lo marcan como sucio; `StaffRegistry.tick` llama a `sync` cuando lo
## está. Las habitaciones se recorren por id y los montones por clave, así que el resultado no depende
## del orden de las señales.

var _jobs: JobBoard
var _rooms: RoomRegistry
var _guests: GuestRegistry
var _cleanliness: RoomCleanliness
var _grid: GridMap2D
var _piles: PiecePiles
var _dirty: bool = true
var _seen_revision: int = -1


## Sin `piles` no hay tareas de montones.
func _init(jobs: JobBoard, rooms: RoomRegistry, guests: GuestRegistry, grid: GridMap2D,
		piles: PiecePiles = null) -> void:
	_jobs = jobs
	_rooms = rooms
	_guests = guests
	_cleanliness = guests.cleanliness
	_grid = grid
	rooms.room_created.connect(_on_room_signal)
	rooms.room_changed.connect(_on_room_signal)
	rooms.room_removed.connect(_on_room_signal)
	rooms.room_type_changed.connect(_on_room_signal)
	guests.guest_arrived.connect(_on_guest_signal)
	guests.guest_state_changed.connect(_on_guest_signal)
	guests.guest_left.connect(_on_guest_signal)
	_cleanliness.cleanliness_changed.connect(mark_dirty)
	_piles = piles
	if piles != null:
		piles.piles_changed.connect(mark_dirty)


## Pide recalcular las tareas en el próximo `sync`.
func mark_dirty() -> void:
	_dirty = true


## true si algo cambió desde el último `sync` (señales o el mapa).
func is_dirty() -> bool:
	return _dirty or _seen_revision != _grid.revision


## `sync` de todos los niveles a la vez.
func sync_all() -> void:
	_rooms.refresh()
	_dirty = false
	_seen_revision = _grid.revision
	for level: int in _grid.get_levels():
		_sync_level(level)


## Deja en el tablón exactamente una tarea `DESK` por recepción operativa del nivel (en su
## mostrador y con la prioridad según su cola), una `CLEAN` por dormitorio operativo sucio (en su
## cama) y una `HAUL` por montón (en su celda). Quita las que ya no corresponden.
func sync(level: int) -> void:
	_rooms.refresh() # antes de limpiar la marca: el recálculo puede emitir señales
	_dirty = false
	_seen_revision = _grid.revision
	_sync_level(level)


func _sync_level(level: int) -> void:
	var receptions: Dictionary = {} # id -> Room
	var dirty_bedrooms: Dictionary = {} # id -> Room
	for room: Room in _rooms.get_rooms(level): # ordenadas por id
		if room.type_id == GuestRegistry.RECEPTION_TYPE:
			if _rooms.get_status(room).is_operational():
				receptions[room.id] = room
		elif room.type_id == GuestRegistry.BEDROOM_TYPE and _cleanliness.is_dirty(room.id):
			if _rooms.get_status(room).is_operational():
				dirty_bedrooms[room.id] = room
	for job: Job in _sync_kind(Job.Kind.DESK, level, receptions):
		_jobs.set_priority(job, 1 if _guests.get_line_length(job.ref_id) > 0 else 0)
	_sync_kind(Job.Kind.CLEAN, level, dirty_bedrooms)
	_sync_piles(level)


## Deja una tarea `HAUL` por montón del nivel, por orden de clave, y quita las de montones que ya no
## están (vaciados o vendidos).
func _sync_piles(level: int) -> void:
	var cells: Array[Vector2i] = _piles.get_cells(level) if _piles != null else [] as Array[Vector2i]
	var wanted: Dictionary = {} # clave del montón -> celda
	for cell: Vector2i in cells:
		wanted[PiecePiles.key(cell, level)] = cell
	for job: Job in _jobs.get_jobs(Job.Kind.HAUL):
		if job.level == level and not wanted.has(job.ref_id):
			_jobs.remove_ref(Job.Kind.HAUL, job.ref_id)
	for cell: Vector2i in cells: # ya ordenadas por clave
		_jobs.add(Job.Kind.HAUL, level, PiecePiles.key(cell, level), cell)


## Deja en el tablón una tarea de esa clase por cada habitación de `wanted` (id -> Room), en la celda
## de su mueble (detrás del mostrador o junto a la cama), y quita las del nivel que no están.
## Devuelve las tareas, por id de habitación.
func _sync_kind(kind: Job.Kind, level: int, wanted: Dictionary) -> Array[Job]:
	for job: Job in _jobs.get_jobs(kind): # ordenadas por ref_id
		if job.level == level and not wanted.has(job.ref_id):
			_jobs.remove_ref(kind, job.ref_id)
	var result: Array[Job] = []
	var ids: Array = wanted.keys()
	ids.sort()
	for id: int in ids:
		var room: Room = wanted[id] as Room
		var cell: Vector2i = GuestRegistry.desk_staff_cell(room, _grid) if kind == Job.Kind.DESK \
				else GuestRegistry.bed_use_cell(room, _grid)
		result.append(_jobs.add(kind, level, id, cell))
	return result


func _on_room_signal(_room: Room) -> void:
	_dirty = true


func _on_guest_signal(_guest: Guest) -> void:
	_dirty = true
