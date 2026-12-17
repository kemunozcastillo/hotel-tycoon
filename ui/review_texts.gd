class_name ReviewTexts
extends RefCounted
## Textos en español de las notas de los huéspedes, la reputación del hotel y las visitas al baño.
## Funciones puras, para el botón de reputación, el panel de opiniones y el panel del huésped.

## Signo menos tipográfico (el de los motivos que restan).
const MINUS: String = "−"


## "7".
static func score_text(score: int) -> String:
	return str(score)


## "Reputación 7,4" o, sin notas todavía, "Reputación 5,0 (inicial)".
static func reputation_text(value: float, initial: bool) -> String:
	var text: String = "Reputación %s" % _decimal(value)
	if initial:
		text += " (inicial)"
	return text


## Qué es un motivo, sin puntos: "Baño lejos", "Habitación Lujosa"...
static func motive_name(motive: GuestReview.Motive, label: String = "") -> String:
	match motive:
		GuestReview.Motive.COMFORT:
			return "Habitación %s" % label
		GuestReview.Motive.PRIVATE_BATH:
			return "Baño propio"
		GuestReview.Motive.WAIT_MEDIUM:
			return "Esperó para tener habitación"
		GuestReview.Motive.WAIT_LONG:
			return "Esperó mucho para tener habitación"
		GuestReview.Motive.BATH_QUEUE:
			return "Tuvo que esperar al baño"
		GuestReview.Motive.BATH_FAR:
			return "Baño lejos"
		GuestReview.Motive.BATH_DESPERATE:
			return "No pudo ir al baño"
		GuestReview.Motive.ROOM_LOST:
			return "Perdió la habitación"
		GuestReview.Motive.LEFT_NO_ROOM:
			return "Se fue sin habitación"
		GuestReview.Motive.LEFT_NO_BATH:
			return "Se fue antes por no tener baño"
		GuestReview.Motive.ELEVATOR_WAIT:
			return "Esperó al ascensor"
		GuestReview.Motive.ELEVATOR_BONUS:
			return "Subió en el ascensor panorámico"
	return ""


## Un motivo con lo que suma o resta: "Baño lejos −1". Los de irse se dicen sin puntos.
static func motive_text(item: GuestReview.Item) -> String:
	var name: String = motive_name(item.motive, item.label)
	if item.motive == GuestReview.Motive.LEFT_NO_ROOM or item.motive == GuestReview.Motive.LEFT_NO_BATH:
		return name
	return "%s %s" % [name, signed(item.points)]


## "+2", "−1", "0".
static func signed(points: int) -> String:
	if points > 0:
		return "+%d" % points
	if points < 0:
		return "%s%d" % [MINUS, -points]
	return "0"


## Los motivos de una nota separados por comas.
static func motives_text(result: GuestReview.Result) -> String:
	var parts := PackedStringArray()
	for item: GuestReview.Item in result.items:
		parts.append(motive_text(item))
	return ", ".join(parts)


## "Nota prevista: 6 (Esperó para tener habitación −1)" o, ya puesta, "Nota: 3 (...)".
static func preview_text(result: GuestReview.Result, final: bool) -> String:
	var text: String = "%s: %s" % ["Nota" if final else "Nota prevista", score_text(result.score)]
	if not result.items.is_empty():
		text += " (%s)" % motives_text(result)
	return text


## Una línea del panel de opiniones: "Huésped 12 · 9 · Habitación Lujosa +2, Baño propio +1".
static func review_line(entry: Reputation.Entry) -> String:
	var text: String = "Huésped %d · %s" % [entry.guest_id, score_text(entry.result.score)]
	if not entry.result.items.is_empty():
		text += " · " + motives_text(entry.result)
	return text


## Una fila del resumen de motivos (`Reputation.motive_summary`): "Baño lejos ×5 (−5)".
static func summary_line(row: Dictionary) -> String:
	return "%s ×%d (%s)" % [motive_name(int(row["motive"]) as GuestReview.Motive, String(row["label"])),
			int(row["count"]), signed(int(row["points"]))]


## Cómo afecta la reputación a las llegadas (`Reputation.arrival_factor`).
static func arrivals_text(factor: float) -> String:
	if factor < 0.95:
		return "Llegan huéspedes más a menudo"
	if factor > 1.05:
		return "Llegan menos huéspedes"
	return "Llegan huéspedes como siempre"


## Qué hace un huésped alojado en su visita al baño, o "" si no está de visita (la espera con ganas
## la explica `GuestTexts.wait_reason_text`).
static func bath_phase_text(guest: Guest) -> String:
	match guest.bath_phase:
		Guest.BathPhase.GOING:
			return "Va al baño"
		Guest.BathPhase.TOILET:
			return "En el baño"
		Guest.BathPhase.SINK:
			return "Lavándose las manos"
	return ""


## Un decimal con coma: "7,4".
static func _decimal(value: float) -> String:
	return ("%.1f" % value).replace(".", ",")
