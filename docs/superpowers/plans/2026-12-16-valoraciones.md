# Necesidades y valoraciones — plan de implementación

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Los huéspedes alojados van al baño (privado o compartido), dejan al irse una nota de 0 a
10 con motivos, y la media de las notas (reputación) cambia el ritmo de llegadas; una nota baja
aplica un descuento por queja.

**Architecture:** Piezas nuevas en `sim/` a las que `GuestRegistry` delega: `GuestRules` (cifras de
`data/guest_rules.json`), `BathroomFinder` (funciones puras: qué baño es privado/público/entre
dormitorios y sus puntos de uso), `GuestReview` (función pura: nota y motivos), `GuestNeeds` (ganas y
viaje al baño, dentro de `Guest.State.STAYING`) y `Reputation` (ventana de las últimas notas).
`GameState.new(...)` usa `GuestRules.disabled()` (sin efectos); `new_hotel_game()` las activa.

**Tech Stack:** Godot 4.7.2, GDScript con tipado estático, tests headless propios (`TestCase`).

**Spec:** `docs/superpowers/specs/2026-12-16-valoraciones-design.md` (léelo entero; este plan no
repite sus tablas).

## Global Constraints

- Lógica en `sim/` (solo `RefCounted`/`Resource`, nada visual). La vista y `ui/` solo leen y
  reaccionan a señales.
- Tipado estático en todo; nombres en inglés; **comentarios y textos en español**; privados con `_`;
  señales en pasado.
- Cada pieza nueva de `sim/` con su test en `tests/test_xxx.gd` (`extends TestCase`, métodos
  `test_*`) registrado en `SUITES` de `tests/run_tests.gd`.
- Tras añadir un `class_name`: `"$GODOT" --headless --path . --import` antes de los tests.
- `GODOT="C:/Proyectos/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe"`.
  Suite: `timeout 600 "$GODOT" --headless --path . --script res://tests/run_tests.gd` (≈3 min; sale
  con 1 si algo falla). `run_tests.gd` no admite filtro: en la tarea 1 añade uno (argumentos tras
  `--` con nombres de archivo de suite; sin argumentos, todas) para correr una suite sola.
- `GameState.new(...)` sin argumentos nuevos no cambia ningún comportamiento existente (la suite de
  antes pasa igual).
- Valores por defecto (deben coincidir en código y en `data/guest_rules.json`): urge 120..180 min;
  inodoro 5; lavabo 2; baño lejos > 10; desesperado ≥ 30; se rinde ≥ 60; base 7; espera media > 15,
  larga > 30; motivos: comfort_level +1 (por nivel), private_bath +1, wait_medium −1, wait_long −2,
  bath_queue −1, bath_far −1, bath_desperate −3, room_lost −2 (por vez); se fue sin habitación = 1;
  se fue sin baño ≤ 3; ventana 20; reputación inicial 5; factor de llegadas 0→3,0, 5→1,0, 10→0,6;
  queja si nota ≤ 4, descuento 50 %; `private_bath_bonus` del dormitorio 15 €.
- No hacer cambios de estilo en `view/tileset_factory.gd`, `view/agent_view.gd` ni en las capas de
  muebles/montones (otra sesión toca el arte).
- Commits en la rama actual (`claude/valoraciones-27b389`); nunca en `main`, nunca push. Mensajes
  en español terminados en `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

- Un huésped que pierde su dormitorio, o cuya estancia termina, **mientras va al baño o está en él**:
  debe soltar la reserva del baño (otro huésped puede usarlo luego) y no quedarse atascado en una
  fase de baño fuera de STAYING. Pruebas en la tarea 6.
- Un baño que se derriba, se queda sin tipo o deja de ser operativo con alguien dentro o de camino:
  el huésped busca otro sin perder las ganas, sin errores. Prueba en la tarea 6.
- Cargar una partida v4 con huéspedes alojados y luego seguir jugando: tendrán ganas a las 2 h y todo
  sigue; y una partida v5 guardada a mitad de un viaje al baño continúa idéntica. Pruebas en la
  tarea 7.
- Cargar desde el **menú de inicio** y con F9 usa las reglas de huéspedes reales (no las
  desactivadas): ya pasó un fallo igual con las reglas de personal. Prueba en la tarea 8 (y en
  `menu_check`).
- La partida nueva con reputación inicial llega al mismo ritmo de antes (factor 1, misma secuencia
  del azar). Prueba en la tarea 5.

---

### Task 1: Reglas de huéspedes (`GuestRules`) y bonus de baño privado en `RoomType`

**Files:**
- Create: `sim/guest_rules.gd`, `data/guest_rules.json`, `tests/test_guest_rules.gd`
- Modify: `sim/room_type.gd` (campo `private_bath_bonus`), `data/room_types.json` (dormitorio:
  `"private_bath_bonus": 15`), `tests/run_tests.gd`

**Interfaces:**
- Produces: `class_name GuestRules extends RefCounted` con `const DEFAULT_PATH :=
  "res://data/guest_rules.json"`; campos (con los valores por defecto de Global Constraints):
  `needs_enabled: bool = true`, `reputation_affects_arrivals: bool = true`, `complaints_enabled: bool
  = true`, `urge_interval_min: float`, `urge_interval_max: float`, `toilet_minutes: float`,
  `sink_minutes: float`, `bath_far_minutes: float`, `desperate_minutes: float`, `give_up_minutes:
  float`, `base_score: int`, `wait_medium_minutes: float`, `wait_long_minutes: float`, `motive_points:
  Dictionary` (StringName → int, claves `comfort_level`, `private_bath`, `wait_medium`, `wait_long`,
  `bath_queue`, `bath_far`, `bath_desperate`, `room_lost`), `left_no_room_score: int`,
  `left_no_bath_max_score: int`, `reputation_window: int`, `initial_reputation: float`,
  `arrival_points: Array[Vector2]` (x = reputación, y = factor; ordenados por x),
  `complaint_max_score: int`, `complaint_discount_percent: int`, `warnings: Array[String]`.
  Funciones: `static load_default() -> GuestRules`, `static load_file(path, report_warnings := true)
  -> GuestRules`, `static parse(text: String) -> GuestRules`, `static disabled() -> GuestRules`
  (carga el archivo sin avisos y pone a false `needs_enabled`, `reputation_affects_arrivals`,
  `complaints_enabled`), `points(motive_key: StringName) -> int`, `arrival_factor_for(reputation:
  float) -> float` (interpolación lineal; fuera del rango, el extremo).
- Produces: `RoomType.private_bath_bonus: int` (leído con `_read_int`, mínimo 0, por defecto 0).

- [ ] **Step 1: Write the failing tests** en `tests/test_guest_rules.gd`:
  - `test_defaults_match_the_data_file`: `GuestRules.load_file(DEFAULT_PATH, false)` sin `warnings`
    y con cada valor de Global Constraints; `GuestRules.new()` da los mismos.
  - `test_bad_values_fall_back_with_a_warning`: `parse('{"toilet_minutes": -3, "base_score":
    "x", "motives": {"bath_far": "y"}, "arrival_factor": {"a": 1}}')` → valores por defecto y 4
    avisos; JSON inválido → 1 aviso y valores por defecto; `urge_interval_min > max` → aviso y los
    dos por defecto.
  - `test_disabled_turns_every_effect_off`: `disabled()` con los tres booleanos a false y las
    cifras de la nota intactas.
  - `test_arrival_factor_interpolates`: `arrival_factor_for(5.0) == 1.0`, `(10.0) == 0.6`,
    `(0.0) == 3.0`, `(2.5) ≈ 2.0`, `(7.5) ≈ 0.8`, `(-1) == 3.0`, `(11) == 0.6`.
  - `test_room_type_reads_the_private_bath_bonus`: el dormitorio del catálogo por defecto tiene 15,
    el baño 0; un `-5` en `from_dict` da error como los demás enteros.
