class_name BorderLayer
extends Sprite2D
## Fronteras de los reinos: una textura del tamaño del mapa (1 píxel = 1 celda)
## con relleno semitransparente del color del reino y borde más opaco.
## Solo se reconstruye cuando cambia el territorio. Se activa/desactiva con
## el botón "Fronteras" (o la tecla B).

@export var fill_alpha: float = 0.16
@export var edge_alpha: float = 0.85

var world: WorldSimulation
var renderer: WorldRenderer
var kingdoms: KingdomManager

var _image: Image
var _texture: ImageTexture


func setup(sim: WorldSimulation, rend: WorldRenderer, km: KingdomManager) -> void:
	world = sim
	renderer = rend
	kingdoms = km
	centered = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	scale = Vector2(renderer.cell_size, renderer.cell_size)
	z_index = 2
	kingdoms.territory_changed.connect(rebuild)
	kingdoms.kingdoms_changed.connect(_on_kingdoms_changed)


var _last_colors: Dictionary = {}


func _on_kingdoms_changed() -> void:
	# Si un reino cae o cambia de color hay que repintar aunque el territorio no cambie.
	var sig := {}
	for k in kingdoms.kingdoms:
		sig[k.id] = k.alive
	if sig != _last_colors:
		_last_colors = sig
		rebuild()


func rebuild() -> void:
	if world == null:
		return
	var w := world.width
	var h := world.height
	var n := w * h
	var terr := kingdoms.territory
	if terr.size() != n:
		return
	# Tabla de colores por id de reino.
	var cols := {}
	for k in kingdoms.kingdoms:
		if k.alive:
			cols[k.id] = k.color
	var data := PackedByteArray()
	data.resize(n * 4)
	# Solo se recorre el rectángulo con territorio; el resto queda transparente.
	var r := kingdoms.claim_rect
	for y in range(r.position.y, mini(r.end.y, h)):
		var row := y * w
		for x in range(r.position.x, mini(r.end.x, w)):
			var i := row + x
			var o := terr[i]
			if o < 0 or not cols.has(o):
				continue
			var edge := (x == 0 or terr[i - 1] != o) or (x == w - 1 or terr[i + 1] != o) \
				or (y == 0 or terr[i - w] != o) or (y == h - 1 or terr[i + w] != o)
			var c: Color = cols[o]
			var p := i * 4
			data[p] = c.r8
			data[p + 1] = c.g8
			data[p + 2] = c.b8
			data[p + 3] = int((edge_alpha if edge else fill_alpha) * 255.0)
	_image = Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, data)
	if _texture == null or _texture.get_size() != Vector2(w, h):
		_texture = ImageTexture.create_from_image(_image)
		texture = _texture
	else:
		_texture.update(_image)
