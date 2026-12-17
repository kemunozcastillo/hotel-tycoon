# Pulido de interfaz y comodidad — plan de implementación

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deshacer/rehacer la construcción, ordenar el HUD a 1280x720, ayudas y atajos, menú de
opciones y refresco espaciado de los paneles.

**Architecture:** El historial vive en `sim/` (`BuildHistory` en `BuildCommands`); deshacer planifica
la orden contraria con los planes de siempre y la pasa por `quote` + `execute` con un destino forzado
para lo retirado. `GameState.undo_build/redo_build` añade la restauración de tipos. La UI solo llama a
esos dos métodos y escucha `history.changed`. Los ajustes de pantalla son `DisplaySettings` (vista),
en el mismo `settings.cfg` que el sonido.

**Tech Stack:** Godot 4.7.2, GDScript con tipado estático, suite headless propia (`TestCase`).

**Spec:** `docs/superpowers/specs/2026-12-17-pulido-interfaz-design.md`

## Global Constraints

- `sim/` sin nodos ni vista; `view/`/`ui/` solo leen `sim/` y reaccionan a señales (CLAUDE.md).
- Tipado estático en todo; nombres en inglés; comentarios y textos en español; privados con `_`;
  señales en pasado.
- No cambiar cifras de `data/*.json` ni el formato de guardado (sigue en la versión 7); el historial
  no se guarda.
- Escala de la interfaz: solo 0,8 / 0,9 / 1,0 / 1,1 / 1,2. Velocidad de cámara: 0,5 / 1 / 1,5 / 2.
- `BuildHistory.MAX_RECORDS` = 50. `RefreshThrottle.INTERVAL` = 0,25 s.
- Tras añadir `class_name`: `"$GODOT" --headless --path . --import`. Suite: `timeout 600 "$GODOT"
  --headless --path . --script res://tests/run_tests.gd` (mirar siempre que no haya `SCRIPT ERROR`).
  Suites sueltas: `... run_tests.gd -- test_xxx.gd`.
- `GODOT="C:/Proyectos/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe"`.
- Cada suite nueva se registra en `SUITES` de `tests/run_tests.gd`.
- Commits con la línea `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`; nada de push ni
  tocar `main`.

## Review Focus

1. **Deshacer a mitad de un arrastre** (Ctrl+Z con el botón pulsado): no debe deshacer el trazo en
   curso a medias ni romper el grupo → Task 4 (Ctrl+Z se ignora mientras `has_cancelable_action()`
   tenga un arrastre; test en `test_build_history.gd`: `undo` con un grupo abierto no hace nada).
2. **Deshacer tras cargar una partida**: el historial empieza vacío, los botones desactivados → Task 4
   (test: `GameState` restaurado con `SaveGame.restore` tiene `build.history.can_undo() == false`).
3. **Deshacer una orden que no cambió nada** (pintar sobre suelo existente): no apila registros
   vacíos → Task 2 (test `test_noop_orders_are_not_recorded`).
4. **Rehacer cuando no hay dinero**: atómico, `funds_insufficient` y el registro sigue en rehacer →
   Task 3 (test `test_redo_without_money_keeps_the_record`).
5. **Escala de la interfaz distinta de 100 % y clic en el mapa**: el clic debe caer en la celda bajo
   el ratón → Task 8 (comprobación con ventana en `interaction_check`).

---

### Task 1: Destino forzado de lo retirado y piezas recogidas de un montón

**Files:**
- Modify: `sim/build_op.gd`, `sim/build_quote.gd`, `sim/build_commands.gd` (`execute`)
- Create: `tests/test_build_disposal.gd` (+ registrar en `tests/run_tests.gd`)