- [ ] **Step 2:** `--import` y la suite de esta tarea → FALLA (clase inexistente).
- [ ] **Step 3:** Implementa `sim/guest_rules.gd` siguiendo el patrón de `sim/staff_rules.gd`
  (`load_default`/`load_file`/`parse`, avisos en vez de errores), el JSON del spec (con
  `"reputation_affects_arrivals": true` y `"complaints_enabled": true`) y el campo de `RoomType`.
- [ ] **Step 4:** la suite de esta tarea pasa; la suite completa sigue sin fallos.
- [ ] **Step 5: Commit** «Valoraciones: reglas de huéspedes y bonus de baño privado».

### Task 2: Baños (`BathroomFinder`) y baños en `HotelFixture`

**Files:**
- Create: `sim/bathroom_finder.gd`, `tests/test_bathroom_finder.gd`
- Modify: `tests/hotel_fixture.gd`, `tests/run_tests.gd`

**Interfaces:**
- Produces: `class_name BathroomFinder extends RefCounted`, `const BATHROOM_TYPE: StringName =
  &"bathroom"`, `const TOILET_FURNITURE := &"toilet"`, `const SINK_FURNITURE := &"sink"`, y estáticas:
  - `enum Kind { NONE, PRIVATE, PUBLIC, BETWEEN_BEDROOMS }`
  - `kind_of(bath: Room, rooms: RoomRegistry) -> Kind` (NONE si no es un baño operativo)
  - `bedrooms_of(bath: Room, rooms: RoomRegistry) -> Array[Room]` (dormitorios a los que da alguna
    puerta, sin repetir, por id)
  - `private_bath_of(bedroom: Room, rooms: RoomRegistry) -> Room` (null si no tiene)
  - `usable_baths_for(bedroom: Room, rooms: RoomRegistry) -> Array[Room]` (por id ascendente)
  - `toilet_use_cell(bath: Room, grid: GridMap2D) -> Vector2i` y `sink_use_cell(...)`
    (`GuestRegistry.NO_CELL` si no hay; usan `RoomFurniture.first_open_spot` como `bed_use_cell`)
  - Operativo = `rooms.get_status(room).is_operational()` (o el nombre real en `RoomStatus`) y
    `room.type_id == BATHROOM_TYPE`; dormitorio = `type_id == GuestRegistry.BEDROOM_TYPE` (con o sin
    estado operativo: la regla mira la puerta, no si el dormitorio funciona).
  - El otro lado de cada puerta: la celda de la arista que no está en `bath.cells`; su habitación con
    `rooms.get_room_at(celda, nivel)` (null = pasillo/exterior).
- Produces (fixture): `HotelFixture.PRIVATE_BATH_RECT := Rect2i(Vector2i(3, 11), Vector2i(3, 2))`
  (bajo el dormitorio 0, puerta en la arista norte de (4,11), que da al dormitorio 0) y
  `HotelFixture.PUBLIC_BATH_RECT := Rect2i(Vector2i(14, 2), Vector2i(3, 2))` (puerta al oeste de
  (14,2), al vestíbulo); `static add_private_bath(state, bedroom_index := 0) -> Room` y `static
  add_public_bath(state, rect := PUBLIC_BATH_RECT) -> Room` (construyen, ponen tipo y
  `furnish`; devuelven la habitación; usa `assert`/null si no cabe). Comprueba en el test que las
  celdas elegidas no chocan con la cama ni con la puerta del dormitorio (la cama del dormitorio 0
  ocupa la columna x = 5, filas 9-10; si la puerta (4,11) queda tapada, mueve la puerta a otra celda
  del borde y anótalo en el comentario de la constante).

