class_name WorldRenderer
extends Sprite2D
## Dibuja el mundo como UNA sola textura: 1 píxel de la Image = 1 celda.
## El Sprite2D se escala `cell_size` veces con filtro Nearest (look pixel art).
##
## Dos fuentes de cambios, ambas volcadas una sola vez por frame:
##  - cells_changed(rect): pinceles de terreno -> rectángulo "sucio".
##  - cells_updated(indices): simulación (fuego, lava...) -> lista de celdas.
## Fuego y lava además se re-colorean cada pocos frames para que "parpadeen".

## Píxeles de pantalla (a zoom 1) por celda.
@export var cell_size: int = 4
## Sombreado sutil según la elevación (da relieve a montañas y profundidad al agua).
@export var elevation_shading: float = 0.18
## Cada cuántos frames se anima el color de fuego y lava.
@export var flicker_every_frames: int = 3

var world: WorldSimulation

var _image: Image
var _texture: ImageTexture
var _jitter: PackedFloat32Array = PackedFloat32Array()
var _dirty := Rect2i()
var _has_dirty := false
var _pending: PackedInt32Array = PackedInt32Array()
var _frame := 0
## Si el área sucia supera este porcentaje del mapa, se redibuja entero (más rápido).
const FULL_REDRAW_RATIO := 0.35

const FIRE_DARK := Color(0.75, 0.12, 0.03)
const FIRE_BRIGHT := Color(1.0, 0.86, 0.25)
const LAVA_COLD := Color(0.30, 0.06, 0.03)
const LAVA_HOT := Color(1.0, 0.52, 0.08)


func _ready() -> void:
	centered = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	scale = Vector2(cell_size, cell_size)


func setup(sim: WorldSimulation) -> void:
	world = sim
	world.world_generated.connect(_on_world_generated)
	world.cells_changed.connect(_on_cells_changed)
	world.cells_updated.connect(_on_cells_updated)


## Tamaño del mapa en coordenadas del mundo (píxeles a zoom 1).
func get_world_size() -> Vector2:
	if world == null:
		return Vector2.ZERO
	return Vector2(world.width, world.height) * float(cell_size)


## Convierte una posición global (p. ej. el ratón) en coordenada de celda.
func global_to_cell(global_pos: Vector2) -> Vector2i:
	var local := to_local(global_pos)
	return Vector2i(floori(local.x), floori(local.y))


## Centro de una celda en coordenadas globales.
func cell_to_global(cell: Vector2i) -> Vector2:
	return to_global(Vector2(cell) + Vector2(0.5, 0.5))


# ---------------------------------------------------------------------------

func _on_world_generated() -> void:
	_build_jitter()
	_full_redraw()
	_has_dirty = false
	_pending = PackedInt32Array()


func _on_cells_changed(rect: Rect2i) -> void:
	if _has_dirty:
		_dirty = _dirty.merge(rect)
	else:
		_dirty = rect
		_has_dirty = true


func _on_cells_updated(indices: PackedInt32Array) -> void:
	_pending.append_array(indices)


func _process(_delta: float) -> void:
	if world == null or _image == null:
		return
	_frame += 1
	# Parpadeo de fuego/lava aunque la simulación esté en pausa.
	if flicker_every_frames > 0 and _frame % flicker_every_frames == 0:
		for k in world.active.keys():
			var i: int = k
			var t: int = world.cells[i]
			if t == TerrainDB.Type.FIRE or t == TerrainDB.Type.LAVA:
				_pending.append(i)

	if not _has_dirty and _pending.is_empty():
		return

	var n := world.cell_count()
	var dirty_area := _dirty.size.x * _dirty.size.y if _has_dirty else 0
	if float(dirty_area + _pending.size()) >= float(n) * FULL_REDRAW_RATIO:
		_full_redraw()
	else:
		if _has_dirty:
			_paint_rect(_dirty)
		var w := world.width
		for i in _pending:
			_image.set_pixel(i % w, i / w, _cell_color(i))
		_texture.update(_image)
	_has_dirty = false
	_pending = PackedInt32Array()


# ---------------------------------------------------------------------------

## Ruido blanco determinista por celda (-1..1) para dar textura al terreno.
func _build_jitter() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = world.current_seed
	var n := world.cell_count()
	_jitter.resize(n)
	for i in n:
		_jitter[i] = rng.randf_range(-1.0, 1.0)


func _cell_color(i: int) -> Color:
	var t: int = world.cells[i]
	if t == TerrainDB.Type.FIRE:
		var c := FIRE_DARK.lerp(FIRE_BRIGHT, randf())
		return c
	if t == TerrainDB.Type.LAVA:
		var heat := clampf(float(world.state[i]) / 200.0, 0.0, 1.0)
		var c := LAVA_COLD.lerp(LAVA_HOT, heat)
		var g := randf_range(-0.06, 0.06)
		return Color(clampf(c.r + g, 0.0, 1.0), clampf(c.g + g * 0.6, 0.0, 1.0), c.b, 1.0)
	var base: Color = TerrainDB.get_color(t)
	var j: float = _jitter[i] * float(TerrainDB.COLOR_JITTER[t])
	# Sombreado por elevación relativo al valor "típico" del tipo.
	var e_ref: float = WorldSimulation.PAINT_ELEVATION[t]
	var shade := (world.elevation[i] - e_ref) * elevation_shading
	var k := j + shade
	return Color(
		clampf(base.r + k, 0.0, 1.0),
		clampf(base.g + k, 0.0, 1.0),
		clampf(base.b + k, 0.0, 1.0),
		1.0)


func _full_redraw() -> void:
	var w := world.width
	var h := world.height
	var n := w * h
	var data := PackedByteArray()
	data.resize(n * 4)
	for i in n:
		var c := _cell_color(i)
		var o := i * 4
		data[o] = c.r8
		data[o + 1] = c.g8
		data[o + 2] = c.b8
		data[o + 3] = 255
	_image = Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, data)
	if _texture == null or _texture.get_size() != Vector2(w, h):
		_texture = ImageTexture.create_from_image(_image)
		texture = _texture
	else:
		_texture.update(_image)


## Escribe un rectángulo en la Image (sin subir la textura; lo hace _process).
func _paint_rect(rect: Rect2i) -> void:
	var r := rect.intersection(world.full_rect())
	if r.size.x <= 0 or r.size.y <= 0:
		return
	var w := world.width
	for y in range(r.position.y, r.end.y):
		var row := y * w
		for x in range(r.position.x, r.end.x):
			_image.set_pixel(x, y, _cell_color(row + x))
