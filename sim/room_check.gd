class_name RoomCheck
extends RefCounted
## Resultado de comprobar UN requisito de un tipo de habitación contra una habitación concreta.

enum Kind { MIN_AREA, MAX_AREA, MIN_SHORT_SIDE, MIN_DOORS, COMPLETE_FLOOR, REQUIRED_FURNITURE }

var kind: Kind
var passed: bool
## Valor que tiene la habitación (celdas, lado, puertas, o celdas sin suelo).
var actual: int
## Valor exigido: el mínimo, el máximo, o 0 celdas sin suelo.
var required: int
## Solo en REQUIRED_FURNITURE: el tipo de mueble, su nombre y cuántos hay en la habitación (`actual`
## son los utilizables).
var furniture_id: StringName = &""
var furniture_name: String = ""
var furniture_feminine: bool = false
var present: int = 0
## Solo en REQUIRED_FURNITURE incumplido: algún mueble de ese tipo tiene el lado del cliente
## alcanzable pero no la celda del empleado (un mostrador al que no se llega por detrás).
var staff_side_blocked: bool = false


func _init(p_kind: Kind, p_passed: bool, p_actual: int, p_required: int) -> void:
	kind = p_kind
	passed = p_passed
	actual = p_actual
	required = p_required
