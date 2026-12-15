class_name ElementSystem
extends Node
## Simulación de elementos por ticks (Fase 2): fuego, tierra quemada, lava,
## lluvia y rayos.
##
## - Corre a `ticks_per_second` (por defecto 15), independiente de los FPS.
## - `speed` multiplica el ritmo: 0 = pausa, 1x, 2x, 4x.
## - Solo recorre WorldSimulation.active (celdas dinámicas), no el mapa entero.
## - Todas las escrituras van por world.put()/put_state(); al final de cada tick
##   world.flush() publica el lote para el renderer.

signal ticked(tick: int, active_count: int)

var _n4: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
var _n8: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1),
]
## Evita la "espiral de la muerte" si un frame tarda mucho.
const MAX_TICKS_PER_FRAME := 8

@export var ticks_per_second: float = 15.0

@export_group("Fuego")
## Probabilidad por tick y por vecino de que el fuego salte a un bosque.
@export var fire_spread_forest: float = 0.045
## Probabilidad por tick y por vecino de que el fuego salte a pasto.
@export var fire_spread_grass: float = 0.03
@export var fire_smoke_chance: float = 0.05

@export_group("Tierra quemada")
## Unidades de regeneración (se descuentan cada 4 ticks, con probabilidad).
@export var burnt_regen_min: int = 45
@export var burnt_regen_max: int = 75
@export var burnt_regen_chance: float = 0.8

@export_group("Lava")
@export var lava_initial_heat: int = 220
## Calor que pierde la lava al avanzar a una celda nueva.
@export var lava_spread_loss: int = 9
## Probabilidad por tick de intentar fluir a un vecino.
@export var lava_flow_chance: float = 0.18
## Margen de altura: la lava solo avanza a celdas más bajas (o casi iguales).
@export var lava_flow_tolerance: float = 0.012
## Probabilidad por tick de enfriarse 1 grado.
@export var lava_cool_chance: float = 0.55
@export var lava_ignite_chance: float = 0.25

@export_group("Lluvia")
@export var rain_drops_per_cell: float = 0.06
@export var rain_lava_cooling: int = 70
@export var rain_burnt_boost: int = 18
@export var rain_grow_forest_chance: float = 0.02

var world: WorldSimulation
var speed: float = 1.0
var tick_count: int = 0

var _accum := 0.0
var _rng := RandomNumberGenerator.new()


func setup(sim: WorldSimulation) -> void:
	world = sim
	_rng.randomize()


func set_speed(s: float) -> void:
	speed = maxf(s, 0.0)


func is_paused() -> bool:
	return speed <= 0.0


func _process(delta: float) -> void:
	if world == null or speed <= 0.0:
		return
	_accum += delta * speed * ticks_per_second
	var n := 0
	while _accum >= 1.0 and n < MAX_TICKS_PER_FRAME:
		_accum -= 1.0
		step()
		n += 1
	if n >= MAX_TICKS_PER_FRAME:
		_accum = 0.0


## Avanza la simulación un tick.
func step() -> void:
	tick_count += 1
	var keys := world.active.keys()
	for k in keys:
		var i: int = k
		var t: int = world.cells[i]
		if t == TerrainDB.Type.FIRE:
			_tick_fire(i)
		elif t == TerrainDB.Type.LAVA:
			_tick_lava(i)
		elif t == TerrainDB.Type.BURNT:
			# La regeneración es lenta: cada celda se procesa 1 de cada 4 ticks.
			if (i + tick_count) % 4 == 0:
				_tick_burnt(i)
		else:
			world.active.erase(i)
	world.flush()
	ticked.emit(tick_count, world.active.size())


# ---------------------------------------------------------------------------
# Reglas por tipo
# ---------------------------------------------------------------------------

func _tick_fire(i: int) -> void:
	var w := world.width
	var x := i % w
	var y := i / w
	for d in _n8:
		var nx: int = x + d.x
		var ny: int = y + d.y
		if nx < 0 or ny < 0 or nx >= w or ny >= world.height:
			continue
		var j := ny * w + nx
		var t: int = world.cells[j]
		if t == TerrainDB.Type.FOREST or t == TerrainDB.Type.HOUSE:
			if _rng.randf() < fire_spread_forest:
				world.ignite(j)
		elif t == TerrainDB.Type.GRASS:
			if _rng.randf() < fire_spread_grass:
				world.ignite(j)
	if _rng.randf() < fire_smoke_chance:
		world.emit_fx(WorldSimulation.Fx.SMOKE, i)
	var life := int(world.state[i]) - 1
	if life <= 0:
		_burn_out(i)
	else:
		world.put_state(i, life)