**Interfaces:**
- Produces:
  - `enum BuildOp.Disposal { BY_MODE, SELL, RESTOCK }`, `var disposal: BuildOp.Disposal = BY_MODE`.
    `SELL`: se vende siempre. `RESTOCK`: al inventario si cabe (sin montón aunque haya personal),
    si no se vende. `BY_MODE`: lo de hoy.
  - `var take_pile: bool = false` y `var take_pile_cell: Vector2i`: la pieza nueva (`needed_kind`) se
    toma primero del montón de `take_pile_cell` en `level` si tiene una de ese tipo (gratis, con su
    estado: usada antes que nueva), si no del inventario, si no se compra.
  - `BuildQuote.evaluate(..., piles: PiecePiles = null)`: simula ambas cosas igual que `execute`
    (lleva la cuenta de lo que ya ha tomado de cada montón). Nuevo campo `from_piles: int`.
  - `PiecePiles.take_kind(cell: Vector2i, level: int, kind: int) -> int`: saca una pieza de ese
    tipo (usada primero) y devuelve su estado o −1.

- [ ] **Step 1: Tests que fallan** en `tests/test_build_disposal.gd` (estado con
  `GameState.new(Vector2i(12, 10), null, rules)`, `rules.start_money = 1000`, y para personal
  `HotelFixture.staffed_rules()` como 5.º parámetro):
  - `test_sell_disposal_sells_even_in_store_mode`: suelo puesto, `removal_mode = STORE`, op de
    quitar con `disposal = SELL` → saldo 1000, inventario vacío.
  - `test_restock_goes_to_inventory_without_piles_when_staff_required`: con personal y un almacén
    (`build_room` 2x2 + tipo `storage`), quitar con `RESTOCK` → `inventory.total(FLOOR) == 1`,
    `piles.total_items() == 0`.
  - `test_restock_without_room_sells`: sin almacén y `limited_storage` → se vende.
  - `test_take_pile_uses_the_pile_piece_for_free`: `piles.add(c, 0, FLOOR, USED)`, op de poner suelo
    con `take_pile` en `c` → saldo sin cambiar, montón vacío, `pieces.floor_condition == USED`.
  - `test_take_pile_falls_back_to_inventory_then_buys`.
  - `test_quote_matches_execute_for_disposals`: para cada caso, `quote(ops).net_money()` == cambio
    del saldo tras `execute(ops)`.
- [ ] **Step 2:** Correr `-- test_build_disposal.gd`; deben fallar (propiedades inexistentes).
- [ ] **Step 3:** Implementar los campos, `PiecePiles.take_kind`, y respetarlos en
  `BuildQuote.evaluate` (paso de retirar y de poner) y en `BuildCommands.execute` (pasos 1 y 2;
  `quote()` pasa `piles`). Lo tomado de un montón usado se marca usado (paso 5).
- [ ] **Step 4:** La suite nueva y `test_build_costs.gd`, `test_hauling.gd`, `test_furniture_build.gd`
  pasan.
- [ ] **Step 5:** Commit «Deshacer: destino forzado y piezas desde un montón».

### Task 2: Historial de órdenes (anotar y agrupar)

**Files:**
- Create: `sim/build_history.gd` (`BuildHistory`, con las clases internas `BuildRecord` y
  `BuildChange`)
- Modify: `sim/build_commands.gd` (`execute` anota; `begin_group`/`end_group`)
- Create: `tests/test_build_history.gd`

**Interfaces:**
- Produces:
  - `class BuildChange`: `enum Kind { FLOOR, EDGE, FURNITURE, ELEVATOR }`, `kind`, `level`, `cell`,
    `edge: Edge`, `floor_before/floor_after: CellTypes.FloorType`, `edge_before/edge_after:
    CellTypes.EdgeType`, `furniture_type: FurnitureType`, `origin`, `rotation`, `elevator_type:
    ElevatorType`, `placed: bool` (mueble/ascensor puesto; false = quitado), `from_stock: bool`
    (la pieza nueva salió del inventario o de un montón), `piled: bool`, `pile_cell: Vector2i` (la
    pieza retirada quedó en un montón ahí), `extra_cost: int`.
  - `class BuildRecord`: `changes: Array[BuildChange]` (orden de ejecución), `room_types:
    Array[Dictionary]` (`{level, cells: Array[Vector2i], type_id}`, Task 4), `func describe(kinds:
    PieceKinds) -> String` («12 suelos, 4 paredes»: cuenta por pieza puesta o quitada).
  - `BuildHistory`: `signal changed`, `const MAX_RECORDS: int = 50`, `push_undo(record)`,
    `push_redo(record)`, `pop_undo() -> BuildRecord`, `pop_redo() -> BuildRecord`,
    `peek_undo()/peek_redo() -> BuildRecord`, `can_undo()/can_redo() -> bool`, `clear_redo()`.
    `push_undo` desde una orden nueva vacía la pila de rehacer (parámetro `from_new_order: bool`).
  - `BuildCommands.history: BuildHistory`, `begin_group() -> void`, `end_group() -> void` (anidables
    con un contador; el registro se apila al cerrar el último), `is_grouping() -> bool`.
