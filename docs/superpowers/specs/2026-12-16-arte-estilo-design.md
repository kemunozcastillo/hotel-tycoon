# Arte por código: estilo visual «clásico cálido» (diseño)

Fecha: 2026-12-16 · Rama: `claude/arte-ee0146`

## Intención

El arte del juego se genera por código y seguirá así (decisión del usuario: nada de paquetes de
recursos ni imágenes externas). Hoy es correcto pero pobre: todos los suelos son el mismo rombo
beige con borde grueso, las paredes son láminas sin grosor, los muebles son cajas lisas que no
cambian al girarlas (el inodoro y el lavabo no se distinguen) y las personas son un rectángulo con
un círculo, difíciles de leer a zoom normal.

Queremos un **estilo inicial** sencillo pero coherente y legible, y dejar el terreno preparado para
**varios estilos** en el futuro (hoteles modernos, de lujo...), porque los hoteles son muy distintos
entre sí. El estilo inicial es **«clásico cálido»**: un hotel de gama media, el que encaja con un
hotel que empieza pequeño.

## Objetivos

- Un objeto de estilo en código del que leen todos los dibujos: cambiar de estilo = otra instancia.
- Suelos con textura y **distintos según el tipo de habitación** (deducido en la vista).
- Paredes con volumen (grosor visible, zócalo, remate) respetando las 3 alturas y el modo corte;
  puertas con marco y hoja.
- Muebles reconocibles, con un **frente** que se nota en sus 4 giros.
- Personas más grandes y legibles; uniformes y huéspedes distinguibles a zoom 1.
- Exterior más vivo (calle con marcas y bordillo, losas de acera, césped con matices) y montones
  a juego.

## No objetivos

- Elegir el estilo desde el juego, guardarlo en la partida o tener estilo por habitación: eso toca
  `sim/` y el guardado (queda para después). Hoy hay un estilo activo global.
- Estilos en JSON (`data/art_styles.json`): cuando haya dos o tres y se sepa qué varía.
- Animaciones (andar, abrir puertas), iluminación, sombras proyectadas.
- Iconos de ánimo, escaleras, etc.: el sistema debe admitirlos, pero no se dibujan ahora.

## Lo que sería un fracaso aunque funcione

- Que se rompan la ordenación agente/pared/mueble o la visibilidad del modo corte.
- Que se pierda legibilidad: la habitación, su estado (operativa o no) y quién es quién deben
  leerse **mejor** que hoy, no peor.
- Que añadir un mueble nuevo al catálogo exija dibujarlo a mano para que se vea (debe tener un
  dibujo por defecto, como hoy).
- Desactivar comprobaciones de píxeles en vez de actualizarlas.

## Restricciones

- Solo `view/` y `tests/` (más la documentación). Nada de `sim/`, `data/` ni formato de guardado.
- `view/main.gd` y `ui/`: como mucho cableado mínimo (otra sesión los toca).
- `IsoProjection` (rombo 64x32), `y_sort_origin = -8` de las paredes, punto de pies de los agentes,
  `SORT_OFFSET` de muebles y montones y la API `TilesetFactory.wall_coords / edge_state /
  terrain_coords` se mantienen.
- `TilesetFactory.build` sigue siendo rápido: dibujo por columnas con `fill_rect`, sin probar cada
  píxel contra polígonos.
- Las comprobaciones por píxeles de `interaction_check.gd` y los tests de vista se actualizan con
  criterio (leyendo los colores del estilo), nunca se desactivan.

## Enfoques considerados

- **A. Estilo en código (`ArtStyle`) — elegido.** Una clase en `view/` con la paleta y las recetas;
  todos los dibujos le preguntan. Algo más de trabajo ahora; el segundo estilo sale casi gratis.
- **B. Estilos en JSON.** Editable sin código, pero con un solo estilo es carga y validación de más.
  Se puede pasar de A a B más adelante sin rehacer los dibujos.
- **C. Constantes sueltas, como hoy.** Lo más rápido, pero para tener estilos habría que desmontarlo.

El usuario eligió A y el estilo «clásico cálido».

## Diseño

### `ArtStyle` (`view/art_style.gd`)

- `class_name ArtStyle extends RefCounted`. Campos tipados con la paleta (suelos, paredes, puertas,
  madera, telas, piel, pelo, exterior, cajas) y las recetas (qué acabado de suelo lleva cada tipo de
  habitación, colores de muebles por id que sustituyen al del catálogo si están definidos).
- `static func classic_warm() -> ArtStyle` construye el estilo inicial.
- `static func current() -> ArtStyle` devuelve el activo (por defecto `classic_warm()`, creado una
  vez); `static func set_current(style)` para el futuro y los tests.
- Los colores que hoy son constantes de las clases de vista (`TilesetFactory.WALL_FACE_X`,
  `AgentView.VEST_COLOR`, `PilesLayer.CRATE_TOP_COLOR`...) pasan al estilo; las comprobaciones los
  leen de ahí.

### Suelos por tipo de habitación

- La fuente de suelo del TileSet tiene un rombo por **acabado**: tarima (pasillos y suelo sin
  habitación), moqueta (dormitorio), baldosa (baño), parqué o mármol (recepción), hormigón
  (almacén). El estilo dice qué acabado lleva cada id de tipo; un tipo sin entrada y una habitación
  sin tipo usan el de pasillo. `TilesetFactory.floor_coords(acabado)` da sus coordenadas.
