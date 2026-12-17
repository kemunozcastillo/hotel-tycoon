# Estilo visual «clásico cálido» Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Sustituir el arte provisional por un estilo «clásico cálido» generado por código, centralizado en un objeto `ArtStyle` para que mañana haya más estilos.

**Architecture:** `ArtStyle` (view/) reúne paleta, acabados de suelo y recetas de muebles. Pintores estáticos (`GroundPainter`, `WallPainter`, `IsoBox`) dibujan las texturas y las cajas; `TilesetFactory`, `LevelView`, `FurnitureLayer`, `AgentView` y `PilesLayer` les piden todo al estilo activo (`ArtStyle.current()`). La simulación no cambia.

**Tech Stack:** Godot 4.7.2, GDScript con tipado estático, `Image.fill_rect` por columnas, `CanvasItem.draw_*`.

**Spec:** `docs/superpowers/specs/2026-12-16-arte-estilo-design.md`

## Global Constraints

- Solo `view/`, `tests/` y documentación; `view/main.gd` solo una línea de cableado; nada en `sim/`, `data/`, `ui/` ni en el guardado.
- Se mantienen: `IsoProjection` (64x32), `TilesetFactory.WALL_Y_SORT_ORIGIN = -8`, `WallStyle` (48/14/3 px), `SORT_OFFSET = 1.0` de muebles y montones, la posición del agente en sus pies, y las firmas `TilesetFactory.build(terrain)`, `edge_state`, `wall_coords`, `terrain_coords`, `FurnitureLayer.top_point`, `PilesLayer.top_face_point / draw_crate / crate_count`, `AgentView.body_color_of`.
- Texturas por columnas con `fill_rect`; los rombos de suelo y terreno (64x32, pocos) pueden ir píxel a píxel. `test_building_the_tileset_is_fast` sigue por debajo de su umbral y la medida real debe quedar en pocos ms.
- Colores planos por banda (sin degradados) en todo lo que mira una comprobación de píxeles; tolerancia de `_close` = suma de diferencias RGB < 0,12.
- Nombres en inglés, comentarios en español, tipado estático en todo.
- Comandos: `GODOT="C:/Proyectos/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe"`; tras crear un `class_name`, `"$GODOT" --headless --path . --import`; suite: `timeout 600 "$GODOT" --headless --path . --script res://tests/run_tests.gd`.

## Review Focus

- Un tipo de habitación sin acabado en el estilo (p. ej. uno nuevo en el JSON): usa el acabado por defecto, sin error.
- Dividir, ampliar o derribar una habitación con tipo: las celdas que dejan de pertenecerle vuelven al acabado de pasillo (no se quedan con la moqueta).
- Un mueble del catálogo sin receta: se dibuja como la caja de hoy.
- Paredes en las esquinas y extremos sueltos con el grosor: sin huecos ni trozos que asomen por delante de un agente en la celda contigua.
- Cargar una partida (`main.gd: _build()` rehace la vista): los suelos salen con su acabado desde el principio.

---

### Task 1: `ArtStyle` y suelos/terreno con textura

**Files:**
- Create: `view/art_style.gd`, `view/floor_finish.gd`, `view/ground_painter.gd`, `tests/test_art_style.gd`
- Modify: `view/tileset_factory.gd` (fuente de suelo por acabado; terreno con `GroundPainter`), `tests/test_terrain_view.gd` (si cambia algo del arte), `tests/run_tests.gd` (registrar la suite)

