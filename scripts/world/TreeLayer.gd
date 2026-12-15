class_name TreeLayer
extends MultiMeshInstance2D
## Árboles sobre las celdas de Bosque, usando el sprite tree.png de Blender.
## Un único MultiMesh: miles de árboles en UNA llamada de dibujo.
## Se reconstruye (con un pequeño retardo) cuando cambia el terreno: incendios,
## talas, pinceles, lava...

const TREE_PATH := "res://assets/sprites/tree.png"
## Tamaño del árbol en píxeles de mundo (1 celda = 4 px).
@export var tree_size: float = 8.0
## Fracción de celdas de bosque que reciben árbol (el resto se ve como sotobosque).
@export var density: float = 0.55
## Tiempo mínimo entre reconstrucciones (segundos reales).
@export var rebuild_delay: float = 0.6

var world: WorldSimulation
var renderer: WorldRenderer

var _dirty := false
var _cooldown := 0.0


func setup(sim: WorldSimulation, rend: WorldRenderer) -> void:
	world = sim
	renderer = rend
	z_index = 1
	if not ResourceLoader.exists(TREE_PATH):
		visible = false
		return
	texture = load(TREE_PATH) as Texture2D
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_colors = true
	mm.mesh = _make_quad(tree_size)
	multimesh = mm
	world.world_generated.connect(_mark_dirty)
	world.cells_changed.connect(func(_r: Rect2i) -> void: _mark_dirty())
	world.cells_updated.connect(func(_i: PackedInt32Array) -> void: _mark_dirty())


## Quad con el "pie" del árbol en (0, 0): el sprite crece hacia arriba.
func _make_quad(s: float) -> ArrayMesh:
	var h := s * 0.5
	var verts := PackedVector2Array([
		Vector2(-h, -s * 0.85), Vector2(h, -s * 0.85), Vector2(h, s * 0.15), Vector2(-h, s * 0.15)])
	var uvs := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
		Mesh.ARRAY_FLAG_USE_2D_VERTICES)
	return mesh


func _mark_dirty() -> void:
	_dirty = true


func _process(delta: float) -> void:
	_cooldown -= delta
	if _dirty and _cooldown <= 0.0 and multimesh != null:
		_dirty = false
		_cooldown = rebuild_delay
		rebuild()


func rebuild() -> void:
	var w := world.width
	var h := world.height
	var cs := float(renderer.cell_size)
	var forest := TerrainDB.Type.FOREST
	var cells := world.cells
	# Hash determinista por celda: el mismo bosque siempre tiene los mismos árboles.
	var threshold := int(density * 1000.0)
	var picks := PackedInt32Array()
	for i in w * h:
		if cells[i] == forest and ((i * 2654435761) >> 7) % 1000 < threshold:
			picks.append(i)
	var mm := multimesh
	mm.instance_count = picks.size()
	for k in picks.size():
		var i := picks[k]
		var x := i % w
		var y := i / w
		var jx := float(((i * 73856093) >> 5) % 100) / 100.0 - 0.5
		var jy := float(((i * 19349663) >> 5) % 100) / 100.0 - 0.5
		var pos := Vector2((float(x) + 0.5 + jx * 0.6) * cs, (float(y) + 0.5 + jy * 0.6) * cs)
		mm.set_instance_transform_2d(k, Transform2D(0.0, pos))
		var shade := 0.85 + float(((i * 83492791) >> 6) % 100) / 100.0 * 0.25
		mm.set_instance_color(k, Color(shade, shade, shade, 1.0))