- [ ] **Step 1: Tests que fallan**:
  - `test_each_order_records_its_changes` (poner suelo: un registro con un cambio FLOOR
    NONE→BASIC, `from_stock` false).
  - `test_noop_orders_are_not_recorded` (pintar donde ya hay suelo).
  - `test_group_makes_one_record` (begin, 5 `place_floor`, end → 1 registro de 5 cambios).
  - `test_failed_order_is_not_recorded` (sin dinero).
  - `test_new_order_clears_redo` (con un registro en rehacer metido a mano, una orden lo vacía).
  - `test_history_keeps_at_most_50` (51 órdenes → 50; la primera fuera).
  - `test_records_piles_and_stock` (con personal y Guardar, quitar suelo → `piled`, `pile_cell`;
    poner con inventario → `from_stock`).
  - `test_demolish_records_furniture_and_upper_walls` (derribo con cama y pared arriba en planta 1:
    los cambios salen en el orden ejecutado).
  - `test_history_changed_signal`.
- [ ] **Step 2:** Correr; fallan.
- [ ] **Step 3:** Implementar. En `execute`, antes de `_apply_to_grid`, leer el estado de antes; tras
  aplicar con éxito crear el `BuildChange`. Una variable `_recording: BuildRecord` abierta por
  `begin_group` o por el propio `execute`; `_replaying: int` (0 normal, 1 deshacer, 2 rehacer) decide
  a qué pila va.
- [ ] **Step 4:** Pasa la suite nueva y toda la suite (nada más cambia de comportamiento).
- [ ] **Step 5:** Commit «Deshacer: historial de órdenes».

### Task 3: `undo()` y `redo()` en `BuildCommands`

**Files:**
- Modify: `sim/build_commands.gd`, `sim/furniture_placement.gd` y `sim/elevator_placement.gd`
  (parámetro opcional de celdas de montón que no estorban)
- Test: `tests/test_build_history.gd`

**Interfaces:**
- Consumes: Task 1 (`disposal`, `take_pile`), Task 2 (`BuildHistory`, registros).
- Produces:
  - `class BuildCommands.UndoResult`: `done: bool`, `reason: String` (vacío si `done`;
    «Nada que deshacer», «Nada que rehacer», «El mapa ha cambiado», «Hay un montón en medio», «No
    hay dinero suficiente»), `net_money: int`, `description: String`, `record: BuildRecord` (el que
    se aplicó, para los tipos de Task 4).
  - `BuildCommands.undo() -> UndoResult`, `redo() -> UndoResult`, `preview_undo() -> UndoResult` y
    `preview_redo() -> UndoResult` (sin ejecutar: para la ayuda del botón, con `net_money` del
    presupuesto).
  - `FurniturePlacement.check(..., ignored_piles: Dictionary = {})` y lo mismo en
    `ElevatorPlacement.check` y `BuildCommands.placement_problem`/`elevator_problem`: claves
    `Vector3i(x, y, nivel)` cuyos montones no cuentan.
