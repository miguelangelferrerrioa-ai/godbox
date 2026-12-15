class_name EntityManager
extends Node2D
## Gestor de vida: aldeanos (civiles y soldados), ovejas, lobos y aldeas.
##
## Rendimiento:
##  - Las criaturas son objetos Entity (RefCounted), no nodos.
##  - Se dibujan todas desde este único nodo en _draw().
##  - El movimiento es continuo (cada frame); las decisiones de IA corren a
##    THINKS_PER_SECOND ticks por segundo de simulación.
##  - Las búsquedas de vecinos usan una rejilla espacial (chunks de 8x8 celdas)
##    reconstruida en cada tick de IA.
##  - Todo respeta la velocidad global de ElementSystem (pausa, 1x, 2x, 4x).
##
## Fase 4 (civilizaciones): piedra, castillos, casas mejoradas, soldados,
## colonias, combate entre reinos en guerra y asedio/conquista de casas.
## Los reinos, el territorio y la diplomacia viven en KingdomManager.
##
## Sprites: se cargan de res://assets/sprites/ (generados con Blender mediante
## tools/blender/render_sprites.py). Si falta alguno, se dibuja la versión
## vectorial de respaldo. Las máscaras *_tunic / *_roof se tiñen con el color
## del reino.

signal stats_changed(stats: Dictionary)

const THINKS_PER_SECOND := 6.0
## Máximo de ticks de IA por segundo REAL: a 2x/4x cada tick avanza más
## tiempo de simulación (dt mayor) en lugar de ejecutarse más veces.
const MAX_THINKS_PER_REAL_SECOND := 8.0
const MAX_ENTITIES := 700
const CHUNK := 8

# --- Economía ---
const HOUSE_COST := 3             # madera por casa
const HOUSE_CAPACITY := 3         # habitantes por casa (nivel 1)
const HOUSE_CAPACITY_L2 := 5      # habitantes por casa mejorada
const HOUSE_UPGRADE_STONE := 3
const MAX_HOUSES_PER_VILLAGE := 14
const CASTLE_STONE := 6
const CASTLE_WOOD := 3
const STONE_WANTED := 10          # piedra que una aldea intenta acumular
const BIRTH_FOOD_COST := 4
const BIRTH_INTERVAL := 6.0
const SOLDIER_FOOD := 5
const SOLDIER_WOOD := 2
const COLONY_INTERVAL := 25.0
const MAX_VILLAGES_PER_KINGDOM := 6
const HUNGRY := 55.0

# --- Combate ---
const SOLDIER_HP := 110.0
const SOLDIER_DAMAGE := 18.0
const CIVILIAN_DAMAGE := 8.0
const HOUSE_HP := 60.0
const HOUSE_DAMAGE := 15.0
const SOLDIER_SIGHT := 7.0
const CIVILIAN_SIGHT := 3.5
const SIEGE_RANGE := 45.0

# --- Dibujo ---
const SPRITE_DIR := "res://assets/sprites/"
## Tamaño en pantalla (píxeles de mundo a zoom 1; 1 celda = 4 px) por especie.
const SPRITE_SIZE := [11.0, 11.0, 13.0]
const SOLDIER_SPRITE_SIZE := 12.0
const HOUSE_SPRITE_SIZE := 15.0
const CASTLE_SPRITE_SIZE := 26.0
const NEUTRAL_COLOR := Color(0.70, 0.70, 0.72)

var world: WorldSimulation
var renderer: WorldRenderer
var elements: ElementSystem
var kingdoms: KingdomManager

var entities: Array[Entity] = []
var villages: Array[Village] = []

var _villages_by_id: Dictionary = {}
var _next_id := 1
var _next_village_id := 0
var _grid: Dictionary = {}
var _counts: Array[int] = [0, 0, 0]
var _soldier_count := 0
var _think_accum := 0.0
var _stats_timer := 0.0
var _rng := RandomNumberGenerator.new()

## Tabla de "transitable" por especie: _walk[especie][tipo_terreno] = 1/0.
var _walk: Array[PackedByteArray] = []
var _mask_forest := PackedByteArray()
var _mask_grass := PackedByteArray()
var _mask_stone := PackedByteArray()

# Sprites (null si no existen -> dibujo vectorial).
var _tex_species: Array[Texture2D] = []
var _tex_tunic: Texture2D
var _tex_soldier: Texture2D
var _tex_soldier_tunic: Texture2D
var _tex_house: Texture2D
var _tex_roof: Texture2D
var _tex_castle: Texture2D
var _tex_castle_roof: Texture2D


func setup(sim: WorldSimulation, rend: WorldRenderer, elem: ElementSystem, km: KingdomManager) -> void:
	world = sim
	renderer = rend
	elements = elem
	kingdoms = km
	z_index = 3
	_rng.randomize()
	_walk.clear()
	for s in SpeciesDB.COUNT:
		var tbl := PackedByteArray()
		tbl.resize(TerrainDB.COUNT)
		for t in SpeciesDB.walkable_types(s):
			tbl[t] = 1
		_walk.append(tbl)
	_mask_forest = _make_mask([TerrainDB.Type.FOREST])
	_mask_grass = _make_mask([TerrainDB.Type.GRASS])
	_mask_stone = _make_mask([TerrainDB.Type.MOUNTAIN, TerrainDB.Type.ROCK])
	_load_sprites()
	world.world_generated.connect(clear)


func _load_sprites() -> void:
	_tex_species = [_load_tex("villager"), _load_tex("sheep"), _load_tex("wolf")]
	_tex_tunic = _load_tex("villager_tunic")
	_tex_soldier = _load_tex("soldier")
	_tex_soldier_tunic = _load_tex("soldier_tunic")
	_tex_house = _load_tex("house")
	_tex_roof = _load_tex("house_roof")
	_tex_castle = _load_tex("castle")
	_tex_castle_roof = _load_tex("castle_roof")


func _load_tex(file: String) -> Texture2D:
	var path := SPRITE_DIR + file + ".png"
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


func _make_mask(types: Array) -> PackedByteArray:
	var m := PackedByteArray()
	m.resize(TerrainDB.COUNT)
	for t in types:
		m[t] = 1
	return m


func clear() -> void:
	entities.clear()
	villages.clear()
	_villages_by_id.clear()
	_grid.clear()
	_counts = [0, 0, 0]
	_soldier_count = 0
	queue_redraw()


# ---------------------------------------------------------------------------
# Creación
# ---------------------------------------------------------------------------