func _burn_out(i: int) -> void:
	world.put(i, TerrainDB.Type.BURNT, _rng.randi_range(burnt_regen_min, burnt_regen_max))


func _tick_burnt(i: int) -> void:
	if _rng.randf() > burnt_regen_chance:
		return
	var s := int(world.state[i]) - 1
	if s <= 0:
		world.put(i, TerrainDB.Type.GRASS)
	else:
		world.put_state(i, s)


func _tick_lava(i: int) -> void:
	var w := world.width
	var h := world.height
	var x := i % w
	var y := i / w

	# 1) Contacto con agua: reacción -> roca + vapor (agua y lava se solidifican).
	#    Contacto con inflamables: los prende.
	for d in _n4:
		var nx: int = x + d.x
		var ny: int = y + d.y
		if nx < 0 or ny < 0 or nx >= w or ny >= h:
			continue
		var j := ny * w + nx
		var t: int = world.cells[j]
		if TerrainDB.is_water(t):
			_solidify_against_water(i, j)
			return
		if TerrainDB.is_flammable(t) and _rng.randf() < lava_ignite_chance:
			world.ignite(j)

	var heat := int(world.state[i])

	# 2) Flujo lento hacia un vecino más bajo (o casi igual de alto).
	if heat > lava_spread_loss and _rng.randf() < lava_flow_chance:
		var d: Vector2i = _n4[_rng.randi() % 4]
		var nx: int = x + d.x
		var ny: int = y + d.y
		if nx >= 0 and ny >= 0 and nx < w and ny < h:
			var j := ny * w + nx
			var t: int = world.cells[j]
			if TerrainDB.lava_can_enter(t) \
					and world.elevation[j] <= world.elevation[i] + lava_flow_tolerance:
				world.put(j, TerrainDB.Type.LAVA, heat - lava_spread_loss)

	# 3) Enfriamiento: al llegar a 0 se vuelve roca.
	if _rng.randf() < lava_cool_chance:
		heat -= 1
		if heat <= 0:
			world.put(i, TerrainDB.Type.ROCK)
			if _rng.randf() < 0.3:
				world.emit_fx(WorldSimulation.Fx.SMOKE, i)
		else:
			world.put_state(i, heat)


## Lava (i) toca agua (j): ambas se convierten en roca y sale vapor.
## La roca nueva sube a nivel de tierra para que se forme costa.
func _solidify_against_water(i: int, j: int) -> void:
	world.put(i, TerrainDB.Type.ROCK)
	world.put(j, TerrainDB.Type.ROCK)
	world.elevation[j] = maxf(world.elevation[j], world.sand_level + 0.02)
	world.emit_fx(WorldSimulation.Fx.STEAM, i)
	world.emit_fx(WorldSimulation.Fx.STEAM, j)


# ---------------------------------------------------------------------------
# Poderes (llamados por el pincel). Funcionan también en pausa.
# ---------------------------------------------------------------------------

## Prende fuego a lo inflamable dentro del círculo.
func ignite_area(center: Vector2i, radius: int) -> void:
	for i in _cells_in_circle(center, radius):
		var t: int = world.cells[i]
		if TerrainDB.is_flammable(t):
			world.ignite(i)
		elif TerrainDB.is_water(t) and _rng.randf() < 0.05:
			world.emit_fx(WorldSimulation.Fx.STEAM, i)
	world.flush()


## Vierte lava. Sobre agua reacciona al instante (roca + vapor).
## Sobre lava existente la recalienta (fuente continua mientras se mantiene el clic).
func pour_lava(center: Vector2i, radius: int) -> void:
	for i in _cells_in_circle(center, radius):
		var t: int = world.cells[i]
		if TerrainDB.is_water(t):
			world.put(i, TerrainDB.Type.ROCK)
			world.elevation[i] = maxf(world.elevation[i], world.sand_level + 0.02)
			if _rng.randf() < 0.3:
				world.emit_fx(WorldSimulation.Fx.STEAM, i)
		elif t == TerrainDB.Type.LAVA:
			world.put_state(i, lava_initial_heat)
		elif t != TerrainDB.Type.SNOW:
			world.put(i, TerrainDB.Type.LAVA, lava_initial_heat)
	world.flush()