- Reglas (de la spec): contrarias en orden inverso; muebles buscados por tipo, origen, giro y nivel;
  si una contraria no se planifica o el estado actual no es el «después» → `done = false` y el
  registro se queda. Deshacer: lo que retira una contraria lleva `RESTOCK` si `from_stock`, si no
  `SELL`; devuelve la excavación con `extra_income = extra_cost`. Lo que pone una contraria lleva
  `take_pile` si el cambio original tenía `piled`. Rehacer: `BY_MODE` y `take_pile` igual. Sin
  dinero: `funds_insufficient` (lo emite `execute`) y `reason` «No hay dinero suficiente».
- [ ] **Step 1: Tests que fallan** (economía con precios por defecto, `start_money` 1000):
  - `test_undo_place_floor_refunds_fully_while_new` (saldo vuelve a 1000).
  - `test_undo_after_it_is_used_refunds_85` (`clock.total_minutes += 61`; suelo de 10 → 8 de vuelta;
    saldo 998).
  - `test_undo_piece_from_inventory_goes_back_to_inventory` (inventario con 1 suelo USED, poner,
    deshacer → inventario 1 USED, saldo igual).
  - `test_undo_removal_rebuilds_paying` (quitar vendiendo, deshacer → suelo de vuelta y se paga).
  - `test_undo_redo_wall_door_and_shapes` (puerta sobre pared vuelve a pared; `build_room` 4x4
    deshecho deja el mapa vacío y redo lo repone).
  - `test_undo_demolish_restores_furniture_and_upper_walls_and_stairs`.
  - `test_undo_elevator_level` (poner 3 plantas en 3 órdenes, deshacer la última → `max_level`
    baja; rehacer la sube).
  - `test_undo_takes_back_the_pile_it_left` (personal, Guardar, quitar una cama → montón;
    deshacer → cama puesta, montón vacío, saldo igual).
  - `test_foreign_pile_blocks_undo` (otro montón en la huella → `reason` «Hay un montón en medio»).
  - `test_changed_map_refuses_undo` (registro cuyo «después» ya no está: quitar el suelo a mano con
    `grid.set_floor_type` → «El mapa ha cambiado», el registro sigue en la pila).
  - `test_redo_without_money_keeps_the_record`.
  - `test_undo_redo_cycles_never_make_money`: con `RandomNumberGenerator` semilla 7, 200 pasos al
    azar entre construir/quitar formas, deshacer y rehacer, con Vender y con Guardar (con
    almacén), y avanzando el reloj; tras cada paso, `ledger.balance + valor de venta del
    inventario y de los montones` nunca sube respecto al paso anterior salvo por las órdenes de
    venta normales (comparar con el valor antes de cada deshacer/rehacer: no sube).
  - `test_preview_undo_matches_undo` (`net_money` igual).
- [ ] **Step 2:** Correr; fallan.
- [ ] **Step 3:** Implementar `undo/redo/preview_*` (un `_plan_inverse(record, undoing: bool) ->
  Array[BuildOp]` común que devuelve vacío y el motivo si algo no encaja) y el parámetro
  `ignored_piles` (las `take_pile_cell` del propio plan, con la huella del mueble).
- [ ] **Step 4:** Pasan la suite nueva y toda la suite.
- [ ] **Step 5:** Commit «Deshacer: undo y redo en BuildCommands».

### Task 4: Tipos de habitación, `GameState` y pincel agrupado

**Files:**
- Modify: `sim/game_state.gd`, `sim/build_commands.gd`, `view/build_controller.gd`
- Test: `tests/test_build_history.gd`

**Interfaces:**
- Consumes: Task 3.
- Produces:
  - `BuildCommands.typed_rooms_provider: Callable` (`func() -> Array[Dictionary]`, entradas
    `{level, cells, type_id}`; vacío = no se anotan tipos). Al abrir un registro se toma la foto; al
    cerrarlo se quedan solo las habitaciones con alguna celda tocada por los cambios.
  - `GameState.undo_build() -> BuildCommands.UndoResult`, `GameState.redo_build() ->
    BuildCommands.UndoResult`: llaman a `build.undo()/redo()`, `rooms.refresh()` y, para cada
    entrada del registro, si la habitación en su primera celda que siga en una habitación está sin
    tipo, `rooms.set_room_type(id, type_id)`.
  - `BuildController`: `begin_group()` al empezar un trazo de pincel de Suelo/Pared/Puerta y
    `end_group()` en `_cancel_stroke` (solo si lo abrió); `is_dragging() -> bool`.
