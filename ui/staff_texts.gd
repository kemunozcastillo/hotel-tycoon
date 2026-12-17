class_name StaffTexts
extends RefCounted
## Textos en español del personal: estado, horas, próximo cambio de turno y aviso de cobertura.
## Funciones puras, para el panel del agente, el de la habitación y la etiqueta de estado.

const RECEPTIONIST_TYPE: StringName = &"receptionist"
const CLEANER_TYPE: StringName = &"cleaner"
const HANDYMAN_TYPE: StringName = &"handyman"
## Días que se miran hacia delante al buscar el próximo cambio de turno.
const SEARCH_DAYS: int = 7


## Qué hace el empleado ahora, según su tarea (mostrador, limpieza o transporte de montones).
static func state_text(member: StaffMember, registry: StaffRegistry) -> String:
	var is_desk: bool = member.job_kind == Job.Kind.DESK
	var is_clean: bool = member.job_kind == Job.Kind.CLEAN
	var is_haul: bool = member.job_kind == Job.Kind.HAUL
	match member.state:
		StaffMember.State.OFF_DUTY:
			if registry.is_on_shift(member):
				# Ya es su hora: aparece en el próximo tick si hay entrada.
				if not registry.has_entrance_for(member):
					return "No puede llegar: no hay entrada"
				return "Llega al hotel"
			var next: String = next_change_text(member, registry.get_clock())
			return "Fuera de turno (%s)" % (next.substr(0, 1).to_lower() + next.substr(1))
		StaffMember.State.ARRIVING:
			return "Llega al hotel"
		StaffMember.State.IDLE:
			return "Sin tarea"
		StaffMember.State.GOING_TO_JOB:
			if is_clean:
				return "Va a limpiar la habitación %d" % member.job_ref
			if is_haul:
				var carried_now: int = member.carried_items()
				if carried_now > 0: # junta otro montón en el mismo viaje
					return "Va a recoger otro montón (lleva %s)" % MoneyTexts.pieces_text(carried_now)
				return "Va a recoger un montón"
			return "Va al mostrador" if is_desk else "Va a su tarea"
		StaffMember.State.WORKING:
			if is_clean:
				# `work_minutes` son los minutos trabajados: faltan los que quedan hasta CLEAN_MINUTES,
				# redondeados hacia arriba y sin bajar de 0.
				var left: int = maxi(ceili(StaffRegistry.CLEAN_MINUTES - member.work_minutes), 0)
				return "Limpiando la habitación %d (%d min)" % [member.job_ref, left]
			# El operario trabaja dos veces: en el montón (con la tarea HAUL) y, ya sin tarea, en el
			# almacén con las piezas en la mano.
			if is_haul:
				return "Recoge piezas"
			if not member.has_job() and member.carried_items() > 0:
				return "Guarda piezas"
			return "Atendiendo el mostrador" if is_desk else "Trabajando"
		StaffMember.State.CARRYING:
			var carried: int = member.carried_items()
			if carried > 0:
				return "Lleva %s al almacén" % MoneyTexts.pieces_text(carried)
			return "Lleva piezas al almacén"
		StaffMember.State.LEAVING:
			return "Sale de turno"
	return ""


## Texto del panel de un agente que es un empleado.
static func describe(member: StaffMember, registry: StaffRegistry, rules: StaffRules) -> String:
	var type: StaffType = rules.get_type(member.type_id)
	var type_name: String = type.display_name if type != null else str(member.type_id)
	var text: String = "%s (%s)\n%s\n%s" % [
		member.name, type_name, state_text(member, registry), hours_text(member, rules)]
	# Fuera de turno el próximo turno ya va en el estado (salvo si ya es su hora y está llegando).
	if member.state != StaffMember.State.OFF_DUTY or registry.is_on_shift(member):
		text += "\n" + next_change_text(member, registry.get_clock())
	return text


## "40 h/sem (máx. 48)".
static func hours_text(member: StaffMember, rules: StaffRules) -> String:
	return "%d h/sem (máx. %d)" % [member.schedule.hours_per_week(), rules.max_hours_per_week]


## Fuera de turno: cuándo empieza el siguiente ("Entra el Mar a las 08:00"). En turno: cuándo
## acaba el actual ("Sale a las 16:00"). Mira hasta 7 días adelante.
static func next_change_text(member: StaffMember, clock: GameClock) -> String:
	var now: int = clock.total_hours()
	var on_now: bool = member.schedule.is_on_hour_index(now)
	for offset: int in range(1, SEARCH_DAYS * GameClock.HOURS_PER_DAY + 1):
		var index: int = now + offset
		if member.schedule.is_on_hour_index(index) != on_now:
			var hour: String = "%02d:00" % GameClock.hour_of_day(index)
			if on_now:
				return "Sale a las %s" % hour
			return "Entra el %s a las %s" % [ClockLabel.weekday_short(GameClock.weekday_of_hour(index)), hour]
	if on_now:
		return "Trabaja toda la semana"
	return "Sin horas asignadas"


## Aviso de que ahora no hay ningún recepcionista en el hotel, o "".
static func coverage_warning(state: GameState) -> String:
	return coverage_warning_of(state.staff)


## Lo mismo a partir del registro de personal (para el panel de personal).
static func coverage_warning_of(staff: StaffRegistry) -> String:
	if staff.count_on_duty(RECEPTIONIST_TYPE) == 0:
		return "Ahora no hay recepcionista en turno"
	return ""


## Qué hacer cuando no llega el dinero para contratar (`missing` es lo que falta, de
## `StaffRegistry.hire_shortfall`), o "" si no falta nada. Si hay piezas en el inventario o en
## montones (`has_sellable`) sugiere venderlas; si no, esperar a cobrar.
static func hire_funds_hint(missing: int, has_sellable: bool) -> String:
	if missing <= 0:
		return ""
	var hint: String = "Vende piezas del inventario o montones (I)" if has_sellable \
			else "Espera a cobrar las estancias"
	return "No llega el dinero (faltan %s). %s" % [MoneyTexts.format(missing), hint]


## Aviso de las piezas en montones del nivel (`GuestTexts.piles_waiting_text`) con el estado de la
## partida: capacidad del almacén, piezas guardadas y operarios en turno.
static func piles_waiting_text_of(state: GameState, level: int) -> String:
	return GuestTexts.piles_waiting_text(state.piles.total_items_on(level), state.inventory.get_capacity(),
			state.inventory.total_items(), state.staff.count_on_duty(HANDYMAN_TYPE))


## Como `piles_waiting_text_of`, con los montones de todas las plantas.
static func piles_waiting_text_all(state: GameState) -> String:
	return GuestTexts.piles_waiting_text(state.piles.total_items(), state.inventory.get_capacity(),
			state.inventory.total_items(), state.staff.count_on_duty(HANDYMAN_TYPE))


## Como `cleaning_warning`, con los dormitorios sucios de todas las plantas.
static func cleaning_warning_all(state: GameState) -> String:
	if not state.staff_rules.staff_required:
		return ""
	if state.guests.count_dirty_bedrooms_all() > 0 and state.staff.count_on_duty(CLEANER_TYPE) == 0:
		return "Sin limpieza en turno"
	return ""


## Aviso de que hay dormitorios sucios y ninguna limpiadora en turno, o "". Solo con personal exigido.
static func cleaning_warning(state: GameState, level: int) -> String:
	if not state.staff_rules.staff_required:
		return ""
	if state.guests.count_dirty_bedrooms(level) > 0 and state.staff.count_on_duty(CLEANER_TYPE) == 0:
		return "Sin limpieza en turno"
	return ""
