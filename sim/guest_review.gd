class_name GuestReview
extends RefCounted
## La nota de 0 a 10 que deja un huésped al irse, con los motivos que la suben o la bajan (funciones
## puras). Las cifras vienen de GuestRules.
##
## Quien se va enfadado sin habitación pone siempre `left_no_room_score`. Los demás parten de
## `base_score` y suman o restan, en este orden: el nivel de confort del dormitorio, el baño privado,
## la espera hasta tener habitación, haber esperado a un baño, un baño lejos, no haber podido ir,
## cada habitación perdida, haber esperado mucho al ascensor y haber viajado en uno que suma (el
## panorámico). La nota se recorta a 0..10 y, si se fue antes de tiempo por no poder ir
## al baño, a `left_no_bath_max_score` como mucho.

enum Motive {
	COMFORT, ## Nivel de confort del dormitorio (Cómoda, Lujosa...).
	PRIVATE_BATH, ## Tenía baño propio.
	WAIT_MEDIUM, ## Esperó bastante hasta tener habitación.
	WAIT_LONG, ## Esperó mucho hasta tener habitación.
	BATH_QUEUE, ## Tuvo que esperar a que quedara libre un baño.
	BATH_FAR, ## El baño le quedaba lejos.
	BATH_DESPERATE, ## Pasó demasiado tiempo sin poder ir al baño.
	ROOM_LOST, ## Perdió la habitación (todas las veces en un solo motivo).
	LEFT_NO_ROOM, ## Se fue enfadado sin habitación.
	LEFT_NO_BATH, ## Se fue antes de tiempo por no poder ir al baño.
	ELEVATOR_WAIT, ## Esperó demasiado al ascensor (en total).
	ELEVATOR_BONUS, ## Viajó en un ascensor que suma (el panorámico).
}

## Id de texto de cada motivo, en el orden del enum (es lo que se guarda en la partida).
const MOTIVE_IDS: Array[StringName] = [
	&"comfort", &"private_bath", &"wait_medium", &"wait_long", &"bath_queue", &"bath_far",
	&"bath_desperate", &"room_lost", &"left_no_room", &"left_no_bath", &"elevator_wait", &"elevator_bonus",
]


## Un motivo de la nota.
class Item extends RefCounted:
	var motive: GuestReview.Motive = GuestReview.Motive.COMFORT
	## Lo que suma o resta a la nota.
	var points: int = 0
	## El nombre del nivel de confort (solo en COMFORT).
	var label: String = ""


## Una nota con sus motivos.
class Result extends RefCounted:
	var score: int = 0
	var items: Array[GuestReview.Item] = []


## Lo que se sabe del dormitorio al evaluar: el nivel de confort alcanzado y si tiene baño propio.
class Context extends RefCounted:
	## Índice del nivel en `RoomType.comfort_levels` (-1 = Básica).
	var comfort_index: int = -1
	var comfort_name: String = ""
	var private_bath: bool = false


## El motivo con ese id de texto, o -1 si no existe.
static func motive_from_id(id: StringName) -> int:
	return MOTIVE_IDS.find(id)


## La nota del huésped con lo que le ha pasado hasta ahora y su dormitorio (`context`).
static func evaluate(guest: Guest, context: GuestReview.Context, rules: GuestRules) -> GuestReview.Result:
	var result := GuestReview.Result.new()
	if guest.left_unhappy and not guest.left_early:
		result.score = rules.left_no_room_score
		_add(result, Motive.LEFT_NO_ROOM, 0, true)
		return result

	if context != null and context.comfort_index >= 0:
		var comfort: Item = _add(result, Motive.COMFORT, (context.comfort_index + 1) * rules.points(&"comfort_level"))
		if comfort != null:
			comfort.label = context.comfort_name
	if context != null and context.private_bath:
		_add(result, Motive.PRIVATE_BATH, rules.points(&"private_bath"))
	if guest.wait_total_minutes > rules.wait_long_minutes:
		_add(result, Motive.WAIT_LONG, rules.points(&"wait_long"))
	elif guest.wait_total_minutes > rules.wait_medium_minutes:
		_add(result, Motive.WAIT_MEDIUM, rules.points(&"wait_medium"))
	if guest.noted_bath_queue:
		_add(result, Motive.BATH_QUEUE, rules.points(&"bath_queue"))
	if guest.noted_bath_far:
		_add(result, Motive.BATH_FAR, rules.points(&"bath_far"))
	if guest.noted_bath_desperate:
		_add(result, Motive.BATH_DESPERATE, rules.points(&"bath_desperate"))
	if guest.rooms_lost > 0:
		_add(result, Motive.ROOM_LOST, guest.rooms_lost * rules.points(&"room_lost"))
	if guest.elevator_wait_minutes > rules.elevator_wait_minutes:
		_add(result, Motive.ELEVATOR_WAIT, rules.points(&"elevator_wait"))
	if guest.elevator_bonus > 0:
		_add(result, Motive.ELEVATOR_BONUS, guest.elevator_bonus)

	var score: int = rules.base_score
	for item: Item in result.items:
		score += item.points
	score = clampi(score, 0, 10)
	if guest.left_early:
		var capped: int = mini(score, rules.left_no_bath_max_score)
		_add(result, Motive.LEFT_NO_BATH, capped - score, true)
		score = capped
	result.score = score
	return result


## Lo que cuenta del dormitorio para la nota. Sin dormitorio (o sin tipo), un contexto vacío. El
## baño propio solo cuenta con las necesidades activas.
static func context_for(bedroom: Room, rooms: RoomRegistry, grid: GridMap2D, rules: GuestRules) -> GuestReview.Context:
	var context := GuestReview.Context.new()
	if bedroom == null:
		return context
	var type: RoomType = rooms.get_type_of(bedroom)
	if type != null:
		var level: RoomType.ComfortLevel = type.comfort_level_for(
				RoomComfort.of(bedroom, type, grid, rooms, rules.needs_enabled))
		if level != null:
			context.comfort_index = type.comfort_levels.find(level)
			context.comfort_name = level.name
	context.private_bath = rules.needs_enabled and BathroomFinder.private_bath_of(bedroom, rooms) != null
	return context


## Añade un motivo si suma o resta algo (o siempre, con `always`). Devuelve el motivo añadido o null.
static func _add(result: GuestReview.Result, motive: Motive, points: int, always: bool = false) -> GuestReview.Item:
	if points == 0 and not always:
		return null
	var item := Item.new()
	item.motive = motive
	item.points = points
	result.items.append(item)
	return item
