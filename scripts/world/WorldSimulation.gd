class_name WorldSimulation
extends Node
## Núcleo de datos del mundo (data-oriented).
##
## La cuadrícula NO usa nodos: cada celda es un byte dentro de `cells`
## (PackedByteArray plano, índice = y * width + x). `elevation` guarda la altura
## normalizada (0..1) de cada celda, útil para las fases de física (lava, agua...).
## Cualquier cambio emite `cells_changed(rect)` para que el renderer redibuje
## solo la región afectada.
##
## Fase 2: `state` es un array paralelo (1 byte por celda) con el estado de las
## celdas dinámicas (vida del fuego, cuenta atrás de la tierra quemada, calor de
## la lava). `active` es el conjunto de celdas dinámicas: el ElementSystem solo
## recorre esas, nunca el mapa entero. Los cambios hechos por la simulación se
## acumulan con put()/put_state() y se publican de una vez con flush().

signal world_generated
signal cells_changed(rect: Rect2i)
## Lista de índices de celdas modificadas por la simulación (una vez por tick).
signal cells_updated(indices: PackedInt32Array)
## Petición de efecto visual (humo, vapor, lluvia, chispa, rayo) en una celda.
signal fx_requested(kind: int, cell: Vector2i)

enum Fx { SMOKE, STEAM, RAIN, SPARK, BOLT }

const CONFIG_PATH := "res://data/world_gen.json"

## Elevación asignada a una celda cuando se pinta con un tipo concreto
## (indexado por TerrainDB.Type).
const PAINT_ELEVATION := [0.20, 0.38, 0.44, 0.55, 0.60, 0.78, 0.90, 0.55, 0.55, 0.60, 0.70, 0.56]

@export var width: int = 256
@export var height: int = 160
## Semilla del mundo. 0 = aleatoria en cada generación.
@export var world_seed: int = 0

# --- Parámetros de generación (sobrescribibles desde data/world_gen.json) ---
var noise_frequency: float = 0.022
var noise_octaves: int = 5
var noise_lacunarity: float = 2.0
var noise_gain: float = 0.5
var moisture_frequency: float = 0.04
var falloff_strength: float = 0.85
var falloff_power: float = 2.2
var land_bias: float = 0.02
var deep_water_level: float = 0.30
var shallow_water_level: float = 0.42
var sand_level: float = 0.46
var mountain_level: float = 0.72
var snow_level: float = 0.86
var forest_moisture: float = 0.55

# --- Estado del mundo ---
var cells: PackedByteArray = PackedByteArray()
var elevation: PackedFloat32Array = PackedFloat32Array()
var state: PackedByteArray = PackedByteArray()
## Celdas dinámicas: índice -> true. Se usa como conjunto.
var active: Dictionary = {}
var current_seed: int = 0

var _changed: PackedInt32Array = PackedInt32Array()


func _ready() -> void:
	_load_config()


# ---------------------------------------------------------------------------
# Configuración
# ---------------------------------------------------------------------------

func _load_config() -> void:
	if not FileAccess.file_exists(CONFIG_PATH):
		return
	var text := FileAccess.get_file_as_string(CONFIG_PATH)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("world_gen.json no es un diccionario válido; se usan valores por defecto.")
		return
	var cfg: Dictionary = parsed
	for key in cfg.keys():
		var k := String(key)
		if k.begins_with("_"):
			continue
		if not (k in self):
			push_warning("world_gen.json: clave desconocida '%s'" % k)
			continue
		var current: Variant = get(k)
		if typeof(current) == TYPE_INT:
			set(k, int(cfg[key]))
		else:
			set(k, float(cfg[key]))


# ---------------------------------------------------------------------------
# Acceso a celdas
# ---------------------------------------------------------------------------

func cell_count() -> int:
	return width * height