- [ ] **Step 1: Tests que fallan**: `test_undo_demolish_restores_room_type` (dormitorio amueblado
  con `HotelFixture.furnish`, `demolish_room`, `undo_build` → tipo `bedroom` y operativa);
  `test_undo_split_wall_keeps_types`; `test_redo_then_undo_again_restores_type`;
  `test_loaded_game_starts_without_history`; `test_undo_with_open_group_does_nothing`.
- [ ] **Step 2:** Correr; fallan.
- [ ] **Step 3:** Implementar; `GameState._init` conecta `typed_rooms_provider` a una función que
  recorre `rooms.get_levels()`/`get_rooms(nivel)` con tipo.
- [ ] **Step 4:** Toda la suite pasa.
- [ ] **Step 5:** Commit «Deshacer: tipos de habitación y trazos de pincel».

### Task 5: Refresco espaciado de los paneles

**Files:**
- Create: `ui/refresh_throttle.gd`, `tests/test_refresh_throttle.gd`
- Modify: `ui/hotel_status_label.gd`, `ui/agent_info_panel.gd`, `ui/staff_panel.gd`,
  `ui/finance_panel.gd`, `ui/money_button.gd`, `ui/clock_label.gd`, `ui/stars_panel.gd`,
  `ui/schedule_editor.gd`

**Interfaces:**
- Produces: `class_name RefreshThrottle extends RefCounted`, `const INTERVAL: float = 0.25`,
  `mark_dirty() -> void`, `should_refresh(delta: float) -> bool` (true si sucio o si se acumulan
  `INTERVAL`; reinicia ambos al devolver true). Cada panel: `refresh_now() -> void` público.
- [ ] **Step 1:** Tests: `test_starts_dirty`, `test_dirty_refreshes_next_call_once`,
  `test_refreshes_every_interval_without_marks`, `test_mark_resets_after_refresh`.
- [ ] **Step 2:** Correr; fallan.
- [ ] **Step 3:** Implementar y usarlo en los paneles: `_process(delta)` → `if
  _throttle.should_refresh(delta): _refresh()`. Marcan sucio: el resumen con `grid` (revisión vía
  `cell_changed`/`edge_changed`/`furniture_changed`), `rooms.*`, `guests` (sus señales de estado) y
  `staff`; el panel del agente con `agent_changed` y `show_agent`; finanzas y saldo con
  `ledger.balance_changed`; personal y horario con sus señales de `staff`.
- [ ] **Step 4:** Toda la suite pasa.
- [ ] **Step 5:** Commit «Interfaz: los paneles se rehacen como mucho 4 veces por segundo».

### Task 6: Nueva disposición del HUD

**Files:**
- Modify: `ui/build_toolbar.gd` (fila Tipos, Deshacer/Rehacer), `view/main.gd` (bloque de la
  derecha, fila de abajo, avisos, botones Inventario y Ayuda), `ui/floor_bar.gd`,
  `ui/removal_mode_bar.gd`, `ui/wall_mode_bar.gd` (sin posición propia: los coloca `main.gd` en un
  `BottomBar`), `ui/room_info_panel.gd`, `ui/agent_info_panel.gd` (más arriba), `ui/notice_label.gd`
  (encima de la fila de abajo), `ui/reputation_button.gd` (sin «(inicial)»), `ui/menu_style.gd`,
  `ui/finance_panel.gd`, `ui/inventory_panel.gd`, `ui/reputation_panel.gd`
- Create: `ui/bottom_bar.gd` (`BottomBar`: HBox centrado abajo con las tres barras y separadores)
- Test: `tests/test_build_toolbar.gd`

