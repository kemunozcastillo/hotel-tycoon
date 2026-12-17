class_name StaffRegistry
extends RefCounted
## Gobierna al personal: contratar y despedir, entrar y salir de turno, y devengar y cobrar los
## sueldos. Cada empleado en el hotel usa un Agent como cuerpo (le ordena adónde ir y observa
## cuándo llega); fuera de turno no tiene agente. Todos los tiempos son minutos de juego, así que
## el reloj manda.
##
## Turnos: en cada tick, un empleado fuera de turno al que le toca trabajar aparece en una entrada
## válida (`valid[(id - 1) % n]`) y uno en turno al que se le acaba la hora suelta su tarea y camina
## a la entrada por la que llegó; al llegar desaparece su agente.
##
## Sueldos: el horario es el contrato. Al cumplirse cada hora del reloj, cada empleado que la tenía
## en su horario suma `hourly_wage`, haya estado o no en el hotel. Al empezar un día nuevo se
## cobra lo acumulado de todos en un solo movimiento, archivado en el día que acaba. Si el reloj
## salta varias horas de golpe, se devenga cada una en orden.
##
## Tareas: al principio de cada tick, si algo cambió, `JobSources` pone al día el tablón. Después,
## también solo si algo cambió (las tareas, los empleados o el mapa), `_assign_jobs` recorre a los
## empleados por id: cada uno que llega o está libre reserva la tarea libre de su clase con más
## prioridad y menor coste de ruta (`JobBoard.pick`) y va a su celda (GOING_TO_JOB); al llegar
## pasa a WORKING. Un recepcionista en un mostrador sin cola se cambia a otro con cola al que pueda
## llegar. Una limpiadora en la cama de un dormitorio sucio trabaja `CLEAN_MINUTES`, lo deja limpio
## y vuelve a IDLE. Si su tarea desaparece del tablón vuelve a IDLE. `_task_can_finish` dice si un
## empleado ocupado ya puede irse al acabar su turno (no a mitad de un check-in ni de una limpieza,
## ni con piezas en la mano).
##
## Operario: solo reserva un montón (`HAUL`) si alcanza un almacén operativo y queda sitio de verdad
## en el inventario (capacidad > piezas guardadas; los montones y lo que llevan los operarios ya
## cuentan como ocupado, así que `capacity_left` no sirve aquí). Va al montón, trabaja
## `PICKUP_MINUTES`, recoge hasta `CARRY_CAPACITY` piezas (las usadas primero) y suelta la tarea.
## Si aún le queda hueco en la mano y en el almacén (`_gather_limit`) y sigue en turno, junta otro
## montón libre a menos de `GATHER_RADIUS` de coste de ruta desde donde está (reserva su tarea y va
## con las piezas en la mano, GOING_TO_JOB) y así hasta llenar la mano o no tener ninguno cerca.
## Después pasa a CARRYING hacia la celda de almacén más cercana por coste. Al llegar, WORKING sin tarea
## (`PICKUP_MINUTES`): mete en el inventario lo que quepa y deja el resto en un montón en esa celda;
## como lo que sobra solo se vuelve a recoger cuando hay sitio, no hay viajes en bucle. Si mientras
## las lleva no queda ningún almacén alcanzable, o lo despiden, o su agente desaparece, deja lo que
## lleva en un montón donde está.
##
## Guardar y cargar: cada empleado guarda su tarea como clase y referencia (los ids de las tareas se
## regeneran) y lo que lleva en la mano; al cargar se rehace el tablón con `JobSources.sync` y se
## vuelven a reservar.

## Cuánto aguanta un empleado (o un despedido que sale) sin camino antes de desaparecer en el
## sitio. Provisional, como el de los huéspedes.
const BLOCKED_PATIENCE_MINUTES: float = 30.0
## Cuánto tarda la limpiadora en dejar limpio un dormitorio, una vez en su cama. Provisional.
const CLEAN_MINUTES: float = 20.0
## Cuántas piezas lleva el operario en cada viaje. Provisional.
const CARRY_CAPACITY: int = 10
## Cuánto tarda el operario en recoger un montón y en dejar las piezas en el almacén. Provisional.
const PICKUP_MINUTES: float = 1.0
## Hasta qué coste de ruta, desde el montón que acaba de recoger, va a por otro para juntarlo en el
## mismo viaje (los montones de un derribo quedan juntos). Provisional.
const GATHER_RADIUS: float = 6.0
## Cuántas horas puede ir la última hora devengada por detrás del reloj en una partida guardada. La
## partida siempre guarda las dos al día (cada tick devenga antes de nada); un atraso mayor cobraría
## de golpe muchas horas de sueldo al cargar, así que `restore` lo rechaza.
const MAX_RESTORED_HOURS_BEHIND: int = GameClock.HOURS_PER_DAY
## Celda imposible: "no hay salida".
const NO_CELL: Vector2i = Vector2i(-1, -1)
## Celda y planta que devuelven las búsquedas cuando no hay ninguna.
const NO_SPOT: Vector3i = Vector3i(-1, -1, -9999)
## Se contrató a un empleado.
signal staff_hired(member: StaffMember)
## Se despidió a un empleado (ya no está en el registro; su agente puede seguir saliendo).
signal staff_fired(member: StaffMember)
## Un empleado cambió de estado.
signal staff_state_changed(member: StaffMember)
## No se pudo contratar (motivo en español).
signal hire_failed(reason: String)
## Se rechazó un cambio de horario porque superaba los límites (motivo en español).
signal schedule_rejected(staff_id: int, reason: String)

var _grid: GridMap2D
var _agents: AgentRegistry
var _rooms: RoomRegistry
var _entrances: EntrancePoints
var _guests: GuestRegistry
var _jobs: JobBoard
var _job_sources: JobSources
var _clock: GameClock
var _staff_rules: StaffRules
var _economy_rules: EconomyRules
var _ledger: Ledger
var _level: int = 0
## Para el operario (los pone `set_hauling`; sin ellos no reserva montones).
var _piles: PiecePiles
var _inventory: Inventory
var _storage: StorageCapacity

var _members: Dictionary = {} # id -> StaffMember
var _by_agent: Dictionary = {} # id del agente -> id del empleado
## Agentes de empleados despedidos que salen andando: id del agente -> celda de salida. Ya no son
## empleados (sin tarea ni sueldo); desaparecen al llegar.
var _departing: Dictionary = {}
var _departing_blocked: Dictionary = {} # id del agente -> minutos sin camino
var _next_id: int = 1
## Última hora absoluta del reloj ya devengada.
var _last_hour_index: int = 0
## Hay que repartir tareas: cambiaron las tareas, el estado de algún empleado o el mapa
## (`_assign_revision` es la última revisión del mapa vista).
var _assign_dirty: bool = true
var _assign_revision: int = -1


