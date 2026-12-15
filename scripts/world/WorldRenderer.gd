class_name WorldRenderer
extends Sprite2D
## Dibuja el mundo como UNA sola textura: 1 píxel de la Image = 1 celda.
## El Sprite2D se escala `cell_size` veces con filtro Nearest (look pixel art).
##
## Los cambios se acumulan en un rectángulo "sucio" y se vuelcan una vez por
## frame: así pintar cientos de celdas por segundo cuesta un único
## ImageTexture.update() por frame.

## Píxeles de pantalla (a zoom 1) por celda.
@export var cell_size: int = 4
## Sombreado sutil según la elevación (da relieve a montañas y profundidad al agua).
@export var elevation_shading: float = 0.18

var world: WorldSimulation

var _image: Image
var _texture: ImageTexture
var _jitter: PackedFloat32Array = PackedFloat32Array()
var _dirty := Rect2i()
var _has_dirty := false
## Si el área sucia supera este porcentaje del mapa, se redibuja entero (más rápido).
const FULL_REDRAW_RATIO := 0.35


func _ready() -> void:
	centered = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	scale = Vector2(cell_size, cell_size)


func setup(sim: WorldSimulation) -> void:
	world = sim
	world.world_generated.connect(_on_world_generated)
	world.cells_changed.connect(_on_cells_changed)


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


func _on_cells_changed(rect: Rect2i) -> void:
	if _has_dirty:
		_dirty = _dirty.merge(rect)
	else:
		_dirty = rect
		_has_dirty = true


func _process(_delta: float) -> void:
	if not _has_dirty or world == null:
		return
	_has_dirty = false
	var area := _dirty.size.x * _dirty.size.y
	if float(area) >= float(world.cell_count()) * FULL_REDRAW_RATIO:
		_full_redraw()
	else:
		_redraw_rect(_dirty)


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


func _redraw_rect(rect: Rect2i) -> void:
	if _image == null:
		_full_redraw()
		return
	var r := rect.intersection(world.full_rect())
	if r.size.x <= 0 or r.size.y <= 0:
		return
	var w := world.width
	for y in range(r.position.y, r.end.y):
		var row := y * w
		for x in range(r.position.x, r.end.x):
			_image.set_pixel(x, y, _cell_color(row + x))
	_texture.update(_image)