**Interfaces:**
- Produces:
  - `class_name FloorFinish extends RefCounted`: `enum Pattern { PLANKS, CARPET, TILES, PARQUET, CONCRETE }`, `var id: StringName`, `var pattern: Pattern`, `var base: Color`, `var accent: Color`; `func _init(p_id, p_pattern, p_base, p_accent)`.
  - `class_name ArtStyle extends RefCounted`: `static func current() -> ArtStyle`, `static func set_current(style: ArtStyle) -> void`, `static func classic_warm() -> ArtStyle`; `var floor_finishes: Array[FloorFinish]` (el 0 es el de pasillo, el de por defecto), `var room_floors: Dictionary` (id de tipo → id de acabado), `func floor_index_for(room_type_id: StringName) -> int` (índice en `floor_finishes`; 0 si no hay entrada o el id es vacío). Paleta (campos `Color`): `wall_face_x`, `wall_face_y`, `wall_cap`, `wall_wainscot_x`, `wall_wainscot_y`, `wall_base`, `wood_dark`, `wood_mid`, `wood_light`, `door_leaf`, `skin`, `outline`, `shadow`, `crate_top`, `crate_left`, `crate_right`, `crate_outline`, `street_marking`, `curb`, más los que añadan las tareas 3-5 (cada tarea los declara en su paso).
  - `GroundPainter.paint_finish(image: Image, offset_x: int, finish: FloorFinish) -> void` y `GroundPainter.paint_terrain(image: Image, offset_x: int, terrain: TerrainType, style: ArtStyle) -> void`: rombo 64x32 en `(offset_x, 0)`.
  - `TilesetFactory.floor_coords(finish_index: int) -> Vector2i` = `(finish_index, 0)`; `GROUND_BASIC_COORDS` se queda como `floor_coords(0)`.

Acabados de `classic_warm()` (ids): `corridor` (PLANKS, tarima de roble claro), `carpet` (CARPET, granate apagado con ribete), `tiles` (TILES, baldosa crema y blanca), `parquet` (PARQUET, espiga o damero de madera media), `concrete` (CONCRETE, gris cálido). `room_floors`: `bedroom → carpet`, `bathroom → tiles`, `reception → parquet`, `storage → concrete`.

- [ ] **Step 1: Write the failing tests** (`tests/test_art_style.gd`)
  - `test_current_is_classic_warm_by_default`: `ArtStyle.current()` no es null y su `floor_finishes[0].id == &"corridor"`.
  - `test_every_room_type_of_the_data_has_a_known_finish`: para cada tipo de `RoomTypeCatalog.load_default()`, `floor_index_for(tipo.id)` está en rango, y los cuatro tipos del archivo dan índices distintos de 0.
  - `test_unknown_room_type_uses_the_default_finish`: `floor_index_for(&"spa") == 0` y `floor_index_for(&"") == 0`.
  - `test_ground_source_has_one_tile_per_finish`: la fuente `GROUND_SOURCE_ID` de `TilesetFactory.build()` tiene `floor_finishes.size()` tiles; el centro (32,16) de cada uno es opaco y la esquina (1,1) transparente.
- [ ] **Step 2: Run** — la suite falla: `ArtStyle` no existe.
- [ ] **Step 3: Implement** `FloorFinish`, `ArtStyle`, `GroundPainter` y la fuente de suelo de `TilesetFactory`. Patrones con coordenadas de celda `u = (x+0.5)/32 + (y+0.5)/16 - 1`, `v = (x+0.5)/32 - (y+0.5)/16 + ...` normalizadas a 0..1 a lo largo de los ejes de la cuadrícula; periodos que dividan 1 para que casen entre celdas; borde de celda sutil (oscurecer ~6% en `d > 0.94`). Terreno: el centro de la celda conserva el color del terreno; calle con textura de asfalto y una marca discontinua (`street_marking`) a lo largo del eje X, fuera del centro (un tile no sabe dónde está la acera, así que no hay bordillo propio: el borde de la acera hace de bordillo con `curb`); acera con losas grandes; césped con briznas.
- [ ] **Step 4: Run** `--import` y la suite → PASS (incluidos `test_terrain_view` y `test_wall_tileset`).
- [ ] **Step 5: Commit** «Arte: ArtStyle con acabados de suelo y terreno con textura».

### Task 2: Suelo según el tipo de habitación

**Files:**
- Modify: `view/level_view.gd`, `view/room_overlay.gd`, `view/main.gd` (una línea), `tests/interaction_check.gd` (solo si alguna comprobación de suelo lo necesita)
- Create: `tests/test_level_view_floors.gd` (registrar en `run_tests.gd`)

**Interfaces:**
- Consumes: `ArtStyle.floor_index_for`, `TilesetFactory.floor_coords`.
- Produces: `LevelView.setup(grid: GridMap2D, level: int, rooms: RoomRegistry = null)`; `LevelView.get_floor_coords(cell: Vector2i) -> Vector2i` ((-1,-1) sin suelo). `RoomOverlay.OPERATIONAL_TINT_ALPHA: float = 0.06`.

