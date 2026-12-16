extends TestCase
## Pruebas de los textos de huéspedes y del resumen del hotel.


func _guest(state: Guest.State) -> Guest:
	var guest := Guest.new(7, 70, 0)
	guest.state = state
	return guest


func test_state_text_for_every_state() -> void:
	var guest: Guest = _guest(Guest.State.ARRIVING)
	assert_eq(GuestTexts.state_text(guest), "Llega a la recepción")

	guest = _guest(Guest.State.QUEUED)
	guest.waited_minutes = 4.4
	assert_eq(GuestTexts.state_text(guest), "Espera su turno de check-in (lleva 4 min)")

	guest = _guest(Guest.State.CHECKING_IN)
	guest.timer_minutes = 1.2
	assert_eq(GuestTexts.state_text(guest), "Hace el check-in (quedan 2 min)")

	guest = _guest(Guest.State.WAITING_ROOM)
	guest.waited_minutes = 25.0
	assert_eq(GuestTexts.state_text(guest), "Sin dormitorio libre: espera (paciencia 25 de 60 min)")

	guest = _guest(Guest.State.GOING_TO_ROOM)
	guest.room_id = 12
	assert_eq(GuestTexts.state_text(guest), "Va a su dormitorio (habitación 12)")

	guest = _guest(Guest.State.STAYING)
	guest.room_id = 12
	guest.timer_minutes = 150.0
	assert_eq(GuestTexts.state_text(guest), "Alojado en la habitación 12 (quedan 2 h 30 min)")
	guest.timer_minutes = 45.2
	assert_eq(GuestTexts.state_text(guest), "Alojado en la habitación 12 (quedan 46 min)")

	guest = _guest(Guest.State.LEAVING)
	assert_eq(GuestTexts.state_text(guest), "Se marcha")
	guest.left_unhappy = true
	assert_eq(GuestTexts.state_text(guest), "Se marcha enfadado")


func test_describe_includes_the_guest_id() -> void:
	var guest: Guest = _guest(Guest.State.ARRIVING)
	assert_eq(GuestTexts.describe(guest), "Huésped 7\nLlega a la recepción")


func test_describe_adds_why_the_guest_waits() -> void:
	var guest: Guest = _guest(Guest.State.QUEUED)
	assert_eq(GuestTexts.describe(guest, GuestRegistry.WaitReason.NONE),
			"Huésped 7\nEspera su turno de check-in (lleva 0 min)", "sin motivo, sin línea de más")
	assert_eq(GuestTexts.describe(guest, GuestRegistry.WaitReason.DESK_UNSTAFFED),
			"Huésped 7\nEspera su turno de check-in (lleva 0 min)\nNadie atiende el mostrador: hace falta un recepcionista en turno")


func test_wait_reason_texts() -> void:
	var guest: Guest = _guest(Guest.State.WAITING_ROOM)
	assert_eq(GuestTexts.wait_reason_text(guest, GuestRegistry.WaitReason.NONE), "")
	assert_eq(GuestTexts.wait_reason_text(guest, GuestRegistry.WaitReason.DESK_UNSTAFFED),
			"Nadie atiende el mostrador: hace falta un recepcionista en turno")
	assert_eq(GuestTexts.wait_reason_text(guest, GuestRegistry.WaitReason.NO_BEDROOMS),
			"No hay ningún dormitorio operativo")
	assert_eq(GuestTexts.wait_reason_text(guest, GuestRegistry.WaitReason.ALL_OCCUPIED),
			"Todos los dormitorios están ocupados")
	assert_eq(GuestTexts.wait_reason_text(guest, GuestRegistry.WaitReason.ALL_DIRTY),
			"Los dormitorios libres están sucios: hace falta limpieza")
	assert_eq(GuestTexts.wait_reason_text(guest, GuestRegistry.WaitReason.UNREACHABLE),
			"No puede llegar a ningún dormitorio libre")
	# Sin camino: yendo a su dormitorio o saliendo se rinde a los 30 min, y lo dice.
	guest = _guest(Guest.State.GOING_TO_ROOM)
	guest.blocked_minutes = 12.3
	assert_eq(GuestTexts.wait_reason_text(guest, GuestRegistry.WaitReason.NO_PATH),
			"Bloqueado: no encuentra camino (12 de 30 min)")
	guest = _guest(Guest.State.ARRIVING) # llegando cuenta su paciencia de siempre, no esta
	guest.blocked_minutes = 5.0
	assert_eq(GuestTexts.wait_reason_text(guest, GuestRegistry.WaitReason.NO_PATH),
			"Bloqueado: no encuentra camino")


func test_agent_panel_text_includes_the_wait_reason() -> void:
	var agent := Agent.new(70, 0, Vector2(1.5, 1.5))
	var guest: Guest = _guest(Guest.State.WAITING_ROOM)
	var text: String = AgentInfoPanel.describe(agent, guest, null, null, null, GuestRegistry.WaitReason.ALL_DIRTY)
	assert_true(text.contains("Sin dormitorio libre"), text)
	assert_true(text.contains("\nLos dormitorios libres están sucios: hace falta limpieza\n"), text)


func test_agent_panel_text_uses_guest_text_when_the_agent_is_a_guest() -> void:
	var agent := Agent.new(70, 0, Vector2(1.5, 1.5))
	var plain: String = AgentInfoPanel.describe(agent)
	assert_true(plain.begins_with("Agente 70"), plain)
	var guest: Guest = _guest(Guest.State.QUEUED)
	var as_guest: String = AgentInfoPanel.describe(agent, guest)
	assert_true(as_guest.begins_with("Huésped 7"), as_guest)
	assert_true(as_guest.contains("Espera su turno"))
	assert_false(as_guest.contains("Agente"))


