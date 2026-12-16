class_name JobSources
extends RefCounted
## Crea y quita las tareas del tablón a partir del estado del hotel. Hoy solo los mostradores: una
## tarea `DESK` por cada recepción operativa, en su `GuestRegistry.far_cell`, con prioridad 1 si
## tiene huéspedes esperando a ser atendidos y 0 si no (los mostradores van por demanda).
##
## Es perezoso: las señales de las habitaciones y de los huéspedes, y los cambios del mapa
## (`grid.revision`), solo lo marcan como sucio; `StaffRegistry.tick` llama a `sync` cuando lo está.
## Las recepciones se recorren por id, así que el resultado no depende del orden de las señales.

var _jobs: JobBoard
var _rooms: RoomRegistry
var _guests: GuestRegistry
var _grid: GridMap2D
var _dirty: bool = true
var _seen_revision: int = -1


func _init(jobs: JobBoard, rooms: RoomRegistry, guests: GuestRegistry, grid: GridMap2D) -> void:
	_jobs = jobs
	_rooms = rooms
	_guests = guests
	_grid = grid
	rooms.room_created.connect(_on_room_signal)
	rooms.room_changed.connect(_on_room_signal)
	rooms.room_removed.connect(_on_room_signal)
	rooms.room_type_changed.connect(_on_room_signal)
	guests.guest_arrived.connect(_on_guest_signal)
	guests.guest_state_changed.connect(_on_guest_signal)
	guests.guest_left.connect(_on_guest_signal)


## Pide recalcular las tareas en el próximo `sync`.
func mark_dirty() -> void:
	_dirty = true


## true si algo cambió desde el último `sync` (señales o el mapa).
func is_dirty() -> bool:
	return _dirty or _seen_revision != _grid.revision


## Deja en el tablón exactamente una tarea `DESK` por recepción operativa del nivel, en su
## mostrador y con la prioridad según su cola. Quita las de recepciones que ya no lo son.
func sync(level: int) -> void:
	_rooms.refresh() # antes de limpiar la marca: el recálculo puede emitir señales
	_dirty = false
	_seen_revision = _grid.revision
	var receptions: Dictionary = {} # id -> Room
	for room: Room in _rooms.get_rooms(level): # ordenadas por id
		if room.type_id == GuestRegistry.RECEPTION_TYPE and _rooms.get_status(room).is_operational():
			receptions[room.id] = room
	for job: Job in _jobs.get_jobs(Job.Kind.DESK): # ordenadas por ref_id
		if job.level == level and not receptions.has(job.ref_id):
			_jobs.remove_ref(Job.Kind.DESK, job.ref_id)
	for room: Room in _rooms.get_rooms(level):
		if not receptions.has(room.id):
			continue
		var job: Job = _jobs.add(Job.Kind.DESK, level, room.id, GuestRegistry.far_cell(room))
		_jobs.set_priority(job, 1 if _guests.get_line_length(room.id) > 0 else 0)


func _on_room_signal(_room: Room) -> void:
	_dirty = true


func _on_guest_signal(_guest: Guest) -> void:
	_dirty = true