- [ ] **Step 1: Write the failing tests** en `tests/test_bathroom_finder.gd`:
  - `test_a_bath_entered_only_from_one_bedroom_is_private`: fixture con 2 dormitorios +
    `add_private_bath(state, 0)` → `kind_of == PRIVATE`, `private_bath_of(dormitorio 0) == baño`,
    `private_bath_of(dormitorio 1) == null`, `usable_baths_for(dormitorio 1)` no lo contiene.
  - `test_a_bath_with_a_door_to_the_lobby_is_public`: `add_public_bath` → `PUBLIC`, está en
    `usable_baths_for` de los dos dormitorios.
  - `test_private_bath_wins_and_hides_public_ones`: con los dos baños, `usable_baths_for(d0) ==
    [privado]`, `usable_baths_for(d1) == [público]`.
  - `test_a_bath_between_two_bedrooms_is_shared_by_them_only`: un baño entre los dormitorios 0 y 1
    con una puerta a cada uno → `BETWEEN_BEDROOMS`, utilizable por d0 y d1, ninguno lo tiene como
    privado; con un tercer dormitorio, d2 no lo ve.
  - `test_a_private_bath_with_a_second_door_to_the_lobby_becomes_public`.
  - `test_a_bath_that_is_not_operational_does_not_count`: quitarle el lavabo → `NONE`, no aparece.
  - `test_use_cells_point_at_toilet_and_sink`: `toilet_use_cell`/`sink_use_cell` son celdas del baño,
    pisables y distintas de las de la huella.
- [ ] **Step 2:** FALLA (clase inexistente).
- [ ] **Step 3:** Implementa `BathroomFinder` y los ayudantes del fixture.
- [ ] **Step 4:** pasa; suite completa sin fallos.
- [ ] **Step 5: Commit** «Valoraciones: baños privados, públicos y entre dormitorios».

### Task 3: La nota (`GuestReview`) y lo que se anota en `Guest`

**Files:**
- Create: `sim/guest_review.gd`, `tests/test_guest_review.gd`
- Modify: `sim/guest.gd`, `tests/run_tests.gd`

**Interfaces:**
- Produces en `Guest` (campos nuevos): `enum BathPhase { NONE, WAITING, GOING, TOILET, SINK }`;
  `urge_minutes_left: float = 0.0`, `urge_minutes: float = -1.0`, `bath_phase: BathPhase =
  BathPhase.NONE`, `bath_room_id: int = 0`, `bath_timer: float = 0.0`, `bath_trip_minutes: float =
  0.0`, `wait_total_minutes: float = 0.0`, `first_room_assigned: bool = false`, `rooms_lost: int = 0`,
  `noted_bath_queue: bool = false`, `noted_bath_far: bool = false`, `noted_bath_desperate: bool =
  false`, `left_early: bool = false`, `review: GuestReview.Result = null`.
- Produces: `class_name GuestReview extends RefCounted` con
  - `enum Motive { COMFORT, PRIVATE_BATH, WAIT_MEDIUM, WAIT_LONG, BATH_QUEUE, BATH_FAR,
    BATH_DESPERATE, ROOM_LOST, LEFT_NO_ROOM, LEFT_NO_BATH }` y `const MOTIVE_IDS: Array[StringName]`
    en ese orden (`&"comfort"`, `&"private_bath"`, `&"wait_medium"`, `&"wait_long"`,
    `&"bath_queue"`, `&"bath_far"`, `&"bath_desperate"`, `&"room_lost"`, `&"left_no_room"`,
    `&"left_no_bath"`) más `static motive_from_id(id: StringName) -> int` (-1 si no existe).
  - `class Item extends RefCounted: var motive: Motive; var points: int; var label: String` (label:
    nombre del nivel de confort para COMFORT; vacío en los demás).
  - `class Result extends RefCounted: var score: int; var items: Array[Item]`.
  - `class Context extends RefCounted: var comfort_index: int = -1; var comfort_name: String = "";
    var private_bath: bool = false` (índice del nivel alcanzado en `RoomType.comfort_levels`; -1 =
    Básica).
  - `static evaluate(guest: Guest, context: Context, rules: GuestRules) -> Result` con las reglas del
    spec (sección «Nota»): se fue sin habitación (`left_unhappy and not left_early`) → nota
    `left_no_room_score` y solo LEFT_NO_ROOM (puntos = 0); si no, base + motivos en el orden del enum,
    ROOM_LOST como un solo item con puntos `room_lost × rooms_lost`, recorte 0..10, y con `left_early`
    el item LEFT_NO_BATH (puntos = diferencia aplicada por el tope, ≤ 0) y nota ≤
    `left_no_bath_max_score`. Items con 0 puntos no se añaden (salvo LEFT_NO_ROOM y LEFT_NO_BATH, que
    siempre se añaden).
  - `static context_for(bedroom: Room, rooms: RoomRegistry, grid: GridMap2D, rules: GuestRules) ->
    Context` (null-safe: sin dormitorio → contexto vacío; `private_bath` solo con
    `rules.needs_enabled`). El índice del nivel: el del `RoomType.ComfortLevel` devuelto por
    `comfort_level_for(RoomFurniture.comfort(room, grid))` dentro de `comfort_levels`.

- [ ] **Step 1: Write the failing tests** en `tests/test_guest_review.gd` (con `GuestRules.new()` y
  `Guest.new(1, 1, 0)` rellenado a mano):
  - `test_a_plain_stay_scores_the_base`: sin nada → 7, sin items.
  - `test_comfort_and_private_bath_add_points`: contexto (1, "Lujosa", true) → 10 con items
    COMFORT(+2, "Lujosa") y PRIVATE_BATH(+1); (0, "Cómoda", false) → 8.
  - `test_waiting_costs_points`: `wait_total_minutes` 15 → 7; 15,1 → 6 (WAIT_MEDIUM −1); 30,1 → 5
    (WAIT_LONG −2, sin WAIT_MEDIUM).
  - `test_bath_troubles_and_lost_rooms`: queue+far+desperate → 7−1−1−3 = 2; `rooms_lost = 2` → un
    item ROOM_LOST −4.
  - `test_the_score_is_clamped`: base 7 con todos los males → 0, nunca negativo; reglas con base 10
    y contexto lujoso + baño → 10.
  - `test_leaving_without_a_room_scores_one`: `left_unhappy = true`, aunque tenga `rooms_lost = 1` y
    contexto lujoso → 1 y solo LEFT_NO_ROOM.
  - `test_leaving_early_caps_at_three`: `left_unhappy = left_early = true`, contexto lujoso → 3, items
    COMFORT(+2), …, LEFT_NO_BATH(−6); con desesperado y nada más → 7−3 = 4 → 3 con LEFT_NO_BATH(−1).
  - `test_motive_ids_round_trip`: `motive_from_id(MOTIVE_IDS[i]) == i` para todos; `&"x"` → -1.