func spawn(species: int, c: Vector2i) -> Entity:
	if entities.size() >= MAX_ENTITIES:
		return null
	if _counts[species] >= int(SpeciesDB.POP_CAP[species]):
		return null
	if not _can_walk(species, c.x, c.y):
		return null
	var e := Entity.new()
	e.id = _next_id
	_next_id += 1
	e.species = species
	e.pos = Vector2(c) + Vector2(_rng.randf_range(0.25, 0.75), _rng.randf_range(0.25, 0.75))
	e.max_hp = float(SpeciesDB.MAX_HP[species])
	e.hp = e.max_hp
	e.hunger = _rng.randf_range(10.0, 35.0)
	e.state = Entity.State.WANDER
	e.facing = 1.0 if _rng.randf() < 0.5 else -1.0
	entities.append(e)
	_counts[species] += 1
	return e


## Crea un grupo alrededor de `center` (más grande cuanto mayor sea el pincel).
func spawn_group(species: int, center: Vector2i, radius: int) -> int:
	var wanted := clampi(radius, 1, 8)
	var made := 0
	var spread := maxi(radius, 1)
	for _k in wanted * 8:
		if made >= wanted:
			break
		var c := center + Vector2i(_rng.randi_range(-spread, spread), _rng.randi_range(-spread, spread))
		var e := spawn(species, c)
		if e != null:
			e.age = float(SpeciesDB.ADULT_AGE[species])  # los invocados ya son adultos
			made += 1
	return made


# ---------------------------------------------------------------------------
# Bucle principal
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if world == null:
		return
	var sp := elements.speed if elements != null else 1.0
	if sp > 0.0 and not entities.is_empty():
		var sdt := delta * sp
		_move_all(sdt)
		_think_accum += sdt
		var step := maxf(1.0 / THINKS_PER_SECOND, sp / MAX_THINKS_PER_REAL_SECOND)
		if _think_accum >= step:
			_think(minf(_think_accum, step * 2.0))
			_think_accum = 0.0
	elif sp > 0.0 and not villages.is_empty():
		_think(delta * sp)
	_stats_timer -= delta
	if _stats_timer <= 0.0:
		_stats_timer = 0.25
		stats_changed.emit(get_stats())
	queue_redraw()


func get_stats() -> Dictionary:
	var houses := 0
	var food := 0
	var alive_villages := 0
	for v in villages:
		if v.alive:
			alive_villages += 1
			houses += v.houses.size()
			food += v.food
	return {
		"villagers": _counts[SpeciesDB.Species.VILLAGER],
		"soldiers": _soldier_count,
		"sheep": _counts[SpeciesDB.Species.SHEEP],
		"wolves": _counts[SpeciesDB.Species.WOLF],
		"houses": houses,
		"villages": alive_villages,
		"kingdoms": kingdoms.alive_kingdoms().size() if kingdoms != null else 0,
		"wars": kingdoms.wars.size() if kingdoms != null else 0,
		"food": food,
	}


func _think(dt: float) -> void:
	_rebuild_grid()
	for v in villages:
		v.members = 0
		v.soldiers = 0
	for e in entities:
		if e.alive and e.species == SpeciesDB.Species.VILLAGER and e.faction >= 0:
			var v: Village = _villages_by_id.get(e.faction)
			if v != null:
				v.members += 1
				if e.role == Entity.Role.SOLDIER:
					v.soldiers += 1

	# Iteramos una copia: durante el tick pueden nacer criaturas.
	var snapshot := entities.duplicate()
	for e: Entity in snapshot:
		if e.alive:
			_think_entity(e, dt)
	for v in villages.duplicate():
		if v.alive:
			_think_village(v, dt)

	# Limpieza de muertos y aldeas abandonadas.
	var alive_list: Array[Entity] = []
	_counts = [0, 0, 0]
	_soldier_count = 0
	for e in entities:
		if e.alive:
			alive_list.append(e)
			_counts[e.species] += 1
			if e.role == Entity.Role.SOLDIER:
				_soldier_count += 1
	entities = alive_list
	var alive_v: Array[Village] = []
	for v in villages:
		if v.alive:
			alive_v.append(v)
		else:
			_villages_by_id.erase(v.id)
	villages = alive_v


# ---------------------------------------------------------------------------
# IA común
# ---------------------------------------------------------------------------

func _think_entity(e: Entity, dt: float) -> void:
	e.age += dt
	e.timer -= dt
	e.cooldown = maxf(e.cooldown - dt, 0.0)
	e.hunger = minf(e.hunger + float(SpeciesDB.HUNGER_RATE[e.species]) * dt, 100.0)

	# Daño del entorno.
	var c := e.cell()
	var t := world.get_cell(c.x, c.y)
	if t == TerrainDB.Type.FIRE:
		e.hp -= 30.0 * dt
	elif t == TerrainDB.Type.LAVA:
		e.hp -= 90.0 * dt
	elif t < 0 or TerrainDB.is_water(t):
		e.hp -= 12.0 * dt
	if e.hunger >= 100.0:
		e.hp -= 2.5 * dt
	elif e.hunger < 50.0:
		e.hp = minf(e.hp + 1.5 * dt, e.max_hp)
	if e.hp <= 0.0:
		_kill(e)
		return

	# Huida (tiene prioridad sobre todo lo demás).
	if e.state == Entity.State.FLEE:
		if e.timer > 0.0:
			if not e.has_target:
				_set_flee_target(e)
			return
		e.state = Entity.State.WANDER
	var danger := _danger_vector(e)
	if danger != Vector2.ZERO:
		_interrupt(e)
		e.state = Entity.State.FLEE
		e.timer = 1.6
		e.flee_dir = danger.normalized()
		_set_flee_target(e)
		return

	match e.species:
		SpeciesDB.Species.VILLAGER:
			_think_villager(e, dt)
		SpeciesDB.Species.SHEEP:
			_think_sheep(e)
		SpeciesDB.Species.WOLF:
			_think_wolf(e)


## Cancela lo que estaba haciendo (devuelve la madera si iba a construir).
func _interrupt(e: Entity) -> void:
	if e.state == Entity.State.BUILD or e.state == Entity.State.CONSTRUCT:
		var v := _village_of(e)
		if v != null:
			v.wood += HOUSE_COST
			v.builders = maxi(v.builders - 1, 0)
	e.prey = null
	e.enemy = null
	e.siege_house = -1


func _kill(e: Entity) -> void:
	if not e.alive:
		return
	_interrupt(e)
	e.alive = false
	e.has_target = false
	var c := e.cell()
	if world.in_bounds(c.x, c.y) and _rng.randf() < 0.5:
		world.emit_fx(WorldSimulation.Fx.SMOKE, c.y * world.width + c.x)