func _init(grid: GridMap2D, agents: AgentRegistry, rooms: RoomRegistry, entrances: EntrancePoints,
		guests: GuestRegistry, jobs: JobBoard, job_sources: JobSources, clock: GameClock,
		staff_rules: StaffRules, economy_rules: EconomyRules, ledger: Ledger, level: int = 0) -> void:
	_grid = grid
	_agents = agents
	_rooms = rooms
	_entrances = entrances
	_guests = guests
	_jobs = jobs
	_job_sources = job_sources
	_clock = clock
	_staff_rules = staff_rules
	_economy_rules = economy_rules
	_ledger = ledger
	_level = level
	_last_hour_index = clock.total_hours()
	agents.agent_removed.connect(_on_agent_removed)
	jobs.jobs_changed.connect(_mark_assign_dirty)


## Lo que necesita el operario: los montones, el inventario al que lleva las piezas y la capacidad
## de los almacenes (sus celdas son los destinos). Un cambio en el inventario o en la capacidad
## puede dejar sitio para un montón, así que pide repartir tareas.
func set_hauling(piles: PiecePiles, inventory: Inventory, storage: StorageCapacity) -> void:
	_piles = piles
	_inventory = inventory
	_storage = storage
	inventory.stock_changed.connect(_mark_assign_dirty)
	storage.capacity_changed.connect(_on_capacity_changed)


## Da por devengadas las horas hasta la actual del reloj. Hay que llamarla tras poner el reloj a
## mano: si retrocede, sin ella no se devengaría nada hasta volver a la hora de antes.
func sync_clock() -> void:
	_last_hour_index = _clock.total_hours()


# --- Consultas -----------------------------------------------------------------------------

## Todos los empleados, ordenados por id.
func get_members() -> Array[StaffMember]:
	var result: Array[StaffMember] = []
	for member: StaffMember in _members.values():
		result.append(member)
	result.sort_custom(func(a: StaffMember, b: StaffMember) -> bool: return a.id < b.id)
	return result


func get_member(id: int) -> StaffMember:
	return _members.get(id) as StaffMember


## El empleado que usa ese agente como cuerpo, o null.
func get_member_by_agent(agent_id: int) -> StaffMember:
	return _members.get(_by_agent.get(agent_id, 0)) as StaffMember


## true si el agente es de un empleado, también de uno despedido que aún sale andando.
func is_staff_agent(agent_id: int) -> bool:
	return _by_agent.has(agent_id) or _departing.has(agent_id)


## Empleados de ese tipo que están en el hotel trabajando o disponibles (no cuenta a los que
## están fuera ni a los que se van).
func count_on_duty(type_id: StringName) -> int:
	var count: int = 0
	for member: StaffMember in _members.values():
		if member.type_id == type_id and member.state != StaffMember.State.OFF_DUTY \
				and member.state != StaffMember.State.LEAVING:
			count += 1
	return count


## true si la hora actual del reloj está en su horario.
func is_on_shift(member: StaffMember) -> bool:
	return member.schedule.is_on_hour_index(_clock.total_hours())


## Piezas que llevan en la mano todos los operarios (van camino del almacén y ya ocupan sitio).
func carried_items() -> int:
	var total: int = 0
	for member: StaffMember in _members.values():
		total += _carried_count(member)
	return total


## El reloj del juego (para los textos de horarios).
func get_clock() -> GameClock:
	return _clock


## Las reglas del personal (tipos, colores, límites de horas).
func get_rules() -> StaffRules:
	return _staff_rules


## true si hay algún punto de llegada válido por el que el empleado pueda entrar al hotel.
func has_entrance_for(member: StaffMember) -> bool:
	return not _entrances.get_valid(member.level).is_empty()


## El empleado que tiene reservada la tarea `DESK` de esa recepción (puede ir aún de camino), o
## null si no hay tarea o nadie la tiene.
func receptionist_at(reception_id: int) -> StaffMember:
	var job: Job = _jobs.find(Job.Kind.DESK, reception_id)
	if job == null or job.reserved_by == 0:
		return null
	return get_member(job.reserved_by)


## true si la recepción está atendida: quien tiene su tarea `DESK` está WORKING y quieto en el
## mostrador. Fuera de turno solo cuenta para terminar el check-in que tiene a medias, así que no
## empieza otro y puede irse.
func is_desk_staffed(reception_id: int) -> bool:
	var member: StaffMember = receptionist_at(reception_id)
	if member == null or member.state != StaffMember.State.WORKING:
		return false
	var agent: Agent = _agents.get_agent(member.agent_id)
	var job: Job = _jobs.find(Job.Kind.DESK, reception_id)
	if agent == null or agent.state != Agent.State.IDLE or agent.get_cell() != job.cell:
		return false
	return is_on_shift(member) or _guests.is_checking_in_at(reception_id)


## Cuánto dinero falta para contratar a uno de ese tipo (0 si llega, si contratar no cuesta o si el
## tipo no existe).
func hire_shortfall(type_id: StringName) -> int:
	var type: StaffType = _staff_rules.get_type(type_id)
	if type == null or not _economy_rules.charges_enabled or _ledger.can_afford(type.hire_cost):
		return 0
	return type.hire_cost - _ledger.balance


# --- Comandos ------------------------------------------------------------------------------

## Contrata a un empleado del tipo con su horario por defecto y cobra su coste. Devuelve null (y
## emite `hire_failed`) si el tipo no existe o no hay saldo. Si le toca trabajar ya, aparece enseguida.
func hire(type_id: StringName) -> StaffMember:
	var type: StaffType = _staff_rules.get_type(type_id)
	if type == null:
		hire_failed.emit("No existe el tipo de empleado «%s»" % type_id)
		return null
	if _economy_rules.charges_enabled and not _ledger.can_afford(type.hire_cost):
		hire_failed.emit("Hacen falta %d €" % type.hire_cost)
		return null
	var member := StaffMember.new(_next_id, type.id, _staff_rules.name_for(_next_id),
			StaffSchedule.from_type(type), _level)
	_next_id += 1
	if _economy_rules.charges_enabled:
		_ledger.record(Ledger.Category.HIRING, -type.hire_cost, "Contratación de %s" % member.name)
	_members[member.id] = member
	staff_hired.emit(member)
	if is_on_shift(member):
		_try_arrive(member)
	return member


