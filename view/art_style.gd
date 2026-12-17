class_name ArtStyle
extends RefCounted
## Estilo visual del juego: la paleta y las recetas con que se dibuja todo (suelos, terreno,
## paredes, muebles, personas, montones). Todos los dibujos de `view/` le piden los colores al
## estilo activo (`current()`) en vez de tenerlos en constantes propias.
##
## Hoy hay un solo estilo, «clásico cálido» (`classic_warm()`): un hotel de gama media con madera,
## tonos crema y telas apagadas. Para añadir otro (moderno, de lujo...) basta con otra función que
## construya un ArtStyle con otros valores y activarlo con `set_current` (elegirlo desde el juego o
## guardarlo en la partida queda para cuando haga falta: tocaría `sim/`).

## Acabados de suelo. El 0 es el de por defecto: suelo sin habitación o de una habitación sin tipo
## (o de un tipo que el estilo no conoce).
var floor_finishes: Array[FloorFinish] = []
## Id de tipo de habitación -> id de acabado.
var room_floors: Dictionary = {}

# --- Paredes y puertas ---
var wall_face_x: Color = Color.WHITE
var wall_face_y: Color = Color.WHITE
var wall_cap: Color = Color.WHITE
var wall_cornice: Color = Color.WHITE
var wall_wainscot_x: Color = Color.WHITE
var wall_wainscot_y: Color = Color.WHITE
var wall_base: Color = Color.BLACK
var door_frame: Color = Color.BLACK
var door_leaf: Color = Color.BLACK
var door_leaf_dark: Color = Color.BLACK
var threshold: Color = Color.BLACK

# --- Maderas y generales ---
var wood_dark: Color = Color.BLACK
var wood_mid: Color = Color.BLACK
var wood_light: Color = Color.BLACK
var outline: Color = Color.BLACK
var shadow: Color = Color(0, 0, 0, 0.3)

# --- Exterior ---
var street_marking: Color = Color.WHITE
var curb: Color = Color.WHITE
var curb_shadow: Color = Color.BLACK

# --- Cajas (montones y la del operario) ---
var crate_top: Color = Color.WHITE
var crate_left: Color = Color.WHITE
var crate_right: Color = Color.WHITE
var crate_outline: Color = Color.BLACK

# --- Personas ---
var skin_tones: Array[Color] = []
var hair_colors: Array[Color] = []
var trousers: Color = Color.BLACK
var shoes: Color = Color.BLACK
var hat: Color = Color.BLACK
var hat_band: Color = Color.BLACK
var bag: Color = Color.BLACK
var helmet: Color = Color.YELLOW
var vest: Color = Color.BLACK
var tie: Color = Color.WHITE
var apron: Color = Color.WHITE
var bucket: Color = Color.GRAY
var bucket_water: Color = Color.BLUE
var selection: Color = Color.YELLOW
var blocked: Color = Color.RED

# --- Plantas ---
## Cómo se ve la planta de debajo de la actual (gris y semitransparente).
var lower_level_modulate: Color = Color(0.6, 0.6, 0.65, 0.5)
## Las celdas del sótano que se pueden excavar (bajo el césped).
var basement_dirt: Color = Color(0.25, 0.2, 0.15)
## El hueco de la escalera en la planta de arriba.
var stairwell: Color = Color(0.12, 0.1, 0.08)
## El marco y las puertas del ascensor (el resto, del color del modelo).
var elevator_frame: Color = Color(0.3, 0.3, 0.32)
var elevator_door: Color = Color(0.72, 0.74, 0.76)
var elevator_light: Color = Color(1.0, 0.8, 0.3)

# --- Muebles ---
## Construye la receta de un tipo de mueble: (estilo, FurnitureType) -> FurnitureRecipe o null (null
## = la caja por defecto, del color y la altura del tipo).
var furniture_builder: Callable = Callable()
var _recipe_cache: Dictionary = {}

static var _current: ArtStyle = null


## El estilo activo (el clásico cálido si nadie ha puesto otro).
static func current() -> ArtStyle:
	if _current == null:
		_current = classic_warm()
	return _current


static func set_current(style: ArtStyle) -> void:
	_current = style


## Índice (en `floor_finishes`) del acabado de un tipo de habitación; 0 si no tiene.
func floor_index_for(room_type_id: StringName) -> int:
	if room_type_id == &"" or not room_floors.has(room_type_id):
		return 0
	var finish_id: StringName = room_floors[room_type_id]
	for i in range(floor_finishes.size()):
		if floor_finishes[i].id == finish_id:
			return i
	return 0


## Cómo se dibuja un tipo de mueble: su receta en este estilo o, si no tiene, una caja de su tamaño,
## su altura y su color. Se guarda por tipo (id, tamaño, altura y color).
func furniture_recipe(type: FurnitureType) -> FurnitureRecipe:
	var key: String = "%s|%s|%d|%s" % [type.id, str(type.size), type.height, type.color.to_html()]
	var recipe: FurnitureRecipe = _recipe_cache.get(key) as FurnitureRecipe
	if recipe != null:
		return recipe
	if furniture_builder.is_valid():
		recipe = furniture_builder.call(self, type) as FurnitureRecipe
	if recipe == null:
		recipe = FurnitureRecipe.default_for(type)
	_recipe_cache[key] = recipe
	return recipe