- [ ] **Step 2:** FALLA.
- [ ] **Step 3:** Implementa `GuestReview` y los campos de `Guest` (con comentarios en español de
  qué es cada uno).
- [ ] **Step 4:** pasa; suite completa sin fallos.
- [ ] **Step 5: Commit** «Valoraciones: la nota de un huésped y sus motivos».

### Task 4: Reputación (`Reputation`)

**Files:**
- Create: `sim/reputation.gd`, `tests/test_reputation.gd`
- Modify: `tests/run_tests.gd`

**Interfaces:**
- Consumes: `GuestReview.Result`, `GuestRules`, `GameClock` (`get_day()` y los minutos del día; usa
  lo que exponga `GameClock`).
- Produces: `class_name Reputation extends RefCounted`:
  - `signal reputation_changed`
  - `class Entry extends RefCounted: var guest_id: int; var day: int; var minute: int; var result:
    GuestReview.Result`
  - `_init(rules: GuestRules, clock: GameClock)`
  - `add(guest_id: int, result: GuestReview.Result) -> void` (guarda con el día y minuto actuales,
    recorta a `reputation_window`, suma `total_reviews`, emite la señal)
  - `get_entries() -> Array[Entry]` (la más reciente primero), `total_reviews: int`
  - `get_value() -> float` (media con huecos = `initial_reputation`), `is_initial() -> bool`
  - `arrival_factor() -> float` (1,0 si `not rules.reputation_affects_arrivals`)
  - `motive_summary() -> Array[Dictionary]` con `{"motive": int, "label": String, "count": int,
    "points": int}` por (motivo, label) en la ventana, ordenado por `points` ascendente y luego por
    `count` descendente y por motivo. LEFT_NO_ROOM (que lleva 0 puntos en su item) suma aquí
    `left_no_room_score − base_score` por nota (−6 con los valores por defecto) para que «se fue sin
    habitación» salga arriba; documéntalo en el comentario.
  - `serialize() -> Dictionary` / `restore(data: Dictionary, reader: SaveReader) -> void` (se usan
    en la tarea 7; implementarlas aquí con su prueba de ida y vuelta).
- [ ] **Step 1: Write the failing tests** en `tests/test_reputation.gd`:
  - `test_a_new_hotel_starts_at_the_initial_value`: 5,0, `is_initial()`, factor 1,0.
  - `test_empty_slots_count_as_initial`: una nota de 1 → (19×5 + 1)/20 = 4,8; veinte notas de 9 →
    9,0; la 21.ª expulsa la más vieja; `total_reviews` = 21; `get_entries()[0]` es la última.
  - `test_the_signal_fires_on_each_review`.
  - `test_arrival_factor_follows_the_value_and_can_be_off`: veinte 10 → 0,6; con
    `reputation_affects_arrivals = false` → 1,0.
  - `test_motive_summary_puts_the_worst_first`: tres notas con BATH_FAR y una con LEFT_NO_ROOM →
    primero LEFT_NO_ROOM (−6), luego BATH_FAR (count 3, −3); COMFORT con distinto label sale en
    filas separadas.
  - `test_round_trip`: `serialize` → `restore` sobre un `Reputation` nuevo da las mismas entradas,
    valor y total; una nota fuera de 0..10 o un motivo desconocido → `reader` con error.
- [ ] **Step 2:** FALLA. **Step 3:** implementa. **Step 4:** pasa; suite completa sin fallos.
- [ ] **Step 5: Commit** «Valoraciones: reputación del hotel».

### Task 5: Notas al irse, reputación en `GameState`, llegadas y economía

**Files:**
- Modify: `sim/guest_registry.gd`, `sim/game_state.gd`, `sim/guest_spawner.gd`, `sim/economy.gd`
- Create: `tests/test_guest_reviews.gd`
- Modify: `tests/test_guest_spawner.gd`, `tests/test_stay_payments.gd`, `tests/hotel_fixture.gd`
  (parámetro `guest_rules` al final de `build`), `tests/run_tests.gd`

**Interfaces:**
- Consumes: tareas 1-4.
- Produces:
  - `GuestRegistry.rules: GuestRules` (por defecto `GuestRules.disabled()`, lo fija `GameState`),
    `signal guest_reviewed(guest: Guest)`, `preview_review(guest: Guest) -> GuestReview.Result`
    (no guarda nada).
  - En `GuestRegistry`: `wait_total_minutes` suma en `_wait` mientras `not first_room_assigned` (los
    estados ARRIVING/QUEUED/CHECKING_IN/WAITING_ROOM); `_try_assign_room` pone `first_room_assigned
    = true` al asignar; `_revoke_room` suma `rooms_lost`; `_start_leaving` calcula `guest.review =
    GuestReview.evaluate(guest, GuestReview.context_for(dormitorio actual o null, ...), rules)`
    **antes** de emitir `guest_stay_completed` y de soltar la habitación, y emite `guest_reviewed`
    tras guardarla. `_start_leaving(guest, unhappy, early := false)` pone `left_early`.
  - `GameState.new(..., furniture_catalog, p_guest_rules: GuestRules = null)` (null =
    `GuestRules.disabled()`), `var guest_rules: GuestRules`, `var reputation: Reputation`
    (conectada a `guests.guest_reviewed` con un callable que no capture `state`);
    `new_hotel_game(economy_rules, staff_rules, guest_rules := null)` con
    `GuestRules.load_default()`.
  - `GuestSpawner.interval_factor: Callable` (vacío = 1,0); `_schedule_next` multiplica el intervalo
    sorteado por el factor (un solo `randf_range`, como ahora). `GameState` le pone
    `reputation.arrival_factor`.
  - `Economy._init(..., piles, guest_rules: GuestRules = null)`; `stay_price_of` suma
    `private_bath_bonus` si `guest_rules.needs_enabled` y hay baño privado
    (`BathroomFinder.private_bath_of`); `_on_stay_completed` aplica el descuento si
    `complaints_enabled` y `guest.review != null and guest.review.score <= complaint_max_score`:
    paga `rest − rest × percent / 100` (enteros) con el texto `"Liquidación del huésped %d (queja:
    −%s)"`; `_refund_deposit` no devuelve si `guest.left_early`.
  - `HotelFixture.build(..., staff_rules, guest_rules: GuestRules = null)`.