**Interfaces:**
- Consumes: Task 4 (`GameState.undo_build/redo_build`, `build.history.changed`, `preview_*`).
- Produces:
  - `BuildToolbar`: `get_types_toggle() -> Button`, `get_undo_button() -> Button`,
    `get_redo_button() -> Button`; `setup(..., history: BuildHistory = null)`; señales
    `undo_requested` y `redo_requested`. Los botones de tipo siguen saliendo de `get_type_button`.
  - `MenuStyle.hud_panel() -> StyleBoxFlat` (el gris oscuro semitransparente del HUD) y
    `MenuStyle.BOTTOM_BAR_HEIGHT: float` (lo que suben los paneles de abajo).
  - `HotelGame`: `inventory_button: Button`, `help_button: Button`, `bottom_bar: BottomBar`,
    `undo_build() -> void`, `redo_build() -> void` (llaman a `GameState`, muestran el aviso).
    `open_center_panel(panel: Control) -> void`: abrir finanzas, inventario, opiniones o atajos
    cierra los demás.
  - Los textos de aviso: `UndoTexts.result_notice(result: BuildCommands.UndoResult, undoing: bool)
    -> String` (`ui/undo_texts.gd`): «Deshecho: 12 suelos (+120 €)», «Rehecho: …», «No se puede
    deshacer: el mapa ha cambiado».
- [ ] **Step 1:** Tests que fallan en `test_build_toolbar.gd`: `test_types_row_opens_without_type`,
  `test_type_button_selects_type_tool`, `test_esc_closes_types_row`, `test_undo_buttons_follow_history`
  (desactivados al empezar; tras una orden, Deshacer activo), y en `tests/test_undo_texts.gd` los
  textos.
- [ ] **Step 2:** Correr; fallan.
- [ ] **Step 3:** Implementar la disposición de la spec (dibujo de la sección 2). El bloque de la
  derecha es un `VBoxContainer` con `grow_horizontal = GROW_DIRECTION_BEGIN` anclado arriba a la
  derecha; el resumen va debajo dentro del mismo bloque o anclado a su borde inferior; `StaffPanel` y
  `ScheduleEditor` siguen colgados de `hotel_status_label`. `ROW_MAX_WIDTH` se ajusta para que las
  filas no lleguen bajo el bloque.
- [ ] **Step 4:** Toda la suite pasa; `ui_showcase.gd` a 1280x720 sin solapes visibles.
- [ ] **Step 5:** Commit «Interfaz: nueva disposición del HUD».

### Task 7: Ayudas al pasar el ratón y ventana de atajos

**Files:**
- Create: `ui/help_texts.gd` (`HelpTexts`), `ui/shortcut_texts.gd` (`ShortcutTexts`),
  `ui/shortcuts_panel.gd` (`ShortcutsPanel`), `tests/test_help_texts.gd`,
  `tests/test_shortcut_texts.gd`
- Modify: `ui/build_toolbar.gd`, `ui/bottom_bar.gd` y las tres barras, `ui/stars_button.gd`,
  `ui/money_button.gd`, `ui/reputation_button.gd`, `view/main.gd` (F1, `?`, Ctrl+Z, Ctrl+Y,
  Ctrl+Mayús+Z)

**Interfaces:**
- Produces:
  - `HelpTexts.tool_tip(tool: BuildController.Tool) -> String`, `room_type_tip(type: RoomType,
    furniture: FurnitureCatalog) -> String` (área mín./máx., lado, puertas, muebles exigidos),
    `furniture_tip(type: FurnitureType, unlocked: bool) -> String` (tamaño, precio, confort, o
    «Se desbloquea con ★★★★»), `elevator_tip(type: ElevatorType, unlocked: bool) -> String`,
    `undo_tip(preview: BuildCommands.UndoResult, undoing: bool) -> String` («Deshacer [Ctrl+Z]: 12
    suelos (+120 €)» / «Nada que deshacer»), `panel_tip(title: String, key: String) -> String`.
  - `ShortcutTexts.groups() -> Array[Dictionary]` (`{title: String, rows: Array[PackedStringArray]}`
    con filas `[tecla, descripción]`; grupos Cámara, Construcción, Paneles, Reloj, Partida).
  - `ShortcutsPanel` (`PanelContainer` centrado, estilo `MenuStyle.hud_panel()`): `setup()`,
    `toggle()`, `is_open()`, `set_open(bool)`, `get_plain_text() -> String`.