`LevelView` guarda `_room_cells: Dictionary` (id → `Array[Vector2i]`). Con `room_created/changed/type_changed` repinta las celdas viejas y las nuevas de esa habitación; con `room_removed`, las viejas. El acabado de una celda: el de `rooms.get_room_at(celda, nivel)` y su tipo (`rooms.get_type_of`), o 0. Sin `rooms`, siempre 0. `main.gd`: `level_view.setup(state.grid, LEVEL, state.rooms)`.

- [ ] **Step 1: Write the failing tests** (`tests/test_level_view_floors.gd`, con `GameState.new(Vector2i(12, 12))`, `state.rooms.refresh()` tras construir):
  - `test_floor_without_room_uses_the_corridor_finish`: suelo suelto → `get_floor_coords == floor_coords(0)`.
  - `test_typed_room_uses_its_finish`: `build_room(Rect2i(2,2,3,3))`, tipo `bedroom` → sus 9 celdas con `floor_coords(floor_index_for(&"bedroom"))`.
  - `test_removing_the_type_restores_the_default`: quitar el tipo → vuelve a 0.
  - `test_cells_leaving_a_room_go_back_to_the_default`: dormitorio de 4x3 partido por una pared → la parte sin tipo vuelve a 0 y la que conserva el id sigue en moqueta; `demolish_room` → sin suelo `(-1,-1)`.
  - `test_without_registry_everything_is_default`.
  - `test_setup_after_rooms_exist_paints_finishes`: con el dormitorio ya tipado antes de crear la vista (como al cargar una partida), sus celdas salen en moqueta desde `setup`.
  - `test_operational_typed_room_tint_is_faint`: `RoomOverlay.tint_of(room, tipo, estado_operativo).a == RoomOverlay.OPERATIONAL_TINT_ALPHA`; no operativo sigue `INCOMPLETE_TINT`.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement** en `LevelView`, `RoomOverlay.tint_of` y la línea de `main.gd`.
- [ ] **Step 4: Run** la suite → PASS; además `capture_view.gd` o `art_showcase.gd` para ver los suelos.
- [ ] **Step 5: Commit** «Arte: suelo según el tipo de habitación».

### Task 3: Paredes con grosor y puertas con hoja

**Files:**
- Create: `view/wall_painter.gd`
- Modify: `view/tileset_factory.gd` (delegar en `WallPainter`; quitar los `const` de color, que pasan al estilo), `tests/test_wall_tileset.gd`, `tests/interaction_check.gd` (comprobaciones de agente tapado por la pared: líneas ~515 y ~529)

**Interfaces:**
- Produces: `WallPainter.draw_edge(image: Image, offset_x: int, axis: Edge.Axis, state: int, style: ArtStyle) -> void`; `WallPainter.fill_convex(image: Image, points: PackedVector2Array, color: Color) -> void` (por columnas: para cada columna con centro `x+0.5`, el tramo vertical que corta el polígono → un `fill_rect`); `WallPainter.THICKNESS: float = 0.12` (fracción de celda hacia dentro de la celda dueña: +y de la cuadrícula para la arista X, +x para la Y); `WallPainter.WAINSCOT_PX: int = 12`; `ArtStyle.wall_colors_x() / wall_colors_y() -> Array[Color]` (todos los colores que puede tener la cara visible de esa arista: cara, zócalo, base, remate).

Bandas de la cara visible (desde la base): base oscura 2 px, zócalo de madera hasta `WAINSCOT_PX`, cara, cornisa 1 px, remate claro (cara de arriba con el grosor). LOW y FLAT recortan las mismas bandas. Puerta: jambas con marco de madera, dintel en FULL, umbral (`wood_mid`) en el suelo del hueco en todas las alturas, y hoja (`door_leaf`) entreabierta ocupando ~30% del hueco junto a la jamba de `DOOR_START`, hasta `DOOR_HEIGHT` (recortada a la altura). El hueco central (fracción 0.5) sigue transparente por encima del umbral.