func test_hotel_summary_asks_for_what_is_missing_first() -> void:
	assert_true(GuestTexts.hotel_summary(0, 0, 0, 0, false, false).contains("punto de llegada"), "sin punto de llegada")
	assert_true(GuestTexts.hotel_summary(0, 0, 0, 0, true, false).contains("recepción"), "sin recepción")
	assert_true(GuestTexts.hotel_summary(0, 0, 0, 0, true, true, false).contains("puerta al exterior"), "recepción inalcanzable")
	assert_eq(GuestTexts.hotel_summary(5, 2, 1, 4, true, true),
			"Huéspedes 5  ·  En espera 2  ·  Dormitorios libres 1/4")


func test_hotel_summary_shows_dirty_bedrooms_and_the_cleaning_warning() -> void:
	assert_eq(GuestTexts.hotel_summary(5, 2, 1, 4, true, true, true, 2),
			"Huéspedes 5  ·  En espera 2  ·  Dormitorios libres 1/4  ·  2 sucios")
	assert_eq(GuestTexts.hotel_summary(5, 2, 1, 4, true, true, true, 1),
			"Huéspedes 5  ·  En espera 2  ·  Dormitorios libres 1/4  ·  1 sucio")
	assert_eq(GuestTexts.hotel_summary(5, 2, 1, 4, true, true, true, 0), "Huéspedes 5  ·  En espera 2  ·  Dormitorios libres 1/4")


func test_room_cleanliness_line() -> void:
	assert_eq(RoomTexts.cleanliness_line(false), "Limpio")
	assert_eq(RoomTexts.cleanliness_line(true), "Sucio (esperando limpieza)")


func test_hotel_summary_matches_a_real_state() -> void:
	var state := HotelFixture.build(3)
	var bedrooms: Vector2i = state.guests.count_bedrooms(0)
	var text: String = GuestTexts.hotel_summary(
			state.guests.get_guest_count(), state.guests.get_waiting_count(0), bedrooms.x, bedrooms.y,
			not state.entrances.get_valid(0).is_empty(), state.guests.has_operational_reception(0))
	assert_eq(text, "Huéspedes 0  ·  En espera 0  ·  Dormitorios libres 3/3")
	state.entrances.remove(HotelFixture.ENTRANCE, 0)
	assert_false(state.entrances.get_valid(0).size() > 0)
	state.rooms.set_room_type(HotelFixture.reception(state).id, &"")
	assert_false(state.guests.has_operational_reception(0))


func test_room_desk_line() -> void:
	assert_eq(RoomTexts.desk_line("", false), "Sin recepcionista")
	assert_eq(RoomTexts.desk_line("Ana", true), "Atendida por Ana")
	assert_eq(RoomTexts.desk_line("Ana", false), "Ana va al mostrador")


func test_room_occupancy_line() -> void:
	assert_eq(RoomTexts.occupancy_line(0), "Libre")
	assert_eq(RoomTexts.occupancy_line(4), "Ocupado por el huésped 4")


func test_piles_waiting_text() -> void:
	assert_eq(GuestTexts.piles_waiting_text(0), "", "sin montones no dice nada")
	assert_eq(GuestTexts.piles_waiting_text(1), "1 pieza esperando al operario")
	assert_eq(GuestTexts.piles_waiting_text(12), "12 piezas esperando al operario")


## Dice por qué esperan: sin almacén, almacén lleno (el operario solo recoge si hay sitio) o sin
## operario en turno, por ese orden.
func test_piles_waiting_text_says_why() -> void:
	assert_eq(GuestTexts.piles_waiting_text(12, 0, 0, 1), "12 piezas esperando: falta un almacén operativo")
	assert_eq(GuestTexts.piles_waiting_text(12, 0, 5, 0), "12 piezas esperando: falta un almacén operativo",
			"un almacén derribado con piezas dentro")
	assert_eq(GuestTexts.piles_waiting_text(12, 48, 48, 1), "12 piezas esperando: el almacén está lleno")
	assert_eq(GuestTexts.piles_waiting_text(12, 48, 50, 0), "12 piezas esperando: el almacén está lleno")
	assert_eq(GuestTexts.piles_waiting_text(1, 48, 10, 0), "1 pieza esperando: no hay operario en turno")
	assert_eq(GuestTexts.piles_waiting_text(12, 48, 47, 1), "12 piezas esperando al operario")
	assert_eq(GuestTexts.piles_waiting_text(12, Inventory.UNLIMITED, 500, 2), "12 piezas esperando al operario")
	assert_eq(GuestTexts.piles_waiting_text(0, 0, 0, 0), "")


func test_status_label_shows_the_pieces_waiting_for_the_handyman() -> void:
	var state: GameState = HotelFixture.build(1, 1, false, null, HotelFixture.staffed_rules())
	var label := HotelStatusLabel.new()
	label.setup(state, 0)
	assert_false(label.text.contains("esperando al operario"), label.text)
	state.piles.add(Vector2i(4, 12), 0, BuildItem.Kind.WALL, BuildItem.Condition.USED, 3)
	label._refresh()
	assert_true(label.text.contains("\n3 piezas esperando: no hay operario en turno"), label.text)
	state.staff.hire(&"handyman")
	state.clock.total_minutes = 9.0 * 60.0 # lunes 09:00: en turno
	state.staff.sync_clock()
	state.tick(0.1)
	label._refresh()
	assert_true(label.text.contains("\n3 piezas esperando al operario"), label.text)
	state.economy.sell_piles()
	label._refresh()
	assert_false(label.text.contains("esperando al operario"), label.text)
	label.free()