- [ ] **Step 1: Write the failing tests** en `tests/test_guest_reviews.gd` (fixture con
  `GuestRules.new()` y su `needs_enabled = false` para no mezclar con los baños; estancias acortadas
  poniendo `timer_minutes` a mano como en `test_save_game.gd`):
  - `test_a_finished_stay_leaves_a_review_and_feeds_the_reputation`: un huésped completa su estancia
    → `guest.review.score == 7`, `guest_reviewed` emitida una vez, `state.reputation.total_reviews ==
    1`, `get_value() ≈ (19×5+7)/20`.
  - `test_waiting_before_the_room_is_counted`: sin dormitorios, llega, espera 20 min, se construye y
    amuebla un dormitorio → al irse tiene WAIT_MEDIUM (`wait_total_minutes` entre 20 y 30) y no
    sigue sumando tras la asignación.
  - `test_an_angry_guest_without_room_scores_one`: sin dormitorios, 60 min → se va enfadado, nota 1.
  - `test_losing_the_room_is_noted`: dormitorio que se queda sin tipo durante la estancia y se le
    devuelve → `rooms_lost == 1` y ROOM_LOST −2 al irse.
  - `test_comfort_is_read_when_leaving`: dormitorio lujoso (añadir muebles hasta confort ≥ 9) → +2.
  - `test_game_state_new_is_neutral`: `GameState.new()` tiene `guest_rules.needs_enabled == false`,
    `reputation.arrival_factor() == 1.0` aunque haya notas malas, y sin descuento.
  En `tests/test_guest_spawner.gd`:
  - `test_initial_reputation_keeps_the_arrival_sequence`: dos estados con la misma semilla, uno con
    `GuestRules.disabled()` y otro con `load_default()` sin notas → mismos `get_minutes_until_next()`
    tras 10 llegadas.
  - `test_bad_reputation_slows_arrivals`: con veinte notas de 0 el intervalo programado es 3× el de
    la misma semilla con factor 1.
  En `tests/test_stay_payments.gd`:
  - `test_a_complaint_halves_the_final_payment`: reglas con cobros, nota forzada ≤ 4 (p. ej.
    `rooms_lost` alto antes de acabar) → liquidación = (precio − anticipo) − (precio − anticipo)×50/100
    y el texto contiene «queja».
  - `test_complaints_off_pay_in_full`.
  - `test_a_private_bath_raises_the_price_only_with_needs`: dormitorio 0 con baño privado →
    `stay_price_of` +15 con `load_default()` y +0 con `disabled()`.
  - `test_leaving_early_keeps_the_deposit`: `left_early` → sin devolución ni liquidación.
- [ ] **Step 2:** FALLAN.
- [ ] **Step 3:** Implementa los cambios de Interfaces.
- [ ] **Step 4:** pasan; **la suite completa sin fallos** (prueba de que `GameState.new` sigue
  neutro).
- [ ] **Step 5: Commit** «Valoraciones: notas al irse, reputación, llegadas y queja».

### Task 6: Ganas de ir al baño (`GuestNeeds`)

**Files:**
- Create: `sim/guest_needs.gd`, `tests/test_guest_needs.gd`
- Modify: `sim/guest_registry.gd` (rama STAYING, `_revoke_room`, `_start_leaving`, `_despawn`/
  `_forget`, `WaitReason`, `wait_reason`), `tests/run_tests.gd`

**Interfaces:**
- Consumes: `BathroomFinder`, `GuestRules`, campos de `Guest` (tarea 3), `GuestRegistry._send`.
- Produces: `class_name GuestNeeds extends RefCounted`:
  - `var rng := RandomNumberGenerator.new()`; `_init(grid, agents, rooms, rules: GuestRules,
    send: Callable)` (`send.call(guest, cell) -> bool` es `GuestRegistry._send`).
  - `enum Outcome { STAY, GIVE_UP }`; `tick_guest(guest: Guest, agent: Agent, game_minutes: float)
    -> Outcome` (no hace nada y devuelve STAY si `not rules.needs_enabled`).
  - `start_stay(guest: Guest) -> void` (al tumbarse por primera vez en un dormitorio: sortea
    `urge_minutes_left` si `urge_minutes < 0` y `urge_minutes_left <= 0`).
  - `release(guest: Guest) -> void` (suelta la reserva, `bath_phase = NONE`, `bath_room_id = 0`,
    `urge_minutes = -1`, `urge_minutes_left = 0`).
  - `bath_user(bath_id: int) -> int` (0 = libre), `set_seed(seed_value: int)`,
    `mark_dirty() -> void` (reintentar búsquedas; `GuestRegistry` la llama en `_on_rooms_changed` y al
    cambiar `grid.revision`), `rebuild_reservations(guests: Array[Guest], reader: SaveReader)` (tarea
    7), `serialize()/restore()` (tarea 7).
  - `GuestRegistry.needs: GuestNeeds` (creada en `_init` con `rules` y `_send`; `GameState` fija
    `guests.rules` y `guests.needs.rules` a la vez, o `GuestRegistry.set_rules(rules)` que hace las
    dos cosas).
  - `GuestRegistry.WaitReason` gana `NO_BATHROOM` y `BATHROOMS_BUSY` (al final del enum);
    `wait_reason` los devuelve para un STAYING en `WAITING`. `GuestNeeds.waiting_reason(guest) ->
    int` (0 = ninguno, 1 = sin baño alcanzable, 2 = ocupados) para que `GuestRegistry` traduzca.
  - `GuestRegistry.count_bath_waiting(level) -> Vector2i` (x = sin baño, y = ocupados) para la UI.
