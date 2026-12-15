class_name EffectsLayer
extends Node2D
## Efectos puramente visuales (no afectan a la simulación):
## humo, vapor, gotas de lluvia, chispas y rayos.
##
## Partículas en arrays paralelos (sin nodos por partícula) dibujadas en _draw.
## Escucha WorldSimulation.fx_requested.

const MAX_PARTICLES := 2500

const KIND_COLORS := [
	Color(0.32, 0.30, 0.30, 0.55),  # SMOKE
	Color(0.92, 0.95, 1.00, 0.70),  # STEAM
	Color(0.62, 0.78, 1.00, 0.80),  # RAIN
	Color(1.00, 0.78, 0.25, 1.00),  # SPARK
]

var world: WorldSimulation
var renderer: WorldRenderer

var _pos := PackedVector2Array()
var _vel := PackedVector2Array()
var _life := PackedFloat32Array()
var _max_life := PackedFloat32Array()
var _size := PackedFloat32Array()
var _kind := PackedByteArray()
var _count := 0

## Rayos activos: cada uno es {points: PackedVector2Array, t: float, center: Vector2}.
var _bolts: Array[Dictionary] = []
const BOLT_TIME := 0.45


func setup(sim: WorldSimulation, rend: WorldRenderer) -> void:
	world = sim
	renderer = rend
	z_index = 5
	_pos.resize(MAX_PARTICLES)
	_vel.resize(MAX_PARTICLES)
	_life.resize(MAX_PARTICLES)
	_max_life.resize(MAX_PARTICLES)
	_size.resize(MAX_PARTICLES)
	_kind.resize(MAX_PARTICLES)
	world.fx_requested.connect(_on_fx_requested)
	world.world_generated.connect(clear)


func clear() -> void:
	_count = 0
	_bolts.clear()
	queue_redraw()


func _on_fx_requested(kind: int, cell: Vector2i) -> void:
	var cs := float(renderer.cell_size)
	var p := renderer.cell_to_global(cell)
	if kind == WorldSimulation.Fx.SMOKE:
		_spawn(0, p + _rand_offset(cs), Vector2(randf_range(-5, 5), randf_range(-22, -12)),
			randf_range(1.6, 2.6), randf_range(3.0, 5.0))
	elif kind == WorldSimulation.Fx.STEAM:
		for _k in 2:
			_spawn(1, p + _rand_offset(cs), Vector2(randf_range(-8, 8), randf_range(-38, -22)),
				randf_range(0.7, 1.2), randf_range(3.0, 5.5))
	elif kind == WorldSimulation.Fx.RAIN:
		# La gota cae desde arriba y "aterriza" en la celda.
		_spawn(2, p + Vector2(randf_range(-2, 2), -26.0), Vector2(-14.0, 170.0), 0.15, 1.0)
	elif kind == WorldSimulation.Fx.SPARK:
		_spawn(3, p, Vector2(randf_range(-60, 60), randf_range(-70, -10)),
			randf_range(0.3, 0.6), 1.5)
	elif kind == WorldSimulation.Fx.BOLT:
		_spawn_bolt(p)


func _rand_offset(cs: float) -> Vector2:
	return Vector2(randf_range(-cs, cs), randf_range(-cs, cs)) * 0.5


func _spawn(kind: int, pos: Vector2, vel: Vector2, life: float, size: float) -> void:
	if _count >= MAX_PARTICLES:
		return
	var i := _count
	_pos[i] = pos
	_vel[i] = vel
	_life[i] = life
	_max_life[i] = life
	_size[i] = size
	_kind[i] = kind
	_count += 1


func _spawn_bolt(target: Vector2) -> void:
	var pts := PackedVector2Array()
	var height := 260.0
	var segments := 12
	for s in range(segments + 1):
		var f := float(s) / float(segments)
		var jitter := 0.0 if s == segments else randf_range(-18.0, 18.0) * (1.0 - f * 0.6)
		pts.append(target + Vector2(jitter, -height * (1.0 - f)))
	_bolts.append({"points": pts, "t": BOLT_TIME, "center": target})
	for _k in 14:
		_spawn(3, target, Vector2(randf_range(-90, 90), randf_range(-110, -20)),
			randf_range(0.3, 0.7), 1.5)


func _process(delta: float) -> void:
	if _count == 0 and _bolts.is_empty():
		return
	var i := 0
	while i < _count:
		_life[i] -= delta
		if _life[i] <= 0.0:
			# Borrado O(1): la última partícula ocupa este hueco.
			_count -= 1
			_pos[i] = _pos[_count]
			_vel[i] = _vel[_count]
			_life[i] = _life[_count]
			_max_life[i] = _max_life[_count]
			_size[i] = _size[_count]
			_kind[i] = _kind[_count]
			continue
		_pos[i] += _vel[i] * delta
		if _kind[i] <= 1:
			# Humo y vapor: se frenan, se expanden y derivan con el "viento".
			_vel[i] = Vector2(_vel[i].x * 0.98 + 4.0 * delta, _vel[i].y * 0.99)
			_size[i] += delta * 2.2
		elif _kind[i] == 3:
			_vel[i] += Vector2(0.0, 160.0) * delta  # chispas: gravedad
		i += 1
	var b := _bolts.size() - 1
	while b >= 0:
		_bolts[b]["t"] = float(_bolts[b]["t"]) - delta
		if float(_bolts[b]["t"]) <= 0.0:
			_bolts.remove_at(b)
		b -= 1
	queue_redraw()


func _draw() -> void:
	for i in _count:
		var k: int = _kind[i]
		var c: Color = KIND_COLORS[k]
		var f := _life[i] / _max_life[i]
		c.a *= f if k != 2 else 1.0
		var s := _size[i]
		if k == 2:
			draw_line(_pos[i], _pos[i] + Vector2(-1.0, 6.0), c, 1.0)
		else:
			draw_rect(Rect2(_pos[i] - Vector2(s, s) * 0.5, Vector2(s, s)), c)
	for bolt in _bolts:
		var t := float(bolt["t"]) / BOLT_TIME
		var pts: PackedVector2Array = bolt["points"]
		var center: Vector2 = bolt["center"]
		draw_circle(center, 40.0 * t + 6.0, Color(1.0, 1.0, 0.85, 0.35 * t))
		draw_polyline(pts, Color(0.75, 0.85, 1.0, 0.35 * t), 7.0)
		draw_polyline(pts, Color(1.0, 1.0, 1.0, t), 2.0)