## Vector de huida: fuego/lava cercanos, lobos (si no es lobo) y, para civiles
## fuera de su territorio, soldados de un reino enemigo.
func _danger_vector(e: Entity) -> Vector2:
	var v := Vector2.ZERO
	var c := e.cell()
	# Fuego/lava en un radio de 2 (solo si hay celdas dinámicas en el mundo).
	if not world.active.is_empty():
		var w := world.width
		var cells := world.cells
		var fire := TerrainDB.Type.FIRE
		var lava := TerrainDB.Type.LAVA
		for y in range(maxi(c.y - 2, 0), mini(c.y + 2, world.height - 1) + 1):
			var row := y * w
			for x in range(maxi(c.x - 2, 0), mini(c.x + 2, w - 1) + 1):
				var t := cells[row + x]
				if t == fire or t == lava:
					var away := Vector2(c.x - x, c.y - y)
					if away == Vector2.ZERO:
						away = Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1))
					v += away.normalized() / maxf(away.length(), 1.0)
	if e.species == SpeciesDB.Species.WOLF:
		return v
	# Los soldados no huyen de lobos ni de enemigos.
	if e.role == Entity.Role.SOLDIER:
		return v
	var r := 5.0 if e.species == SpeciesDB.Species.SHEEP else 3.5
	var my_k := _kingdom_id_of(e) if e.species == SpeciesDB.Species.VILLAGER else -1
	var fear_soldiers := my_k >= 0 and kingdoms != null and kingdoms.has_war(my_k) \
		and kingdoms.owner_at(c.x, c.y) != my_k
	for o: Entity in _query(e.pos, r):
		if not o.alive or o == e:
			continue
		var scary := o.species == SpeciesDB.Species.WOLF
		if not scary and fear_soldiers and o.role == Entity.Role.SOLDIER and _is_enemy(my_k, o):
			scary = true
		if scary:
			var away := e.pos - o.pos
			if away == Vector2.ZERO:
				away = Vector2.RIGHT
			v += away.normalized() * 2.0
	return v


func _set_flee_target(e: Entity) -> void:
	var base_angle := e.flee_dir.angle()
	for k in 7:
		var ang := base_angle + float(k) * 0.45 * (1.0 if k % 2 == 0 else -1.0)
		var p := e.pos + Vector2.from_angle(ang) * 6.0
		if _can_walk(e.species, floori(p.x), floori(p.y)):
			e.target = p
			e.has_target = true
			return
	e.target = e.pos + e.flee_dir * 2.0
	e.has_target = true


# ---------------------------------------------------------------------------
# Aldeanos: economía
# ---------------------------------------------------------------------------

func _village_of(e: Entity) -> Village:
	if e.faction < 0:
		return null
	var v: Village = _villages_by_id.get(e.faction)
	if v == null or not v.alive:
		e.faction = -1
		return null
	return v


func _kingdom_id_of(e: Entity) -> int:
	var v := _village_of(e)
	return v.kingdom_id if v != null else -1


func _think_villager(e: Entity, _dt: float) -> void:
	var v := _village_of(e)
	var c := e.cell()

	# Guerra, patrullas y asedios tienen prioridad.
	if _think_combat(e, v):
		return

	match e.state:
		Entity.State.GATHER:
			if e.timer > 0.0:
				return
			if world.get_cell(c.x, c.y) == TerrainDB.Type.FOREST:
				e.food += 2
				e.wood += 1
				e.hunger = maxf(e.hunger - 45.0, 0.0)
				# Talar: a veces el bosque se convierte en pasto.
				if _rng.randf() < 0.12:
					world.set_cell(c.x, c.y, TerrainDB.Type.GRASS)
			e.state = Entity.State.WANDER
			return
		Entity.State.SEEK_FOOD:
			if e.has_target:
				return
			if e.at_target():
				if world.get_cell(c.x, c.y) == TerrainDB.Type.FOREST:
					e.state = Entity.State.GATHER
					e.timer = 1.8
					return
				if v != null and e.pos.distance_to(_center_pos(v)) < 1.6 and v.food > 0:
					v.food -= 1
					e.hunger = maxf(e.hunger - 50.0, 0.0)
			e.state = Entity.State.WANDER
			return
		Entity.State.GO_MINE:
			if e.has_target:
				return
			if e.at_target() and _quarry_bonus(c) > 0:
				e.state = Entity.State.MINE
				e.timer = 2.2
			else:
				e.state = Entity.State.WANDER
			return
		Entity.State.MINE:
			if e.timer > 0.0:
				return
			e.stone += _quarry_bonus(c)
			if v != null:
				e.set_target_cell(v.center)
				e.state = Entity.State.RETURN
			else:
				e.state = Entity.State.WANDER
			return
		Entity.State.RETURN:
			if e.has_target:
				return
			if v != null and e.pos.distance_to(_center_pos(v)) < 1.8:
				v.food += e.food
				v.wood += e.wood
				v.stone += e.stone
				e.food = 0
				e.wood = 0
				e.stone = 0
				if e.hunger > 40.0 and v.food > 0:
					v.food -= 1
					e.hunger = maxf(e.hunger - 50.0, 0.0)
			e.state = Entity.State.WANDER
			return
		Entity.State.BUILD:
			if e.has_target:
				return
			if v == null:
				e.state = Entity.State.WANDER
				return
			if e.at_target(0.8):
				e.state = Entity.State.CONSTRUCT
				e.timer = 2.5
			else:
				_interrupt(e)  # bloqueado: devuelve la madera
				e.state = Entity.State.WANDER
			return
		Entity.State.CONSTRUCT:
			if e.timer > 0.0:
				return
			_finish_house(e, v)
			e.state = Entity.State.WANDER
			return

	# --- WANDER: decidir qué hacer ---
	if e.hunger > HUNGRY:
		if v != null and v.food > 0 and e.pos.distance_to(_center_pos(v)) < 30.0:
			e.set_target_cell(v.center)
			e.state = Entity.State.SEEK_FOOD
			return
		var f := _find_nearest(c, 14, _mask_forest)
		if f.x >= 0:
			e.set_target_cell(f)
			e.state = Entity.State.SEEK_FOOD
			return

	if v == null:
		# ¿Hay una aldea cerca a la que unirse?
		for vv in villages:
			if vv.alive and Vector2(vv.center).distance_to(e.pos) < 12.0:
				e.faction = vv.id
				return
		# ¿Puede el grupo fundar una aldea aquí?
		if world.get_cell(c.x, c.y) == TerrainDB.Type.GRASS and e.wood > 0:
			var group: Array[Entity] = []
			var wood := 0
			for o: Entity in _query(e.pos, 6.0):
				if o.alive and o.species == SpeciesDB.Species.VILLAGER and o.faction < 0:
					group.append(o)
					wood += o.wood
			if group.size() >= 2 and wood >= HOUSE_COST:
				_found_village(c, group)
				return
		# Recolectar para reunir madera.
		if not e.has_target and e.wood < HOUSE_COST:
			var f2 := _find_nearest(c, 12, _mask_forest)
			if f2.x >= 0:
				e.set_target_cell(f2)
				e.state = Entity.State.SEEK_FOOD
				return
	else:
		if e.food + e.wood + e.stone >= 3:
			e.set_target_cell(v.center)
			e.state = Entity.State.RETURN
			return
		if v.wood >= HOUSE_COST and v.builders == 0 \
				and v.houses.size() < MAX_HOUSES_PER_VILLAGE \
				and _capacity(v) < v.members + 2:
			var site := _find_build_site(v)
			if site.x >= 0:
				v.wood -= HOUSE_COST
				v.builders += 1
				e.build_cell = site
				e.set_target_cell(site)
				e.state = Entity.State.BUILD
				return
		# Piedra para castillos y mejoras (solo aldeas que ya tienen reino).
		if not e.has_target and v.kingdom_id >= 0 and v.stone < STONE_WANTED and _rng.randf() < 0.3:
			var q := _find_quarry(c)
			if q.x >= 0:
				e.set_target_cell(q)
				e.state = Entity.State.GO_MINE
				return
		if not e.has_target and _rng.randf() < 0.45:
			var f3 := _find_nearest(c, 12, _mask_forest)
			if f3.x >= 0:
				e.set_target_cell(f3)
				e.state = Entity.State.SEEK_FOOD
				return

	if not e.has_target:
		var around := e.pos
		if v != null and e.pos.distance_to(_center_pos(v)) > 7.0:
			around = _center_pos(v)
		_random_target(e, around, 5)


