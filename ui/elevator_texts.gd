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
