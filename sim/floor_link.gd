class_name FloorLink
extends RefCounted
## Un paso entre plantas que el buscador de rutas añade a los de la propia planta: subir o bajar una
## escalera (de su entrada a su salida o al revés) o viajar en un ascensor (de un rellano al de otra
## planta). Lo da `GridMap2D.get_links`; el coste según quién viaja, `Pathfinder.link_cost`.

enum Kind { STAIRS, ELEVATOR }

var kind: Kind = Kind.STAIRS
## Adónde lleva: (x, y, planta).
var to: Vector3i = Vector3i.ZERO
## El id del mueble (escalera) o del ascensor.
var ref_id: int = 0
## Solo ascensor: minutos previstos (espera y viaje, `Elevator.travel_estimate`).
var minutes: float = 0.0
## Solo ascensor: si es del personal.
var staff_only: bool = false


func _init(p_kind: Kind = Kind.STAIRS, p_to: Vector3i = Vector3i.ZERO, p_ref_id: int = 0) -> void:
	kind = p_kind
	to = p_to
	ref_id = p_ref_id