## Despide al empleado: cobra ya su sueldo acumulado, suelta su tarea, deja en un montón lo que
## llevara en la mano y deja de ser empleado. Su agente, si lo tiene, sale andando hasta una entrada
## (o desaparece en el sitio si no puede).
func fire(staff_id: int) -> bool:
	var member: StaffMember = get_member(staff_id)
	if member == null:
		return false
	if _economy_rules.charges_enabled:
		_ledger.record(Ledger.Category.WAGES, -member.accrued_wages, "Sueldo de %s (despido)" % member.name)
	member.accrued_wages = 0
	_release_job(member)
	_drop_carried_at_body(member) # lo que lleve en la mano (operario) queda en el suelo
	_members.erase(member.id)
	var agent_id: int = member.agent_id
	member.agent_id = 0
	member.has_target = false
	if agent_id != 0:
		_by_agent.erase(agent_id)
		_start_departing(agent_id, member.level, member.entrance_cell)
	staff_fired.emit(member)
	return true


## Activa o desactiva las horas [from_hour, to_hour) de un día de su horario. Si el horario
## resultante supera los límites, emite `schedule_rejected` y devuelve false sin cambiar nada.
func set_hours(staff_id: int, weekday: int, from_hour: int, to_hour: int, on: bool) -> bool:
	var member: StaffMember = get_member(staff_id)
	if member == null or weekday < 0 or weekday >= StaffSchedule.DAYS:
		return false
	var schedule: StaffSchedule = member.schedule.copy()
	schedule.set_range(weekday, from_hour, to_hour, on)
	return _apply_schedule(member, schedule)


## Copia el horario de un día a todos los demás, con las mismas reglas que `set_hours`.
func copy_day_to_all(staff_id: int, weekday: int) -> bool:
	var member: StaffMember = get_member(staff_id)
	if member == null or weekday < 0 or weekday >= StaffSchedule.DAYS:
		return false
	var schedule: StaffSchedule = member.schedule.copy()
	schedule.copy_day_to_all(weekday)
	return _apply_schedule(member, schedule)


func _apply_schedule(member: StaffMember, schedule: StaffSchedule) -> bool:
	var reason: String = schedule.violation(_staff_rules.max_hours_per_day, _staff_rules.max_hours_per_week)
	if reason != "":
		schedule_rejected.emit(member.id, reason)
		return false
	member.schedule = schedule
	return true


# --- Avance --------------------------------------------------------------------------------

## Devenga las horas cumplidas y avanza a los empleados con los minutos de juego transcurridos.
func tick(game_minutes: float) -> void:
	_accrue_wages()
	if game_minutes <= 0.0:
		return
	if _job_sources.is_dirty():
		_job_sources.sync_all()
	for member: StaffMember in get_members():
		_update_member(member, game_minutes)
	_update_departing(game_minutes)
	# Lo que cambió durante el avance (una limpieza terminada) llega al tablón antes del reparto,
	# para que nadie reserve la tarea de un dormitorio que ya está limpio.
	if _job_sources.is_dirty():
		_job_sources.sync_all()
	_assign_jobs()


func _update_member(member: StaffMember, game_minutes: float) -> void:
	var on_shift: bool = is_on_shift(member)
	if member.state == StaffMember.State.OFF_DUTY:
		if on_shift:
			_try_arrive(member)
		return
	var agent: Agent = _agents.get_agent(member.agent_id)
	if agent == null: # no debería pasar: `_on_agent_removed` ya lo saca del hotel
		_go_off_duty(member)
		return
	member.blocked_minutes = member.blocked_minutes + game_minutes if agent.state == Agent.State.BLOCKED else 0.0
	match member.state:
		StaffMember.State.ARRIVING, StaffMember.State.IDLE:
			if not on_shift:
				_start_leaving(member)
			elif member.state == StaffMember.State.ARRIVING and agent.state == Agent.State.IDLE:
				# Sin tarea todavía: se queda donde llegó. `_assign_jobs` le dará una si la hay.
				_set_state(member, StaffMember.State.IDLE)
		StaffMember.State.GOING_TO_JOB:
			if not on_shift and _carried_count(member) > 0:
				# Iba a juntar otro montón: deja de juntar y entrega lo que lleva antes de irse.
				_release_job(member)
				_carry_to_storage(member, agent)
			elif not on_shift and _task_can_finish(member):
				_start_leaving(member)
			else:
				_follow_job(member, agent)
		StaffMember.State.WORKING, StaffMember.State.CARRYING:
			if not on_shift and _task_can_finish(member):
				_start_leaving(member)
			elif member.state == StaffMember.State.CARRYING:
				_follow_carry(member, agent)
			elif _carried_count(member) > 0 and not member.has_job(): # WORKING sin tarea: entrega en el almacén
				_work_delivering(member, agent, game_minutes)
			else:
				_follow_job(member, agent)
				if member.state == StaffMember.State.WORKING and member.job_kind == Job.Kind.CLEAN:
					_work_cleaning(member, game_minutes)
				elif member.state == StaffMember.State.WORKING and member.job_kind == Job.Kind.HAUL:
					_work_pickup(member, agent, game_minutes)
		StaffMember.State.LEAVING:
			if on_shift:
				_resume_shift(member)
			elif _is_at_target(member, agent) or member.blocked_minutes >= BLOCKED_PATIENCE_MINUTES:
				_go_off_duty(member)


## Sigue la tarea de un empleado que va a ella o la está haciendo: si desapareció del tablón vuelve
## a IDLE; si su celda cambió, o se paró lejos de ella, vuelve a ir; al llegar pasa a WORKING. Si
## no puede llegar en `BLOCKED_PATIENCE_MINUTES`, la suelta.
func _follow_job(member: StaffMember, agent: Agent) -> void:
	var job: Job = _current_job(member)
	if job == null:
		_drop_job(member)
		return
	if not member.has_target or member.target_cell != job.cell or member.target_level != job.level:
		_go_to_job(member, job) # la habitación cambió de forma y la tarea se movió
		return
	if agent.state != Agent.State.IDLE:
		if member.blocked_minutes >= BLOCKED_PATIENCE_MINUTES:
			_drop_job(member)
		return
	if agent.get_cell() == job.cell and agent.level == job.level:
		_set_state(member, StaffMember.State.WORKING)
	else:
		_go_to_job(member, job) # se paró lejos de su tarea (alguien lo movió): vuelve


## La tarea reservada del empleado si sigue en el tablón y es la que él cree tener; si no, null.
func _current_job(member: StaffMember) -> Job:
	var job: Job = _jobs.reserved_job_of(member.id)
	if job == null or job.kind != member.job_kind or job.ref_id != member.job_ref:
		return null
	return job


