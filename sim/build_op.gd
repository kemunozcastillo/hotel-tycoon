class_name BuildOp
extends RefCounted
## Una operación de construcción sobre una celda (suelo) o una arista (pared o puerta): qué hay
## ahora, qué habrá y qué piezas implica. BuildCommands planifica listas de operaciones y de la
## misma lista saca el presupuesto y la ejecución, así que lo que se ve en la vista previa es lo
## que luego se cobra.

## Adónde va la pieza retirada (`freed_kind`): según el modo «Al quitar» (lo normal), vendida
## siempre o de vuelta al inventario (si cabe; nunca a un montón, aunque haya personal; si no cabe,
## se vende). Deshacer usa SELL y RESTOCK para que cada pieza vuelva a su origen.
enum Disposal { BY_MODE, SELL, RESTOCK }

var level: int = 0
## true si cambia el suelo de `cell`; false si cambia la pared o puerta de `edge`.
var is_floor: bool = true
var cell: Vector2i = Vector2i.ZERO
var edge: Edge = null
var new_floor: CellTypes.FloorType = CellTypes.FloorType.NONE
var new_edge: CellTypes.EdgeType = CellTypes.EdgeType.NONE

## Variante mueble (`is_floor` es false y no hay `edge`): coloca `furniture_type` en `origin` con
## `rotation`, o retira el mueble `furniture_id` (0 = se coloca uno). Al retirar, `origin` es el
## origen del mueble (donde queda su montón).
var is_furniture: bool = false
var furniture_type: FurnitureType = null
var origin: Vector2i = Vector2i.ZERO
var rotation: int = 0
var furniture_id: int = 0

## Variante ascensor (`is_floor` e `is_furniture` false, sin `edge`): construye en `cell`, `level` una
## planta de un ascensor `elevator_type` con la puerta hacia `elevator_rotation` (o, con
## `removes_elevator`, quita esa planta del ascensor que tenga allí su hueco). No pasa por el
## inventario: el precio va en `extra_cost` y lo que se cobra al quitarla en `extra_income`.
var is_elevator: bool = false
var elevator_type: ElevatorType = null
var elevator_rotation: int = 0
var removes_elevator: bool = false

## La pieza que se retira (BuildItem.Kind, o -1 si no había) y en qué estado está.
var freed_kind: int = -1
var freed_condition: BuildItem.Condition = BuildItem.Condition.USED
## La pieza que hace falta colocar (BuildItem.Kind, o -1 si solo se retira algo).
var needed_kind: int = -1

var disposal: BuildOp.Disposal = BuildOp.Disposal.BY_MODE
## Si la pieza nueva (`needed_kind`) se toma antes del montón de `take_pile_cell` (en `level`): gratis
## y con su estado, si el montón tiene una de ese tipo; si no, del inventario o se compra. Lo usa
## deshacer para recoger la pieza que la orden deshecha dejó en un montón.
var take_pile: bool = false
var take_pile_cell: Vector2i = Vector2i.ZERO

## Con personal exigido, lo que se guarda va a un montón: en qué celda (`pile_cell`) y si hay alguna
## donde dejarlo (`can_pile`; una pared o puerta sin ninguna celda pisable a su lado se vende). Lo
## rellena `BuildCommands.quote` antes del presupuesto, y la ejecución usa lo mismo.
var pile_cell: Vector2i = Vector2i.ZERO
var can_pile: bool = true

## Dinero que no pasa por el inventario: un suplemento que se paga siempre al hacer la operación (la
## excavación del sótano, cada planta de un ascensor) y lo que se cobra siempre al deshacerla (vender
## una planta de ascensor). Lo suman el presupuesto y la ejecución.
var extra_cost: int = 0
var extra_income: int = 0
## Qué es ese dinero, para el libro de cuentas («excavación», «ascensor»).
var extra_label: String = ""
