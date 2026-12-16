# Fase de personal — diseño

Fecha: 2026-12-15. Estado: aprobado e implementado.

## Intención

Hoy el hotel funciona solo: el check-in avanza sin nadie en el mostrador, un dormitorio queda libre
en cuanto sale el huésped, lo que se quita con «Guardar» entra al inventario al instante y no hay
gasto de personal. Esta fase introduce **empleados** que el jugador contrata, programa por horas y
paga, y sin los cuales el hotel **se bloquea**. Es la capa de gestión que da sentido al resto
(Project Hospital, Prison Architect; los horarios, como Big Ambitions y RimWorld).

## Objetivos

- Tres puestos: **recepcionista**, **limpieza** y **operario** (mantenimiento).
- Sin el personal necesario, el hotel se bloquea:
  - sin recepcionista en el mostrador no hay check-in (los huéspedes esperan y se marchan enfadados
    a los 60 min, como hoy);
  - un dormitorio queda **sucio** al irse su huésped y no se alquila hasta que lo limpian;
  - lo quitado con «Guardar» queda en un **montón** en el suelo y no está en el inventario hasta que
    un operario lo lleva andando a un almacén.
- Contratar y despedir desde un **panel de personal**. Contratar cuesta un pago único; despedir es
  gratis. La partida nueva empieza sin personal.
- **Horario por horas y por día de la semana** (cuadrícula de 7 × 24) para cada empleado. Fuera
  de su horario, el empleado se va por la acera y vuelve cuando empieza su siguiente hora.
- **Sueldo por hora programada**, con un máximo de horas al día y a la semana por empleado, de
  modo que cubrir las 24 h exige varios empleados.
- La asignación de trabajo es **automática**: el jugador decide cuántos contrata y cuándo
  trabajan, no adónde va cada uno.

## Fuera de alcance

- Necesidades del personal (cansancio, hambre, ánimo), habilidades, niveles o despidos por
  insatisfacción.
- Elegir la recepción por la que pasa un huésped según si tiene a alguien (sigue eligiendo la
  operativa más cercana).
- Llevar piezas **del** almacén **a** la obra: construir con piezas del inventario sigue siendo
  instantáneo.
- Limpiar habitaciones que no sean dormitorios, y desgaste o reparaciones.
- Zonas o restricciones de adónde puede ir cada empleado.
- Ajustar la demanda de huéspedes por la noche.

## Lo que haría que fallara aunque funcione

- Que se rompan los tests de las fases anteriores o que haya que llenarlos de personal: el personal
  debe ser **opcional** en `GameState.new(...)`, como la economía con `without_costs()`.
- Que el jugador no entienda por qué el hotel no funciona: cada bloqueo debe verse en la etiqueta
  de estado, en el panel de la habitación o en el del agente.
- Que `view/` guarde estado de juego o que `sim/` toque nodos.

## Enfoques considerados

- **A. Tablón de tareas compartido (elegido por el usuario).** `StaffRegistry` lleva lo que
  comparten todos los empleados: contratar, despedir, horario, entrada y salida por la acera,
  bloqueos, sueldos y guardado. `JobBoard` guarda tareas que se reservan (como hoy `RoomOccupancy`
  reserva dormitorios). Unas fuentes pequeñas las crean y las quitan: los mostradores de las
  recepciones operativas, los dormitorios sucios y los montones. Cada empleado en turno coge la
  tarea libre más cercana de su clase. Un puesto nuevo es una clase de tarea más y una entrada en
  el JSON.
- B. Un registro por puesto, cada uno con su máquina de estados (como `GuestRegistry`). Al principio
  es más directo, pero repite el horario, los desplazamientos, los bloqueos y el guardado tres
  veces, y otra vez por cada puesto nuevo.
- C. Meterlo dentro de `GuestRegistry` y `Economy`. Es lo que menos código lleva hoy, pero mezcla el
  personal con los huéspedes y el operario no encaja ahí.

## Diseño

### Datos: `data/staff_types.json`

