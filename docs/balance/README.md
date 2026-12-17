# Equilibrio de cifras: antes y después

Partidas de 30 días jugadas sin ventana por `tests/tools/sim_playthrough.gd` (ver «Partidas simuladas»
en CLAUDE.md), 3 semillas por jugador. Cada carpeta tiene el `README.md` con la tabla de sus partidas
y, por partida, `report.md` y `days.csv`.

- `antes/`: cifras de main (5aa0db3).
- `despues/`: cifras y arreglos de esta rama. `propuesta.md`: el diagnóstico y la propuesta que se
  acordó (la «candidata E»); lo aplicado es E más los ajustes de la sección «Qué se cambió».

Los jugadores (`tests/tools/playthrough_strategy.gd`):
- **basica**: no toca los horarios (1 recepcionista y limpiadoras de 08 a 16, de lunes a viernes).
- **24h**: con 3 dormitorios cubre el mostrador y la limpieza las 24 h; sin muebles de confort.
- **confort**: como 24h, con dormitorios de 6x3 y los muebles de confort en cuanto se desbloquean.

## Resultado (medias de 3 semillas)

| Jugador | | Estrellas (día de 2★ · 3★ · 4★ · 5★) | Saldo día 7 | Neto/día (días 20-30) | Saldo día 30 | Nota media | Ocupación |
|---|---|---|---:|---:|---:|---:|---:|
| confort | antes | 5★: 3 · 3 · 3-4 · 4 | 32.400 € | +7.200 € | ~198.000 € | 8,0 | 77 % |
| confort | después | 5★: 5-6 · 6 · 9-13 · 12-16 | 560 € | +1.900 € | ~41.000 € | 8,0 | 56 % |
| 24h | antes | 2★ el día 3-4 | 11.900 € | +3.100 € | ~83.000 € | 6,6 | 68 % |
| 24h | después | 2★ el día 6 | 710 € | +340 € | ~6.500 € | 6,6 | 55 % |
| basica | antes | 1★ | 20 € | −40 € | ~−90 € | 2,3 | 13 % |
| basica | después | 1-2★ | 150 € | −80 € | ~−1.250 € | 5,2 | 23 % |

- **El jugador competente** ya no tiene 5★ en el día 4 ni 200.000 € al mes: la primera semana es
  ajustada (pierde en la apertura y crece con lo que gana) y las estrellas llegan escalonadas en unas
  dos semanas. Sigue acabando con ~40.000 €: margen para plantas y ascensores, que estas estrategias
  no usan.
- **Cubrir las 24 h sin confort** da para vivir (+340 €/día al final), no para hacerse rico. La 3.ª
  estrella exige un dormitorio Cómoda (es así por diseño).
- **El que no toca los horarios** ya no hunde su reputación (5,2 frente a 2,3): con el mostrador
  vacío el hotel está «cerrado» y no llega nadie (35 intentos de llegada al día, 8 llegan). Pierde
  unos 40-80 €/día: la señal de que le faltan horas de personal, sin espiral sin salida.

## Qué se cambió

Arreglos de diseño (en `sim/`, con sus tests):
1. **Sin recepcionista no llega nadie** (`GuestRegistry.arrive(nivel, only_if_open)`, que usan las
   llegadas automáticas, con personal exigido). Antes llegaban de noche y en fin de semana, esperaban
   60 min y se iban con un 1.
2. **Llegadas y estancias en datos**: `arrival_interval_min/max` y `stay_min/max_minutes` en
   `guest_rules.json` (antes constantes en el código; `GuestRules.disabled()` mantiene 15-45 y 120-360
   para no cambiar las pruebas de otras fases).

Cifras:

| Archivo | Cifra | Antes | Después |
|---|---|---:|---:|
| economy | dinero inicial | 2.000 | 4.000 |
| economy | suelo / pared / puerta / suelo del sótano | 10 / 8 / 25 / 25 | 15 / 12 / 35 / 40 |
| furniture_types | cama, mostrador, inodoro, lavabo | 60, 80, 40, 30 | 120, 150, 80, 60 |
| furniture_types | mesilla, armario, sofá, planta, alfombra, escalera | 20, 45, 70, 15, 25, 120 | 40, 90, 140, 30, 50, 240 |
| room_types | dormitorio: precio base / por celda extra | 40 / 5 | 30 / 3 |
| room_types | dormitorio: Cómoda / Lujosa / baño propio | +10 / +25 / +15 | +6 / +15 / +10 |
| room_types | mantenimiento: dormitorio / baño / recepción / almacén | 20 / 10 / 30 / 15 | 50 / 15 / 40 / 20 |
| staff_types | sueldo €/h: recepción / limpieza / operario | 6 / 5 / 6 | 8 / 7 / 8 |
| staff_types | contratar: recepción / limpieza / operario | 50 / 40 / 50 | 80 / 60 / 80 |
| guest_rules | minutos entre llegadas | 15-45 (código) | 20-60 |
| guest_rules | ventana de reputación | 20 notas | 50 notas |
| guest_rules | factor de llegadas con reputación 10 | ×0,6 | ×0,8 |
| guest_rules | nota de quien se va sin habitación | 1 | 3 |
| star_levels | mejor día de ingresos 3★ / 4★ / 5★ | 400 / 800 / 1.500 | 1.500 / 3.000 / 3.500 |
| star_levels | reputación 5★ | 8,0 | 8,5 |

No se tocaron los ascensores, el almacén ni el operario: las estrategias no los usan (ver «Aplazado»).

## Aplazado y fallos de diseño que quedan

- **Ascensores, plantas, almacén y operario sin medir**: las estrategias construyen todo en la planta
  baja y venden al quitar. Sus precios (300-1.000 €/planta) se quedan como estaban; con ~40.000 € al
  final de mes probablemente son baratos.
- **El final sigue creciendo solo** (+1.900 €/día con 14 dormitorios lujosos) y no hay en qué
  gastarlo más allá de ampliar. Haría falta algo que escale con el tamaño: más demanda de personal
  (p. ej. limpieza más larga), o gastos que crezcan con las estrellas.
- **Las llegadas no dependen del tamaño del hotel**: un hotel pequeño ve llegar a más gente de la que
  cabe. Con la nota de «sin habitación» en 3 ya no hunde la reputación, pero sigue siendo raro.
- **La interfaz no dice «cerrado»**: la etiqueta de estado ya avisa de «Ahora no hay recepcionista
  en turno», pero no de que por eso no llega nadie (es de `ui/`, de la otra sesión).
- **Constantes que siguen en el código**: paciencia (60 min), check-in (3), cola máxima (4) y
  limpieza (20). La interfaz lee la paciencia y la limpieza, así que moverlas a datos toca `ui/`.
- **La reputación es una media de las últimas 50 notas**: menos lotería que con 20, pero una meta de
  reputación sigue quedándose tachada para siempre al cumplirse una vez.