## Reparte tareas, solo si algo cambió desde la última vez: los que llegan o están libres cogen
## la mejor tarea libre de su clase, y un recepcionista en un mostrador sin cola se cambia a uno
## con cola. Recorre a los empleados por id para que el reparto sea siempre el mismo.
func _assign_jobs() -> void:
	if _grid.revision != _assign_revision:
		_assign_revision = _grid.revision
		_assign_dirty = true
	if not _assign_dirty:
		return
	_assign_dirty = false # lo que cambie durante el reparto lo marca otra vez: un repaso más
	for member: StaffMember in get_members():
		match member.state:
			StaffMember.State.ARRIVING, StaffMember.State.IDLE:
				# Fuera de turno no se coge tarea nueva (acaba de soltar la suya y se va en el
				# próximo avance).
				if is_on_shift(member):
					_try_take_job(member)
			StaffMember.State.WORKING:
				if member.job_kind == Job.Kind.DESK:
					_try_switch_desk(member)


## Reserva la tarea libre de su clase con más prioridad y menor coste de ruta desde su celda y va
## a ella. Sin ninguna alcanzable no hace nada.
func _try_take_job(member: StaffMember) -> void:
	var job: Job = _pick_from_agent(member, _job_kind_of(member))
	if job != null:
		_take_job(member, job)


## Los mostradores van por demanda: un recepcionista en un mostrador sin nadie esperando (ni
## check-in en curso) se cambia a un mostrador libre con cola (prioridad 1) al que pueda llegar.
func _try_switch_desk(member: StaffMember) -> void:
	if _guests.get_line_length(member.job_ref) > 0 or _guests.is_checking_in_at(member.job_ref):
		return
	var job: Job = _pick_from_agent(member, Job.Kind.DESK)
	if job == null or job.priority < 1:
		return
	_release_job(member)
	_take_job(member, job)


## `JobBoard.pick` con los costes de ruta desde la celda del agente del empleado, o null.
func _pick_from_agent(member: StaffMember, kind: int) -> Job:
	var agent: Agent = _agents.get_agent(member.agent_id)
	if agent == null or kind < 0 or not _jobs.has_free_anywhere(kind as Job.Kind):
		return null # sin tarea libre no hace falta calcular las rutas
	var costs: Dictionary = Pathfinder.route_costs(_grid, agent.get_spot(), _staff_profile())
	if kind == Job.Kind.HAUL:
		if not _can_haul(costs):
			return null
		# Un montón en una celda que no se pisa (el que deja al derribarse el almacén bajo sus pies en
		# un mapa sin terreno, por ejemplo) no se puede recoger: `find_path` no va a celdas no
		# pisables, así que lo soltaría en el acto y lo volvería a reservar en cada tick. Queda ahí
		# (se ve y se puede vender) hasta que su celda vuelva a pisarse. De `costs` solo la celda de
		# origen puede no pisarse.
		if not _grid.is_walkable(agent.get_cell(), agent.level):
			costs.erase(agent.get_spot())
	return _jobs.pick_anywhere(kind as Job.Kind, costs)


## Cómo viaja el personal (la escalera a paso normal; puede usar el montacargas). Sin quien lleve las
## cabinas, sin ascensores.
func _staff_profile() -> TravelProfile:
	var profile: TravelProfile = TravelProfile.of(TravelProfile.Kind.STAFF)
	profile.elevators = not _agents.ride_requested.is_null()
	return profile


## La clase de tarea de su tipo de empleado, o -1 si el tipo ya no existe.
func _job_kind_of(member: StaffMember) -> int:
	var type: StaffType = _staff_rules.get_type(member.type_id)
	return type.job if type != null else -1


## Reserva la tarea y manda al empleado a su celda. Devuelve false (sin hacer nada) si no la puede
## reservar.
func _take_job(member: StaffMember, job: Job) -> bool:
	if not _jobs.reserve(job, member.id):
		return false
	member.job_kind = job.kind
	member.job_ref = job.ref_id
	member.work_minutes = 0.0
	_go_to_job(member, job)
	return true


## Va a la celda de su tarea (GOING_TO_JOB); sin camino la suelta.
func _go_to_job(member: StaffMember, job: Job) -> void:
	member.blocked_minutes = 0.0
	if not _send(member, job.cell, job.level):
		_drop_job(member)
		return
	_set_state(member, StaffMember.State.GOING_TO_JOB)


## Suelta la tarea y se queda quieto donde está, libre (IDLE) para la siguiente. Un operario que
## iba a juntar otro montón con piezas en la mano no se queda con ellas: las lleva al almacén.
func _drop_job(member: StaffMember) -> void:
	_release_job(member)
	if _carried_count(member) > 0:
		var agent: Agent = _agents.get_agent(member.agent_id)
		if agent != null:
			_carry_to_storage(member, agent)
			return
	member.has_target = false
	member.blocked_minutes = 0.0
	_agents.stop(member.agent_id)
	_set_state(member, StaffMember.State.IDLE)


## Limpia: suma el tiempo trabajado en la cama y, al llegar a `CLEAN_MINUTES`, deja el dormitorio
## limpio, suelta la tarea y queda libre (o, si ya acabó su turno, se va).
func _work_cleaning(member: StaffMember, game_minutes: float) -> void:
	member.work_minutes += game_minutes
	if member.work_minutes < CLEAN_MINUTES:
		return
	_guests.cleanliness.mark_clean(member.job_ref)
	_after_task(member)


## Terminó lo que hacía: queda libre (IDLE) o, si ya acabó su turno, se va.
func _after_task(member: StaffMember) -> void:
	if is_on_shift(member):
		_drop_job(member)
	else:
		_start_leaving(member)


## true si el empleado, con una tarea (yendo a ella, WORKING o CARRYING), ya puede dejarla para
## irse: un recepcionista no se va a mitad de un check-in en su recepción, tampoco si lo apartaron
## del mostrador y está volviendo; una limpiadora no deja una limpieza empezada, tampoco si la
## apartaron de la cama y está volviendo; un operario no se va con piezas en la mano (mientras las
## lleva o las deja en el almacén), pero sí puede dejar un montón que aún no ha recogido.
func _task_can_finish(member: StaffMember) -> bool:
	if _carried_count(member) > 0:
		return false
	var working: bool = member.state == StaffMember.State.WORKING
	var going: bool = member.state == StaffMember.State.GOING_TO_JOB
	if member.job_kind == Job.Kind.DESK and (working or going):
		return not _guests.is_checking_in_at(member.job_ref)
	if member.job_kind == Job.Kind.CLEAN:
		return not (working or (going and member.work_minutes > 0.0))
	return true


func _is_at_target(member: StaffMember, agent: Agent) -> bool:
	return member.has_target and agent.state == Agent.State.IDLE and agent.get_cell() == member.target_cell \
			and agent.level == member.target_level


# --- Operario ------------------------------------------------------------------------------

## Puede reservar un montón: queda sitio de verdad en el inventario (capacidad > piezas guardadas;
## lo que está en camino no cuenta aquí, porque es justo lo que va a entrar) y alcanza (`costs`)
## alguna celda de un almacén operativo de cualquier planta (`costs`: (x, y, nivel) -> coste).
func _can_haul(costs: Dictionary) -> bool:
	if _inventory == null or _storage == null:
		return false
	if _inventory.get_capacity() <= _inventory.total_items():
		return false
	for spot: Vector3i in _storage_spots():
		if costs.has(spot):
			return true
	return false