- [ ] **Step 1:** Tests: `test_every_main_shortcut_is_listed` (cada tecla que atiende
  `HotelGame._unhandled_key_input` —F, F1, F5, F9, I, P, O, G, V, C, RePág, AvPág, Espacio, 1, 2, 3,
  Ctrl+Z, Ctrl+Y— y R, Esc, Mayús, Supr aparecen en algún grupo); `test_room_type_tip_lists_requirements`
  (el dormitorio dice su área mínima y «Cama»); `test_locked_furniture_tip_says_stars`;
  `test_undo_tip_with_and_without_history`.
- [ ] **Step 2:** Correr; fallan.
- [ ] **Step 3:** Implementar y poner `tooltip_text` en todos los botones del HUD (también
  Personal, Inventario, Ayuda, los de las tres barras y los de las filas). Deshacer/Rehacer
  actualizan su ayuda con `history.changed`. `main.gd`: F1 y `?` (`KEY_QUESTION` o `/` con Mayús)
  abren/cierran `ShortcutsPanel` (Esc también lo cierra antes de abrir la pausa); Ctrl+Z
  `undo_build()`, Ctrl+Y y Ctrl+Mayús+Z `redo_build()`, ignorados si
  `build_controller.is_dragging()`.
- [ ] **Step 4:** Toda la suite pasa.
- [ ] **Step 5:** Commit «Interfaz: ayudas y ventana de atajos».

### Task 8: Opciones

**Files:**
- Create: `view/display_settings.gd` (`DisplaySettings`), `ui/options_box.gd` (`OptionsBox`),
  `tests/test_display_settings.gd`, `tests/test_options_box.gd`
- Modify: `view/audio/audio_settings.gd` (guardar sin pisar otras secciones), `view/iso_camera.gd`
  (`ui_scale`, `speed_factor`), `ui/pause_menu.gd`, `ui/start_menu.gd`, `view/main.gd`,
  `tests/test_audio_settings.gd`

**Interfaces:**
- Produces:
  - `DisplaySettings`: `const SECTION := "display"`, `const UI_SCALES: Array[float] = [0.8, 0.9,
    1.0, 1.1, 1.2]`, `const CAMERA_SPEEDS: Array[float] = [0.5, 1.0, 1.5, 2.0]`, `var fullscreen:
    bool = false`, `var ui_scale: float = 1.0`, `var camera_speed: float = 1.0`, `var directory`,
    `static current() -> DisplaySettings`, `static load_from(dir := "user://") -> DisplaySettings`,
    `save() -> Error`, `apply(window: Window) -> void` (modo y `content_scale_factor`),
    `static nearest(value: float, allowed: Array[float]) -> float`, `signal changed`.
  - `IsoCamera.ui_scale: float` (zoom efectivo = zoom del jugador / `ui_scale`; `set_ui_scale(s)`
    conserva el zoom del jugador) y `IsoCamera.speed_factor: float` (multiplica `MOVE_SPEED`).
    `main.gd` los toma de `DisplaySettings.current()` al construir y en `changed`.
  - `OptionsBox extends VBoxContainer`: `setup(audio: AudioSettings, display: DisplaySettings)`,
    `get_sound_box() -> SoundSettingsBox`, `get_fullscreen_check() -> CheckBox`,
    `get_scale_button(scale: float) -> Button`, `get_speed_button(speed: float) -> Button`,
    `signal back_pressed`.
  - `PauseMenu.get_options_button() -> Button`, `open_options()`, `get_options_box() -> OptionsBox`;
    lo mismo en `StartMenu`. Esc en Opciones vuelve al menú.
