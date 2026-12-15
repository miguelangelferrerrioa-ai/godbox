class_name KingdomManager
extends Node
## Civilizaciones (Fase 4): reinos, territorio, diplomacia y estadísticas.
##
## - Un reino nace cuando una aldea sin reino termina su PRIMERA casa y no está
##   dentro del territorio de otro reino (si lo está, se une a ese reino).
## - Territorio: array plano `territory` (id de reino o -1 por celda). Cada centro
##   de aldea y cada casa reclaman un radio de tierra firme; en las zonas en
##   disputa gana el reclamo más cercano. Se recalcula cada pocos segundos de
##   simulación, así las fronteras se mueven en tiempo real.
## - Diplomacia: matriz de guerras (par de reinos -> tiempo en guerra). Si las
##   fronteras de dos reinos se rozan mucho, puede estallar una guerra; las
##   guerras largas pueden acabar en paz. La UI puede forzar ambas cosas.

signal kingdoms_changed
signal territory_changed
signal event_logged(text: String)

const TERRITORY_INTERVAL := 1.0      # segundos REALES entre recálculos (coste fijo)
const DIPLOMACY_INTERVAL := 4.0
const CLAIM_CENTER := 6.0            # radio que reclama un centro de aldea
const CLAIM_CASTLE := 9.0            # ... si tiene castillo
const CLAIM_HOUSE := 4.5             # radio que reclama una casa (nivel 1)
const CLAIM_HOUSE_L2 := 5.5          # ... casa mejorada
const FRICTION_FOR_WAR := 14         # celdas en disputa necesarias para tensión
const WAR_CHANCE := 0.12             # probabilidad por chequeo si hay fricción
const PEACE_MIN_TIME := 45.0
const PEACE_CHANCE := 0.06

const PREFIXES := ["Reino de", "Imperio de", "Ducado de", "Principado de", "Señorío de", "Tribu de"]
const SYL_A := ["Val", "Mor", "Ast", "Bel", "Cor", "Dra", "El", "Fen", "Gal", "Kar",
	"Lun", "Ner", "Or", "Ros", "Sil", "Tor", "Ur", "Zan", "Roc", "Ib"]
const SYL_B := ["oria", "enia", "ado", "ar", "eth", "ira", "on", "ia", "uno", "ella",
	"os", "amar", "endel", "isca", "ora"]
const COLORS := [
	Color(0.86, 0.20, 0.20), Color(0.20, 0.45, 0.92), Color(0.96, 0.80, 0.15),
	Color(0.62, 0.25, 0.82), Color(0.10, 0.72, 0.66), Color(0.96, 0.50, 0.10),
	Color(0.90, 0.35, 0.65), Color(0.45, 0.80, 0.25), Color(0.35, 0.30, 0.75),
	Color(0.75, 0.55, 0.30),
]

var world: WorldSimulation
var elements: ElementSystem
var entities: EntityManager

var kingdoms: Array[Kingdom] = []
## Celda -> id de reino (-1 = sin dueño).
var territory: PackedInt32Array = PackedInt32Array()
## Guerras activas: clave de par -> segundos en guerra.
var wars: Dictionary = {}
## Celdas en disputa por par (último recálculo).
var friction: Dictionary = {}
var events: PackedStringArray = PackedStringArray()

var _by_id: Dictionary = {}
var _next_id := 0
var _dist: PackedFloat32Array = PackedFloat32Array()
var _territory_timer := 0.0
## Rectángulo que contiene todo el territorio reclamado (BorderLayer solo recorre esto).
var claim_rect := Rect2i()
var _counts: Dictionary = {}
var _diplomacy_timer := 0.0
var _rng := RandomNumberGenerator.new()


func setup(sim: WorldSimulation, elem: ElementSystem, ents: EntityManager) -> void:
	world = sim
	elements = elem
	entities = ents
	_rng.randomize()
	world.world_generated.connect(clear)


func clear() -> void:
	kingdoms.clear()
	_by_id.clear()
	wars.clear()
	friction.clear()
	events = PackedStringArray()
	territory.resize(world.cell_count())
	territory.fill(-1)
	_dist.resize(world.cell_count())
	kingdoms_changed.emit()
	territory_changed.emit()