## Las celdas (x, y, nivel) de los almacenes operativos de todas las plantas, de abajo arriba.
func _storage_spots() -> Array[Vector3i]:
	var spots: Array[Vector3i] = []
	if _storage == null:
		return spots
	for level: int in _grid.get_levels():
		for room: Room in _rooms.get_rooms(level):
			if _storage.capacity_of(room) > 0:
				for cell: Vector2i in room.cells:
					spots.append(Vector3i(cell.x, cell.y, level))
	return spots


func _is_storage_cell(level: int, cell: Vector2i) -> bool:
	if _storage == null:
		return false
	var room: Room = _rooms.get_room_at(cell, level)
	return room != null and _storage.capacity_of(room) > 0


## La celda (x, y, nivel) de almacén operativo más cercana por coste de ruta desde `from` (a igual
## coste, la de menor planta, fila y columna), o NO_SPOT si no se alcanza ninguna.
func _nearest_storage_spot(from: Vector3i) -> Vector3i:
	var spots: Array[Vector3i] = _storage_spots()
	if spots.is_empty():
		return NO_SPOT
	var costs: Dictionary = Pathfinder.route_costs(_grid, from, _staff_profile())
	var best: Vector3i = NO_SPOT
	var best_cost: float = 0.0
	for spot: Vector3i in spots:
		if not costs.has(spot):
			continue
		var cost: float = costs[spot]
		if best == NO_SPOT or cost < best_cost or (cost == best_cost \
				and [spot.z, spot.y, spot.x] < [best.z, best.y, best.x]):
			best = spot
			best_cost = cost
	return best


## Recoge el montón: tras `PICKUP_MINUTES` en su celda saca piezas (las usadas primero) y suelta la
## tarea (lo que quede del montón se puede volver a reservar). Del primer montón del viaje saca hasta
## `CARRY_CAPACITY`; de los que junta después, solo hasta `_gather_limit`. Luego junta otro montón
## cercano (`_try_gather`) o, si no, lleva lo que tiene al almacén.
func _work_pickup(member: StaffMember, agent: Agent, game_minutes: float) -> void:
	member.work_minutes += game_minutes
	if member.work_minutes < PICKUP_MINUTES:
		return
	var carried: int = _carried_count(member)
	var wanted: int = CARRY_CAPACITY if carried == 0 else _gather_limit(member) - carried
	var taken: PackedInt32Array = _piles.take(PiecePiles.cell_of(member.job_ref), PiecePiles.level_of(member.job_ref), maxi(wanted, 0))
	_release_job(member)
	if carried == 0 and _sum(taken) == 0:
		_after_task(member)
		return
	if carried == 0:
		member.carrying = taken
	else:
		for slot in range(taken.size()):
			member.carrying[slot] += taken[slot]
	if not _try_gather(member, agent):
		_carry_to_storage(member, agent)


## Cuántas piezas puede llevar el operario en la mano para que todas quepan al llegar al almacén:
## `CARRY_CAPACITY` o menos si no queda tanto sitio (capacidad - guardadas - lo que llevan los demás).
func _gather_limit(member: StaffMember) -> int:
	var others: int = carried_items() - _carried_count(member)
	return mini(CARRY_CAPACITY, _inventory.get_capacity() - _inventory.total_items() - others)


## Con hueco en la mano y en el almacén, y en turno, reserva el montón libre más cercano a menos de
## `GATHER_RADIUS` (sin contar la celda en la que está, cuyo montón acaba de recoger) y va a por él.
## Devuelve false si no junta ninguno.
func _try_gather(member: StaffMember, agent: Agent) -> bool:
	if not is_on_shift(member) or _carried_count(member) >= _gather_limit(member):
		return false
	var from: Vector3i = agent.get_spot()
	var costs: Dictionary = Pathfinder.route_costs(_grid, from, _staff_profile())
	if not _can_haul(costs):
		return false
	var near: Dictionary = {}
	for spot: Vector3i in costs:
		if spot != from and float(costs[spot]) <= GATHER_RADIUS:
			near[spot] = costs[spot]
	var job: Job = _jobs.pick_anywhere(Job.Kind.HAUL, near)
	return job != null and _take_job(member, job)


## Lleva lo que tiene en la mano a la celda de almacén más cercana (CARRYING). Si no alcanza
## ninguna, lo deja en un montón donde está y termina.
func _carry_to_storage(member: StaffMember, agent: Agent) -> void:
	member.work_minutes = 0.0
	member.blocked_minutes = 0.0
	var target: Vector3i = _nearest_storage_spot(agent.get_spot())
	if target == NO_SPOT or not _send(member, Vector2i(target.x, target.y), target.z):
		_drop_carried(member, agent.get_cell(), agent.level)
		_after_task(member)
		return
	_set_state(member, StaffMember.State.CARRYING)


## Mientras lleva piezas: si su almacén dejó de serlo o el camino se cortó, busca otro (o las deja);
## al llegar, pasa a WORKING para entregarlas.
func _follow_carry(member: StaffMember, agent: Agent) -> void:
	if not member.has_target or agent.state == Agent.State.BLOCKED \
			or not _is_storage_cell(member.target_level, member.target_cell):
		_carry_to_storage(member, agent)
		return
	if agent.state != Agent.State.IDLE:
		return
	if agent.get_cell() == member.target_cell and agent.level == member.target_level:
		member.work_minutes = 0.0
		_set_state(member, StaffMember.State.WORKING)
	else:
		_carry_to_storage(member, agent) # se paró lejos (alguien lo movió): vuelve


## Entrega en el almacén: tras `PICKUP_MINUTES` en la celda, mete lo que quepa en el inventario y
## deja el resto en un montón allí. Si ya no está en un almacén, vuelve a llevarlo.
func _work_delivering(member: StaffMember, agent: Agent, game_minutes: float) -> void:
	if not member.has_target or agent.state != Agent.State.IDLE or agent.get_cell() != member.target_cell \
			or agent.level != member.target_level or not _is_storage_cell(member.target_level, member.target_cell):
		_carry_to_storage(member, agent)
		return
	member.work_minutes += game_minutes
	if member.work_minutes < PICKUP_MINUTES:
		return
	_deliver(member, member.target_cell, member.target_level)
	_after_task(member)