- Comportamiento: el del spec, sección «Ganas de ir al baño». Integración en la rama STAYING:
  ```
  if not _room_is_valid(guest): _revoke_room(guest)
  else:
      if needs.tick_guest(guest, agent, minutos) == GuestNeeds.Outcome.GIVE_UP:
          _start_leaving(guest, true, true); continue
      if guest.bath_phase == Guest.BathPhase.NONE: _keep_in_bed(guest, agent)
      (cuenta atrás de la estancia como ahora; al acabar: needs.release(guest) y _start_leaving)
  ```
  `needs.start_stay(guest)` cuando pasa de GOING_TO_ROOM a STAYING. `_revoke_room`, `_start_leaving`
  y `_forget` llaman a `needs.release(guest)` (en `_start_leaving` después de evaluar la nota y de
  `_dirty_if_stayed`). Al volver del lavabo `_keep_in_bed` se encarga de llevarlo a la cama; como la
  caché `_bed_checks` mira la celda, al cambiar de celda vuelve a comprobar.
  Los motivos BATH_QUEUE/BATH_DESPERATE se anotan en `tick_guest` aunque no se reintente la búsqueda
  (la desesperación depende solo de `urge_minutes`); BATH_QUEUE se anota en una búsqueda que encuentra
  baños utilizables y alcanzables pero todos reservados.

- [ ] **Step 1: Write the failing tests** en `tests/test_guest_needs.gd` (fixture con
  `GuestRules.load_default()` de reglas de huéspedes, sin personal; ayudante `_staying_guest(state)`
  que hace llegar a uno y corre hasta STAYING; ayudante que pone `urge_minutes_left = 0.1` para
  forzar las ganas):
  - `test_a_staying_guest_gets_an_urge_between_two_and_three_hours`: tras tumbarse,
    `urge_minutes_left` en [120, 180].
  - `test_the_guest_uses_toilet_then_sink_and_goes_back_to_bed`: con baño público → GOING, al llegar
    TOILET 5 min, SINK, 2 min, NONE, vuelve a `bed_rest_cell`; durante el viaje sigue STAYING y
    `timer_minutes` baja; `urge_minutes_left` vuelve a [120, 180]; sin motivos anotados.
  - `test_the_private_bath_is_used_and_others_cannot`: d0 con baño privado, d1 sin baños → el
    huésped de d0 lo usa; el de d1 queda en WAITING con `wait_reason == NO_BATHROOM`.
  - `test_one_guest_at_a_time_and_the_queue_is_noted`: dos huéspedes con ganas a la vez y un solo
    baño público → uno GOING, el otro WAITING (`BATHROOMS_BUSY`) con `noted_bath_queue`; cuando el
    primero termina, el segundo va.
  - `test_a_far_bath_is_noted`: baño público lejos (más de 20 celdas de camino: usa un fixture de 5
    dormitorios y un baño en el extremo opuesto, o comprueba con `bath_trip_minutes`) →
    `noted_bath_far`.
  - `test_without_any_bath_the_guest_gets_desperate_and_leaves_early`: sin baños → a los 30 min
    `noted_bath_desperate`; a los 60 se va (`left_early`, `left_unhappy`, LEAVING), nota ≤ 3, el
    dormitorio queda sucio solo si `dirties_rooms`, y con cobros: sin liquidación ni devolución.
  - `test_a_bath_demolished_on_the_way_releases_it_and_keeps_the_urge`: `demolish_room` del baño con
    el huésped en GOING → WAITING, `bath_room_id == 0`, `urge_minutes` sigue subiendo; al
    construir otro baño, lo usa.
  - `test_the_stay_ending_during_a_trip_frees_the_bath`: `timer_minutes = 0.1` en TOILET → LEAVING,
    `bath_user(baño) == 0`, `bath_phase == NONE`.
  - `test_losing_the_room_during_a_trip_frees_the_bath`: quitar el tipo del dormitorio en GOING →
    WAITING_ROOM, `bath_phase == NONE`, baño libre, `rooms_lost == 1`.
  - `test_needs_are_off_with_disabled_rules`: `GuestRules.disabled()` → nunca sale de la cama en 6 h.
- [ ] **Step 2:** FALLAN.
- [ ] **Step 3:** Implementa `GuestNeeds` y la integración.
- [ ] **Step 4:** pasan; suite completa sin fallos.
- [ ] **Step 5: Commit** «Valoraciones: los huéspedes van al baño».

### Task 7: Guardar y cargar (versión 5)

**Files:**
- Modify: `sim/save_game.gd`, `sim/guest_registry.gd` (serialize/restore de los campos nuevos),
  `sim/guest_needs.gd`, `sim/reputation.gd` (si falta algo), `sim/guest_spawner.gd` (nada que guardar
  del factor: se recalcula), `tests/test_save_game.gd`

**Interfaces:**
- Produces: `SaveGame.VERSION = 5`; sección `"reputation"`; en `"guests"` la subsección `"needs":
  {"rng"}` y por huésped los campos de la tarea 3 (`review` como `{"score", "motives": [[id, puntos,
  label]]}` o ausente); `SaveGame.restore(data, rules, catalog, staff_rules, furniture_catalog,
  guest_rules: GuestRules = null)` y `load_slot(..., furniture_catalog, guest_rules: GuestRules =
  null)` (null = `GuestRules.disabled()`); `migrate` desde la 4 según el spec (ganas a
  `GuestRules.new().urge_interval_min` = 120, `first_room_assigned` = true si `room_id != 0` o estado
  GOING_TO_ROOM/STAYING, `needs.rng` con semilla fija `0`, `reputation` vacía con `total_reviews` 0).
  Orden de restauración: `guests` (incluye necesidades y `rebuild_reservations`) tras `rooms` y
  `agents`; `reputation` después de `clock`.