## Todos los colores que puede tener la cara visible de una pared del eje X (cara, zócalo, moldura,
## base y remate): lo que se ve de una pared delante de algo.
func wall_colors_x() -> Array[Color]:
	return [wall_face_x, wall_wainscot_x, wood_light, wall_base, wall_cap]


## Lo mismo para la pared del eje Y.
func wall_colors_y() -> Array[Color]:
	return [wall_face_y, wall_wainscot_y, wood_light, wall_base, wall_cap]


## Estilo «clásico cálido»: tarima de roble en los pasillos, moqueta granate en los dormitorios,
## baldosa crema en los baños, parqué en la recepción y hormigón en el almacén; paredes crema con
## zócalo de madera.
static func classic_warm() -> ArtStyle:
	var style := ArtStyle.new()
	style.floor_finishes = [
		FloorFinish.new(&"corridor", FloorFinish.Pattern.PLANKS, Color(0.74, 0.58, 0.40), Color(0.60, 0.45, 0.30)),
		FloorFinish.new(&"carpet", FloorFinish.Pattern.CARPET, Color(0.56, 0.25, 0.27), Color(0.70, 0.52, 0.32)),
		FloorFinish.new(&"tiles", FloorFinish.Pattern.TILES, Color(0.90, 0.87, 0.79), Color(0.76, 0.82, 0.83)),
		FloorFinish.new(&"parquet", FloorFinish.Pattern.PARQUET, Color(0.66, 0.45, 0.27), Color(0.55, 0.36, 0.21)),
		FloorFinish.new(&"concrete", FloorFinish.Pattern.CONCRETE, Color(0.60, 0.58, 0.54), Color(0.50, 0.48, 0.45)),
	]
	style.room_floors = {
		&"bedroom": &"carpet",
		&"bathroom": &"tiles",
		&"reception": &"parquet",
		&"storage": &"concrete",
	}

	style.wall_face_x = Color(0.93, 0.88, 0.78)
	style.wall_face_y = Color(0.79, 0.74, 0.65)
	style.wall_cap = Color(0.98, 0.96, 0.91)
	style.wall_cornice = Color(0.70, 0.62, 0.50)
	style.wall_wainscot_x = Color(0.58, 0.40, 0.25)
	style.wall_wainscot_y = Color(0.47, 0.32, 0.20)
	style.wall_base = Color(0.30, 0.21, 0.14)
	style.door_frame = Color(0.42, 0.27, 0.15)
	style.door_leaf = Color(0.62, 0.42, 0.24)
	style.door_leaf_dark = Color(0.50, 0.33, 0.18)
	style.threshold = Color(0.48, 0.33, 0.20)

	style.wood_dark = Color(0.40, 0.26, 0.15)
	style.wood_mid = Color(0.58, 0.39, 0.22)
	style.wood_light = Color(0.76, 0.58, 0.38)
	style.outline = Color(0.12, 0.09, 0.07, 0.85)
	style.shadow = Color(0.05, 0.03, 0.02, 0.30)

	style.street_marking = Color(0.92, 0.88, 0.70)
	style.curb = Color(0.82, 0.80, 0.75)
	style.curb_shadow = Color(0.36, 0.36, 0.38)

	style.lower_level_modulate = Color(0.62, 0.63, 0.68, 0.5)
	style.basement_dirt = Color(0.27, 0.21, 0.16)
	style.stairwell = Color(0.13, 0.10, 0.08)
	style.elevator_frame = Color(0.33, 0.33, 0.36)
	style.elevator_door = Color(0.74, 0.76, 0.78)
	style.elevator_light = Color(1.0, 0.82, 0.32)

	style.crate_top = Color(0.86, 0.66, 0.36)
	style.crate_left = Color(0.62, 0.43, 0.20)
	style.crate_right = Color(0.72, 0.51, 0.26)
	style.crate_outline = Color(0.25, 0.16, 0.08, 0.9)

	style.skin_tones = [Color(0.96, 0.80, 0.66), Color(0.87, 0.67, 0.50), Color(0.70, 0.50, 0.36), Color(0.52, 0.36, 0.25)]
	style.hair_colors = [Color(0.22, 0.15, 0.10), Color(0.45, 0.30, 0.16), Color(0.80, 0.64, 0.36), Color(0.10, 0.09, 0.09), Color(0.62, 0.30, 0.16), Color(0.75, 0.75, 0.75)]
	style.trousers = Color(0.24, 0.24, 0.30)
	style.shoes = Color(0.14, 0.11, 0.09)
	style.hat = Color(0.32, 0.22, 0.16)
	style.hat_band = Color(0.62, 0.20, 0.18)
	style.bag = Color(0.62, 0.40, 0.20)
	style.helmet = Color(0.97, 0.80, 0.15)
	style.vest = Color(0.16, 0.16, 0.20)
	style.tie = Color(0.97, 0.97, 0.97)
	style.apron = Color(0.96, 0.96, 0.98)
	style.bucket = Color(0.55, 0.62, 0.70)
	style.bucket_water = Color(0.40, 0.75, 0.95)
	style.selection = Color(1.0, 0.92, 0.4, 0.95)
	style.blocked = Color(1.0, 0.35, 0.3)

	style.furniture_builder = ClassicWarmFurniture.recipe_for
	return style