func _center_pos(v: Village) -> Vector2:
	return Vector2(v.center) + Vector2(0.5, 0.5)


## Plazas de vivienda de la aldea según el nivel de sus casas.
func _capacity(v: Village) -> int:
	var cap := 0
	for idx in v.houses:
		cap += HOUSE_CAPACITY_L2 if int(v.house_level.get(idx, 1)) >= 2 else HOUSE_CAPACITY
	return cap


## Piedra que da picar en esta celda: 2 junto a una montaña, 1 sobre roca volcánica.
func _quarry_bonus(c: Vector2i) -> int:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if world.get_cell(c.x + dx, c.y + dy) == TerrainDB.Type.MOUNTAIN:
				return 2
	return 1 if world.get_cell(c.x, c.y) == TerrainDB.Type.ROCK else 0


## Celda transitable desde la que se puede picar piedra (o (-1,-1)).
func _find_quarry(c: Vector2i) -> Vector2i:
	var q := _find_nearest(c, 14, _mask_stone)
	if q.x < 0:
		return q
	if world.get_cell(q.x, q.y) == TerrainDB.Type.ROCK:
		return q
	for d in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1),
			Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
		var n: Vector2i = q + d
		if _can_walk(SpeciesDB.Species.VILLAGER, n.x, n.y):
			return n
	return Vector2i(-1, -1)


func _found_village(c: Vector2i, group: Array[Entity]) -> Village:
	var v := _new_village(c)
	for m in group:
		v.food += m.food
		v.wood += m.wood
		v.stone += m.stone
		m.food = 0
		m.wood = 0
		m.stone = 0
		m.faction = v.id
	v.members = group.size()
	return v


func _new_village(c: Vector2i) -> Village:
	var v := Village.new()
	v.id = _next_village_id
	_next_village_id += 1
	v.name = "Aldea %d" % (v.id + 1)
	v.color = NEUTRAL_COLOR
	v.center = c
	villages.append(v)
	_villages_by_id[v.id] = v
	world.emit_fx(WorldSimulation.Fx.SPARK, c.y * world.width + c.x)
	return v


## Busca un solar libre cerca del centro de la aldea.
func _find_build_site(v: Village) -> Vector2i:
	var r := 2 + int(v.houses.size() / 2)
	for _k in 30:
		var c := v.center + Vector2i(_rng.randi_range(-r - 1, r + 1), _rng.randi_range(-r - 1, r + 1))
		if c == v.center or not world.in_bounds(c.x, c.y):
			continue
		var t := world.get_cell(c.x, c.y)
		if t != TerrainDB.Type.GRASS and t != TerrainDB.Type.SAND and t != TerrainDB.Type.BURNT:
			continue
		# Con castillo, deja libre el anillo alrededor del centro.
		if v.has_castle and absi(c.x - v.center.x) <= 1 and absi(c.y - v.center.y) <= 1:
			continue
		var free := true
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if world.get_cell(c.x + d.x, c.y + d.y) == TerrainDB.Type.HOUSE:
				free = false
				break
		if free:
			return c
	return Vector2i(-1, -1)


func _finish_house(e: Entity, v: Village) -> void:
	if v == null:
		return
	v.builders = maxi(v.builders - 1, 0)
	var c := e.build_cell
	var t := world.get_cell(c.x, c.y)
	if t == TerrainDB.Type.GRASS or t == TerrainDB.Type.SAND or t == TerrainDB.Type.BURNT:
		world.set_cell(c.x, c.y, TerrainDB.Type.HOUSE)
		var idx := c.y * world.width + c.x
		v.houses.append(idx)
		v.house_level[idx] = 1
		v.house_hp[idx] = HOUSE_HP
		world.emit_fx(WorldSimulation.Fx.SMOKE, idx)
		# Primera casa -> nace (o se une a) un reino.
		if kingdoms != null and v.kingdom_id < 0:
			kingdoms.on_house_built(v)
	else:
		v.wood += HOUSE_COST  # el solar dejó de ser válido


func _think_village(v: Village, dt: float) -> void:
	# Las casas pueden quemarse, cubrirse de lava, ser conquistadas o borradas.
	var kept: Array[int] = []
	for idx in v.houses:
		if world.cells[idx] == TerrainDB.Type.HOUSE:
			kept.append(idx)
		else:
			v.house_level.erase(idx)
			v.house_hp.erase(idx)
	v.houses = kept

	v.birth_timer -= dt
	if v.birth_timer <= 0.0:
		v.birth_timer = BIRTH_INTERVAL
		_village_growth(v)

	v.colony_timer -= dt
	if v.colony_timer <= 0.0:
		v.colony_timer = COLONY_INTERVAL
		_try_colony(v)

	if v.members <= 0 and v.houses.is_empty():
		v.alive = false