func in_bounds(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < width and y < height


func index_of(x: int, y: int) -> int:
	return y * width + x


func get_cell(x: int, y: int) -> int:
	if not in_bounds(x, y):
		return -1
	return cells[y * width + x]


func set_cell(x: int, y: int, t: int) -> void:
	if not in_bounds(x, y):
		return
	var i := y * width + x
	if cells[i] == t:
		return
	cells[i] = t
	elevation[i] = PAINT_ELEVATION[t]
	state[i] = 0
	active.erase(i)
	cells_changed.emit(Rect2i(x, y, 1, 1))


func full_rect() -> Rect2i:
	return Rect2i(0, 0, width, height)


func cell_of(i: int) -> Vector2i:
	return Vector2i(i % width, i / width)


# ---------------------------------------------------------------------------
# API de simulación (usada por ElementSystem). No emite señales por celda:
# acumula los índices cambiados y flush() los publica de una vez.
# ---------------------------------------------------------------------------

## Cambia el tipo y el estado de una celda. La elevación no se toca: el fuego
## o la lava ocupan el terreno sin alterar su altura.
func put(i: int, t: int, s: int = 0) -> void:
	cells[i] = t
	state[i] = clampi(s, 0, 255)
	if TerrainDB.is_dynamic(t):
		active[i] = true
	else:
		active.erase(i)
	_changed.append(i)


## Cambia solo el estado (vida, calor...) de una celda.
func put_state(i: int, s: int) -> void:
	state[i] = clampi(s, 0, 255)
	_changed.append(i)


## Prende fuego a una celda inflamable. Devuelve true si se prendió.
## La vida del fuego depende del combustible (el bosque arde más tiempo).
func ignite(i: int) -> bool:
	var t: int = cells[i]
	if t == TerrainDB.Type.FOREST:
		put(i, TerrainDB.Type.FIRE, randi_range(28, 46))
		return true
	if t == TerrainDB.Type.GRASS:
		put(i, TerrainDB.Type.FIRE, randi_range(8, 14))
		return true
	if t == TerrainDB.Type.HOUSE:
		put(i, TerrainDB.Type.FIRE, randi_range(35, 50))
		return true
	return false


## Publica los cambios acumulados (una señal para todo el lote).
func flush() -> void:
	if _changed.is_empty():
		return
	var batch := _changed
	_changed = PackedInt32Array()
	cells_updated.emit(batch)


func emit_fx(kind: int, i: int) -> void:
	fx_requested.emit(kind, cell_of(i))


# ---------------------------------------------------------------------------
# Generación procedural
# ---------------------------------------------------------------------------

func generate(seed_value: int = -1) -> void:
	if seed_value >= 0:
		current_seed = seed_value
	elif world_seed != 0:
		current_seed = world_seed
	else:
		current_seed = randi()

	var n := cell_count()
	cells.resize(n)
	elevation.resize(n)
	state.resize(n)
	state.fill(0)
	active.clear()
	_changed = PackedInt32Array()

	var height_noise := FastNoiseLite.new()
	height_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	height_noise.seed = current_seed
	height_noise.frequency = noise_frequency
	height_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	height_noise.fractal_octaves = noise_octaves
	height_noise.fractal_lacunarity = noise_lacunarity
	height_noise.fractal_gain = noise_gain

	var moisture_noise := FastNoiseLite.new()
	moisture_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	moisture_noise.seed = current_seed + 7919
	moisture_noise.frequency = moisture_frequency
	moisture_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	moisture_noise.fractal_octaves = 3

	# 1) Ruido crudo + rango real para normalizar a 0..1 (el FBM no cubre -1..1).
	var raw_h := PackedFloat32Array()
	var raw_m := PackedFloat32Array()
	raw_h.resize(n)
	raw_m.resize(n)
	var h_min := INF
	var h_max := -INF
	var m_min := INF
	var m_max := -INF
	for y in height:
		for x in width:
			var i := y * width + x
			var hv := height_noise.get_noise_2d(x, y)
			var mv := moisture_noise.get_noise_2d(x, y)
			raw_h[i] = hv
			raw_m[i] = mv
			h_min = minf(h_min, hv)
			h_max = maxf(h_max, hv)
			m_min = minf(m_min, mv)
			m_max = maxf(m_max, mv)
	var h_range := maxf(h_max - h_min, 0.0001)
	var m_range := maxf(m_max - m_min, 0.0001)

	# 2) Máscara radial (elíptica, adaptada al aspecto del mapa) + clasificación.
	var inv_w := 1.0 / float(width)
	var inv_h := 1.0 / float(height)
	for y in height:
		var dy := (float(y) + 0.5) * inv_h * 2.0 - 1.0
		for x in width:
			var dx := (float(x) + 0.5) * inv_w * 2.0 - 1.0
			var i := y * width + x
			var d := clampf(sqrt(dx * dx + dy * dy), 0.0, 1.0)
			var e := (raw_h[i] - h_min) / h_range
			e = clampf(e + land_bias - falloff_strength * pow(d, falloff_power), 0.0, 1.0)
			var m := (raw_m[i] - m_min) / m_range
			elevation[i] = e
			cells[i] = _classify(e, m)

	# cells_changed primero (para futuros sistemas); world_generated después,
	# así el renderer hace un único redibujado completo y limpia lo pendiente.
	cells_changed.emit(full_rect())
	world_generated.emit()


func _classify(e: float, m: float) -> int:
	if e < deep_water_level:
		return TerrainDB.Type.DEEP_WATER
	if e < shallow_water_level:
		return TerrainDB.Type.SHALLOW_WATER
	if e < sand_level:
		return TerrainDB.Type.SAND
	if e >= snow_level:
		return TerrainDB.Type.SNOW
	if e >= mountain_level:
		return TerrainDB.Type.MOUNTAIN
	if m >= forest_moisture:
		return TerrainDB.Type.FOREST
	return TerrainDB.Type.GRASS


# ---------------------------------------------------------------------------
# Pinceles
# ---------------------------------------------------------------------------

## Pinta un círculo de radio `radius` (en celdas). Devuelve true si cambió algo.
func paint_circle(center: Vector2i, radius: int, t: int) -> bool:
	var rect := _stamp(center, radius, t)
	if rect.size.x > 0:
		cells_changed.emit(rect)
		return true
	return false


## Pinta un trazo continuo entre dos celdas (evita huecos al mover rápido el ratón).
## Emite una sola señal con el rectángulo que engloba todo el trazo.
func paint_line(from: Vector2i, to: Vector2i, radius: int, t: int) -> bool:
	var delta := to - from
	var steps := maxi(absi(delta.x), absi(delta.y))
	var spacing := maxi(1, radius / 2)
	var total := Rect2i()
	var any := false
	var i := 0
	while i <= steps:
		var f := 0.0 if steps == 0 else float(i) / float(steps)
		var p := Vector2i(roundi(lerpf(from.x, to.x, f)), roundi(lerpf(from.y, to.y, f)))
		var r := _stamp(p, radius, t)
		if r.size.x > 0:
			total = r if not any else total.merge(r)
			any = true
		if i == steps:
			break
		i = mini(i + spacing, steps)
	if any:
		cells_changed.emit(total)
	return any


## Escribe el círculo en los arrays sin emitir señal. Devuelve el rect modificado
## (tamaño 0 si no cambió ninguna celda).
func _stamp(center: Vector2i, radius: int, t: int) -> Rect2i:
	var r := maxi(radius, 0)
	var min_x := maxi(center.x - r, 0)
	var max_x := mini(center.x + r, width - 1)
	var min_y := maxi(center.y - r, 0)
	var max_y := mini(center.y + r, height - 1)
	if min_x > max_x or min_y > max_y:
		return Rect2i()
	var r2 := r * r + r  # círculo un poco más "lleno", queda mejor en pixel art
	var target_elev: float = PAINT_ELEVATION[t]
	var bx0 := max_x + 1
	var by0 := max_y + 1
	var bx1 := -1
	var by1 := -1
	for y in range(min_y, max_y + 1):
		var dy := y - center.y
		var row := y * width
		for x in range(min_x, max_x + 1):
			var dx := x - center.x
			if dx * dx + dy * dy > r2:
				continue
			var i := row + x
			if cells[i] == t:
				continue
			cells[i] = t
			elevation[i] = target_elev
			state[i] = 0
			active.erase(i)
			bx0 = mini(bx0, x)
			by0 = mini(by0, y)
			bx1 = maxi(bx1, x)
			by1 = maxi(by1, y)
	if bx1 < 0:
		return Rect2i()
	return Rect2i(bx0, by0, bx1 - bx0 + 1, by1 - by0 + 1)