## Mete en el inventario lo que lleva hasta llenar la capacidad (las usadas primero, como al
## recogerlas) y deja el resto en un montón en `cell`. Lo que lleva ya ocupaba sitio, así que solo
## cuenta lo guardado de verdad.
func _deliver(member: StaffMember, cell: Vector2i, level: int) -> void:
	var carried: PackedInt32Array = member.carrying
	member.carrying = PackedInt32Array()
	var room_left: int = maxi(_inventory.get_capacity() - _inventory.total_items(), 0)
	for condition: BuildItem.Condition in [BuildItem.Condition.USED, BuildItem.Condition.NEW]:
		for kind in range(_inventory.kinds.count()):
			var amount: int = carried[Inventory.stock_index(kind, condition)]
			var stored: int = mini(amount, room_left)
			room_left -= stored
			_inventory.add(kind, condition, stored)
			_piles.add(cell, level, kind, condition, amount - stored)


## Deja todo lo que lleva en un montón en `cell` de `level` (no se pierde nada).
func _drop_carried(member: StaffMember, cell: Vector2i, level: int) -> void:
	var carried: PackedInt32Array = member.carrying
	member.carrying = PackedInt32Array()
	if _sum(carried) == 0:
		return
	for kind in range(_inventory.kinds.count()):
		for condition in range(BuildItem.CONDITION_COUNT):
			var amount: int = carried[Inventory.stock_index(kind, condition as BuildItem.Condition)]
			_piles.add(cell, level, kind, condition as BuildItem.Condition, amount)


## Deja lo que lleva donde está su agente (o, si ya no tiene, en la entrada por la que llegó).
func _drop_carried_at_body(member: StaffMember) -> void:
	if _carried_count(member) == 0:
		return
	var agent: Agent = _agents.get_agent(member.agent_id)
	if agent != null:
		_drop_carried(member, agent.get_cell(), agent.level)
	else:
		_drop_carried(member, member.entrance_cell, member.level)


func _carried_count(member: StaffMember) -> int:
	return member.carried_items()


static func _sum(counts: PackedInt32Array) -> int:
	var total: int = 0
	for amount: int in counts:
		total += amount
	return total


func _on_capacity_changed(_capacity: int) -> void:
	_assign_dirty = true


# --- Entrar y salir de turno ---------------------------------------------------------------

## Aparece en una entrada válida con un agente que no pasea. Sin entrada válida sigue fuera.
func _try_arrive(member: StaffMember) -> bool:
	var valid: Array[Vector2i] = _entrances.get_valid(member.level)
	if valid.is_empty():
		return false
	var cell: Vector2i = valid[(member.id - 1) % valid.size()]
	var agent: Agent = _agents.spawn(cell, member.level)
	if agent == null:
		return false
	agent.wanders = false
	agent.profile = TravelProfile.Kind.STAFF
	member.agent_id = agent.id
	_by_agent[agent.id] = member.id
	member.entrance_cell = cell
	member.has_target = false
	member.blocked_minutes = 0.0
	_set_state(member, StaffMember.State.ARRIVING)
	return true


## Se acabó su turno: suelta la tarea y camina a la entrada por la que llegó (u otra válida). Sin
## entrada válida, o sin camino, desaparece en el sitio.
func _start_leaving(member: StaffMember) -> void:
	_release_job(member)
	member.blocked_minutes = 0.0
	var exit: Vector2i = _exit_cell(member.level, member.entrance_cell)
	if exit == NO_CELL or not _send(member, exit, member.level):
		_go_off_duty(member)
		return
	_set_state(member, StaffMember.State.LEAVING)


## Volvió a ser su hora antes de llegar a la salida: se queda, como si acabara de llegar.
func _resume_shift(member: StaffMember) -> void:
	_agents.stop(member.agent_id)
	member.has_target = false
	member.blocked_minutes = 0.0
	_set_state(member, StaffMember.State.ARRIVING)


## Sale del hotel: suelta la tarea, pierde el agente (si aún existe, se quita) y pasa a OFF_DUTY.
func _go_off_duty(member: StaffMember) -> void:
	_release_job(member)
	_drop_carried_at_body(member)
	var agent_id: int = member.agent_id
	# Se olvida el agente antes de quitarlo, para que `_on_agent_removed` no lo trate otra vez.
	member.agent_id = 0
	member.has_target = false
	member.blocked_minutes = 0.0
	if agent_id != 0:
		_by_agent.erase(agent_id)
		if _agents.get_agent(agent_id) != null:
			_agents.remove(agent_id)
	_set_state(member, StaffMember.State.OFF_DUTY)


## La entrada preferida si sigue siendo válida; si no, la primera válida; NO_CELL si no hay.
func _exit_cell(level: int, preferred: Vector2i) -> Vector2i:
	var valid: Array[Vector2i] = _entrances.get_valid(level)
	if valid.is_empty():
		return NO_CELL
	return preferred if valid.has(preferred) else valid[0]


# --- Despedidos que salen ------------------------------------------------------------------

## El agente de un despedido camina a una entrada; si no puede, desaparece ya.
func _start_departing(agent_id: int, level: int, preferred: Vector2i) -> void:
	var exit: Vector2i = _exit_cell(level, preferred)
	if exit == NO_CELL or not _agents.set_destination(agent_id, exit, level):
		_agents.remove(agent_id)
		return
	_departing[agent_id] = exit
	_departing_blocked[agent_id] = 0.0


func _update_departing(game_minutes: float) -> void:
	var agent_ids: Array = _departing.keys()
	agent_ids.sort() # por id: el orden no depende de cómo se cargó la partida
	for agent_id: int in agent_ids:
		var agent: Agent = _agents.get_agent(agent_id)
		if agent == null:
			_forget_departing(agent_id)
			continue
		var blocked: float = float(_departing_blocked[agent_id]) + game_minutes if agent.state == Agent.State.BLOCKED else 0.0
		_departing_blocked[agent_id] = blocked
		var exit: Vector2i = _departing[agent_id]
		if (agent.state == Agent.State.IDLE and agent.get_cell() == exit) or blocked >= BLOCKED_PATIENCE_MINUTES:
			_forget_departing(agent_id)
			_agents.remove(agent_id)


func _forget_departing(agent_id: int) -> void:
	_departing.erase(agent_id)
	_departing_blocked.erase(agent_id)


## Alguien quitó un agente desde fuera: si era de un empleado, este sale del hotel (OFF_DUTY) y
## suelta su tarea; si era de un despedido, se olvida.
func _on_agent_removed(agent: Agent) -> void:
	if _departing.has(agent.id):
		_forget_departing(agent.id)
		return
	var member: StaffMember = get_member_by_agent(agent.id)
	if member != null:
		# El agente ya no está en el registro: lo que llevaba queda donde estaba.
		_drop_carried(member, agent.get_cell(), agent.level)
		_go_off_duty(member)


# --- Sueldos -------------------------------------------------------------------------------

