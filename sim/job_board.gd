class_name JobBoard
extends RefCounted
## Tablón de tareas del personal. Cada tarea se identifica por (clase, ref_id); un empleado puede
## reservar una sola a la vez y una tarea solo la tiene un empleado. Las fuentes de tareas las
## añaden y quitan; aquí solo se guardan y reservan.

## Cambió el conjunto de tareas, una reserva o una prioridad.
signal jobs_changed

var _jobs: Dictionary = {} # id de tarea -> Job
var _by_ref: Dictionary = {} # clave (clase, ref_id) -> Job
var _by_staff: Dictionary = {} # id de empleado -> Job
var _next_id: int = 1


static func _key(kind: int, ref_id: int) -> Vector2i:
	return Vector2i(kind, ref_id)


## Añade la tarea; si ya existía una igual (misma clase y ref_id) solo actualiza su celda.
func add(kind: Job.Kind, level: int, ref_id: int, cell: Vector2i) -> Job:
	var key: Vector2i = _key(kind, ref_id)
	if _by_ref.has(key):
		var existing: Job = _by_ref[key]
		if existing.cell != cell or existing.level != level:
			existing.cell = cell
			existing.level = level
			jobs_changed.emit()
		return existing
	var job := Job.new()
	job.id = _next_id
	_next_id += 1
	job.kind = kind
	job.level = level
	job.ref_id = ref_id
	job.cell = cell
	_jobs[job.id] = job
	_by_ref[key] = job
	jobs_changed.emit()
	return job


## Quita la tarea (y su reserva) si existe.
func remove_ref(kind: Job.Kind, ref_id: int) -> void:
	var key: Vector2i = _key(kind, ref_id)
	if not _by_ref.has(key):
		return
	var job: Job = _by_ref[key]
	if job.reserved_by != 0:
		_by_staff.erase(job.reserved_by)
	_by_ref.erase(key)
	_jobs.erase(job.id)
	jobs_changed.emit()


## La tarea de esa clase y ref_id, o null.
func find(kind: Job.Kind, ref_id: int) -> Job:
	return _by_ref.get(_key(kind, ref_id), null)


func get_job(id: int) -> Job:
	return _jobs.get(id, null)


## Las tareas de esa clase, ordenadas por ref_id.
func get_jobs(kind: Job.Kind) -> Array[Job]:
	var result: Array[Job] = []
	for job: Job in _jobs.values():
		if job.kind == kind:
			result.append(job)
	result.sort_custom(func(a: Job, b: Job) -> bool: return a.ref_id < b.ref_id)
	return result


## Reserva la tarea para el empleado. Falla (sin cambiar nada) si el id de empleado no es válido,
## si la tarea ya no está en el tablón, si ya está reservada o si él ya tiene otra.
func reserve(job: Job, staff_id: int) -> bool:
	if job == null or staff_id <= 0 or _jobs.get(job.id) != job:
		return false
	if job.reserved_by != 0 or _by_staff.has(staff_id):
		return false
	job.reserved_by = staff_id
	_by_staff[staff_id] = job
	jobs_changed.emit()
	return true


## Suelta la reserva del empleado, si tiene.
func release_staff(staff_id: int) -> void:
	if not _by_staff.has(staff_id):
		return
	var job: Job = _by_staff[staff_id]
	job.reserved_by = 0
	_by_staff.erase(staff_id)
	jobs_changed.emit()


## La tarea que tiene reservada el empleado, o null.
func reserved_job_of(staff_id: int) -> Job:
	return _by_staff.get(staff_id, null)


func set_priority(job: Job, value: int) -> void:
	if job == null or job.priority == value:
		return
	job.priority = value
	jobs_changed.emit()


## true si hay alguna tarea libre (sin reservar) de esa clase y nivel. Es barata: sirve para no
## calcular rutas cuando no hay nada que coger.
func has_free(kind: Job.Kind, level: int) -> bool:
	for job: Job in _jobs.values():
		if job.kind == kind and job.level == level and job.reserved_by == 0:
			return true
	return false


## true si hay alguna tarea libre de esa clase en cualquier nivel.
func has_free_anywhere(kind: Job.Kind) -> bool:
	for job: Job in _jobs.values():
		if job.kind == kind and job.reserved_by == 0:
			return true
	return false


## Como `pick`, en cualquier nivel: `costs` es (x, y, nivel) -> coste (Pathfinder.route_costs).
func pick_anywhere(kind: Job.Kind, costs: Dictionary) -> Job:
	var best: Job = null
	var best_cost: float = 0.0
	for job in get_jobs(kind): # ya ordenadas por ref_id
		var key := Vector3i(job.cell.x, job.cell.y, job.level)
		if job.reserved_by != 0 or not costs.has(key):
			continue
		var cost: float = costs[key]
		if best == null or job.priority > best.priority \
				or (job.priority == best.priority and cost < best_cost):
			best = job
			best_cost = cost
	return best


## La tarea libre de esa clase y nivel cuya celda está en `costs` (celda -> coste, de
## Pathfinder.reachable_costs): mayor prioridad, luego menor coste, luego menor ref_id.
## Nunca desempata por Job.id (los ids se regeneran al cargar una partida).
func pick(kind: Job.Kind, level: int, costs: Dictionary) -> Job:
	var best: Job = null
	var best_cost: float = 0.0
	for job in get_jobs(kind): # ya ordenadas por ref_id
		if job.level != level or job.reserved_by != 0 or not costs.has(job.cell):
			continue
		var cost: float = costs[job.cell]
		if best == null or job.priority > best.priority \
				or (job.priority == best.priority and cost < best_cost):
			best = job
			best_cost = cost
	return best
