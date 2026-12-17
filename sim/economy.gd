class_name Economy
extends RefCounted
## El dinero que mueve el hotel mientras funciona: lo que pagan los huéspedes, el mantenimiento
## diario de las habitaciones y la venta de piezas del inventario y de los montones. (Lo que cuesta
## construir lo gestiona BuildCommands.)
##
## Pago de una estancia:
##   - Al hacer el check-in (cuando se le asigna dormitorio) se cobra el anticipo: la mitad del
##     precio, redondeada hacia abajo. El precio queda fijado en ese momento.
##   - Al terminar la estancia contento se cobra el resto.
##   - Si no la completa (pierde su habitación, no puede llegar a ella, o desaparece su agente) se
##     le devuelve el anticipo. Si luego recibe otro dormitorio, paga un anticipo nuevo.
##   - Un huésped que se marcha enfadado antes de tener habitación no ha pagado nada.
##
## Mantenimiento: al empezar cada día de juego se cobra la suma de `daily_upkeep` de cada habitación
## con tipo (también las no operativas, que no dejan de costar). Si el reloj salta varios días, se
## cobra cada uno y se archiva en su día.
##
## Con `EconomyRules.charges_enabled = false` nada de esto mueve dinero.

var _rules: EconomyRules
var _ledger: Ledger
var _inventory: Inventory
var _rooms: RoomRegistry
var _catalog: RoomTypeCatalog
var _grid: GridMap2D
var _clock: GameClock
var _piles: PiecePiles
var _guest_rules: GuestRules
var _last_day: int = 1


func _init(rules: EconomyRules, ledger: Ledger, inventory: Inventory, rooms: RoomRegistry,
		catalog: RoomTypeCatalog, grid: GridMap2D, guests: GuestRegistry, clock: GameClock,
		piles: PiecePiles = null, guest_rules: GuestRules = null) -> void:
	_rules = rules
	_ledger = ledger
	_inventory = inventory
	_rooms = rooms
	_catalog = catalog
	_grid = grid
	_clock = clock
	_piles = piles
	_guest_rules = guest_rules if guest_rules != null else GuestRules.disabled()
	_last_day = clock.get_day()
	guests.guest_checked_in.connect(_on_guest_checked_in)
	guests.guest_stay_completed.connect(_on_stay_completed)
	guests.guest_room_lost.connect(_on_room_lost)
	guests.guest_left.connect(_on_guest_left)


## Precio de una estancia en esa habitación: el del tipo más un extra por cada celda por encima del
## mínimo, el de su categoría de confort y, con las necesidades de los huéspedes activas, el de su
## baño privado. 0 si la habitación no tiene tipo o no se alquila.
func stay_price_of(room: Room) -> int:
	var type: RoomType = _catalog.get_type(room.type_id)
	if type == null:
		return 0
	var extra_cells: int = maxi(room.get_area() - type.min_area, 0)
	var price: int = type.stay_price + extra_cells * type.stay_price_per_extra_cell
	var level: RoomType.ComfortLevel = type.comfort_level_for(
			RoomComfort.of(room, type, _grid, _rooms, _guest_rules.needs_enabled))
	if level != null:
		price += level.stay_bonus
	if _guest_rules.needs_enabled and type.private_bath_bonus > 0 \
			and BathroomFinder.private_bath_of(room, _rooms) != null:
		price += type.private_bath_bonus
	return price


## Lo que cuesta ahora mismo un día de mantenimiento de todas las habitaciones y ascensores.
func daily_upkeep() -> int:
	var total: int = 0
	for level: int in _grid.get_levels():
		for room: Room in _rooms.get_rooms(level):
			var type: RoomType = _catalog.get_type(room.type_id)
			if type != null:
				total += type.daily_upkeep
	for elevator: Elevator in _grid.get_elevators():
		total += elevator.type.daily_upkeep * elevator.level_count()
	return total


