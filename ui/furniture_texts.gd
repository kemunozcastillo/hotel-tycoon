class_name FurnitureTexts
extends RefCounted
## Textos en español de la herramienta de muebles. Funciones puras.


## Por qué no se puede colocar el mueble ahí (vacío si se puede).
static func problem_text(problem: FurniturePlacement.Problem, type: FurnitureType) -> String:
	match problem:
		FurniturePlacement.Problem.NO_FLOOR:
			return "Hace falta suelo"
		FurniturePlacement.Problem.OUT_OF_BOUNDS:
			return "Fuera del mapa"
		FurniturePlacement.Problem.OCCUPIED:
			return "Ocupado"
		FurniturePlacement.Problem.PILE:
			return "Hay piezas en el suelo"
		FurniturePlacement.Problem.CROSSES_WALL:
			return "Cruza una pared"
		FurniturePlacement.Problem.SPOT_BLOCKED:
			return "No queda sitio para usarlo"
		FurniturePlacement.Problem.COVERS_SPOT:
			return "Tapa el acceso de otro mueble"
		FurniturePlacement.Problem.LOCKED:
			return locked_text(type.required_stars if type != null else 0)
		FurniturePlacement.Problem.NO_UPPER_LEVEL:
			return "No hay planta encima"
		FurniturePlacement.Problem.NO_UPPER_FLOOR:
			return "Falta suelo arriba"
		FurniturePlacement.Problem.EXIT_BLOCKED:
			return "La salida está tapada"
	return ""


## «Se desbloquea con ★★★».
static func locked_text(required_stars: int) -> String:
	return "Se desbloquea con %s" % stars_text(required_stars)


## Tantas estrellas llenas como `count`: «★★★».
static func stars_text(count: int) -> String:
	return "★".repeat(maxi(count, 0))


## Texto del botón de la barra: «Cama (60 €)».
static func button_text(type: FurnitureType) -> String:
	return "%s (%s)" % [type.display_name, MoneyTexts.format(type.price)]