```json
{
	"staff_required": true,
	"max_hours_per_day": 10,
	"max_hours_per_week": 48,
	"staff_types": [
		{ "id": "receptionist", "name": "Recepcionista", "color": "#d0603a", "job": "desk",
		  "hire_cost": 50, "hourly_wage": 6, "default_hours": [8, 16], "default_days": [0, 1, 2, 3, 4] },
		{ "id": "cleaner", "name": "Limpieza", "color": "#6fb3d9", "job": "clean",
		  "hire_cost": 40, "hourly_wage": 5, "default_hours": [8, 16], "default_days": [0, 1, 2, 3, 4] },
		{ "id": "handyman", "name": "Operario", "color": "#e8c33a", "job": "haul",
		  "hire_cost": 50, "hourly_wage": 6, "default_hours": [8, 16], "default_days": [0, 1, 2, 3, 4] }
	],
	"names": ["Ana", "Luis", "Marta", "Jorge", "Lucía", "Pablo", "Elena", "Diego", "Sara", "Raúl"]
}
```

- `job` es una de las clases de tarea que conoce el código (`desk`, `clean`, `haul`). Un tipo con
  una clase desconocida se descarta con un aviso.
- `default_hours` = [inicio, fin) y `default_days` (0 = lunes) forman el horario con el que llega
  un empleado recién contratado (aquí, 08-16 de lunes a viernes = 40 h).
- `StaffRules` (sim/) carga el archivo como los demás catálogos: descarta lo mal formado con un
  aviso en `warnings` y nunca rompe el arranque. Tiene `staff_required`, los dos máximos, los
  tipos (`StaffType`) y los nombres.
- **Personal opcional:** `StaffRules.not_required()` tiene los mismos tipos pero
  `staff_required = false`, y es lo que usa `GameState.new(...)` por defecto. Así los tests de
  otras fases no cambian. `GameState.new_hotel_game()` usa `StaffRules.load_default()`
  (`staff_required: true`). El valor por defecto en código es `false`, igual que
  `limited_storage`.
- Con `staff_required = false`: el check-in no necesita recepcionista, los dormitorios nunca se
  ensucian y «Guardar» mete las piezas en el inventario al instante, como hoy. Aun así se puede
  contratar y los empleados trabajan si hay algo que hacer.
- Con `charges_enabled = false` (`EconomyRules.without_costs()`) no se cobra ni la contratación ni
  los sueldos.

### Reloj: días de la semana

`GameClock.get_weekday()` devuelve 0..6, con el día 1 = lunes (`(get_day() - 1) % 7`). Hay
también `weekday_name(i)` en los textos de la UI ("Lun"..."Dom"). La etiqueta del reloj muestra
el día de la semana. No cambia el formato guardado del reloj.

### Horario: `StaffSchedule`

- 7 × 24 horas marcadas o no; la hora `h` cubre de h:00 a h+1:00. Se guarda como 7 enteros de
  24 bits.
- Consultas: `is_on(weekday, hour)`, `hours_on(weekday)`, `hours_per_week()`, y si está en turno
  en un instante del reloj.
- Las ediciones van por comandos del registro (`StaffRegistry.set_hours(staff_id, weekday,
  from_hour, to_hour, on)` y `copy_day_to_all(staff_id, weekday)`). Una edición que dejaría
  cualquier día por encima de `max_hours_per_day` o la semana por encima de `max_hours_per_week`
  se **rechaza entera** (devuelve false y emite `schedule_rejected` con el motivo).
- Los turnos pueden cruzar la medianoche (22-06 = 22..23 del lunes + 0..5 del martes). Cada hora
  cuenta para su propio día.

### Empleados: `StaffMember` y `StaffRegistry`

`StaffMember` guarda id, nombre (de la lista, `names[(id - 1) % n]`), tipo, horario, estado,
agente (0 cuando está fuera), tarea reservada, entrada por la que llegó, piezas que lleva (solo el
operario) y el sueldo acumulado del día.

Estados:

