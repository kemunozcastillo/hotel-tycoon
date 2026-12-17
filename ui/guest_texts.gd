class_name GuestTexts
extends RefCounted
## Textos en español de los huéspedes y del estado del hotel. Funciones puras, para el panel del
## agente y la etiqueta de estado.


## Qué está haciendo el huésped, con los tiempos que importan al jugador.
static func state_text(guest: Guest) -> String:
	match guest.state:
		Guest.State.ARRIVING:
			return "Llega a la recepción"
		Guest.State.QUEUED:
			return "Espera su turno de check-in (lleva %d min)" % roundi(guest.waited_minutes)
		Guest.State.CHECKING_IN:
			return "Hace el check-in (quedan %d min)" % ceili(maxf(guest.timer_minutes, 0.0))
		Guest.State.WAITING_ROOM:
			return "Sin dormitorio libre: espera (paciencia %d de %d min)" % [
				roundi(guest.waited_minutes), roundi(GuestRegistry.PATIENCE_MINUTES)]
		Guest.State.GOING_TO_ROOM:
			return "Va a su dormitorio (habitación %d)" % guest.room_id
		Guest.State.STAYING:
			return "Alojado en la habitación %d (quedan %s)" % [guest.room_id, _duration_text(guest.timer_minutes)]
		Guest.State.LEAVING:
			return "Se marcha enfadado" if guest.left_unhappy else "Se marcha"
	return ""


## Texto del panel de un agente que es un huésped, con una línea más que explica por qué espera
## (`GuestRegistry.wait_reason`) si hay algo que explicar, otra con su visita al baño si está en ella
## y otra con su nota (`review`: la prevista, o la que dejó si ya la tiene en `guest.review`).
static func describe(guest: Guest, reason: GuestRegistry.WaitReason = GuestRegistry.WaitReason.NONE,
		review: GuestReview.Result = null, agent: Agent = null) -> String:
	var text: String = "Huésped %d\n%s" % [guest.id, state_text(guest)]
	var travel: String = travel_text(agent) if agent != null else ""
	if not travel.is_empty():
		text += "\n" + travel
	var bath: String = ReviewTexts.bath_phase_text(guest)
	if not bath.is_empty():
		text += "\n" + bath
	var why: String = wait_reason_text(guest, reason)
	if not why.is_empty():
		text += "\n" + why
	if review != null:
		text += "\n" + ReviewTexts.preview_text(review, guest.review != null)
	return text


## Qué hace el agente entre plantas, o "" si no está cambiando de planta: esperando el ascensor (y a
## qué planta va), dentro de él o en la escalera. Sirve para huéspedes, personal y agentes sueltos.
static func travel_text(agent: Agent) -> String:
	match agent.state:
		Agent.State.WAITING_ELEVATOR:
			var to_level: int = agent.path_levels[0] if not agent.path_levels.is_empty() else agent.destination_level
			return "Esperando el ascensor para ir %s" % FloorTexts.to_level_text(to_level)
		Agent.State.RIDING:
			return "En el ascensor"
	if agent.on_stairs:
		var to: int = agent.path_levels[0] if not agent.path_levels.is_empty() else agent.level
		return "Subiendo la escalera" if to > agent.stairs_from.z else "Bajando la escalera"
	return ""


## Aviso de huéspedes que llevan rato esperando el ascensor, o "".
static func elevator_warning(count: int) -> String:
	if count <= 0:
		return ""
	return "%d esperando el ascensor" % count