- [ ] **Step 1:** Tests: `test_defaults`, `test_load_rounds_scale_to_allowed` (1.17 → 1.2),
  `test_bad_values_fall_back`, `test_save_and_load_roundtrip`, y en `test_audio_settings.gd`
  `test_saving_audio_keeps_display_section` y `test_saving_display_keeps_audio_section`;
  `test_options_box_saves_on_change` (en carpeta `user://test_settings`, emitiendo las señales a
  mano como hace `test_sound_settings_box.gd`); `test_camera_scale_keeps_world_size`
  (`IsoCamera` sin árbol: `set_ui_scale(1.2)` → `zoom` × 1.2 == zoom del jugador).
- [ ] **Step 2:** Correr; fallan.
- [ ] **Step 3:** Implementar (la casilla «Silencio» y la de pantalla completa, legibles sobre el
  fondo oscuro). Al arrancar, `StartMenu._ready` aplica
  `DisplaySettings.current().apply(get_window())`. Las comprobaciones con ventana no deben escribir
  ajustes del jugador: `OptionsBox` guarda en `display.directory`, que las comprobaciones cambian a
  una carpeta de prueba.
- [ ] **Step 4:** Toda la suite pasa.
- [ ] **Step 5:** Commit «Interfaz: menú de opciones».

### Task 9: Comprobaciones con ventana, capturas y documentación

**Files:**
- Modify: `tests/interaction_check.gd`, `tests/menu_check.gd`, `tests/ui_showcase.gd` (ya creado:
  añadir las filas Tipos, la ventana de atajos y una ayuda visible), `CLAUDE.md`, `AGENTS.md`
- [ ] **Step 1:** `interaction_check`: las comprobaciones que pulsan un tipo abren antes la fila
  Tipos con clic real; nueva `_check_undo` (pintar 3 suelos arrastrando, Ctrl+Z real → 0 suelos y
  saldo igual; Ctrl+Y → 3; botón Deshacer con clic real; su `tooltip_text` dice «12»/«3 suelos»
  según el caso); `_check_help` (F1 real abre y cierra; el botón Ayuda; el botón Inventario abre el
  inventario y cierra finanzas); `_check_layout` (regla de no solapamiento de la spec, con saldo
  −99.999.999 €, cada fila abierta por turno; a escala 1,2 con las filas cerradas; un clic real a
  escala 1,2 pone suelo en la celda bajo el ratón). `menu_check`: Opciones en el inicio y en la
  pausa (volumen como hoy, pantalla completa, escala, velocidad, Volver y Esc).
- [ ] **Step 2:** Correr `interaction_check.gd` y `menu_check.gd` con ventana: 0 fallos.
- [ ] **Step 3:** CLAUDE.md y AGENTS.md (idénticos): deshacer en «Modelo» (historial, «vuelve a su
  origen», montones, tipos), estructura de carpetas, controles nuevos (Tipos, Ctrl+Z/Y, F1/?,
  Inventario, Ayuda, Opciones), `settings.cfg` con la sección `display`, el refresco espaciado en
  «Rendimiento» (quitar de pendientes lo resuelto), `ui_showcase.gd` en «Verificación con ventana».
  `diff CLAUDE.md AGENTS.md` vacío.
- [ ] **Step 4:** Suite completa sin fallos ni `SCRIPT ERROR`; capturas «después» con
  `ui_showcase.gd` y `art_showcase.gd`.
- [ ] **Step 5:** Commit «Interfaz: comprobaciones con ventana y documentación».

### Task 10: Revisión final

- [ ] **Step 1:** Revisión de toda la rama (subagente revisor) contra la spec y el plan.
- [ ] **Step 2:** Corregir lo encontrado, repetir suite y comprobaciones con ventana.
- [ ] **Step 3:** Commit «Interfaz: arreglos de la revisión final» y notas para la fusión en la
  carpeta compartida (`interfaz.md`: archivos tocados fuera de `ui/`, posibles roces con la sesión
  de equilibrio).