| Estado | Significado |
|---|---|
| `OFF_DUTY` | Fuera de turno; no tiene agente ni está en el mapa. |
| `ARRIVING` | Recién aparecido en un punto de llegada, buscando tarea. |
| `IDLE` | En turno y sin tarea: se queda donde está (no pasea). |
| `GOING_TO_JOB` | Camina hacia su tarea. |
| `WORKING` | En su tarea (en el mostrador, limpiando, recogiendo o entregando un montón). |
| `LEAVING` | Termina su turno: camina hacia un punto de llegada para irse. |

Reglas:

- **Contratar** (`hire(type_id) -> StaffMember`): cobra `hire_cost` (categoría `HIRING`). Si no hay
  saldo, falla y emite `hire_failed`. El empleado llega con el horario por defecto de su tipo. Si
  le toca trabajar en ese momento aparece enseguida; si no, espera fuera.
- **Entrar en turno:** al empezar una hora programada, el empleado aparece en un punto de llegada
  válido (`EntrancePoints`, como los huéspedes) con un agente `wanders = false`. Si no hay ninguno
  válido sigue fuera, y su estado lo dice ("no puede llegar: no hay entrada").
- **Salir de turno:** cuando acaba su horario, si está `WORKING` en una tarea que «se termina»
  (un check-in en curso, una limpieza empezada o unas piezas en la mano), la termina primero y
  después se va. En los demás casos suelta la tarea y se va. Al llegar a la entrada desaparece su
  agente y pasa a `OFF_DUTY`. Si no puede llegar a ninguna entrada en `BLOCKED_PATIENCE_MINUTES`,
  desaparece en el sitio, como los huéspedes.
- **Despedir** (`fire(staff_id)`): suelta su tarea, cobra en ese momento el sueldo acumulado del día,
  el operario deja en el suelo lo que llevaba como un montón y su agente se va andando a la entrada
  (o desaparece en el sitio si no hay camino). Desde ese momento ya no cuenta como empleado.
- **Asignación automática:** cada tick, solo si algo cambió (el mapa, las habitaciones, las tareas,
  los empleados en turno o las colas de las recepciones), cada empleado `IDLE` o `ARRIVING` reserva
  la tarea libre de su clase con menor coste de ruta desde su celda (`Pathfinder.reachable_costs`).
  Sin tarea alcanzable se queda `IDLE`.
- **Los mostradores van por demanda** (decidido por el usuario): entre las tareas `DESK` libres, el
  recepcionista elige primero las recepciones con huéspedes en la cola y, entre ellas, la más
  cercana. Si no hay cola en ninguna, va a la más cercana. Si un recepcionista está en un mostrador
  sin nadie en la cola (y sin check-in en curso) y otra recepción tiene cola sin atender a la que
  puede llegar, suelta su tarea y se cambia. Así no se queda en una recepción vacía mientras la
  otra se llena de huéspedes enfadados. El tablón admite, por clase de tarea, una prioridad además
  de la distancia; la de `CLEAN` y `HAUL` es solo la distancia.
- Si la tarea desaparece (recepción derribada, dormitorio que deja de ser dormitorio, montón vaciado
  por la venta), el empleado vuelve a `IDLE` y busca otra.
- El agente de un empleado no lo mueven las herramientas de desarrollo: «Agente» puede
  seleccionarlo para ver su estado, pero clic derecho y `Supr` no le hacen nada.

### Tablón: `JobBoard`

Una `Job` tiene id, clase (`DESK`, `CLEAN`, `HAUL`), nivel, referencia (id de habitación o de
montón), celda de trabajo y quién la tiene reservada (0 = libre). El tablón solo guarda las tareas
y sus reservas; las crean y las quitan tres fuentes que escuchan señales:

- **Mostradores** (`DESK`): una tarea por cada recepción operativa. La celda de trabajo es el
  **mostrador**, la celda de la recepción más alejada de sus puertas (hoy es el primer puesto de
  la cola). **Cambio en los huéspedes:** la cola empieza ahora en el segundo puesto más lejano, así
  que el mostrador queda siempre para el recepcionista.