## Nacimientos, castillo, mejoras de casas y entrenamiento de soldados.
func _village_growth(v: Village) -> void:
	# Nacimientos.
	if not v.houses.is_empty() and v.food >= BIRTH_FOOD_COST and v.members < _capacity(v):
		var h: int = v.houses[_rng.randi() % v.houses.size()]
		var hc := world.cell_of(h)
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(0, 0)]:
			var baby := spawn(SpeciesDB.Species.VILLAGER, hc + d)
			if baby != null:
				baby.faction = v.id
				baby.hunger = 10.0
				v.food -= BIRTH_FOOD_COST
				v.members += 1
				break

	if v.kingdom_id < 0 or kingdoms == null:
		return

	# Castillo (las capitales ya lo tienen).
	if not v.has_castle and v.houses.size() >= 3 and v.stone >= CASTLE_STONE and v.wood >= CASTLE_WOOD:
		v.stone -= CASTLE_STONE
		v.wood -= CASTLE_WOOD
		v.has_castle = true
		for _k in 6:
			world.emit_fx(WorldSimulation.Fx.SPARK, v.center.y * world.width + v.center.x)
		var k := kingdoms.get_kingdom(v.kingdom_id)
		if k != null:
			kingdoms.log_event("%s levanta un castillo en %s" % [k.name, v.name])

	# Mejorar una casa cuando la aldea está casi llena.
	if v.stone >= HOUSE_UPGRADE_STONE and v.members >= _capacity(v) - 1:
		for idx in v.houses:
			if int(v.house_level.get(idx, 1)) < 2:
				v.house_level[idx] = 2
				v.house_hp[idx] = HOUSE_HP * 1.6
				v.stone -= HOUSE_UPGRADE_STONE
				world.emit_fx(WorldSimulation.Fx.SPARK, idx)
				break

	# Entrenar soldados cuando el reino crece (más en guerra).
	var wanted := v.members / 4
	if kingdoms.has_war(v.kingdom_id):
		wanted = v.members / 3 + 1
	if v.members >= 6 and v.soldiers < wanted and v.food >= SOLDIER_FOOD and v.wood >= SOLDIER_WOOD:
		for e in entities:
			if e.alive and e.faction == v.id and e.role == Entity.Role.CIVILIAN \
					and e.state != Entity.State.BUILD and e.state != Entity.State.CONSTRUCT:
				e.role = Entity.Role.SOLDIER
				e.max_hp = SOLDIER_HP
				e.hp = SOLDIER_HP
				e.state = Entity.State.WANDER
				e.has_target = false
				v.food -= SOLDIER_FOOD
				v.wood -= SOLDIER_WOOD
				v.soldiers += 1
				break


## Una aldea grande envía colonos a fundar otra aldea del mismo reino.
func _try_colony(v: Village) -> void:
	if kingdoms == null or v.kingdom_id < 0 or v.members < 9 or v.food < 6 or v.wood < 3:
		return
	var count := 0
	for o in villages:
		if o.alive and o.kingdom_id == v.kingdom_id:
			count += 1
	if count >= MAX_VILLAGES_PER_KINGDOM:
		return
	var site := _find_colony_site(v)
	if site.x < 0:
		return
	var colony := _new_village(site)
	kingdoms.adopt(colony, v.kingdom_id)
	colony.food = 4
	colony.wood = 3
	v.food -= 4
	v.wood -= 3
	var moved := 0
	for e in entities:
		if moved >= 3:
			break
		if e.alive and e.faction == v.id and e.role == Entity.Role.CIVILIAN \
				and e.state != Entity.State.BUILD and e.state != Entity.State.CONSTRUCT:
			e.faction = colony.id
			e.set_target_cell(site)
			e.state = Entity.State.WANDER
			moved += 1
	var k := kingdoms.get_kingdom(v.kingdom_id)
	if k != null:
		kingdoms.log_event("%s funda una colonia" % k.name)


func _find_colony_site(v: Village) -> Vector2i:
	for _k in 30:
		var ang := _rng.randf() * TAU
		var dist := _rng.randf_range(12.0, 20.0)
		var c := v.center + Vector2i(roundi(cos(ang) * dist), roundi(sin(ang) * dist))
		if not world.in_bounds(c.x, c.y) or world.get_cell(c.x, c.y) != TerrainDB.Type.GRASS:
			continue
		var crowded := false
		for o in villages:
			if o.alive and Vector2(o.center).distance_to(Vector2(c)) < 10.0:
				crowded = true
				break
		if not crowded:
			return c
	return Vector2i(-1, -1)


# ---------------------------------------------------------------------------
# Aldeanos: guerra
# ---------------------------------------------------------------------------

func _is_enemy(my_k: int, o: Entity) -> bool:
	if kingdoms == null or my_k < 0 or not o.alive or o.species != SpeciesDB.Species.VILLAGER:
		return false
	var ok := _kingdom_id_of(o)
	return ok >= 0 and kingdoms.at_war(my_k, ok)


## Devuelve true si el combate/patrulla/asedio decide la acción de este tick.
func _think_combat(e: Entity, v: Village) -> bool:
	if kingdoms == null or v == null or v.kingdom_id < 0:
		return false
	var k := v.kingdom_id
	var soldier := e.role == Entity.Role.SOLDIER

	# 1) Combate en curso.
	if e.state == Entity.State.FIGHT:
		var t := e.enemy
		if t != null and t.alive and e.pos.distance_to(t.pos) <= 12.0 and _is_enemy(k, t):
			e.target = t.pos
			e.has_target = true
			if e.pos.distance_to(t.pos) < 0.9 and e.cooldown <= 0.0:
				t.hp -= SOLDIER_DAMAGE if soldier else CIVILIAN_DAMAGE
				e.cooldown = 0.8
				if t.hp <= 0.0:
					_kill(t)
					e.enemy = null
					e.state = Entity.State.WANDER
					e.has_target = false
			return true
		e.enemy = null
		e.state = Entity.State.WANDER
		e.has_target = false

	if not kingdoms.has_war(k):
		if e.state == Entity.State.SIEGE:
			e.state = Entity.State.WANDER
			e.siege_house = -1
		return _patrol(e, v) if soldier else false

	# 2) Buscar enemigos cerca. Los civiles solo defienden su propio territorio.
	var best: Entity = null
	var best_d := INF
	for o: Entity in _query(e.pos, SOLDIER_SIGHT if soldier else CIVILIAN_SIGHT):
		if o == e or not _is_enemy(k, o):
			continue
		if not soldier:
			var oc := o.cell()
			if kingdoms.owner_at(oc.x, oc.y) != k:
				continue
		var d := e.pos.distance_squared_to(o.pos)
		if d < best_d:
			best_d = d
			best = o
	if best != null:
		_interrupt(e)
		e.enemy = best
		e.state = Entity.State.FIGHT
		e.target = best.pos
		e.has_target = true
		return true

	if not soldier:
		return false
	# 3) Soldados: asediar casas enemigas (si no tienen hambre).
	if e.state == Entity.State.SIEGE:
		return _siege_step(e, v)
	if e.hunger <= HUNGRY and _start_siege(e, k):
		return true
	return _patrol(e, v)


