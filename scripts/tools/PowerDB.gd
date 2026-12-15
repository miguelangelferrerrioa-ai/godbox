class_name PowerDB
extends RefCounted
## Catálogo de "poderes de dios" (herramientas que no son pintar terreno).
## La UI genera sus botones a partir de estas listas.
## Los IDs se usan como índice en NAMES / COLORS / SHORTCUTS / KEYS.

enum Power {
	NONE = -1,
	FIRE = 0,
	RAIN = 1,
	LAVA = 2,
	LIGHTNING = 3,
	SPAWN_VILLAGER = 4,
	SPAWN_SHEEP = 5,
	SPAWN_WOLF = 6,
}

## Sección "Poderes" de la barra (en orden).
const LIST := [Power.FIRE, Power.RAIN, Power.LAVA, Power.LIGHTNING]
## Sección "Vida" de la barra (en orden).
const LIFE_LIST := [Power.SPAWN_VILLAGER, Power.SPAWN_SHEEP, Power.SPAWN_WOLF]

const NAMES := ["Fuego", "Lluvia", "Lava", "Rayo", "Aldeanos", "Ovejas", "Lobos"]

const COLORS := [
	Color(1.0, 0.45, 0.08),
	Color(0.45, 0.70, 1.0),
	Color(0.85, 0.22, 0.04),
	Color(1.0, 1.0, 0.65),
	Color(0.85, 0.72, 0.55),
	Color(0.95, 0.95, 0.92),
	Color(0.45, 0.45, 0.48),
]

## Texto de la tecla de atajo y su keycode.
const SHORTCUTS := ["7", "8", "9", "0", "Q", "E", "R"]
const KEYS := [KEY_7, KEY_8, KEY_9, KEY_0, KEY_Q, KEY_E, KEY_R]


static func get_name_of(p: int) -> String:
	if p < 0 or p >= NAMES.size():
		return "-"
	return NAMES[p]


static func get_color(p: int) -> Color:
	if p < 0 or p >= COLORS.size():
		return Color.WHITE
	return COLORS[p]


## Los poderes puntuales actúan una vez por clic (no se arrastran).
static func is_single_shot(p: int) -> bool:
	return p == Power.LIGHTNING or spawn_species(p) >= 0


## Especie que invoca el poder, o -1 si no invoca nada.
static func spawn_species(p: int) -> int:
	if p == Power.SPAWN_VILLAGER:
		return SpeciesDB.Species.VILLAGER
	if p == Power.SPAWN_SHEEP:
		return SpeciesDB.Species.SHEEP
	if p == Power.SPAWN_WOLF:
		return SpeciesDB.Species.WOLF
	return -1
