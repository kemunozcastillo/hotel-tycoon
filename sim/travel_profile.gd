class_name TravelProfile
extends RefCounted
## Cómo se mueve un tipo de persona entre plantas: cuánto le cuesta la escalera (el huésped va con
## maleta) y si puede usar los ascensores del personal (montacargas). Lo guarda cada agente por su
## clase (`Agent.profile`); el buscador de rutas lo usa para el coste de los enlaces.

enum Kind { DEFAULT, GUEST, STAFF }

## Multiplicador del coste (y del tiempo) de subir o bajar una escalera.
var stairs_factor: float = 1.0
## Si puede usar los ascensores `staff_only`.
var staff: bool = true
## Si puede usar ascensores (no, si nadie lleva las cabinas: un AgentRegistry sin ElevatorSystem).
var elevators: bool = true


## El perfil de una clase. DEFAULT (los agentes de desarrollo) es como el personal.
static func of(kind: int) -> TravelProfile:
	var profile := TravelProfile.new()
	if kind == Kind.GUEST:
		profile.stairs_factor = 3.0
		profile.staff = false
	return profile


## El id de texto de una clase (para el guardado).
static func id_of(kind: int) -> String:
	match kind:
		Kind.GUEST:
			return "guest"
		Kind.STAFF:
			return "staff"
	return "default"


## La clase de un id de texto, o -1 si no existe.
static func kind_from_id(text: String) -> int:
	match text:
		"default":
			return Kind.DEFAULT
		"guest":
			return Kind.GUEST
		"staff":
			return Kind.STAFF
	return -1