func _process(delta: float) -> void:
	if world == null or elements == null:
		return
	var sdt := delta * elements.speed
	if sdt <= 0.0:
		return
	for k in kingdoms:
		k.age += sdt
	for key in wars.keys():
		wars[key] = float(wars[key]) + sdt
	_territory_timer -= delta
	if _territory_timer <= 0.0:
		_territory_timer = TERRITORY_INTERVAL
		recompute()
	_diplomacy_timer -= sdt
	if _diplomacy_timer <= 0.0:
		_diplomacy_timer = DIPLOMACY_INTERVAL
		_diplomacy_step()


# ---------------------------------------------------------------------------
# Consultas
# ---------------------------------------------------------------------------

func get_kingdom(id: int) -> Kingdom:
	if id < 0:
		return null
	var k: Kingdom = _by_id.get(id)
	if k == null or not k.alive:
		return null
	return k


func owner_at(x: int, y: int) -> int:
	if territory.is_empty() or not world.in_bounds(x, y):
		return -1
	return territory[y * world.width + x]


func owner_name_at(c: Vector2i) -> String:
	var k := get_kingdom(owner_at(c.x, c.y))
	return "" if k == null else k.name


static func pair_key(a: int, b: int) -> int:
	return mini(a, b) * 100000 + maxi(a, b)


func at_war(a: int, b: int) -> bool:
	if a < 0 or b < 0 or a == b:
		return false
	return wars.has(pair_key(a, b))


func has_war(a: int) -> bool:
	for key in wars.keys():
		var k: int = key
		if k / 100000 == a or k % 100000 == a:
			return true
	return false


func alive_kingdoms() -> Array[Kingdom]:
	var out: Array[Kingdom] = []
	for k in kingdoms:
		if k.alive:
			out.append(k)
	return out


# ---------------------------------------------------------------------------
# Fundación
# ---------------------------------------------------------------------------

## EntityManager la llama cuando una aldea termina una casa.
## Devuelve el reino asignado (nuevo o existente).
func on_house_built(v: Village) -> Kingdom:
	if v.kingdom_id >= 0:
		var current := get_kingdom(v.kingdom_id)
		if current != null:
			return current
	var host := get_kingdom(owner_at(v.center.x, v.center.y))
	if host != null:
		_assign(v, host)
		log_event("%s se une al %s" % [v.name, host.name])
		return host
	var k := Kingdom.new()
	k.id = _next_id
	_next_id += 1
	k.name = _make_name()
	k.color = COLORS[k.id % COLORS.size()]
	k.capital_village = v.id
	kingdoms.append(k)
	_by_id[k.id] = k
	_assign(v, k)
	v.has_castle = true   # la capital levanta su castillo al fundarse
	log_event("Se funda el %s" % k.name)
	recompute()
	return k


## Una aldea colonia hereda el reino de su aldea madre.
func adopt(v: Village, kingdom_id: int) -> void:
	var k := get_kingdom(kingdom_id)
	if k != null:
		_assign(v, k)


func _assign(v: Village, k: Kingdom) -> void:
	v.kingdom_id = k.id
	v.color = k.color
	kingdoms_changed.emit()


func _make_name() -> String:
	for _attempt in 10:
		var base: String = SYL_A[_rng.randi() % SYL_A.size()] + SYL_B[_rng.randi() % SYL_B.size()]
		var full: String = PREFIXES[_rng.randi() % PREFIXES.size()] + " " + base
		var taken := false
		for k in kingdoms:
			if k.name == full:
				taken = true
		if not taken:
			return full
	return "Reino %d" % (_next_id + 1)


# ---------------------------------------------------------------------------
# Territorio
# ---------------------------------------------------------------------------

func recompute() -> void:
	var n := world.cell_count()
	if territory.size() != n:
		territory.resize(n)
		_dist.resize(n)
	var before := territory.duplicate()
	var old_rect := claim_rect
	territory.fill(-1)
	_dist.fill(1.0e9)
	friction.clear()
	_counts.clear()
	claim_rect = Rect2i()

	for v in entities.villages:
		if not v.alive or v.kingdom_id < 0 or get_kingdom(v.kingdom_id) == null:
			continue
		_claim(v.center, CLAIM_CASTLE if v.has_castle else CLAIM_CENTER, v.kingdom_id)
		for idx in v.houses:
			var lvl: int = v.house_level.get(idx, 1)
			_claim(world.cell_of(idx), CLAIM_HOUSE_L2 if lvl >= 2 else CLAIM_HOUSE, v.kingdom_id)

	_update_stats()
	if territory != before:
		# El rectángulo a repintar debe cubrir también el territorio que se perdió.
		if old_rect.has_area():
			claim_rect = claim_rect.merge(old_rect) if claim_rect.has_area() else old_rect
		territory_changed.emit()
	kingdoms_changed.emit()