- Errores (el spec, «Guardar y cargar»): `bath_phase` fuera de rango; fase distinta de NONE sin
  estar STAYING; en GOING/TOILET/SINK, `bath_room_id` que no es un baño existente; dos huéspedes con el
  mismo baño; motivo desconocido o nota fuera de 0..10 (en `review` y en la reputación).

- [ ] **Step 1: Write the failing tests** en `tests/test_save_game.gd`:
  - Ampliar `_busy_hotel` no (cambiaría los tests existentes): añadir `_needs_hotel(seed)` = fixture
    con 3 dormitorios, un baño privado en d0 y uno público, `GuestRules.load_default()`, llegadas
    automáticas, estancias acortadas, jugado hasta que haya al menos un huésped en GOING/TOILET/SINK
    y `reputation.total_reviews >= 1` (correr en bucle con tope).
  - `test_a_game_with_needs_and_reviews_round_trips`: guardar → cargar → guardar da el mismo texto.
  - `test_a_game_saved_mid_bath_trip_continues_identically`: como
    `test_a_loaded_game_continues_exactly_like_the_original` sobre `_needs_hotel` (`_reload` debe
    pasar `guest_rules` del estado original).
  - `test_a_version_4_game_loads_with_initial_reputation`: serializar un `_busy_hotel`, poner
    `version = 4`, quitar `reputation` y los campos nuevos de cada huésped y `needs` → carga sin
    errores, `reputation.is_initial()`, un huésped STAYING tiene `urge_minutes_left == 120`.
  - `test_broken_needs_and_reviews_are_rejected`: cada uno de los errores de Interfaces da un error
    y ningún estado.
  - Actualizar a 5 lo que compare la versión, si algún test lo hace.
- [ ] **Step 2:** FALLAN.
- [ ] **Step 3:** Implementa.
- [ ] **Step 4:** `test_save_game.gd`, `test_save_furniture.gd`, `test_save_slots.gd` pasan; suite
  completa sin fallos (incluido `test_random_damage_never_crashes_and_always_ends_clean`).
- [ ] **Step 5: Commit** «Valoraciones: guardado versión 5».

### Task 8: Textos y UI (reputación, panel de opiniones, paneles y aviso)

**Files:**
- Create: `ui/review_texts.gd`, `ui/reputation_button.gd`, `ui/reputation_panel.gd`,
  `tests/test_review_texts.gd`, `tests/test_reputation_panel.gd`
- Modify: `ui/agent_info_panel.gd`, `ui/guest_texts.gd`, `ui/room_info_panel.gd`, `ui/room_texts.gd`,
  `ui/hotel_status_label.gd`, `view/main.gd` (botón junto al saldo, panel, tecla `O`, `load_slot`
  con `GuestRules.load_default()`), `ui/start_menu.gd` (`load_slot` con
  `GuestRules.load_default()`), `tests/test_guest_texts.gd`, `tests/test_room_texts.gd`,
  `tests/run_tests.gd`

**Interfaces:**
- Produces `ReviewTexts` (estáticas): `score_text(score: int) -> String` («7»), `reputation_text(value:
  float, initial: bool) -> String` («Reputación 7,4» / «Reputación 5,0 (inicial)»: coma decimal),
  `motive_text(item: GuestReview.Item) -> String` (tabla abajo), `review_line(entry:
  Reputation.Entry) -> String` («Huésped 12 · 9 · Lujosa +2, Baño propio +1»), `summary_line(row:
  Dictionary) -> String` («Baño lejos ×5 (−5)»), `arrivals_text(factor: float) -> String` («Llegan
  huéspedes más a menudo» si < 0,95; «Llegan huéspedes como siempre»; «Llegan menos huéspedes» si >
  1,05), `bath_phase_text(guest: Guest, reason: GuestRegistry.WaitReason) -> String` (vacío si
  NONE), `preview_text(result: GuestReview.Result, final: bool) -> String` («Nota prevista: 6
  (Esperó para tener habitación −1)» / «Nota: 3 (...)»).
  Motivos: COMFORT «Habitación <label> +n»; PRIVATE_BATH «Baño propio +1»; WAIT_MEDIUM y WAIT_LONG
  «Esperó para tener habitación −n»; BATH_QUEUE «Tuvo que esperar al baño −1»; BATH_FAR «Baño lejos
  −1»; BATH_DESPERATE «No pudo ir al baño −3»; ROOM_LOST «Perdió la habitación −n»; LEFT_NO_ROOM «Se
  fue sin habitación»; LEFT_NO_BATH «Se fue antes por no tener baño». Signo menos tipográfico «−»
  como en `MoneyTexts`. Fases: GOING «Va al baño»; TOILET «En el baño»; SINK «Lavándose las manos»;
  WAITING con NO_BATHROOM «Tiene ganas de ir al baño: no hay ningún baño al que llegar», con
  BATHROOMS_BUSY «Tiene ganas de ir al baño: los baños están ocupados».
- `ReputationButton extends Button`: `setup(reputation: Reputation)`; texto
  `ReviewTexts.reputation_text(...) + "  [O]"`; color rojo (`Color(1.0, 0.55, 0.5)`) si < 4, verde
  (`Color(0.6, 1.0, 0.6)`) si ≥ 7; `focus_mode = FOCUS_NONE`; tooltip «Opiniones (O)». Se refresca con
  `reputation_changed` (no en cada fotograma).