## Soldado sin enemigos a la vista: patrulla su territorio.
func _patrol(e: Entity, v: Village) -> bool:
	if e.hunger > HUNGRY:
		return false   # que vaya a comer con la lógica normal
	if e.state == Entity.State.PATROL and e.has_target:
		return true
	e.state = Entity.State.PATROL
	for _k in 10:
		var c := v.center + Vector2i(_rng.randi_range(-9, 9), _rng.randi_range(-9, 9))
		if kingdoms.owner_at(c.x, c.y) == v.kingdom_id and _can_walk(e.species, c.x, c.y):
			e.set_target_cell(c)
			return true
	_random_target(e, _center_pos(v), 5)
	return true


func _village_owning_house(idx: int) -> Village:
	for v in villages:
		if v.alive and v.houses.has(idx):
			return v
	return null


func _start_siege(e: Entity, k: int) -> bool:
	var best := -1
	var best_d := SIEGE_RANGE * SIEGE_RANGE
	for vv in villages:
		if not vv.alive or vv.kingdom_id < 0 or not kingdoms.at_war(k, vv.kingdom_id):
			continue
		for idx in vv.houses:
			var d := e.pos.distance_squared_to(Vector2(world.cell_of(idx)) + Vector2(0.5, 0.5))
			if d < best_d:
				best_d = d
				best = idx
	if best < 0:
		return false
	e.siege_house = best
	e.state = Entity.State.SIEGE
	e.timer = 40.0   # sin pathfinding: si no llega en 40 s, abandona
	e.set_target_cell(world.cell_of(best))
	return true


func _siege_step(e: Entity, v: Village) -> bool:
	var idx := e.siege_house
	var owner_v: Village = _village_owning_house(idx) if idx >= 0 else null
	if owner_v == null or world.cells[idx] != TerrainDB.Type.HOUSE or e.timer < 0.0 \
			or not kingdoms.at_war(v.kingdom_id, owner_v.kingdom_id):
		e.state = Entity.State.WANDER
		e.siege_house = -1
		e.has_target = false
		return false
	var hpos := Vector2(world.cell_of(idx)) + Vector2(0.5, 0.5)
	if e.pos.distance_to(hpos) > 1.3:
		if not e.has_target:
			e.target = hpos
			e.has_target = true
		return true
	if e.cooldown <= 0.0:
		e.cooldown = 1.0
		var hp := float(owner_v.house_hp.get(idx, HOUSE_HP)) - HOUSE_DAMAGE
		world.emit_fx(WorldSimulation.Fx.SPARK, idx)
		if hp <= 0.0:
			_house_falls(idx, owner_v, v)
			e.state = Entity.State.WANDER
			e.siege_house = -1
		else:
			owner_v.house_hp[idx] = hp
	return true


## Una casa asediada cae: se conquista (pasa al atacante) o se quema.
func _house_falls(idx: int, loser: Village, winner: Village) -> void:
	loser.houses.erase(idx)
	loser.house_level.erase(idx)
	loser.house_hp.erase(idx)
	var kw := kingdoms.get_kingdom(winner.kingdom_id)
	var kl := kingdoms.get_kingdom(loser.kingdom_id)
	var near := Vector2(winner.center).distance_to(Vector2(world.cell_of(idx))) < 25.0
	if near and _rng.randf() < 0.5:
		winner.houses.append(idx)
		winner.house_level[idx] = 1
		winner.house_hp[idx] = HOUSE_HP
		if kw != null and kl != null:
			kingdoms.log_event("%s conquista una casa de %s" % [kw.name, kl.name])
	else:
		world.ignite(idx)
		world.flush()
		if kw != null and kl != null:
			kingdoms.log_event("%s arrasa una casa de %s" % [kw.name, kl.name])
	kingdoms.recompute()


# ---------------------------------------------------------------------------
# Ovejas
# ---------------------------------------------------------------------------

func _think_sheep(e: Entity) -> void:
	var c := e.cell()
	if e.state == Entity.State.EAT:
		if e.timer > 0.0:
			return
		if world.get_cell(c.x, c.y) == TerrainDB.Type.GRASS:
			e.hunger = maxf(e.hunger - 45.0, 0.0)
		e.state = Entity.State.WANDER
		return

	if e.hunger > 50.0:
		if world.get_cell(c.x, c.y) == TerrainDB.Type.GRASS:
			e.state = Entity.State.EAT
			e.timer = 1.5
			e.has_target = false
			return
		if not e.has_target:
			var g := _find_nearest(c, 8, _mask_grass)
			if g.x >= 0:
				e.set_target_cell(g)
				return

	# Reproducción lenta cuando está bien alimentada.
	if e.hunger < 35.0 and e.age > float(SpeciesDB.ADULT_AGE[e.species]) and _rng.randf() < 0.006:
		var lamb := spawn(SpeciesDB.Species.SHEEP, c)
		if lamb != null:
			lamb.hunger = 20.0
			e.hunger += 25.0

	if not e.has_target or _rng.randf() < 0.02:
		# Rebaño: tiende hacia el centro de las ovejas cercanas.
		var sum := Vector2.ZERO
		var n := 0
		for o: Entity in _query(e.pos, 6.0):
			if o.alive and o.species == SpeciesDB.Species.SHEEP and o != e:
				sum += o.pos
				n += 1
		var around := e.pos if n == 0 else (sum / float(n)).lerp(e.pos, 0.3)
		_random_target(e, around, 4)


# ---------------------------------------------------------------------------
# Lobos
# ---------------------------------------------------------------------------

func _think_wolf(e: Entity) -> void:
	if e.state == Entity.State.HUNT:
		var p := e.prey
		if p == null or not p.alive or e.pos.distance_to(p.pos) > 18.0:
			e.prey = null
			e.state = Entity.State.WANDER
			e.has_target = false
			return
		e.target = p.pos
		e.has_target = true
		if e.pos.distance_to(p.pos) < 0.9 and e.cooldown <= 0.0:
			p.hp -= 22.0
			e.cooldown = 0.7
			if p.hp <= 0.0:
				_kill(p)
				e.hunger = maxf(e.hunger - 70.0, 0.0)
				e.prey = null
				e.state = Entity.State.WANDER
				e.has_target = false
		return

	if e.hunger > 45.0:
		var prey := _nearest_prey(e)
		if prey != null:
			e.prey = prey
			e.state = Entity.State.HUNT
			return

	if e.hunger < 25.0 and e.age > float(SpeciesDB.ADULT_AGE[e.species]) and _rng.randf() < 0.004:
		var pup := spawn(SpeciesDB.Species.WOLF, e.cell())
		if pup != null:
			pup.hunger = 30.0
			e.hunger += 30.0

	if not e.has_target:
		_random_target(e, e.pos, 7)