- **Dormitorios sucios** (`CLEAN`): una tarea por dormitorio sucio. La celda de trabajo es la
  «cama», la celda más alejada de la puerta, la misma a la que va el huésped.
- **Montones** (`HAUL`): una tarea por montón no vacío, en la celda del montón.

### Recepción con personal

- `GuestRegistry` recibe un gancho `desk_staffed: Callable(reception_id) -> bool`, como
  `Inventory.capacity_provider`. Vacío = siempre atendido (los tests de hoy). `GameState` lo
  conecta a `StaffRegistry.is_desk_staffed` cuando `staff_required` es true.
- Hay recepcionista si el empleado que tiene la tarea `DESK` de esa recepción está `WORKING` en el
  mostrador.
- Un check-in solo **empieza** con la recepción atendida y su cuenta atrás solo **avanza** mientras
  lo está. La paciencia del huésped sigue contando igual que hoy.
- Se sigue llegando aunque no haya recepcionista (la recepción operativa basta). Esos huéspedes se
  marchan enfadados, y ese es el castigo que se busca.

### Limpieza

- `RoomCleanliness` (sim/) guarda el conjunto de habitaciones sucias y emite `room_dirtied` y
  `room_cleaned`.
- Un dormitorio se ensucia cuando lo deja un huésped que llegó a estar `STAYING` en él, tanto si
  termina su estancia como si pierde la habitación. Hace falta una señal nueva en `GuestRegistry`:
  `room_vacated(guest, room_id, was_used)`.
- `GuestRegistry` no asigna dormitorios sucios: `_try_assign_room` los salta y `count_bedrooms`
  devuelve también cuántos están sucios. Al limpiarse se marca la asignación como pendiente de
  repetir, igual que cuando cambia la ocupación.
- Limpiar: la limpiadora va a la cama y trabaja `CLEAN_MINUTES` = 20 (constante provisional con su
  comentario). Al terminar, el dormitorio queda limpio.
- Una habitación derribada deja de estar sucia. Si una habitación sucia se divide, la parte que
  conserva el id sigue sucia y la nueva queda limpia. Si un dormitorio sucio pierde el tipo, sigue
  sucio pero su tarea desaparece (solo se limpian dormitorios) y reaparece si vuelve a serlo.
- Con `staff_required = false`, nunca se ensucia nada.

### Montones y operario

- `PiecePiles` (sim/) guarda montones por celda y nivel, con cuántas piezas hay de cada clase y
  estado (como `Inventory`). Emite `piles_changed`.
- Con `staff_required = true`, quitar en modo **«Guardar»** no mete la pieza en el inventario: la
  deja en un montón. Una pieza de suelo va a su celda. Una de pared o puerta va a la celda de su
  arista que se pueda pisar (si se pueden las dos, la que posee la arista).
- **La capacidad cuenta las piezas en camino:** lo que se puede guardar es la capacidad de los
  almacenes menos (inventario + montones + piezas en manos de operarios). Así nunca hay más piezas
  en camino que sitio, y `BuildQuote` y `BuildCommands.execute` siguen igual por dentro (lo que no
  cabe se vende). Hay un solo sitio que da ese «total ocupado», y lo usan el presupuesto y la
  ejecución.
- Las piezas de un montón **no** se pueden usar para construir hasta que llegan al almacén, ni
  siquiera dentro de la misma orden.
- El operario reserva un montón, va a su celda, recoge hasta `CARRY_CAPACITY` = 10 piezas (las
  usadas primero) en `PICKUP_MINUTES` = 1, y las lleva a la celda más cercana de un almacén
  operativo (por coste de ruta). Allí, en `PICKUP_MINUTES`, entran al inventario. Si el montón
  tenía más piezas, queda con el resto y se puede volver a reservar.
- Si mientras las lleva no queda ningún almacén operativo alcanzable, las deja en un montón donde
  esté y vuelve a `IDLE`. Si no hay almacén operativo alcanzable, las tareas `HAUL` no se reservan.