- [ ] **Step 1: Update the tests** de `test_wall_tileset.gd` a la geometría nueva: filas esperadas desplazadas por el grosor (calcularlas en el test a partir de `WallPainter.THICKNESS`, no a mano); `test_wall_faces_use_the_axis_colors` compara con `style.wall_face_x / wall_face_y` a la altura 30; puertas: el centro del hueco sigue transparente a media altura, hay dintel en FULL y jamba a un lado. Nuevo `test_fill_convex_fills_a_diamond`: un rombo de 64x32 rellena (32,16) y deja (1,1) vacío.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement** `WallPainter` y conéctalo desde `TilesetFactory._build_wall_source`.
- [ ] **Step 4: Run** la suite → PASS; `interaction_check.gd` con las dos comprobaciones de «agente tapado» cambiadas a «el píxel está cerca de alguno de `wall_colors_x()` (o `_y`) y no del color del cuerpo». Revisar con `art_showcase.gd` (modos Arriba, Corte, Bajas) esquinas y extremos sueltos.
- [ ] **Step 5: Commit** «Arte: paredes con grosor y zócalo, puertas con marco y hoja».

### Task 4: Muebles por recetas de cajas

**Files:**
- Create: `view/iso_box.gd`, `view/furniture_recipe.gd`, `view/classic_warm_furniture.gd`, `tests/test_furniture_recipe.gd` (registrar)
- Modify: `view/furniture_layer.gd`, `view/art_style.gd` (`furniture_recipes`), `tests/interaction_check.gd` (color de la cama, línea ~625, solo si hace falta)

**Interfaces:**
- Produces:
  - `class_name IsoBox`: `static func draw(canvas: CanvasItem, origin: Vector2, min_corner: Vector3, max_corner: Vector3, top: Color, left: Color, right: Color, outline: Color, outline_sides: int) -> void` — `min/max` en (x, y en celdas relativas al centro del nodo; z en px); `outline_sides` máscara de bits de los bordes exteriores de verdad.
  - `class_name FurnitureRecipe`: `class Box` con `min_corner: Vector3`, `max_corner: Vector3`, `color: Color`; `var boxes: Array[Box]`; `var decorate: Callable` opcional `(canvas, cell_center: Vector2, rotation: int, part: Vector2i) -> void` para detalles (almohada, hojas, grifo); `static func rotate_box(box_min: Vector3, box_max: Vector3, size: Vector2i, rotation: int) -> Array[Vector3]` (regla de cuarto de vuelta `(u, v) → (alto − v, u)` aplicada a las esquinas en el marco que gira, devuelve `[min, max]` normalizados); `func pieces_for_cell(origin: Vector2i, rotation: int, size: Vector2i, cell: Vector2i) -> Array` (trozos de cada caja recortados a la celda, ordenados de atrás adelante y de abajo arriba, cada uno con su máscara de bordes exteriores).
  - `ClassicWarmFurniture.build(style: ArtStyle) -> Dictionary` (id → `FurnitureRecipe`), recetas de: `bed` (somier de madera, colchón, colcha `type.color` en la celda de pies, almohada y cabecero alto en la celda origen, se usa por +x), `desk` (mostrador con frente en +y y faldón, encimera clara), `toilet` (base, taza y cisterna atrás en −y), `sink` (pie, lavabo, espejo/grifo atrás), `nightstand` (cajón en +y), `wardrobe` (dos puertas en +y, alto 30), `sofa` (asiento, respaldo en −x, brazos en ±y), `plant` (maceta y follaje), `rug` (plana con ribete). Alturas máximas = `height` del catálogo.
  - `FurnitureLayer`: si el estilo tiene receta para `type.id`, cada nodo de celda dibuja `pieces_for_cell`; si no, la caja de hoy. `top_point` no cambia: en la celda de pies de la cama el centro de la cara de arriba a `height` es `type.color`.
- [ ] **Step 1: Write the failing tests** (`tests/test_furniture_recipe.gd`):
  - `test_rotation_matches_the_footprint`: para `bed` (1x2) y `desk` (2x1) y giros 0..3, una caja que cubre todo el marco sin girar, girada y trasladada, cubre exactamente `type.footprint(origen, giro)`.
  - `test_box_on_the_use_side_follows_the_use_cells`: una caja fina en el borde +x de la cama sin girar queda, en cada giro, en el borde de la huella que toca `type.use_cells(origen, giro)`.
  - `test_pieces_are_clipped_to_their_cell`: los trozos de `pieces_for_cell` de cada celda de la cama caben en esa celda y su unión cubre la caja.
  - `test_every_catalog_type_draws_something`: para cada tipo de `FurnitureCatalog.load_default()`, en cada celda de la huella hay al menos un trozo (con receta) o el tipo no tiene receta (cae a la caja).
  - `test_bed_top_at_the_foot_cell_is_the_blanket`: el trozo más alto de la celda de pies de la cama llega a `height` y es `type.color`.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement** `IsoBox`, `FurnitureRecipe`, `ClassicWarmFurniture` y el cambio de `FurnitureLayer`.