## Presa más cercana: ovejas; si no hay, aldeanos aislados.
func _nearest_prey(e: Entity) -> Entity:
	var best: Entity = null
	var best_d := INF
	for o: Entity in _query(e.pos, 14.0):
		if o.alive and o.species == SpeciesDB.Species.SHEEP:
			var d := e.pos.distance_squared_to(o.pos)
			if d < best_d:
				best_d = d
				best = o
	if best != null:
		return best
	for o: Entity in _query(e.pos, 10.0):
		if not o.alive or o.species != SpeciesDB.Species.VILLAGER:
			continue
		var friends := 0
		for f: Entity in _query(o.pos, 4.0):
			if f.alive and f.species == SpeciesDB.Species.VILLAGER and f != o:
				friends += 1
		if friends == 0:
			var d := e.pos.distance_squared_to(o.pos)
			if d < best_d:
				best_d = d
				best = o
	return best


# ---------------------------------------------------------------------------
# Movimiento
# ---------------------------------------------------------------------------

func _move_all(sdt: float) -> void:
	for e in entities:
		if not e.alive or not e.has_target:
			continue
		if e.state == Entity.State.GATHER or e.state == Entity.State.CONSTRUCT \
				or e.state == Entity.State.EAT or e.state == Entity.State.MINE:
			continue
		var to := e.target - e.pos
		var dist := to.length()
		if dist < 0.1:
			e.has_target = false
			continue
		var mult := 1.0
		if e.state == Entity.State.FLEE:
			mult = 1.6
		elif e.state == Entity.State.HUNT or e.state == Entity.State.FIGHT:
			mult = 1.35
		var dir := to / dist
		if absf(dir.x) > 0.1:
			e.facing = signf(dir.x)
		var step := minf(float(SpeciesDB.SPEED[e.species]) * mult * sdt, dist)
		var np := e.pos + dir * step
		if _walkable_at(e, np):
			e.pos = np
		else:
			var nx := Vector2(np.x, e.pos.y)
			var ny := Vector2(e.pos.x, np.y)
			if absf(dir.x) > 0.05 and _walkable_at(e, nx):
				e.pos = nx
			elif absf(dir.y) > 0.05 and _walkable_at(e, ny):
				e.pos = ny
			else:
				e.has_target = false  # bloqueado: la IA elegirá otro destino


## Se puede pisar `p`. Moverse dentro de la celda actual siempre se permite
## (para poder escapar si el terreno cambió bajo sus pies).
func _walkable_at(e: Entity, p: Vector2) -> bool:
	var x := floori(p.x)
	var y := floori(p.y)
	if x == floori(e.pos.x) and y == floori(e.pos.y):
		return true
	return _can_walk(e.species, x, y)


func _can_walk(species: int, x: int, y: int) -> bool:
	if not world.in_bounds(x, y):
		return false
	return _walk[species][world.cells[y * world.width + x]] == 1


func _random_target(e: Entity, around: Vector2, radius: int) -> void:
	for _k in 8:
		var c := Vector2i(floori(around.x), floori(around.y)) \
			+ Vector2i(_rng.randi_range(-radius, radius), _rng.randi_range(-radius, radius))
		if _can_walk(e.species, c.x, c.y):
			e.set_target_cell(c)
			return


## Celda más cercana (por anillos) cuyo tipo esté en `mask`. (-1,-1) si no hay.
func _find_nearest(center: Vector2i, radius: int, mask: PackedByteArray) -> Vector2i:
	var w := world.width
	var h := world.height
	for r in range(0, radius + 1):
		var hits: Array[Vector2i] = []
		for k in range(-r, r + 1):
			var pts: Array[Vector2i] = [
				Vector2i(center.x + k, center.y - r), Vector2i(center.x + k, center.y + r),
				Vector2i(center.x - r, center.y + k), Vector2i(center.x + r, center.y + k),
			]
			for p in pts:
				if p.x < 0 or p.y < 0 or p.x >= w or p.y >= h:
					continue
				if mask[world.cells[p.y * w + p.x]] == 1:
					hits.append(p)
		if not hits.is_empty():
			return hits[_rng.randi() % hits.size()]
	return Vector2i(-1, -1)


# ---------------------------------------------------------------------------
# Rejilla espacial
# ---------------------------------------------------------------------------

func _chunk_key(cx: int, cy: int) -> int:
	return cy * 4096 + cx


func _rebuild_grid() -> void:
	_grid.clear()
	for e in entities:
		if not e.alive:
			continue
		var key := _chunk_key(floori(e.pos.x / CHUNK), floori(e.pos.y / CHUNK))
		if _grid.has(key):
			(_grid[key] as Array).append(e)
		else:
			_grid[key] = [e]


func _query(p: Vector2, radius: float) -> Array:
	var out := []
	var r2 := radius * radius
	var x0 := floori((p.x - radius) / CHUNK)
	var x1 := floori((p.x + radius) / CHUNK)
	var y0 := floori((p.y - radius) / CHUNK)
	var y1 := floori((p.y + radius) / CHUNK)
	for cy in range(y0, y1 + 1):
		for cx in range(x0, x1 + 1):
			var bucket: Variant = _grid.get(_chunk_key(cx, cy))
			if bucket == null:
				continue
			for o: Entity in bucket:
				if o.pos.distance_squared_to(p) <= r2:
					out.append(o)
	return out


# ---------------------------------------------------------------------------
# Dibujo (un único nodo para todas las criaturas, casas y castillos)
# ---------------------------------------------------------------------------

