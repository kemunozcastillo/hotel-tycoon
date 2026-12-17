class_name ElevatorTexts
extends RefCounted
## Textos en español de los ascensores. Funciones puras.


## Por qué no se puede construir ahí (vacío si se puede).
static func problem_text(problem: ElevatorPlacement.Problem, type: ElevatorType) -> String:
	match problem:
		ElevatorPlacement.Problem.OUT_OF_BOUNDS:
			return "Fuera del mapa"
		ElevatorPlacement.Problem.NO_FLOOR:
			return "Hace falta suelo"
		ElevatorPlacement.Problem.OCCUPIED:
			return "Ocupado"
		ElevatorPlacement.Problem.PILE:
			return "Hay piezas en el suelo"
		ElevatorPlacement.Problem.LANDING_BLOCKED:
			return "El rellano está tapado"
		ElevatorPlacement.Problem.LOCKED:
			var stars: int = type.required_stars if type != null else 0
			return "Se desbloquea con %d estrella%s" % [stars, "" if stars == 1 else "s"]
	return ""


## Texto del botón de la barra: «Ascensor básico (300 €/planta)» o, bloqueado, «Ascensor rápido ★3».
static func button_text(type: ElevatorType, unlocked: bool) -> String:
	if not unlocked:
		return "%s ★%d" % [type.display_name, type.required_stars]
	return "%s (%s/planta)" % [type.display_name, MoneyTexts.format(type.price_per_level)]


## Lo que dice el panel de un ascensor: modelo, plantas que sirve, ocupación y quién espera.
static func describe(elevator: Elevator, elevators: ElevatorSystem) -> String:
	var text: String = elevator.type.display_name + ": "
	if elevator.min_level == elevator.max_level:
		text += "solo la %s (amplíalo a otra planta)" % FloorTexts.level_name(elevator.min_level).to_lower()
	else:
		text += "%s a %s" % [FloorTexts.level_name(elevator.min_level).to_lower(),
				FloorTexts.level_name(elevator.max_level).to_lower()]
	if elevator.type.staff_only:
		text += " · solo personal"
	var cabin: ElevatorCabin = elevators.cabin_of(elevator.id) if elevators != null else null
	var riders: int = cabin.riders.size() if cabin != null else 0
	text += "\nOcupación %d/%d" % [riders, elevator.type.capacity]
	var waiting: int = 0
	var where: Array[String] = []
	for level: int in elevator.levels():
		var count: int = elevators.waiting_at(elevator.id, level) if elevators != null else 0
		if count > 0:
			waiting += count
			where.append(FloorTexts.level_name(level).to_lower())
	if waiting > 0:
		text += " · esperan %d (%s)" % [waiting, ", ".join(where)]
	return text
