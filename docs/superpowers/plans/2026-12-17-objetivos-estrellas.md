# Objetivos y progresión por estrellas — plan de implementación

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** El hotel empieza sin estrellas y sube hasta 5 cumpliendo metas medibles (la 1.ª son los
primeros pasos); cada estrella desbloquea muebles y da un premio; con 5 sale una pantalla de final.
El confort pasa a contar cada tipo de mueble una vez, más el tamaño y el baño privado.

**Architecture:** Piezas nuevas en `sim/`: `RoomComfort` (función pura, regla nueva del confort),
`StarGoal`/`StarLevel`/`StarLevels` (catálogo de `data/star_levels.json`) y `StarProgress` (mide en
cada tick las metas de la siguiente estrella, las tacha, da la estrella y el premio, emite señales).
El bloqueo es `FurnitureType.required_stars` comprobado en `BuildCommands.placement_problem` a
través de `stars_provider`. `GameState.new(...)` usa `StarLevels.disabled()` (neutro);
`new_hotel_game()` lo activa. Guardado versión 6. UI: botón, panel (`G`), avisos, fila de muebles y
pantalla de final.

**Tech Stack:** Godot 4.7.2, GDScript con tipado estático, tests headless propios (`TestCase`).

**Spec:** `docs/superpowers/specs/2026-12-17-objetivos-estrellas-design.md` (léelo entero; este plan
no repite sus tablas ni el JSON de metas).

## Global Constraints

- Lógica en `sim/` (solo `RefCounted`, nada visual); `ui/` y `view/` solo leen y reaccionan a
  señales. Tipado estático; nombres en inglés; **comentarios y textos en español**; privados con `_`;
  señales en pasado. Lee `CLAUDE.md` entero antes de empezar.
- Cada pieza nueva de `sim/` con su test `tests/test_xxx.gd` (`extends TestCase`, métodos `test_*`)
  registrado en `SUITES` de `tests/run_tests.gd`.
- `GODOT="C:/Proyectos/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe"`. Tras
  añadir un `class_name`: `"$GODOT" --headless --path . --import`. Una suite:
  `timeout 600 "$GODOT" --headless --path . --script res://tests/run_tests.gd -- test_xxx.gd`. Toda
  la suite: sin argumentos tras `--` (≈3 min). **Mirar siempre si hay `SCRIPT ERROR`** (una suite
  que no compila sale con 0).
- `GameState.new(...)` sin el 8.º parámetro no bloquea nada, no tiene metas ni premios.
- Cifras (deben coincidir en código y datos): confort del dormitorio `comfort_cells_step` 5,
  `private_bath_comfort` 2, Cómoda 6 (+10 €), Lujosa 13 (+25 €). `required_stars`: bed, desk,
  toilet, sink, plant 0; nightstand, rug 2; wardrobe 3; sofa 4. `MAX_STARS` = 5. Metas y premios
  (300/500/1000/1500/2500): el JSON de la sección «Datos» del spec (la tarea 3 le añade `text`).