## Por qué está parado o esperando el huésped, o "" si no hay nada que explicar. Sin camino, yendo a
## su dormitorio o saliendo dice cuánto lleva bloqueado frente a lo que aguanta.
static func wait_reason_text(guest: Guest, reason: GuestRegistry.WaitReason) -> String:
	match reason:
		GuestRegistry.WaitReason.NO_PATH:
			if guest.state == Guest.State.GOING_TO_ROOM or guest.state == Guest.State.LEAVING:
				return "Bloqueado: no encuentra camino (%d de %d min)" % [
					floori(guest.blocked_minutes), roundi(GuestRegistry.BLOCKED_PATIENCE_MINUTES)]
			return "Bloqueado: no encuentra camino"
		GuestRegistry.WaitReason.DESK_UNSTAFFED:
			return "Nadie atiende el mostrador: hace falta un recepcionista en turno"
		GuestRegistry.WaitReason.NO_BEDROOMS:
			return "No hay ningún dormitorio operativo"
		GuestRegistry.WaitReason.ALL_OCCUPIED:
			return "Todos los dormitorios están ocupados"
		GuestRegistry.WaitReason.ALL_DIRTY:
			return "Los dormitorios libres están sucios: hace falta limpieza"
		GuestRegistry.WaitReason.UNREACHABLE:
			return "No puede llegar a ningún dormitorio libre"
		GuestRegistry.WaitReason.NO_BATHROOM:
			return "Tiene ganas de ir al baño: no hay ningún baño al que llegar"
		GuestRegistry.WaitReason.BATHROOMS_BUSY:
			return "Tiene ganas de ir al baño: los baños están ocupados"
	return ""


## "2 h 30 min" / "45 min".
static func _duration_text(minutes: float) -> String:
	var total: int = ceili(maxf(minutes, 0.0))
	if total >= 60:
		return "%d h %02d min" % [floori(total / 60.0), total % 60]
	return "%d min" % total


## Resumen del hotel para la etiqueta de estado. Si falta algo imprescindible para que lleguen
## huéspedes, lo avisa en lugar de mostrar contadores.
static func hotel_summary(guest_count: int, waiting: int, free_bedrooms: int, total_bedrooms: int,
		has_entrance: bool, has_reception: bool, reception_reachable: bool = true,
		dirty_bedrooms: int = 0) -> String:
	if not has_entrance:
		return "No hay ningún punto de llegada de huéspedes en el mapa"
	if not has_reception:
		return "Falta una recepción operativa (tipo Recepción, con puerta)"
	if not reception_reachable:
		return "Ninguna recepción es alcanzable desde la calle: construye una puerta al exterior"
	var summary: String = "Huéspedes %d  ·  En espera %d  ·  Dormitorios libres %d/%d" % [
		guest_count, waiting, free_bedrooms, total_bedrooms]
	if dirty_bedrooms > 0:
		summary += "  ·  %d %s" % [dirty_bedrooms, "sucio" if dirty_bedrooms == 1 else "sucios"]
	return summary


## Aviso de los huéspedes alojados que esperan con ganas de ir al baño: `no_bath` sin ningún baño
## al que llegar y `busy` con los baños ocupados. Con `no_baths_at_all` (hay dormitorios y ningún baño
## operativo) avisa aunque todavía nadie tenga ganas. "" si no hay nada que decir.
static func bath_warning(no_bath: int, busy: int, no_baths_at_all: bool = false) -> String:
	var lines := PackedStringArray()
	if no_baths_at_all and no_bath == 0:
		lines.append("Sin baños: los huéspedes alojados necesitarán uno")
	if no_bath > 0:
		lines.append("Faltan baños: %d %s sin poder ir" % [no_bath, "huésped" if no_bath == 1 else "huéspedes"])
	if busy > 0:
		lines.append("Baños ocupados: %d esperando" % busy)
	return "\n".join(lines)


## Aviso de las piezas que esperan en montones a que el operario las lleve al almacén, o "". Dice
## por qué esperan si el operario no puede llevarlas: no hay almacén operativo (`capacity` 0), el
## almacén está lleno (el operario solo recoge si hay sitio: `capacity` <= `stored`, las piezas ya
## guardadas) o no hay ningún operario en turno (`handymen_on_duty`), por ese orden.
static func piles_waiting_text(count: int, capacity: int = Inventory.UNLIMITED, stored: int = 0,
		handymen_on_duty: int = 1) -> String:
	if count <= 0:
		return ""
	var pieces: String = MoneyTexts.pieces_text(count)
	if capacity <= 0:
		return "%s esperando: falta un almacén operativo" % pieces
	if capacity <= stored:
		return "%s esperando: el almacén está lleno" % pieces
	if handymen_on_duty <= 0:
		return "%s esperando: no hay operario en turno" % pieces
	return "%s esperando al operario" % pieces