## Cobra el mantenimiento de los días que hayan empezado desde la última vez.
func update() -> void:
	var day: int = _clock.get_day()
	while _last_day < day:
		_last_day += 1
		if _rules.charges_enabled:
			var upkeep: int = daily_upkeep()
			_ledger.record(Ledger.Category.UPKEEP, -upkeep, "Mantenimiento diario", _last_day)


## Vende piezas del inventario al valor de su estado. Devuelve el dinero recibido (0 y sin cambios
## si no hay tantas piezas).
func sell_stock(kind: int, condition: BuildItem.Condition, amount: int) -> int:
	if not _inventory.remove_stock(kind, condition, amount):
		return 0
	var income: int = _inventory.kinds.sale_value(kind, condition) * amount
	_ledger.record(Ledger.Category.SALE, income, "Venta del inventario: %s" % _inventory.kinds.describe_count(kind, amount))
	return income


## Vende todas las piezas de los montones al valor de su estado y lo anota como venta. Lo que
## llevan los operarios en la mano no se vende. Devuelve el dinero recibido (0 y sin movimiento si
## no hay montones).
func sell_piles() -> int:
	if _piles == null or _piles.total_items() == 0:
		return 0
	var all: PackedInt32Array = _piles.clear_all()
	var income: int = 0
	var parts := PackedStringArray()
	for kind in range(_inventory.kinds.count()):
		var amount_of_kind: int = 0
		for condition in range(BuildItem.CONDITION_COUNT):
			var amount: int = all[Inventory.stock_index(kind, condition as BuildItem.Condition)]
			income += _inventory.kinds.sale_value(kind, condition as BuildItem.Condition) * amount
			amount_of_kind += amount
		if amount_of_kind > 0:
			parts.append(_inventory.kinds.describe_count(kind, amount_of_kind))
	_ledger.record(Ledger.Category.SALE, income, "Venta de montones: %s" % ", ".join(parts))
	return income


# --- Pagos de las estancias -----------------------------------------------------------------

func _on_guest_checked_in(guest: Guest) -> void:
	if not _rules.charges_enabled:
		return
	var room: Room = _rooms.get_room(guest.room_id)
	if room == null:
		return
	guest.stay_price = stay_price_of(room)
	guest.deposit_paid = _rules.deposit_of(guest.stay_price)
	_ledger.record(Ledger.Category.STAY_DEPOSIT, guest.deposit_paid, "Anticipo del huésped %d" % guest.id)


func _on_stay_completed(guest: Guest) -> void:
	if not _rules.charges_enabled or (guest.deposit_paid <= 0 and guest.stay_price <= 0):
		return
	var rest: int = guest.stay_price - guest.deposit_paid
	var note: String = "Liquidación del huésped %d" % guest.id
	if _guest_rules.complaints_enabled and guest.review != null \
			and guest.review.score <= _guest_rules.complaint_max_score:
		# Queja: paga menos del resto (lo que paga, redondeado hacia abajo).
		var paid: int = rest * (100 - _guest_rules.complaint_discount_percent) / 100
		var discount: int = rest - paid
		rest = paid
		note += " (queja: −%d €)" % discount
	_ledger.record(Ledger.Category.STAY_FINAL, rest, note)


func _on_room_lost(guest: Guest) -> void:
	_refund_deposit(guest)


func _on_guest_left(guest: Guest) -> void:
	_refund_deposit(guest)


## Devuelve el anticipo si la estancia no llegó a completarse. No hace nada si ya se devolvió, ni si
## se fue antes de tiempo por no poder ir al baño (se queda el anticipo por lo que sí disfrutó).
func _refund_deposit(guest: Guest) -> void:
	if guest.deposit_paid <= 0 or guest.stay_completed or guest.left_early:
		return
	_ledger.record(Ledger.Category.DEPOSIT_REFUND, -guest.deposit_paid, "Devolución del anticipo del huésped %d" % guest.id)
	guest.deposit_paid = 0
	guest.stay_price = 0


# --- Guardado -----------------------------------------------------------------------------------

func serialize() -> Dictionary:
	return {"last_day": _last_day}


func restore(data: Dictionary, reader: SaveReader) -> void:
	_last_day = reader.read_int(data, "last_day", "economía", 1)