- Patrones continuos entre celdas (periodo que divide la celda) y un borde de celda **sutil** (para
  seguir contando celdas sin el enrejado grueso de hoy).
- `LevelView` recibe el `RoomRegistry` (parámetro opcional de `setup`; `main.gd` lo pasa: una línea)
  y escucha `room_created/changed/removed/room_type_changed`: repinta las celdas de la habitación
  (las de antes y las de ahora; guarda id → celdas). Sin registro, todo con el acabado de pasillo
  (los tests que ya usan `LevelView` siguen igual).
- `RoomOverlay`: el tinte de una habitación con tipo y operativa baja mucho (el suelo ya dice qué
  es); el naranja de «no cumple» y el resalte al pasar el ratón se quedan como están.

### Paredes y puertas

- Cada arista sigue siendo un panel en el tile de la celda dueña, pero con **grosor hacia dentro de
  esa celda** (unos 3-4 px en pantalla): cara visible desplazada, remate (cara de arriba) claro con
  ese grosor, zócalo de madera abajo, cornisa fina bajo el remate. En LOW y FLAT las mismas bandas
  recortadas.
- Se dibuja por columnas con un rellenado genérico de polígono convexo (`_fill_convex`: para cada
  columna, el tramo vertical que corta el polígono → un `fill_rect`). Sigue siendo rápido.
- Colores planos por banda (sin degradados), para que las comprobaciones con tolerancia funcionen.
- Puerta: marco de madera con grosor, umbral en el suelo y una hoja de madera entreabierta pegada a
  una jamba; en FULL, dintel. En LOW, jambas bajas y la hoja recortada; en FLAT, el umbral de color.
- Las paredes siguen viéndose con la cara del eje X algo más clara que la del eje Y.

### Muebles

- Cada tipo tiene una **receta**: una lista de cajas en coordenadas del mueble **sin girar**
  (x, y en celdas, dentro del marco ancho x alto; z en píxeles) con un color o «rol» de color, más
  detalles opcionales (almohada, hojas, grifo...). La receta pone el frente donde están los puntos
  de uso (cama: almohada en la celda origen y se usa por +x; mostrador: el cliente en +y, el
  empleado en −y; inodoro y lavabo, +y; armario y mesilla, puertas/cajón en +y; sofá, respaldo en
  −x).
- Al dibujar, las cajas se giran con la misma regla que las celdas (cuarto de vuelta:
  (u, v) → (alto − v, u)), se trasladan al origen y **se parten por celdas**: cada nodo de celda
  (los de hoy, uno por celda de la huella, que se ordenan por Y con paredes y agentes) dibuja sus
  trozos de atrás adelante y de abajo arriba. Los contornos solo en los bordes de verdad de cada
  caja, no en los cortes.
- Un id sin receta usa la caja de hoy (color del tipo, `height` del tipo): un mueble nuevo del
  catálogo se ve sin tocar código.
- `FurnitureLayer.top_point(celda, tipo)` sigue dando un punto de la cara de arriba en el color
  principal del tipo (la cama en su celda de pies: la colcha).

### Personas

- Algo más grandes (~1,25x): piernas, torso con lado en sombra, brazos, cabeza con pelo (color
  estable por agente), contorno. El centro del cuerpo (pies − 9,5 px, el punto que miran las
  comprobaciones) sigue en el color de la ropa.
- Huésped: sombrero y maleta más claros; tumbado: cuerpo bajo una colcha, cabeza en la almohada.
- Personal: recepcionista con chaleco y pajarita, limpieza con delantal y cofia (cubo al fregar),
  operario con casco, mono y caja al cargar. Colores del tipo de `data/staff_types.json` como hoy.
- Sin orientación ni animación todavía.

### Exterior y montones

- Calle con bordillo junto a la acera y marcas discontinuas; acera de losas; césped con matices. El
  centro de cada celda sigue en el color del terreno (lo mira la comprobación).
- Cajas de los montones con tablas y esquinas; el centro de la cara de arriba en el color de la tapa.

## Decisiones tomadas por el constructor (revisables)

- Recepción con **parqué** (el mármol queda para un futuro estilo de lujo).
- El suelo bajo los muebles no cambia (la alfombra se dibuja encima, como hoy).
- Tinte de `RoomOverlay` para una habitación con tipo y operativa: alfa ~0,06 (hoy 0,20).
- Frente de mesilla y armario en +y y respaldo del sofá en −x (no tienen puntos de uso: es arbitrario).

## Lo que queda al constructor

- Valores exactos de la paleta, tamaños de bandas, patrones y recetas: ajustarlos mirando las
  capturas de `tests/art_showcase.gd` (nuevo: monta un hotel completo y saca 8 capturas).
- Orden de los commits (sugerido: estilo + suelos y exterior → paredes y puertas → muebles →
  personas y montones → documentación).

## Verificación

- Suite headless (`timeout 600`), `tests/interaction_check.gd` y `tests/menu_check.gd` sin fallos.
- Tests nuevos de vista: acabado de suelo por tipo de habitación y su actualización al cambiar el
  tipo o la forma; giro de las cajas de una receta; el estilo por defecto existe y tiene todos los
  acabados que usan los tipos de `data/room_types.json`; `TilesetFactory.build` sigue rápido.
- Capturas antes/después con `tests/art_showcase.gd`, enseñadas al usuario.
- CLAUDE.md y AGENTS.md actualizados e idénticos.