- Ledger: `Category.AWARD` al final, `CATEGORY_COUNT` = 9, etiqueta «Premios».
- `SaveGame.VERSION` = 6.
- Commits pequeños por tarea; mensaje en español que empiece por «Objetivos: », con la línea
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>` al final.

## Review Focus

- Un tick que cruza la medianoche con un cobro anotado en el día que termina: ese cobro cuenta para
  `day_income` (test en la tarea 4).
- Una meta que se cumple y deja de cumplirse (reputación que baja) sigue tachada (tarea 4).
- Un mueble bloqueado que está en el inventario (gratis) tampoco se puede colocar (tarea 2).
- Una partida con más estrellas que niveles tiene el catálogo actual carga recortada con aviso y sin
  `done` (tarea 5).
- Varias estrellas cumplidas a la vez: una por tick, cada una con su premio y su señal (tarea 4).

---

### Task 1: Regla nueva del confort (`RoomComfort`)

**Files:**
- Create: `sim/room_comfort.gd`, `tests/test_room_comfort.gd`
- Modify: `sim/room_type.gd` (campos `comfort_cells_step`, `private_bath_comfort`),
  `data/room_types.json` (dormitorio: los dos campos y niveles 6/13), `sim/economy.gd:61`
  (`stay_price_of`), `sim/guest_review.gd:101-112` (`context_for`), `ui/room_info_panel.gd:67`,
  `ui/room_texts.gd:137` (`comfort_line`), `sim/room_furniture.gd:201-206` (quitar `comfort`),
  `tests/test_comfort.gd`, `tests/test_room_texts.gd`, `tests/test_guest_reviews.gd`,
  `tests/run_tests.gd`, CLAUDE.md/AGENTS.md («Requisitos y confort»).

**Interfaces:**
- Produces:
  ```gdscript
  class_name RoomComfort extends RefCounted
  class Breakdown:
      var furniture: int = 0   # suma del confort de cada tipo presente, una vez por tipo
      var size: int = 0        # floor(max(área - min_area, 0) / comfort_cells_step); 0 sin paso
      var bath: int = 0        # private_bath_comfort si tiene baño privado y count_private_bath
      func total() -> int
  static func evaluate(room: Room, type: RoomType, grid: GridMap2D, rooms: RoomRegistry,
          count_private_bath: bool) -> RoomComfort.Breakdown
  static func of(room: Room, type: RoomType, grid: GridMap2D, rooms: RoomRegistry,
          count_private_bath: bool) -> int
  ```
  Con `type == null`: solo `furniture`. `RoomType.comfort_cells_step: int`,
  `RoomType.private_bath_comfort: int` (opcionales, enteros >= 0, por defecto 0; mal formados → 0
  con aviso, como `private_bath_bonus`). `RoomTexts.comfort_line(breakdown: RoomComfort.Breakdown,
  type: RoomType) -> String`.

- [ ] **Step 1: Write the failing tests** en `tests/test_room_comfort.gd` (mapa y habitaciones como
  `tests/test_comfort.gd`; baños con `HotelFixture.add_private_bath` sobre `HotelFixture.build(1, …,
  GuestRules.load_default())`):
  - `test_each_furniture_type_counts_once`: cama + 2 plantas + mesilla → `furniture == 1 + 1 + 2`.
  - `test_size_adds_one_per_step_over_min_area`: dormitorio de 3x3 (9 celdas, min 6) → `size == 0`;
    de 4x3 (12) → 1; de 4x4 (16) → 2.
  - `test_private_bath_counts_only_when_asked`: con baño privado, `evaluate(..., true).bath == 2` y
    `evaluate(..., false).bath == 0`.
  - `test_total_adds_the_three_parts`.
  - `test_room_type_reads_the_new_fields`: el dormitorio del JSON real tiene paso 5, baño 2, niveles
    `Cómoda` 6 / `Lujosa` 13; `RoomTypeCatalog.parse` con `"comfort_cells_step": -1` da 0 y un aviso.
- [ ] **Step 2: Run** `... run_tests.gd -- test_room_comfort.gd` → falla (no existe `RoomComfort`).
- [ ] **Step 3: Implement** `RoomComfort` (tipos presentes vía `RoomFurniture.furniture_in`; baño
  vía `BathroomFinder.private_bath_of`), los campos de `RoomType` y el JSON.
- [ ] **Step 4: Cambia los usos** a la regla nueva y quita `RoomFurniture.comfort`:
  `Economy.stay_price_of` usa `RoomComfort.of(room, type, _grid, _rooms, _guest_rules.needs_enabled)`;
  `GuestReview.context_for` usa `RoomComfort.of(bedroom, type, grid, rooms, rules.needs_enabled)`;
  `RoomInfoPanel` pasa el `Breakdown` (con `_shows_baths()` como `count_private_bath`) a
  `comfort_line`, que escribe «Confort 7 (muebles 5 · tamaño 1 · baño propio 1) · Cómoda (+10 €) ·
  Lujosa con 13» (las partes a 0 no se escriben; sin partes distintas de cero: «Confort 0 · Básica ·
  Cómoda con 6»; un tipo sin niveles: «Confort N»).
- [ ] **Step 5: Ajusta los tests que amontonaban muebles**: `test_comfort.gd` (la suma por tipo;
  los umbrales 6/13; precio 50/65 subiendo el confort de un tipo en el catálogo del propio estado,
  como ya hace), `test_room_texts.gd::test_comfort_line` (formato nuevo), y
  `test_guest_reviews.gd::test_comfort_is_read_when_leaving` (que siga llegando a Cómoda: sube el
  confort de un tipo en `state.furniture`).
- [ ] **Step 6: Run** la suite entera → 0 fallos, sin `SCRIPT ERROR`.
- [ ] **Step 7: Commit** «Objetivos: el confort cuenta cada mueble una vez, el tamaño y el baño propio».

### Task 2: Muebles bloqueados por estrellas

**Files:**
- Modify: `sim/furniture_type.gd` (`required_stars`), `data/furniture_types.json`,
  `sim/furniture_placement.gd:11` (`Problem.LOCKED` al final), `sim/build_commands.gd`
  (`stars_provider`, `placement_problem`), `ui/furniture_texts.gd` (`problem_text`, `locked_text`),
  `tests/test_furniture_catalog.gd`, `tests/test_furniture_build.gd`, `tests/test_furniture_texts.gd`.

**Interfaces:**
- Produces: `FurnitureType.required_stars: int` (0..`FurnitureType.MAX_REQUIRED_STARS` = 5; fuera
  de rango o no entero → aviso y el tipo se descarta, como los demás campos);
  `FurniturePlacement.Problem.LOCKED`; `BuildCommands.stars_provider: Callable` (`Callable() -> int`;
  `is_null()` = sin límite); `FurnitureTexts.locked_text(required_stars: int) -> String`
  («Se desbloquea con ★★★»); `FurnitureTexts.stars_text(count: int) -> String` («★★★»).

- [ ] **Step 1: Write the failing tests**:
  - `test_furniture_catalog.gd::test_required_stars_from_json`: bed/desk/toilet/sink/plant 0,
    nightstand/rug 2, wardrobe 3, sofa 4; y `parse` con `"required_stars": 9` descarta la entrada
    con un aviso.
  - `test_furniture_build.gd::test_locked_furniture_cannot_be_placed`: `GameState.new` con suelo;
    `state.build.stars_provider = func() -> int: return 2`; `placement_problem(sofa, …) == LOCKED`,
    `place_furniture(&"sofa", …)` false, `plan_place_furniture` vacío; nightstand sí se coloca.
  - `test_locked_furniture_from_inventory_is_also_rejected`: con un sofá en el inventario
    (`inventory.add(state.piece_kinds.furniture_kind(sofa), BuildItem.Condition.USED, 1)`), sigue
    `LOCKED` y el inventario no cambia.
  - `test_without_stars_provider_nothing_is_locked`: sin proveedor el sofá se coloca.
  - `test_furniture_texts.gd`: `problem_text(LOCKED, sofa) == "Se desbloquea con ★★★★"`,
    `stars_text(2) == "★★"`.
- [ ] **Step 2: Run** las tres suites → fallan.
- [ ] **Step 3: Implement**: el campo, los valores del JSON, `LOCKED` comprobado en
  `BuildCommands.placement_problem` **antes** de `FurniturePlacement.check`, y los textos.
- [ ] **Step 4: Run** las tres suites y luego la suite entera → 0 fallos.
- [ ] **Step 5: Commit** «Objetivos: los muebles pueden pedir estrellas».

### Task 3: Catálogo de metas (`StarGoal`, `StarLevel`, `StarLevels`)

**Files:**
- Create: `sim/star_goal.gd`, `sim/star_level.gd`, `sim/star_levels.gd`, `data/star_levels.json`
  (el JSON del spec más un `"text"` en cada meta de habitaciones y de personal: «Recepción
  operativa», «Dormitorio operativo», «Baño operativo», «Recepcionista contratado» en la 1.ª
  estrella y «Dormitorios operativos» en las demás), `tests/test_star_levels.gd`
- Modify: `tests/run_tests.gd`

**Interfaces:**
- Produces:
  ```gdscript
  class_name StarGoal extends RefCounted
  enum Kind { OPERATIONAL_ROOMS, RECEPTION_REACHABLE, STAFF_COUNT, GUESTS_SERVED, REPUTATION,
          DAY_INCOME, COMFORT_ROOMS }
  var kind: Kind; var room_type: StringName; var staff_type: StringName
  var comfort_level: String; var target: float; var text: String  # "text" opcional del JSON
  static func from_dict(data: Dictionary, errors: Array[String]) -> StarGoal  # null si inválida
  static func kind_from_id(id: String) -> int  # -1 si no existe; ids = los "kind" del JSON

  class_name StarLevel extends RefCounted
  var name: String; var reward: int; var goals: Array[StarGoal]

  class_name StarLevels extends RefCounted
  const DEFAULT_PATH := "res://data/star_levels.json"
  const MAX_STARS: int = 5
  var enabled: bool = true
  var warnings: Array[String] = []
  static func load_default() -> StarLevels
  static func load_file(path: String, report_warnings: bool = true) -> StarLevels
  static func parse(text: String) -> StarLevels
  static func disabled() -> StarLevels      # sin niveles, enabled = false
  func check_catalogs(room_types: RoomTypeCatalog, staff_rules: StaffRules) -> void
  func get_levels() -> Array[StarLevel]
  func count() -> int
  func get_level(star: int) -> StarLevel     # 1..count(); null fuera de rango
  ```
  Reglas de lectura: `target` número > 0 (`REPUTATION` <= 10; los demás enteros >= 1;
  `RECEPTION_REACHABLE` = 1); falta el parámetro de su tipo → meta descartada; `reward` entero >= 0
  (mal → 0 con aviso); nivel sin metas válidas → descartado entero; más de `MAX_STARS` niveles → los
  sobrantes se descartan con aviso. `check_catalogs` descarta (con aviso) las metas con tipo de
  habitación o de empleado desconocido o con un `comfort_level` que no está en los niveles del tipo
  `GuestRegistry.BEDROOM_TYPE`, y luego los niveles que se quedan sin metas.

- [ ] **Step 1: Write the failing tests**: `test_the_real_file_has_five_levels` (5 niveles, premios
  300/500/1000/1500/2500, la 1.ª con 6 metas y la 3.ª con `COMFORT_ROOMS` «Cómoda» objetivo 1, sin
  avisos tras `check_catalogs` con los catálogos reales); `test_bad_goals_are_dropped_with_a_warning`
  (kind desconocido, `target` 0, falta `room_type`); `test_a_level_without_valid_goals_is_dropped`;
  `test_bad_reward_falls_back_to_zero`; `test_check_catalogs_drops_unknown_ids`;
  `test_disabled_has_no_levels` (`count() == 0`, `enabled == false`); `test_invalid_json_warns`.
- [ ] **Step 2: Run** `--import` y la suite → falla.
- [ ] **Step 3: Implement** las tres clases y el JSON.
- [ ] **Step 4: Run** → pasa.
- [ ] **Step 5: Commit** «Objetivos: catálogo de estrellas y metas».

### Task 4: Progreso (`StarProgress`), premio en el libro y `GameState`

**Files:**
- Create: `sim/star_progress.gd`, `tests/test_star_progress.gd`
- Modify: `sim/ledger.gd` (`AWARD`, `CATEGORY_COUNT` = 9), `ui/money_texts.gd` («Premios»),
  `sim/game_state.gd`, `tests/test_ledger.gd`, `tests/test_money_texts.gd`, `tests/run_tests.gd`

**Interfaces:**
- Consumes: `StarLevels` (tarea 3), `RoomComfort.of` (tarea 1), `BuildCommands.stars_provider`
  (tarea 2).
- Produces:
  ```gdscript
  class_name StarProgress extends RefCounted
  signal goal_completed(star: int, goal_index: int)   # star = la que se persigue (1..5)
  signal star_earned(stars: int)
  var enabled: bool
  func _init(levels: StarLevels, rooms: RoomRegistry, guests: GuestRegistry, staff: StaffRegistry,
          reputation: Reputation, ledger: Ledger, clock: GameClock, grid: GridMap2D,
          guest_rules: GuestRules) -> void
  func get_levels() -> StarLevels
  func get_stars() -> int
  func max_stars() -> int
  func is_complete() -> bool
  func is_unlocked(required_stars: int) -> bool       # not enabled or stars >= required
  func next_level() -> StarLevel                       # null si completo o desactivado
  func is_goal_done(goal_index: int) -> bool           # de la siguiente estrella
  func goal_value(goal: StarGoal) -> float
  func best_day_income() -> int
  func update() -> void
  func recognize_existing() -> int                     # sin premios ni señales
  func debug_set_stars(stars: int) -> void             # pruebas con ventana: fija y limpia `done`
  func debug_complete_goals() -> void                  # pruebas con ventana: tacha todas
  func serialize() -> Dictionary                       # (tarea 5)
  func restore(data: Dictionary, reader: SaveReader) -> void  # (tarea 5)
  ```
  `GameState.new(..., p_guest_rules, p_star_levels: StarLevels = null)` (null →
  `StarLevels.disabled()`; si está activo llama a `check_catalogs(room_types, staff_rules)`);
  `var stars: StarProgress`; `build.stars_provider = stars.get_stars` solo si `enabled`;
  `tick()` termina con `stars.update()`. `new_hotel_game(economy_rules, staff_rules, guest_rules,
  p_star_levels: StarLevels = null)` usa `StarLevels.load_default()` por defecto.
  Medidas (nivel 0): ver la tabla del spec. `GUESTS_SERVED` = `guests.total_left_happy`;
  `STAFF_COUNT` = miembros con ese `type_id`; `COMFORT_ROOMS` = dormitorios operativos con
  `type.comfort_levels.find(nivel_alcanzado) >= índice del nivel pedido`. **`day_income`**:
  `_best_day_income` se actualiza en `update()` mirando los días desde `_last_seen_day` hasta el
  actual (ambos incluidos) con `ledger.get_day_total(día, STAY_DEPOSIT) + get_day_total(día,
  STAY_FINAL)`; `_last_seen_day` empieza en el día del reloj y no se guarda.
  Premio: `ledger.record(Ledger.Category.AWARD, reward, "Premio: %d estrella(s)" % stars)` (texto
  propio: `sim/` no usa `ui/`). Con premio 0 no se anota.

- [ ] **Step 1: Write the failing tests** en `tests/test_star_progress.gd` (con un `StarLevels.parse`
  de prueba cuando haga falta aislar una meta; hoteles de `HotelFixture.build(..., GuestRules.load_default())`
  pasando los niveles a mano, o `GameState.new(..., levels)`):
  - `test_disabled_is_neutral`: `GameState.new()` → `enabled` false, `is_unlocked(5)` true,
    `update()` no anota nada, `build.stars_provider.is_null()`.
  - `test_new_hotel_game_starts_without_stars`: `get_stars() == 0`, `max_stars() == 5`,
    `is_unlocked(0)` true, `is_unlocked(2)` false, el sofá da `LOCKED`.
  - Una por tipo de meta: `test_measures_operational_rooms`, `test_measures_reception_reachable`,
    `test_measures_staff_count`, `test_measures_guests_served`, `test_measures_reputation`,
    `test_measures_comfort_rooms` (Lujosa cuenta como Cómoda), `test_day_income_counts_only_stays`
    (una venta de 1000 € no sube `best_day_income`).
  - `test_day_income_counts_a_payment_on_a_day_that_just_ended` (anota un `STAY_FINAL` con
    `day_override` del día anterior tras cambiar de día, o avanza el reloj de 23:59 a 00:01 en un
    tick con el cobro anotado antes: debe contar).
  - `test_a_goal_stays_done_when_the_value_drops` (reputación por encima y luego por debajo).
  - `test_completing_a_level_earns_one_star_per_tick_and_pays`: dos niveles de metas triviales →
    primer `update()` da 1 estrella y +premio (`AWARD`), el segundo da la 2.ª; señales
    `goal_completed` y `star_earned(1)`, `star_earned(2)` en orden.
  - `test_recognize_existing_cascades_without_rewards_or_signals`.
  - `test_complete_progress_stops` (`is_complete()`, `next_level() == null`, `update()` no hace nada).
  - `test_ledger.gd`: `AWARD` cuenta como ingreso del día; `test_money_texts.gd`: etiqueta «Premios».
- [ ] **Step 2: Run** `--import` y las suites → fallan.
- [ ] **Step 3: Implement** `Ledger.AWARD`, la etiqueta, `StarProgress` (sin `serialize/restore`
  aún) y el cableado de `GameState`.
- [ ] **Step 4: Run** la suite entera → 0 fallos (atención a los tests sobre `new_hotel_game`, p. ej.
  `test_street_arrivals.gd` y `test_save_game.gd::_street_hotel`: ahora pueden ganar la 1.ª
  estrella; ajusta saldos esperados solo si un test los comprueba al céntimo).
- [ ] **Step 5: Commit** «Objetivos: progreso por estrellas con premios».

### Task 5: Guardado versión 6

**Files:**
- Modify: `sim/star_progress.gd` (`serialize`, `restore`), `sim/save_game.gd` (VERSION 6,
  `serialize`, `restore`, `migrate`, `_pad_ledger_days`), `tests/test_save_game.gd`,
  `tests/test_save_reviews.gd` / `test_save_furniture.gd` (lo que mire la versión o migre a mano)

**Interfaces:**
- Produces: sección `"stars": {"enabled": bool, "stars": int, "done": [int], "best_day_income":
  int}`; con `"recognize": true` (solo la pone `migrate`) se recalcula `best_day_income` desde todos
  los días del libro y se llama a `recognize_existing()`. `SaveGame.STARS_MIGRATION_WARNING_FORMAT
  = "Partida de una versión anterior: se le reconocen %d estrella(s)"`.
  `SaveGame.restore` lee `stars.enabled` **antes** de crear el `GameState` y le pasa
  `StarLevels.load_default()` o `StarLevels.disabled()` como 8.º parámetro; `stars` se restaura al
  final (tras `economy`). `_pad_ledger_days(data, from_size: int)` rellena con ceros hasta
  `Ledger.CATEGORY_COUNT` solo los días con exactamente `from_size` totales; `migrate` lo llama con
  6 si `from_version < 3` y con 8 si `from_version < 6`.
  Errores: `stars` < 0 o > `StarLevels.MAX_STARS`, `done` con índices negativos o repetidos,
  `best_day_income` < 0. Avisos (recorte): más estrellas que niveles → recorta y vacía `done`;
  índices de `done` fuera de las metas de la siguiente estrella → se quitan.

- [ ] **Step 1: Write the failing tests** en `tests/test_save_game.gd`:
  - `test_stars_round_trip` (hotel con `GameState.new(..., StarLevels.load_default())`, 1 estrella
    y una meta tachada: guardar y cargar da el mismo texto y mismo `get_stars()`/`is_goal_done`).
  - `test_a_loaded_game_with_stars_continues_exactly_like_the_original` (como
    `test_a_loaded_game_continues_exactly_like_the_original`, con niveles de prueba que se cumplen
    durante los ticks posteriores a cargar: ambos ganan la estrella en el mismo paso y los textos
    coinciden).
  - `test_a_version_5_game_gets_its_stars_recognized` (partida actual rebajada a mano a la versión
    5: quitar `stars`, recortar los días del libro a 8 totales; al cargar tiene las estrellas que
    cumple, sin movimientos `AWARD` y con el aviso del formato).
  - `test_broken_stars_are_rejected` (estrellas −1 y 6, índice repetido, `best_day_income` −1).
  - `test_more_stars_than_levels_are_trimmed_with_a_warning`.
  - Ajusta `test_migrate_pads_only_the_old_ledger_days` si hace falta (siguen rechazándose 5 y 7).
- [ ] **Step 2: Run** → fallan.
- [ ] **Step 3: Implement**.
- [ ] **Step 4: Run** la suite entera → 0 fallos.
- [ ] **Step 5: Commit** «Objetivos: guardado versión 6 con las estrellas».

### Task 6: Textos, botón, panel de metas y avisos

**Files:**
- Create: `ui/star_texts.gd`, `ui/stars_button.gd`, `ui/stars_panel.gd`, `tests/test_star_texts.gd`
- Modify: `view/main.gd` (fila del saldo, `KEY_G`, avisos, abrir el panel en partida nueva),
  `tests/run_tests.gd`

**Interfaces:**
- Consumes: `StarProgress` (tarea 4), `FurnitureTexts.stars_text` (tarea 2).
- Produces:
  ```gdscript
  class_name StarTexts
  static func button_text(stars: int, max_stars: int) -> String     # "★★☆☆☆  [G]"
  static func title(stars: int, max_stars: int) -> String            # "Hotel sin estrellas" / "Hotel de 1 estrella" / "Hotel de N estrellas"
  static func goal_line(goal: StarGoal, value: float, done: bool, room_types: RoomTypeCatalog,
          staff_rules: StaffRules) -> String
  static func goal_completed_notice(goal: StarGoal, room_types: RoomTypeCatalog,
          staff_rules: StaffRules) -> String                         # "Meta cumplida: …"
  static func star_earned_notice(stars: int, unlocked: Array[FurnitureType], reward: int) -> String
  static func unlocked_by(star: int, furniture: FurnitureCatalog) -> Array[FurnitureType]
  class_name StarsButton extends Button   # setup(progress: StarProgress); oculto si desactivado
  class_name StarsPanel extends PanelContainer
  # setup(progress, furniture, room_types, staff_rules); is_open(); set_open(bool); toggle();
  # get_plain_text() -> String
  ```
  Línea de meta: marca «✓ » (tachada) u «○ » y luego, si la meta trae `text` (del JSON), «{text}:
  v/t»; si no, el texto por defecto de su tipo: `OPERATIONAL_ROOMS` «Habitaciones «{Nombre del
  tipo}» operativas: v/t»; `STAFF_COUNT` «{Nombre del puesto}: v/t contratados»; `GUESTS_SERVED`
  «Huéspedes atendidos: v/t»; `REPUTATION` «Reputación: 5,8 / 6,0» (una cifra decimal con coma,
  como `ReviewTexts`); `DAY_INCOME` «Mejor día de ingresos: 320 € / 400 €» (`MoneyTexts.format`);
  `COMFORT_ROOMS` «Dormitorios {nivel} o mejor: v/t». `RECEPTION_REACHABLE` nunca lleva cifras:
  «Una puerta une la recepción con la acera» (o su `text`).
  Aviso de estrella: «¡Tu hotel ya tiene ★★★! Desbloqueado: Armario. Premio: +1.000 €» (sin
  desbloqueos ni premio, se omiten esas partes; con todas: «¡Hotel de 5 estrellas!»).
  Panel: anclado a la izquierda bajo la barra de herramientas (no al centro: en una partida nueva se
  abre solo y no debe tapar el mapa central), `MOUSE_FILTER_IGNORE`, estilo de `ReputationPanel`,
  se refresca cada 0,25 s mientras está abierto; contenido: título, «Siguiente: ★★★ Hotel acogedor»,
  una línea por meta, «Premio: +1.000 €», «Desbloquea: Armario»; completo: «¡Hotel de 5 estrellas!
  Has cumplido todas las metas».
  `main.gd`: `StarsButton` entre «Personal» y la reputación; `KEY_G` → `stars_panel.toggle()`;
  `goal_completed`/`star_earned` → `notice_label.show_notice`; si el estado se creó como partida
  nueva (`initial_state == null` en `_ready`) y el progreso está activo, el panel empieza abierto.

- [ ] **Step 1: Write the failing tests** en `tests/test_star_texts.gd`: `button_text(2, 5) ==
  "★★☆☆☆  [G]"`; `title(0,5)`, `title(1,5)`, `title(3,5)`; `goal_line` de cada tipo con sus
  cifras y la marca; `star_earned_notice(3, [armario], 1000)`; `unlocked_by(2, catálogo real)` =
  mesilla y alfombra (orden del catálogo).
- [ ] **Step 2: Run** → falla.
- [ ] **Step 3: Implement** textos, botón, panel y cableado de `main.gd`.
- [ ] **Step 4: Run** la suite entera y arranca `"$GODOT" --path . --quit` sin errores de parseo.
- [ ] **Step 5: Commit** «Objetivos: panel de metas, botón de estrellas y avisos».

### Task 7: Fila de muebles bloqueados y pantalla de final

**Files:**
- Create: `ui/victory_panel.gd`
- Modify: `ui/build_toolbar.gd` (`setup` recibe `stars: StarProgress = null`), `view/main.gd`,
  `tests/test_build_toolbar.gd`

**Interfaces:**
- Produces: `BuildToolbar.setup(controller, catalog, furniture = null, stars: StarProgress = null)`;
  un botón bloqueado: `disabled = true`, texto `"%s %s" % [nombre, FurnitureTexts.stars_text(n)]`,
  `tooltip_text = "Se desbloquea con %d estrellas"`; se rehace con `star_earned`.
  `class_name VictoryPanel extends PanelContainer`: `setup(state: GameState)`, `open()`, `is_open()`,
  `get_continue_button() -> Button`; centrado, `MOUSE_FILTER_STOP`; «¡Hotel de 5 estrellas!», día de
  juego, huéspedes atendidos (`total_left_happy`), reputación y saldo; «Seguir jugando» lo cierra.
  Al abrir pausa el reloj (`clock.set_speed(PAUSED)`) recordando la velocidad; al cerrar la
  restaura (si ya estaba en pausa, sigue). `main.gd` lo abre con `star_earned` cuando
  `stars.is_complete()`.

- [ ] **Step 1: Write the failing tests** en `tests/test_build_toolbar.gd`:
  `test_locked_furniture_buttons_are_disabled` (con `new_hotel_game`: sofá desactivado con «Sofá
  ★★★★», cama activa con su precio) y `test_buttons_unlock_when_a_star_is_earned`
  (`debug_set_stars(3)` + emitir `star_earned(4)` o ganarla con `debug_complete_goals()` y
  `update()`: el sofá se activa con su precio).
- [ ] **Step 2: Run** → falla.
- [ ] **Step 3: Implement** la fila y `VictoryPanel`, y conéctalos en `main.gd`.
- [ ] **Step 4: Run** la suite entera y `--quit`.
- [ ] **Step 5: Commit** «Objetivos: muebles bloqueados en la barra y pantalla de final».

### Task 8: Comprobaciones con ventana y documentación

**Files:**
- Modify: `tests/interaction_check.gd`, `tests/menu_check.gd` (si algo cambia), `CLAUDE.md` y
  `AGENTS.md` (idénticos)

- [ ] **Step 1: `interaction_check.gd`**: al empezar, comprobar que el panel de metas está abierto
  (partida nueva) y que la tecla `G` real lo cierra y lo abre; luego
  `_main.state.stars.debug_set_stars(5)` para que las comprobaciones de siempre puedan colocar
  cualquier mueble. Sección nueva `_check_stars` (al final, antes de `_check_saves`):
  `debug_set_stars(1)`; el botón del sofá está desactivado; con la herramienta Muebles elegida a mano
  para el sofá (`build_controller.select_furniture(&"sofa")`), un clic real sobre suelo no lo coloca
  y la vista previa dice «Se desbloquea con ★★★★»; `debug_complete_goals()` + unos fotogramas: el
  botón dice «★★☆☆☆  [G]», el aviso nombra «Mesilla, Alfombra», el saldo sube 500 € y el botón de la
  mesilla se activa; `debug_set_stars(4)` + `debug_complete_goals()`: aparece la pantalla de final,
  el reloj queda en pausa, un clic real en «Seguir jugando» la cierra y devuelve la velocidad.
  Captura 32.ª (`_save_args(31)`) del panel de metas y 33.ª (`_save_args(32)`) de la pantalla de
  final. Deja `debug_set_stars(5)` al acabar.
- [ ] **Step 2: Run** `"$GODOT" --path . --script res://tests/interaction_check.gd` → «0 fallos»
  (sin mover el ratón sobre la ventana).
- [ ] **Step 3: Run** `"$GODOT" --path . --script res://tests/menu_check.gd` → todo OK.
- [ ] **Step 4: Documenta** en CLAUDE.md (y copia idéntica en AGENTS.md): sección «Objetivos y
  estrellas» (catálogo, medidas, tachado, premio, bloqueo, señales `goal_completed`/`star_earned`),
  la regla nueva del confort en «Requisitos y confort», el 8.º parámetro de `GameState.new`, la
  versión 6 del guardado, la categoría `AWARD`, la tecla `G` en «Controles», los archivos nuevos en
  «Estructura de carpetas», las capturas 32.ª y 33.ª. Comprueba `diff CLAUDE.md AGENTS.md` vacío.
- [ ] **Step 5: Run** la suite entera una última vez → 0 fallos, sin `SCRIPT ERROR`.
- [ ] **Step 6: Commit** «Objetivos: comprobación con ventana y documentación».
