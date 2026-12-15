class_name PowerDB
extends RefCounted
## Catálogo de "poderes de dios" (herramientas que no son pintar terreno).
## La UI genera sus botones a partir de estas listas.

enum Power {
	NONE = -1,
	FIRE = 0,
	RAIN = 1,
	LAVA = 2,
	LIGHTNING = 3,
}

## Orden en la barra de herramientas.
const LIST := [Power.FIRE, Power.RAIN, Power.LAVA, Power.LIGHTNING]

const NAMES := ["Fuego", "Lluvia", "Lava", "Rayo"]

const COLORS := [
	Color(1.0, 0.45, 0.08),
	Color(0.45, 0.70, 1.0),
	Color(0.85, 0.22, 0.04),
	Color(1.0, 1.0, 0.65),
]

## Tecla de atajo (texto mostrado en el botón).
const SHORTCUTS := ["7", "8", "9", "0"]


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
	return p == Power.LIGHTNING
