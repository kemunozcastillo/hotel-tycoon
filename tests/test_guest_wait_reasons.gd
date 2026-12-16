extends TestCase
## Pruebas de `GuestRegistry.wait_reason`: por qué está parado o esperando un huésped (sin nadie en el
## mostrador, sin dormitorio operativo, todos ocupados, los libres sucios, ninguno alcanzable o sin
## camino), para el panel del agente.

const RECEPTIONIST: StringName = &"receptionist"


## Hotel de prueba con `bedrooms` dormitorios, sin personal exigido salvo con `staffed`, y el reloj a
## las 09:00 del lunes.
func _hotel(bedrooms: int, staffed: bool = false) -> GameState:
	var state: GameState = HotelFixture.build(bedrooms, 1, false, null,
			HotelFixture.staffed_rules() if staffed else null)
	state.clock.total_minutes = 9.0 * 60.0
	state.staff.sync_clock()
	return state


## Hace llegar a un huésped y avanza hasta que esté en `wanted` (falla el test si no llega).
func _guest_in(state: GameState, wanted: Guest.State, max_minutes: float = 40.0) -> Guest:
	var guest: Guest = state.guests.arrive(0)
	assert_true(guest != null, "llega un huésped")
	if guest == null:
		return null
	var elapsed: float = HotelFixture.run_until(state, func() -> bool: return guest.state == wanted, max_minutes)
	assert_true(elapsed >= 0.0, "el huésped llega al estado %d (está en %d)" % [wanted, guest.state])
	return guest


func test_a_guest_with_nothing_wrong_has_no_reason() -> void:
	var state := _hotel(1)
	var guest: Guest = state.guests.arrive(0)
	assert_eq(state.guests.wait_reason(guest), GuestRegistry.WaitReason.NONE, "llegando")
	assert_true(HotelFixture.run_until(state, func() -> bool: return guest.state == Guest.State.STAYING, 40.0) >= 0.0)
	assert_eq(state.guests.wait_reason(guest), GuestRegistry.WaitReason.NONE, "alojado")


func test_an_unstaffed_desk_is_the_reason_in_the_line_and_at_check_in() -> void:
	var state := _hotel(1, true)
	var guest: Guest = _guest_in(state, Guest.State.QUEUED)
	assert_eq(state.guests.wait_reason(guest), GuestRegistry.WaitReason.DESK_UNSTAFFED, "en la cola sin recepcionista")
	state.staff.hire(RECEPTIONIST)
	var elapsed: float = HotelFixture.run_until(state,
			func() -> bool: return guest.state == Guest.State.CHECKING_IN, 40.0)
	assert_true(elapsed >= 0.0, "con recepcionista empieza el check-in")
	assert_eq(state.guests.wait_reason(guest), GuestRegistry.WaitReason.NONE, "atendido")
	# Se va la recepcionista a mitad del check-in: se para.
	state.staff.fire(state.staff.get_members()[0].id)
	assert_eq(guest.state, Guest.State.CHECKING_IN)
	assert_eq(state.guests.wait_reason(guest), GuestRegistry.WaitReason.DESK_UNSTAFFED, "check-in parado")


func test_without_staff_required_the_desk_is_never_the_reason() -> void:
	var state := _hotel(0)
	state.guests.arrive(0)
	var second: Guest = _guest_in(state, Guest.State.QUEUED)
	assert_eq(state.guests.wait_reason(second), GuestRegistry.WaitReason.NONE, "solo espera su turno")


func test_no_bedroom_at_all() -> void:
	var state := _hotel(0)
	var guest: Guest = _guest_in(state, Guest.State.WAITING_ROOM)
	assert_eq(state.guests.wait_reason(guest), GuestRegistry.WaitReason.NO_BEDROOMS)


func test_all_bedrooms_occupied() -> void:
	var state := _hotel(1)
	_guest_in(state, Guest.State.GOING_TO_ROOM)
	var second: Guest = _guest_in(state, Guest.State.WAITING_ROOM)
	assert_eq(state.guests.wait_reason(second), GuestRegistry.WaitReason.ALL_OCCUPIED)


func test_free_bedrooms_are_dirty() -> void:
	var state := _hotel(2)
	_guest_in(state, Guest.State.GOING_TO_ROOM)
	var free_id: int = HotelFixture.bedroom(state, 0).id
	if not state.guests.occupancy.is_free(free_id):
		free_id = HotelFixture.bedroom(state, 1).id
	state.guests.cleanliness.mark_dirty(free_id)
	var second: Guest = _guest_in(state, Guest.State.WAITING_ROOM)
	assert_eq(state.guests.wait_reason(second), GuestRegistry.WaitReason.ALL_DIRTY,
			"uno ocupado y el libre, sucio")


func test_free_bedrooms_out_of_reach() -> void:
	var state := _hotel(1)
	# La puerta del dormitorio da a una celda cerrada por paredes: sigue operativo, pero no se llega.
	var door_cell: Vector2i = HotelFixture.bedroom_rect(0).position + Vector2i(0, -1)
	state.build.outline_rect_walls(Rect2i(door_cell, Vector2i.ONE), 0)
	var guest: Guest = _guest_in(state, Guest.State.WAITING_ROOM)
	assert_eq(state.guests.count_bedrooms(0), Vector2i(1, 1), "el dormitorio está libre y operativo")
	assert_eq(state.guests.wait_reason(guest), GuestRegistry.WaitReason.UNREACHABLE)


func test_a_blocked_guest_has_no_path() -> void:
	var state := _hotel(1)
	var guest: Guest = state.guests.arrive(0)
	state.tick(0.1)
	# Se cierra la celda de la entrada mientras sale de ella: no tiene camino.
	state.build.outline_rect_walls(Rect2i(HotelFixture.ENTRANCE, Vector2i.ONE), 0)
	state.tick(0.1)
	assert_eq(state.agents.get_agent(guest.agent_id).state, Agent.State.BLOCKED)
	assert_eq(state.guests.wait_reason(guest), GuestRegistry.WaitReason.NO_PATH)