## Devenga, en orden, cada hora absoluta alcanzada desde la última vez. Al empezar un día se
## cobra antes lo acumulado del día que acaba.
func _accrue_wages() -> void:
	var now: int = _clock.total_hours()
	while _last_hour_index < now:
		_last_hour_index += 1
		var hour: int = _last_hour_index
		if hour % GameClock.HOURS_PER_DAY == 0:
			_pay_day(floori(hour / float(GameClock.HOURS_PER_DAY)))
		for member: StaffMember in get_members():
			if member.schedule.is_on_hour_index(hour):
				member.accrued_wages += _hourly_wage_of(member)


## Cobra lo acumulado de todos en un solo movimiento archivado en `day` y lo pone a 0. Sin cobros
## (`charges_enabled = false`) solo lo pone a 0.
func _pay_day(day: int) -> void:
	var total: int = 0
	for member: StaffMember in get_members():
		total += member.accrued_wages
		member.accrued_wages = 0
	if _economy_rules.charges_enabled:
		_ledger.record(Ledger.Category.WAGES, -total, "Sueldos del día %d" % day, day)


func _hourly_wage_of(member: StaffMember) -> int:
	var type: StaffType = _staff_rules.get_type(member.type_id)
	return type.hourly_wage if type != null else 0


# --- Guardar y cargar ----------------------------------------------------------------------

## Los empleados (cada tarea como clase y referencia), los despedidos que aún salen andando, el
## siguiente id, la última hora devengada y si hay un reparto de tareas pendiente. El tablón no se
## guarda: se rehace al cargar.
func serialize() -> Dictionary:
	var rows: Array = []
	for member: StaffMember in get_members():
		var carrying: Array = []
		for amount: int in member.carrying:
			carrying.append(amount)
		rows.append({
			"id": member.id, "type_id": str(member.type_id), "name": member.name,
			"schedule": member.schedule.serialize(), "state": member.state, "level": member.level,
			"agent_id": member.agent_id, "job_kind": member.job_kind, "job_ref": member.job_ref,
			"entrance_cell": SaveReader.vec2i_data(member.entrance_cell),
			"target_cell": SaveReader.vec2i_data(member.target_cell), "target_level": member.target_level,
			"has_target": member.has_target,
			"work_minutes": SaveReader.float_data(member.work_minutes),
			"blocked_minutes": SaveReader.float_data(member.blocked_minutes),
			"accrued_wages": member.accrued_wages, "carrying": carrying,
		})
	var departing: Array = []
	var agent_ids: Array = _departing.keys()
	agent_ids.sort()
	for agent_id: int in agent_ids:
		departing.append({
			"agent_id": agent_id, "exit": SaveReader.vec2i_data(_departing[agent_id]),
			"blocked_minutes": SaveReader.float_data(float(_departing_blocked.get(agent_id, 0.0))),
		})
	return {
		"members": rows, "departing": departing, "next_id": _next_id,
		"last_hour_index": _last_hour_index, "assign_pending": _is_assign_pending(),
	}


## Sustituye al personal por el guardado (el reloj, el mapa, las habitaciones, los dormitorios
## sucios, los montones, los agentes y los huéspedes ya deben estar restaurados). No emite señales
## propias: se usa sobre un estado recién creado. Un tipo de empleado que ya no existe es un error,
## porque sin él no puede trabajar. Al final rehace el tablón (con las tareas de los dormitorios
## sucios y de los montones) y vuelve a reservar la tarea de cada empleado.
func restore(data: Dictionary, reader: SaveReader) -> void:
	_members.clear()
	_by_agent.clear()
	_departing.clear()
	_departing_blocked.clear()
	var rows: Array = reader.read_array(data, "members", "personal")
	for i in range(rows.size()):
		var where: String = "personal.members[%d]" % i
		var row: Dictionary = reader.as_dict(rows[i], where)
		if row.is_empty():
			continue
		var member: StaffMember = _restore_member(row, reader, where)
		if member == null:
			continue
		_members[member.id] = member
		if member.agent_id != 0:
			_by_agent[member.agent_id] = member.id
	var departing: Array = reader.read_array(data, "departing", "personal")
	for i in range(departing.size()):
		var where: String = "personal.departing[%d]" % i
		var row: Dictionary = reader.as_dict(departing[i], where)
		if row.is_empty():
			continue
		var agent_id: int = reader.read_int(row, "agent_id", where, 1)
		var exit: Vector2i = reader.read_vec2i(row, "exit", where)
		var blocked: float = reader.read_float(row, "blocked_minutes", where, 0.0)
		if _agents.get_agent(agent_id) == null:
			reader.fail("%s: su agente %d no existe" % [where, agent_id])
		elif _is_agent_taken(agent_id):
			reader.fail("%s: el agente %d ya es de otra persona" % [where, agent_id])
		else:
			_departing[agent_id] = exit
			_departing_blocked[agent_id] = blocked
	_next_id = reader.read_int(data, "next_id", "personal", 1)
	for id: int in _members.keys():
		_next_id = maxi(_next_id, id + 1)
	_last_hour_index = reader.read_int(data, "last_hour_index", "personal", 0)
	# El reloj ya está restaurado: no se puede haber devengado una hora que aún no ha llegado.
	if _last_hour_index > _clock.total_hours():
		reader.fail("personal: 'last_hour_index' (%d) va por delante del reloj (%d)"
				% [_last_hour_index, _clock.total_hours()])
	elif _clock.total_hours() - _last_hour_index > MAX_RESTORED_HOURS_BEHIND:
		reader.fail("personal: 'last_hour_index' (%d) va más de %d h por detrás del reloj (%d)"
				% [_last_hour_index, MAX_RESTORED_HOURS_BEHIND, _clock.total_hours()])
	var assign_pending: bool = reader.read_bool(data, "assign_pending", "personal")
	if not reader.is_ok():
		return
	_restore_jobs(reader)
	# Después de rehacer el tablón, que al emitir `jobs_changed` marca el reparto como pendiente.
	_assign_dirty = assign_pending
	_assign_revision = _grid.revision