- Un montón puede quedarse en una celda sin suelo o en la que luego se construye: no estorba (no
  hay colisiones) y se ve encima.
- **Vender montones:** el panel de inventario muestra «En montones: N piezas» y un botón que las
  vende todas al valor de su estado (categoría `SALE`). Es la salida si no hay operario. Lo que
  llevan los operarios no se vende.

### Sueldos y dinero

- `Ledger.Category` gana `WAGES` («Sueldos») y `HIRING` («Contratación»), así que
  `CATEGORY_COUNT` pasa a 8. `FinancePanel` y `MoneyTexts` las muestran.
- **Devengo por hora programada:** al cumplirse cada hora del reloj, cada empleado que tenía esa
  hora en su horario suma `hourly_wage` a su sueldo acumulado del día, haya estado o no en el
  hotel (el horario es el contrato). Al cambiar de día se cobran los sueldos
  (decisión tomada al implementar: los cobra `StaffRegistry` en `_pay_day`, no `Economy.update`)
  acumulados en un solo movimiento («Sueldos del día N», archivado en el día que acaba) y los pone
  a 0. Al despedir se cobra el acumulado en ese momento. Si el reloj salta varias horas, se devenga
  cada una.
- Los sueldos y el mantenimiento pueden dejar el saldo en negativo; contratar, no.

### Vista y UI

- **`AgentView`**: el personal lleva uniforme del color de su tipo y un distintivo, con arte
  provisional por código. Recepcionista: chaleco y pajarita. Limpieza: delantal y un cubo cuando
  limpia. Operario: casco amarillo y una caja cuando lleva piezas. `AgentsLayer` recibe el
  registro de personal para saberlo.
- **`PilesLayer`** (view/): dibuja cada montón como unas cajitas apiladas sobre su celda, dentro
  del nodo de entidades ordenado por Y.
- **`StaffPanel`** (ui/, tecla `P` y un botón «Personal» en el HUD junto al saldo):
  - Una fila por tipo con «Contratar (50 €, 6 €/h)».
  - La lista de empleados con nombre, puesto, estado corto, horas por semana, «Horario» y
    «Despedir». Despedir pide un segundo clic («¿Seguro?»).
  - Arriba, los avisos de cobertura: «Ahora no hay recepcionista en turno».
- **`ScheduleEditor`** (ui/): una cuadrícula de 7 filas (Lun-Dom) × 24 columnas. Clic o arrastre
  marca o desmarca horas. Muestra las horas de cada día y de la semana frente a los máximos y tiene
  el botón «Copiar este día a todos». Si un cambio se rechaza, sale un aviso en `NoticeLabel` con
  el motivo.
- **`AgentInfoPanel`**: con un empleado muestra nombre, puesto y estado («Atendiendo el
  mostrador», «Limpiando el dormitorio 7 (12 min)», «Lleva 8 piezas al almacén», «Sale de turno»)
  y su próxima hora de entrada o de salida. Los textos van en `StaffTexts` (ui/).
- **`RoomInfoPanel`**: un dormitorio muestra «Limpio» o «Sucio (esperando limpieza)». Una recepción
  muestra «Atendida por Ana» o «Sin recepcionista».
- **`HotelStatusLabel`**: añade los avisos «Sin recepcionista en turno», «N dormitorios sucios» y
  «N piezas esperando al operario». `count_bedrooms` separa los libres de los sucios.
- **`ClockLabel`**: «Lun · Día 3 · 08:15».

### Guardar y cargar (versión 3)

- `SaveGame.VERSION` = 3. Se guardan el personal (empleados, horarios, estados, agentes, tareas
  reservadas, piezas en la mano, sueldos acumulados, siguiente id y última hora devengada), los
  dormitorios sucios y los montones. El tablón **no** se guarda: se reconstruye a partir de las
  recepciones, los dormitorios sucios y los montones, y las reservas salen de lo que guarda cada
  empleado.