func _claim(center: Vector2i, radius: float, kid: int) -> void:
	var r := int(ceil(radius))
	var r2 := radius * radius
	var w := world.width
	var y0 := maxi(center.y - r, 0)
	var x0 := maxi(center.x - r, 0)
	var rect := Rect2i(x0, y0, mini(center.x + r, w - 1) - x0 + 1, mini(center.y + r, world.height - 1) - y0 + 1)
	claim_rect = claim_rect.merge(rect) if claim_rect.has_area() else rect
	for y in range(maxi(center.y - r, 0), mini(center.y + r, world.height - 1) + 1):
		var dy := float(y - center.y)
		for x in range(maxi(center.x - r, 0), mini(center.x + r, w - 1) + 1):
			var dx := float(x - center.x)
			var d2 := dx * dx + dy * dy
			if d2 > r2:
				continue
			var i := y * w + x
			if TerrainDB.is_water(world.cells[i]):
				continue
			var other := territory[i]
			if other >= 0 and other != kid:
				var key := pair_key(other, kid)
				friction[key] = int(friction.get(key, 0)) + 1
			if d2 < _dist[i]:
				_dist[i] = d2
				if other >= 0:
					_counts[other] = int(_counts.get(other, 0)) - 1
				_counts[kid] = int(_counts.get(kid, 0)) + 1
				territory[i] = kid


func _update_stats() -> void:
	for k in kingdoms:
		k.population = 0
		k.soldiers = 0
		k.villages = 0
		k.houses = 0
		k.territory = 0
		k.food = 0
		k.wood = 0
		k.stone = 0
	for v in entities.villages:
		if not v.alive:
			continue
		var k: Kingdom = get_kingdom(v.kingdom_id)
		if k == null:
			continue
		k.villages += 1
		k.houses += v.houses.size()
		k.population += v.members
		k.soldiers += v.soldiers
		k.food += v.food
		k.wood += v.wood
		k.stone += v.stone
	for id in _counts.keys():
		var k: Kingdom = _by_id.get(id)
		if k != null:
			k.territory = int(_counts[id])
	# Un reino sin aldeas desaparece.
	for k in kingdoms:
		if k.alive and k.villages == 0 and k.age > 3.0:
			k.alive = false
			log_event("El %s ha caído" % k.name)
			for key in wars.keys():
				var kk: int = key
				if kk / 100000 == k.id or kk % 100000 == k.id:
					wars.erase(key)


# ---------------------------------------------------------------------------
# Diplomacia
# ---------------------------------------------------------------------------

func _diplomacy_step() -> void:
	# Fronteras que se rozan -> posible guerra.
	for key in friction.keys():
		if wars.has(key):
			continue
		var pk: int = key
		var a := get_kingdom(pk / 100000)
		var b := get_kingdom(pk % 100000)
		if a == null or b == null:
			continue
		if int(friction[key]) >= FRICTION_FOR_WAR and _rng.randf() < WAR_CHANCE:
			declare_war(a.id, b.id, "las fronteras chocan")
	# Guerras largas -> posible paz.
	for key in wars.keys():
		if float(wars[key]) > PEACE_MIN_TIME and _rng.randf() < PEACE_CHANCE:
			var pk: int = key
			make_peace(pk / 100000, pk % 100000, "agotamiento")


func declare_war(a: int, b: int, reason: String = "") -> void:
	var ka := get_kingdom(a)
	var kb := get_kingdom(b)
	if ka == null or kb == null or a == b or at_war(a, b):
		return
	wars[pair_key(a, b)] = 0.0
	var why := "" if reason == "" else " (%s)" % reason
	log_event("GUERRA: %s contra %s%s" % [ka.name, kb.name, why])
	kingdoms_changed.emit()


func make_peace(a: int, b: int, reason: String = "") -> void:
	if not at_war(a, b):
		return
	wars.erase(pair_key(a, b))
	var ka: Kingdom = _by_id.get(a)
	var kb: Kingdom = _by_id.get(b)
	var why := "" if reason == "" else " (%s)" % reason
	if ka != null and kb != null:
		log_event("PAZ entre %s y %s%s" % [ka.name, kb.name, why])
	kingdoms_changed.emit()


func log_event(text: String) -> void:
	events.append(text)
	if events.size() > 6:
		events.remove_at(0)
	event_logged.emit(text)
