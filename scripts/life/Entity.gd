class_name Entity
extends RefCounted
## Criatura ligera (sin nodo). EntityManager la mueve, la piensa y la dibuja.
## Las posiciones están en unidades de CELDA (float): (10.5, 3.5) = centro de la celda (10, 3).

enum State {
	WANDER,     # deambular / decidir qué hacer
	SEEK_FOOD,  # ir a por comida (bosque o almacén de la aldea)
	GATHER,     # recolectar en el bosque (comida + madera)
	RETURN,     # volver a la aldea a dejar lo recolectado
	BUILD,      # caminar hasta el solar de una casa
	CONSTRUCT,  # construyendo (temporizador)
	EAT,        # pastar (ovejas)
	HUNT,       # perseguir una presa (lobos)
	FLEE,       # huir de fuego, lava o depredadores
	GO_MINE,    # ir a una cantera (montaña / roca)
	MINE,       # picar piedra (temporizador)
	FIGHT,      # combatir cuerpo a cuerpo contra una unidad enemiga
	SIEGE,      # atacar una casa enemiga
	PATROL,     # soldado patrullando su territorio
}

enum Role { CIVILIAN, SOLDIER }

const STATE_NAMES := [
	"Deambula", "Busca comida", "Recolecta", "Vuelve a la aldea",
	"Va a construir", "Construye", "Pasta", "Caza", "Huye",
	"Va a la cantera", "Pica piedra", "Combate", "Asedia", "Patrulla",
]

var id: int = 0
var species: int = 0
var alive: bool = true

var pos: Vector2 = Vector2.ZERO
var target: Vector2 = Vector2.ZERO
var has_target: bool = false
var facing: float = 1.0

var hp: float = 1.0
var max_hp: float = 1.0
## 0 = saciado, 100 = muriéndose de hambre.
var hunger: float = 0.0
var age: float = 0.0

var state: int = State.WANDER
## Temporizador genérico del estado actual (segundos de simulación).
var timer: float = 0.0
var cooldown: float = 0.0

## Aldea a la que pertenece (id) o -1 si no tiene. Solo aldeanos.
var faction: int = -1
## Recursos que lleva encima (aldeanos).
var food: int = 0
var wood: int = 0
var stone: int = 0
## Civil o soldado (solo aldeanos).
var role: int = Role.CIVILIAN

## Combate.
var enemy: Entity = null
var siege_house: int = -1

var prey: Entity = null
var flee_dir: Vector2 = Vector2.ZERO
var build_cell: Vector2i = Vector2i(-1, -1)


func cell() -> Vector2i:
	return Vector2i(floori(pos.x), floori(pos.y))


func set_target_cell(c: Vector2i) -> void:
	target = Vector2(c) + Vector2(0.5, 0.5)
	has_target = true


## Ha llegado (o está encima) del objetivo actual.
func at_target(tolerance: float = 0.6) -> bool:
	return pos.distance_to(target) <= tolerance