- `ReputationPanel` (como `FinancePanel`: mismo estilo, `toggle()`, `get_plain_text() -> String`):
  `setup(reputation: Reputation)`; líneas: valor, «N notas de las últimas 20 · T en total», texto de
  llegadas, «Lo que más pesa:» con hasta 5 `summary_line`, «Últimas opiniones:» con hasta 10
  `review_line`; sin notas: «Todavía no hay opiniones». Se cierra con `O`, `Esc` (si está abierto,
  `Esc` lo cierra antes que la pausa, como hagan los otros paneles) o su botón.
- `AgentInfoPanel.describe(...)`: para un huésped añade, en líneas nuevas, `bath_phase_text` si
  STAYING y `preview_text(guests.preview_review(guest), false)` (o `guest.review` con `final = true`
  si ya la tiene). Pasar lo necesario por parámetros opcionales nuevos al final para no romper
  llamadas.
- `RoomTexts`: para un dormitorio «Baño propio: sí (+15 €)» (el bonus solo si > 0) o «Baño propio:
  no»; para un baño operativo «Privado del dormitorio» / «Compartido» / «Entre dormitorios» y «En uso
  por el huésped N» / «Libre». `RoomInfoPanel.setup` recibe además `GuestNeeds` (o `GuestRegistry`)
  y `GuestRules`; actualizar la llamada de `main.gd`.
- `GuestTexts.bath_warning(no_bath: int, busy: int) -> String`: «Faltan baños: N huésped(es) sin
  poder ir» / «Baños ocupados: N esperando» (las dos en líneas separadas si hay ambas; vacío si 0);
  `HotelStatusLabel` la añade con `guests.count_bath_waiting(level)`.

- [ ] **Step 1: Write the failing tests**: `tests/test_review_texts.gd` (cada texto de arriba con
  sus valores exactos, incluida la coma decimal y «(inicial)»); `tests/test_reputation_panel.gd`
  (panel sin notas → «Todavía no hay opiniones»; con 3 notas → contiene sus líneas y «Lo que más
  pesa:»; `toggle()` alterna `visible`); en `test_guest_texts.gd`, `bath_warning`; en
  `test_room_texts.gd`, las líneas de baño propio y de baño.
- [ ] **Step 2:** FALLAN.
- [ ] **Step 3:** Implementa; en `main.gd` coloca el botón en `money_row` (antes de `money_button`)
  y el panel en `hud`; `KEY_O` alterna el panel; las dos llamadas a `SaveGame.load_slot` (`main.gd`
  y `start_menu.gd`) pasan `GuestRules.load_default()`. Revisa `_build()` para que al cargar se
  reconecte todo a la reputación nueva.
- [ ] **Step 4:** pasan; suite completa sin fallos; `"$GODOT" --headless --path . --quit` sin errores
  de parseo.
- [ ] **Step 5: Commit** «Valoraciones: reputación y opiniones en la interfaz».

### Task 9: Comprobación con ventana y documentación

**Files:**
- Modify: `tests/interaction_check.gd`, `CLAUDE.md`, `AGENTS.md`

- [ ] **Step 1:** Nueva sección «necesidades y valoraciones» en `interaction_check.gd`, siguiendo
  el estilo de las existentes (`_check`, `_save_args`): el botón de reputación dice «Reputación 5,0
  (inicial)»; la tecla `O` real abre el panel («Todavía no hay opiniones») y lo cierra; construir (con
  comandos de `sim`, como hacen otras secciones) un dormitorio con baño privado amueblado → el panel
  de la habitación (cursor encima) dice «Baño propio: sí»; un huésped alojado con `urge_minutes_left`
  forzado se levanta: `AgentView.is_lying()` pasa a false y llega a `bath_phase == TOILET`; el panel
  del agente seleccionado contiene «En el baño» y «Nota prevista»; al acabar su estancia (forzada) el
  botón ya no dice «(inicial)» y el panel lista su línea. Guardar una captura nueva al final (la
  31.ª ruta tras `--`, el panel de opiniones abierto). Actualizar el comentario de cabecera y CLAUDE
  con el número de capturas.
- [ ] **Step 2:** Ejecutar `timeout 900 "$GODOT" --path . --script res://tests/interaction_check.gd`
  → 0 fallos. Ejecutar `timeout 600 "$GODOT" --path . --script res://tests/menu_check.gd` → 0
  fallos. (Sin mover el ratón sobre la ventana; si falla algo de ratón, repetir una vez.)
- [ ] **Step 3:** Documentación en `CLAUDE.md` y copiar idéntico a `AGENTS.md`: párrafos nuevos en
  «Modelo de la cuadrícula» para **Necesidades y baños** (`GuestNeeds`, `BathroomFinder`, privado /
  público / entre dormitorios, una persona a la vez, urgencia y salida antes de tiempo), **Notas y
  reputación** (`GuestReview`, motivos, `Reputation`, ventana con relleno, factor de llegadas, queja,
  `GuestRules` y `data/guest_rules.json`, `GameState.new` con 7.º parámetro y neutro); quitar «Sin
  valoraciones todavía»; guardado versión 5 y su migración; `SaveGame.restore/load_slot` con
  `guest_rules`; estructura de carpetas (archivos nuevos de `sim/`, `ui/` y `data/`); controles (`O`,
  botón de reputación, textos de baño); `interaction_check` (lo que comprueba la sección nueva). Verificar
  `diff CLAUDE.md AGENTS.md` vacío.
- [ ] **Step 4:** Suite completa: `--import` y `timeout 600 ... run_tests.gd` → 0 fallos.
- [ ] **Step 5: Commit** «Valoraciones: comprobación con ventana y documentación».

### Task 10: Revisión final

- [ ] **Step 1:** Revisión de código de toda la rama frente a `main` (subagente revisor con el spec
  y este plan), centrada en la Review Focus.
- [ ] **Step 2:** Corregir lo que encuentre (con test si es un fallo), suite completa e
  `interaction_check` otra vez si se tocó la vista.
- [ ] **Step 3: Commit** de las correcciones y nota de traspaso en la carpeta de notas compartidas
  (`valoraciones.md`: rama, commits, archivos tocados fuera de lo nuevo, versión de guardado, lo
  aplazado).