- [ ] **Step 4: Run** suite → PASS; `art_showcase.gd` (galería con los 4 giros, dormitorios, recepción, baño); `interaction_check.gd` (color de la cama).
- [ ] **Step 5: Commit** «Arte: muebles reconocibles con frente en sus cuatro giros».

### Task 5: Personas y montones

**Files:**
- Modify: `view/agent_view.gd`, `view/piles_layer.gd`, `view/art_style.gd` (colores de ropa y accesorios: `hat`, `bag`, `helmet`, `vest`, `tie`, `apron`, `bucket`, `bucket_water`, `hair_colors: Array[Color]`, `selection`, `blocked`), `tests/interaction_check.gd` (líneas ~935, ~1051, ~1405, ~1441), `tests/test_furniture_layer.gd` y `tests/test_piles_layer.gd` si leen constantes movidas.

**Interfaces:**
- Consumes: `IsoBox.draw` (las cajas de los montones).
- Produces: `AgentView.body_color_of(agent)` sin cambios; `AgentView.BODY_CENTER_OFFSET: Vector2 = Vector2(0, -9.5)` (el punto que miran las comprobaciones, siempre en la ropa); `AgentView.BUCKET_POINT: Vector2` y `PilesLayer.top_face_point` siguen dando un píxel del color comprobado. Los colores de accesorios se leen de `ArtStyle.current()`.

Persona ~1,25x: piernas oscuras (0 a −6 px), torso de −6 a −19 en el color de la ropa con un lado en sombra (fuera del eje central ±2 px), brazos, cabeza (radio 5) con pelo de `hair_colors[id % n]`, contorno. Huésped con sombrero de ala y maleta con asa; tumbado: colcha encima y cabeza en la almohada, con el centro del cuerpo en `body_color_of`. Recepcionista: chaleco `vest` con el centro en (0, −9.5) y la ropa del tipo a los lados; limpieza: delantal y cofia, cubo con agua en `BUCKET_POINT`; operario: casco y mono, caja con `PilesLayer.draw_crate`. Montones: `draw_crate` con tablas (líneas `crate_outline` paralelas) dejando el centro de la tapa en `crate_top`.

- [ ] **Step 1: Update** las comprobaciones de `interaction_check.gd` para leer los colores del estilo (`ArtStyle.current().vest`, `.bucket`, `.crate_top`) y los puntos de `AgentView`/`PilesLayer`; los tests headless que usen constantes movidas.
- [ ] **Step 2: Run** la suite → FAIL hasta mover los colores.
- [ ] **Step 3: Implement** el dibujo nuevo de `AgentView` y `PilesLayer.draw_crate`.
- [ ] **Step 4: Run** suite y `interaction_check.gd` → PASS; `art_showcase.gd` (recepción y dormitorios a zoom 2,2-2,4).
- [ ] **Step 5: Commit** «Arte: personas más legibles y cajas con tablas».

### Task 6: Verificación completa, capturas y documentación

**Files:**
- Modify: `CLAUDE.md` y `AGENTS.md` (idénticos): estructura de `view/` (ArtStyle, FloorFinish, GroundPainter, WallPainter, IsoBox, FurnitureRecipe, ClassicWarmFurniture), «Detalles a tener en cuenta» (estilo activo, suelos por tipo de habitación, grosor de paredes, recetas de muebles y su caída a la caja, cómo añadir un estilo), `tests/art_showcase.gd` en «Verificación con ventana».

- [ ] **Step 1:** `timeout 600` suite completa → 0 fallos.
- [ ] **Step 2:** `interaction_check.gd` y `menu_check.gd` → sin fallos (repetir una vez si un fallo es de ratón real).
- [ ] **Step 3:** `art_showcase.gd` a `scratchpad/after`, comparar con `before` y enseñar al usuario.
- [ ] **Step 4:** Documentación; `diff CLAUDE.md AGENTS.md` vacío.
- [ ] **Step 5: Commit** «Arte: documentación del estilo visual».