## Lluvia: gotas aleatorias dentro del círculo, proporcionales al área y al tiempo.
func rain_area(center: Vector2i, radius: int, delta: float) -> void:
	var area := PI * float(radius * radius + radius + 1)
	var expected := area * rain_drops_per_cell * delta * 60.0
	var drops := int(expected)
	if _rng.randf() < expected - float(drops):
		drops += 1
	drops = maxi(drops, 1)
	var r := float(radius) + 0.5
	for _k in drops:
		var ang := _rng.randf() * TAU
		var dist := sqrt(_rng.randf()) * r
		var cx := center.x + roundi(cos(ang) * dist)
		var cy := center.y + roundi(sin(ang) * dist)
		if not world.in_bounds(cx, cy):
			continue
		var i := cy * world.width + cx
		world.emit_fx(WorldSimulation.Fx.RAIN, i)
		_rain_hit(i)
	world.flush()


func _rain_hit(i: int) -> void:
	var t: int = world.cells[i]
	if t == TerrainDB.Type.FIRE:
		_burn_out(i)
		if _rng.randf() < 0.5:
			world.emit_fx(WorldSimulation.Fx.STEAM, i)
	elif t == TerrainDB.Type.LAVA:
		var heat := int(world.state[i]) - rain_lava_cooling
		world.emit_fx(WorldSimulation.Fx.STEAM, i)
		if heat <= 0:
			world.put(i, TerrainDB.Type.ROCK)
		else:
			world.put_state(i, heat)
	elif t == TerrainDB.Type.BURNT:
		var s := int(world.state[i]) - rain_burnt_boost
		if s <= 0:
			world.put(i, TerrainDB.Type.GRASS)
		else:
			world.put_state(i, s)
	elif t == TerrainDB.Type.GRASS:
		if _rng.randf() < rain_grow_forest_chance:
			world.put(i, TerrainDB.Type.FOREST)


## Rayo: cráter de roca en el centro, anillo de tierra quemada, fuego alrededor
## y humo. Sobre agua solo levanta vapor.
func lightning_strike(center: Vector2i) -> void:
	if not world.in_bounds(center.x, center.y):
		return
	var ci := center.y * world.width + center.x
	world.emit_fx(WorldSimulation.Fx.BOLT, ci)
	for i in _cells_in_circle(center, 6):
		var c := world.cell_of(i)
		var d := Vector2(c - center).length()
		var t: int = world.cells[i]
		if TerrainDB.is_water(t):
			if d <= 2.5 and _rng.randf() < 0.5:
				world.emit_fx(WorldSimulation.Fx.STEAM, i)
			continue
		if d <= 1.5:
			world.put(i, TerrainDB.Type.ROCK)
			world.elevation[i] = maxf(world.elevation[i] - 0.02, world.sand_level)
		elif d <= 3.2:
			if t != TerrainDB.Type.MOUNTAIN and t != TerrainDB.Type.SNOW \
					and t != TerrainDB.Type.ROCK and t != TerrainDB.Type.LAVA:
				world.put(i, TerrainDB.Type.BURNT,
					_rng.randi_range(burnt_regen_min, burnt_regen_max))
			if _rng.randf() < 0.35:
				world.emit_fx(WorldSimulation.Fx.SPARK, i)
		elif TerrainDB.is_flammable(t) and _rng.randf() < 0.65:
			world.ignite(i)
		if d <= 3.5 and _rng.randf() < 0.4:
			world.emit_fx(WorldSimulation.Fx.SMOKE, i)
	world.flush()


func _cells_in_circle(center: Vector2i, radius: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var r := maxi(radius, 0)
	var r2 := r * r + r
	var w := world.width
	for y in range(maxi(center.y - r, 0), mini(center.y + r, world.height - 1) + 1):
		var dy := y - center.y
		for x in range(maxi(center.x - r, 0), mini(center.x + r, w - 1) + 1):
			var dx := x - center.x
			if dx * dx + dy * dy <= r2:
				out.append(y * w + x)
	return out