## Un empleado guardado, o null (con el error anotado) si no se puede usar.
func _restore_member(row: Dictionary, reader: SaveReader, where: String) -> StaffMember:
	var id: int = reader.read_int(row, "id", where, 1)
	if _members.has(id):
		reader.fail("%s: el id %d está repetido" % [where, id])
		return null
	var type_id := StringName(reader.read_string(row, "type_id", where))
	var type: StaffType = _staff_rules.get_type(type_id)
	if type == null:
		reader.fail("%s: el tipo de empleado '%s' no existe" % [where, str(type_id)])
		return null
	var level: int = reader.read_int(row, "level", where, -64, 64)
	if not _grid.has_level(level):
		reader.fail("%s: el nivel %d no existe" % [where, level])
		return null
	var schedule: StaffSchedule = StaffSchedule.restore(row.get("schedule"), reader, where + ".schedule")
	var member := StaffMember.new(id, type_id, reader.read_string(row, "name", where), schedule, level)
	member.state = reader.read_enum(row, "state", where, StaffMember.State.size()) as StaffMember.State
	member.agent_id = reader.read_int(row, "agent_id", where, 0)
	member.job_kind = reader.read_int(row, "job_kind", where, -1, Job.Kind.size() - 1)
	# La clave de un montón del sótano es negativa (PiecePiles.key).
	member.job_ref = reader.read_int(row, "job_ref", where)
	member.entrance_cell = reader.read_vec2i(row, "entrance_cell", where)
	member.target_cell = reader.read_vec2i(row, "target_cell", where)
	member.target_level = reader.read_int(row, "target_level", where, -64, 64)
	member.has_target = reader.read_bool(row, "has_target", where)
	member.work_minutes = reader.read_float(row, "work_minutes", where, 0.0)
	member.blocked_minutes = reader.read_float(row, "blocked_minutes", where, 0.0)
	member.accrued_wages = reader.read_int(row, "accrued_wages", where, 0)
	var carrying: Array = reader.read_array(row, "carrying", where)
	# `carrying` está vacío o tiene una cifra por tipo de pieza de la paleta del archivo y por estado,
	# como el inventario (`PieceKinds.remap_counts`).
	if not carrying.is_empty():
		member.carrying = _inventory.kinds.remap_counts(carrying, reader, where + ".carrying")
	var carried: int = _sum(member.carrying)
	if carried == 0:
		member.carrying = PackedInt32Array() # todo a cero es no llevar nada
		if PieceKinds.has_pieces(carrying) and not member.has_job() and (member.state == StaffMember.State.CARRYING
				or member.state == StaffMember.State.WORKING):
			# Solo llevaba piezas de tipos que ya no existen (se perdieron con un aviso): ya no tiene
			# nada que entregar, así que queda libre.
			member.state = StaffMember.State.IDLE
			member.has_target = false
			member.work_minutes = 0.0
	# Solo el operario lleva piezas, y solo mientras las lleva (CARRYING, sin tarea: la soltó al
	# recogerlas), las entrega (WORKING sin tarea) o junta otro montón (GOING_TO_JOB o WORKING con la
	# tarea de ese montón).
	if member.state == StaffMember.State.CARRYING and carried == 0:
		reader.fail("%s: lleva piezas al almacén sin llevar ninguna" % where)
	if carried > 0:
		if type.job != Job.Kind.HAUL:
			reader.fail("%s: solo el operario lleva piezas" % where)
		var gathering: bool = member.job_kind >= 0
		var can_carry: bool = member.state == StaffMember.State.WORKING \
				or (member.state == StaffMember.State.CARRYING and not gathering) \
				or (member.state == StaffMember.State.GOING_TO_JOB and gathering)
		if not can_carry:
			reader.fail("%s: lleva piezas en un estado en que no puede llevarlas (%d)" % [where, member.state])
		if member.state == StaffMember.State.CARRYING and gathering:
			reader.fail("%s: llevando piezas al almacén no puede tener tarea" % where)
		if carried > CARRY_CAPACITY:
			reader.fail("%s: lleva %d piezas y en la mano caben %d" % [where, carried, CARRY_CAPACITY])
	if member.job_kind >= 0 and member.job_kind != type.job:
		reader.fail("%s: su tarea no es de las que hace su puesto (%s)" % [where, type.display_name])
	if member.job_kind >= 0 and (member.state == StaffMember.State.OFF_DUTY \
			or member.state == StaffMember.State.LEAVING):
		reader.fail("%s: fuera de turno o saliendo no puede tener tarea" % where)
	# Fuera del hotel no tiene cuerpo; dentro, su agente existe y no es de nadie más.
	if member.state == StaffMember.State.OFF_DUTY:
		if member.agent_id != 0:
			reader.fail("%s: fuera de turno no puede tener agente" % where)
	elif _agents.get_agent(member.agent_id) == null:
		reader.fail("%s: su agente %d no existe" % [where, member.agent_id])
	elif _is_agent_taken(member.agent_id):
		reader.fail("%s: el agente %d ya es de otra persona" % [where, member.agent_id])
	return member


## true si el agente ya es el cuerpo de un empleado, de un despedido que sale o de un huésped.
func _is_agent_taken(agent_id: int) -> bool:
	return _by_agent.has(agent_id) or _departing.has(agent_id) or _guests.get_guest_by_agent(agent_id) != null


## Rehace el tablón con el estado ya cargado y vuelve a reservar, por id de empleado, la tarea que
## cada uno tenía (la prioridad y la celda las pone `sync` como en la partida original). Si su
## tarea ya no sale en el tablón (se guardó con el tablón sin poner al día, por ejemplo justo tras
## derribar la recepción), la sigue teniendo anotada sin reserva y el primer tick la suelta, como
## habría pasado en la partida original.
func _restore_jobs(reader: SaveReader) -> void:
	_job_sources.sync_all()
	for member: StaffMember in get_members():
		if member.job_kind < 0:
			continue
		var job: Job = _jobs.find(member.job_kind as Job.Kind, member.job_ref)
		if job == null:
			continue
		if not _jobs.reserve(job, member.id):
			reader.fail("personal: la tarea de %s (%d) ya la tiene otro empleado" % [member.name, member.id])


## Hay un reparto de tareas pendiente para el próximo tick: lo pidió algún cambio, cambió el mapa o
## el tablón está por poner al día (y al ponerlo al día puede cambiar y pedir un reparto). Es lo que
## se guarda, porque al cargar el tablón ya se rehace al día.
func _is_assign_pending() -> bool:
	return _assign_dirty or _assign_revision != _grid.revision or _job_sources.is_dirty()


# --- Utilidades ----------------------------------------------------------------------------

## Suelta la tarea reservada del empleado (si tiene) en el tablón y en el propio empleado.
func _release_job(member: StaffMember) -> void:
	_jobs.release_staff(member.id)
	member.job_kind = -1
	member.job_ref = 0
	member.work_minutes = 0.0


## Manda al agente del empleado a una celda de una planta y la recuerda como su objetivo. Devuelve
## false si no hay camino.
func _send(member: StaffMember, cell: Vector2i, level: int) -> bool:
	member.target_cell = cell
	member.target_level = level
	member.has_target = true
	return _agents.set_destination(member.agent_id, cell, level)


func _set_state(member: StaffMember, new_state: StaffMember.State) -> void:
	if member.state == new_state:
		return
	member.state = new_state
	_assign_dirty = true
	staff_state_changed.emit(member)


func _mark_assign_dirty() -> void:
	_assign_dirty = true