func _draw() -> void:
	if world == null or renderer == null:
		return
	var cs := float(renderer.cell_size)

	# Aldeas: casas (encima de su celda HOUSE) y castillo o bandera en el centro.
	for v in villages:
		for idx in v.houses:
			var hc := world.cell_of(idx)
			var hp := (Vector2(hc) + Vector2(0.5, 0.5)) * cs
			var lvl: int = v.house_level.get(idx, 1)
			if _tex_house != null:
				var s := HOUSE_SPRITE_SIZE * (1.18 if lvl >= 2 else 1.0)
				var tint := Color(0.85, 0.88, 0.95) if lvl >= 2 else Color.WHITE
				_blit(_tex_house, hp + Vector2(0, 3.0), s, 1.0, tint)
				if _tex_roof != null:
					_blit(_tex_roof, hp + Vector2(0, 3.0), s, 1.0, v.color)
			else:
				_draw_house(hp, v.color)
		var cp := _center_pos(v) * cs
		if v.has_castle and _tex_castle != null:
			_blit(_tex_castle, cp + Vector2(0, 6.0), CASTLE_SPRITE_SIZE, 1.0)
			if _tex_castle_roof != null:
				_blit(_tex_castle_roof, cp + Vector2(0, 6.0), CASTLE_SPRITE_SIZE, 1.0, v.color)
		else:
			draw_line(cp + Vector2(0, 2), cp + Vector2(0, -7), Color(0.25, 0.18, 0.12), 1.0)
			draw_colored_polygon(PackedVector2Array([
				cp + Vector2(0, -7), cp + Vector2(4, -5.5), cp + Vector2(0, -4)]), v.color)

	# Criaturas.
	for e in entities:
		if not e.alive:
			continue
		var p := e.pos * cs
		draw_rect(Rect2(p + Vector2(-2.0, 0.6), Vector2(4.0, 1.0)), Color(0, 0, 0, 0.25))
		var tex: Texture2D = _tex_species[e.species] if e.species < _tex_species.size() else null
		var bar_y := -8.0
		if tex != null:
			_draw_creature_sprite(e, p, tex)
			bar_y = -float(SPRITE_SIZE[e.species]) * 0.85
		elif e.species == SpeciesDB.Species.VILLAGER:
			_draw_villager(e, p)
		elif e.species == SpeciesDB.Species.SHEEP:
			_draw_sheep(e, p)
		else:
			_draw_wolf(e, p)
		if e.hp < e.max_hp - 0.5:
			var f := clampf(e.hp / e.max_hp, 0.0, 1.0)
			draw_rect(Rect2(p + Vector2(-2.5, bar_y), Vector2(5.0, 1.0)), Color(0.2, 0, 0, 0.8))
			draw_rect(Rect2(p + Vector2(-2.5, bar_y), Vector2(5.0 * f, 1.0)), Color(0.3, 0.95, 0.3))


## Dibuja una textura de tamaño `s` con los "pies" en `p`, volteada si facing < 0.
## Un Rect2 con ancho negativo hace que Godot voltee la textura horizontalmente.
func _blit(tex: Texture2D, p: Vector2, s: float, facing: float, color: Color = Color.WHITE) -> void:
	var w := s if facing >= 0.0 else -s
	draw_texture_rect(tex, Rect2(p.x - w * 0.5, p.y - s * 0.8, w, s), false, color)


func _draw_creature_sprite(e: Entity, p: Vector2, tex: Texture2D) -> void:
	var s: float = SPRITE_SIZE[e.species]
	if e.species == SpeciesDB.Species.VILLAGER:
		var v: Village = _villages_by_id.get(e.faction) if e.faction >= 0 else null
		var base := tex
		var mask := _tex_tunic
		if e.role == Entity.Role.SOLDIER and _tex_soldier != null:
			base = _tex_soldier
			mask = _tex_soldier_tunic
			s = SOLDIER_SPRITE_SIZE
		_blit(base, p, s, e.facing)
		if v != null and mask != null:
			_blit(mask, p, s, e.facing, v.color)
		if e.wood > 0 or e.stone > 0:
			var load_col := Color(0.45, 0.28, 0.12) if e.wood > 0 else Color(0.6, 0.6, 0.62)
			draw_rect(Rect2(p + Vector2(e.facing * 2.2 - 0.7, -4.0), Vector2(1.6, 1.6)), load_col)
		if e.state == Entity.State.CONSTRUCT or e.state == Entity.State.MINE:
			draw_line(p + Vector2(e.facing * 2.0, -5.0), p + Vector2(e.facing * 4.0, -7.5), Color(0.9, 0.9, 0.9), 1.0)
	elif e.species == SpeciesDB.Species.WOLF and e.state == Entity.State.HUNT:
		_blit(tex, p, s, e.facing, Color(1.0, 0.7, 0.65))
	else:
		_blit(tex, p, s, e.facing)


func _draw_house(p: Vector2, roof: Color) -> void:
	draw_rect(Rect2(p + Vector2(-3.0, -2.0), Vector2(6.0, 4.5)), Color(0.86, 0.74, 0.55))
	draw_colored_polygon(PackedVector2Array([
		p + Vector2(-4.0, -1.8), p + Vector2(0.0, -6.0), p + Vector2(4.0, -1.8)]), roof.darkened(0.15))
	draw_rect(Rect2(p + Vector2(-0.8, 0.2), Vector2(1.6, 2.3)), Color(0.35, 0.22, 0.12))


func _draw_villager(e: Entity, p: Vector2) -> void:
	var tunic := NEUTRAL_COLOR
	var v: Village = _villages_by_id.get(e.faction) if e.faction >= 0 else null
	if v != null:
		tunic = v.color
	draw_rect(Rect2(p + Vector2(-1.5, -3.0), Vector2(3.0, 3.6)), tunic)
	draw_rect(Rect2(p + Vector2(-1.0, -5.0), Vector2(2.0, 2.0)), SpeciesDB.COLORS[0])
	if e.wood > 0:
		draw_rect(Rect2(p + Vector2(e.facing * 1.6 - 0.6, -2.5), Vector2(1.4, 1.4)), Color(0.45, 0.28, 0.12))
	if e.state == Entity.State.CONSTRUCT:
		draw_line(p + Vector2(e.facing * 1.5, -3.5), p + Vector2(e.facing * 3.5, -5.5), Color(0.9, 0.9, 0.9), 1.0)


func _draw_sheep(e: Entity, p: Vector2) -> void:
	draw_rect(Rect2(p + Vector2(-2.0, -2.2), Vector2(4.0, 3.0)), SpeciesDB.COLORS[1])
	draw_rect(Rect2(p + Vector2(e.facing * 2.0 - 0.8, -2.8), Vector2(1.6, 1.6)), Color(0.2, 0.2, 0.22))


func _draw_wolf(e: Entity, p: Vector2) -> void:
	var body: Color = SpeciesDB.COLORS[2]
	if e.state == Entity.State.HUNT:
		body = body.lerp(Color(0.6, 0.25, 0.2), 0.35)
	draw_rect(Rect2(p + Vector2(-2.5, -2.2), Vector2(5.0, 2.8)), body)
	draw_rect(Rect2(p + Vector2(e.facing * 2.5 - 1.0, -3.2), Vector2(2.0, 2.0)), body.darkened(0.25))
	draw_rect(Rect2(p + Vector2(-e.facing * 3.0 - 0.5, -2.6), Vector2(1.0, 1.0)), body.darkened(0.25))