- `migrate` desde la 2 (y la 1): sin personal, sin dormitorios sucios y sin montones, y los totales
  diarios del libro se rellenan con ceros hasta 8 categorías. Una partida vieja cargada en el juego
  real necesita contratar personal para volver a funcionar, y es lo esperado.
- Valen las mismas trampas del formato que hoy: decimales con `SaveReader.float_data` y errores
  acumulados que descartan la partida. Un tipo de empleado que ya no existe en el JSON es un
  **error**, porque el empleado no puede funcionar sin su tipo. El test de «una partida cargada
  continúa igual que la original» debe incluir personal trabajando.

### `GameState` y el orden del tick

`GameState.new(map_size, catalog, economy_rules, terrain_catalog, staff_rules)`. Lo nuevo:
`staff_rules`, `staff`, `jobs`, `cleanliness`, `piles`. Orden del tick: spawner, **personal**
(turnos, tareas y trabajo), huéspedes, paseo, agentes, habitaciones, economía (los sueldos los cobra `StaffRegistry`, dentro de su `tick`).

### Tests

Cada pieza nueva de sim/ tiene su suite: `test_staff_rules`, `test_staff_schedule`,
`test_staff_registry` (contratar, despedir, entrar y salir de turno, sin entrada), `test_job_board`,
`test_reception_staffing`, `test_room_cleanliness` y `test_cleaning`, `test_piece_piles` y
`test_hauling`, `test_wages`, y lo nuevo en `test_save_game` y `test_game_clock` (día de la semana).
`HotelFixture.build(...)` acepta `staff_rules`. Un `HotelFixture.add_storage(...)` (o similar) sirve
para las pruebas del operario. `interaction_check.gd` comprueba con clics reales: contratar desde
el panel, editar el horario, que el recepcionista desbloquea el check-in, que un dormitorio sucio
se limpia, que un montón llega al almacén, y el uniforme por color de píxeles.

### Entregas

Un commit por entrega, cada una jugable y con todos los tests en verde:

1. Reloj semanal, `StaffRules`, `StaffSchedule`, `StaffRegistry`, `JobBoard` con `DESK`, recepción con
   personal, sueldos y contratación en el libro, panel de personal y editor de horario, uniforme,
   guardado v3 (con personal).
2. Limpieza: `RoomCleanliness`, tareas `CLEAN`, cambios en la asignación de dormitorios, UI y guardado.
3. Operario: `PiecePiles`, el «Guardar» que deja montones, tareas `HAUL`, `PilesLayer`, vender
   montones, UI y guardado.

Al final se actualiza `CLAUDE.md` (modelo, carpetas, controles) y `AGENTS.md` se deja como copia
idéntica de `CLAUDE.md` y se añade a git (decidido por el usuario).

## Decisiones menores tomadas por el diseñador (se pueden corregir)

- **Sueldo de la hora en curso:** se devenga la hora entera para quien la tenía programada al
  empezarla. Contratar a media hora no devenga esa hora, y despedir a media hora tampoco. Al editar
  el horario, la hora en curso no cambia lo devengado.
- **Almacén lleno al llegar el operario** (otro lo llenó o se encogió): mete lo que quepa y deja el
  resto en un montón en la celda de entrega.
- **Empleado despedido que aún sale andando:** deja de figurar como empleado al instante. Su agente
  sale como un «visitante que se va», sin tarea ni sueldo, y desaparece al llegar a la entrada.
- **Versión 3 única:** los campos de limpieza y montones forman parte de la versión 3 desde la
  primera entrega (vacíos hasta que existan), para no subir la versión tres veces.

## Lo que queda al constructor

- La forma interna de las fuentes de tareas (clases aparte o funciones de `StaffRegistry`), siempre
  que el tablón solo guarde tareas y reservas.
- El dibujo exacto de uniformes, montones y la cuadrícula del horario.
- Los valores provisionales (`CLEAN_MINUTES`, `CARRY_CAPACITY`, `PICKUP_MINUTES`, precios y sueldos)
  y dónde viven sus constantes.
- Ajustar los tests de huéspedes que dependan de que el primer puesto de la cola sea el mostrador.
