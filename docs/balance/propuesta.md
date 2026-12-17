# Diagnóstico y propuesta de cifras

> Acordada el 17-12-2026 y aplicada junto con los dos arreglos de diseño y unos retoques (llegadas
> cada 20-60 min, nota 3 sin habitación, 3.500 € para la 5★): el resultado está en `README.md`.

Partidas de 30 días con `tests/tools/sim_playthrough.gd`, 3 semillas por estrategia. Informe completo
de las cifras actuales en `docs/balance/antes/`.

## Qué pasa hoy

| Jugador | ★ (día de 2★..5★) | Saldo al día 30 | Comentario |
|---|---|---:|---|
| confort (24 h + muebles) | 5★ en el día 3-4 | ~198.000 € | gana ~7.000 €/día; un dormitorio se paga en ~1 día |
| 24h (sin muebles de confort) | 2★ el día 3-4 | ~83.000 € | sin Cómoda no hay 3.ª estrella (es así por diseño) |
| basica (no toca horarios) | 1★ para siempre | ~−100 € | reputación ~3; 400 h/mes con el mostrador vacío |

- **Demasiado fácil y demasiado rápido** para quien cubre las 24 h: las estrellas 2-5 llegan en
  cascada en un día porque el dinero sobra para todas las metas a la vez.
- **Una trampa invisible** para quien no toca horarios: los huéspedes llegan las 24 h, el horario por
  defecto es 08-16 de lunes a viernes, y quien espera de noche se va con un 1.
- **La meta de reputación es una lotería**: la reputación son las últimas 20 notas (unas 8 h de juego
  con el hotel lleno); una racha la cumple y se queda tachada.
- **La meta de mejor día de ingresos** (400 / 800 / 1.500 €) se cumple sola.

## Fallos de diseño que no se arreglan con cifras

1. **Llegan huéspedes con el mostrador vacío** (de noche, fines de semana): esperan 60 min y se van
   con un 1. Propuesta: con personal exigido, sin recepcionista no llega nadie («cerrado»).
2. **Llegan ~48 huéspedes/día sea cual sea el hotel** y cada uno sin habitación pone un 1: un hotel
   pequeño se hunde en reputación. Por eso, al apretar el principio con cifras, los jugadores caen en
   una espiral de quiebra (4 intentos de cifras lo confirmaron). Mitigación con cifras:
   `left_no_room_score` 1 → 3.
3. **Cifras fijas en código que deberían estar en datos**: intervalo de llegadas (15-45 min), duración
   de la estancia (2-6 h), limpieza (20 min), paciencia (60 min), cola máxima (4). Con ellas en
   `guest_rules.json` / `staff_types.json` se podría frenar el final (p. ej. llegadas cada 20-60 min).

## Propuesta de cifras (candidata E)

| Archivo | Cifra | Hoy | Propuesta |
|---|---|---:|---:|
| economy | dinero inicial | 2.000 | 4.000 |
| economy | suelo / pared / puerta / sótano | 10 / 8 / 25 / 25 | 15 / 12 / 35 / 40 |
| furniture | cama, mostrador, inodoro, lavabo | 60, 80, 40, 30 | 120, 150, 80, 60 |
| furniture | mesilla, armario, sofá, planta, alfombra, escalera | 20, 45, 70, 15, 25, 120 | 40, 90, 140, 30, 50, 240 |
| room_types | dormitorio: precio base / por celda extra | 40 / 5 | 30 / 3 |
| room_types | dormitorio: Cómoda / Lujosa / baño propio | +10 / +25 / +15 | +6 / +15 / +10 |
| room_types | mantenimiento: dormitorio / baño / recepción / almacén | 20 / 10 / 30 / 15 | 50 / 15 / 40 / 20 |
| staff_types | sueldo €/h (recepción / limpieza / operario) | 6 / 5 / 6 | 8 / 7 / 8 |
| staff_types | contratar (recepción / limpieza / operario) | 50 / 40 / 50 | 80 / 60 / 80 |
| guest_rules | ventana de reputación | 20 notas | 50 notas |
| guest_rules | factor de llegadas con reputación 10 | ×0,6 | ×0,8 |
| star_levels | mejor día de ingresos 3★ / 4★ / 5★ | 400 / 800 / 1.500 | 1.500 / 3.000 / 4.500 |
| star_levels | reputación 5★ | 8,0 | 8,5 |

Resultado (30 días, semillas 1-3):

| Jugador | ★ (día de 2★..5★) | Saldo al día 30 |
|---|---|---:|
| confort | 5★: 2★ día 7, 3★ día 7, 4★ día 8, 5★ día 9-12 | ~70.000 € |
| 24h | 2★ el día 6-8 | ~21.000 € |
| basica | 1★ | −2.000 a −3.200 € (quiebra: el fallo de diseño 1) |

La primera semana es ajustada (saldo 500-1.000 € mientras crece); a partir de la segunda el hotel
lleno sigue ganando ~3.000 €/día. Frenar eso exige el punto 3 (menos llegadas): con llegadas cada
20-60 min, el jugador confort llega a 4★ el día 13, no a 5★ en 30 días, y acaba con ~38.000 €.
