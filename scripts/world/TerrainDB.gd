class_name TerrainDB
extends RefCounted
## Catálogo estático de tipos de terreno.
## Cada celda del mundo guarda solo un byte (el ID); aquí vive todo lo demás
## (nombre, color, si es agua, si es inflamable, si es dinámico...).
##
## Tipos "dinámicos" (Fuego, Tierra quemada, Lava) usan además el array paralelo
## WorldSimulation.state (vida del fuego, cuenta atrás de regeneración, calor).

enum Type {
	DEEP_WATER = 0,
	SHALLOW_WATER = 1,
	SAND = 2,
	GRASS = 3,
	FOREST = 4,
	MOUNTAIN = 5,
	SNOW = 6,
	FIRE = 7,
	BURNT = 8,
	LAVA = 9,
	ROCK = 10,
	HOUSE = 11,
}

const COUNT := 12

const NAMES := [
	"Agua profunda",
	"Agua poco profunda",
	"Arena",
	"Pasto",
	"Bosque",
	"Montaña",
	"Nieve",
	"Fuego",
	"Tierra quemada",
	"Lava",
	"Roca volcánica",
	"Casa",
]

## Colores base (sRGB). El renderer les aplica una ligera variación por celda.
## Fuego y Lava se colorean dinámicamente según su estado (ver WorldRenderer).
const COLORS := [
	Color(0.110, 0.247, 0.471),  # DEEP_WATER
	Color(0.184, 0.435, 0.710),  # SHALLOW_WATER
	Color(0.878, 0.812, 0.541),  # SAND
	Color(0.373, 0.627, 0.251),  # GRASS
	Color(0.184, 0.420, 0.165),  # FOREST
	Color(0.502, 0.478, 0.455),  # MOUNTAIN
	Color(0.925, 0.941, 0.961),  # SNOW
	Color(0.950, 0.450, 0.080),  # FIRE
	Color(0.180, 0.155, 0.140),  # BURNT
	Color(0.950, 0.330, 0.050),  # LAVA
	Color(0.260, 0.240, 0.250),  # ROCK
	Color(0.560, 0.330, 0.200),  # HOUSE
]

## Intensidad de la variación de color por celda (0 = plano).
const COLOR_JITTER := [0.04, 0.05, 0.06, 0.08, 0.10, 0.10, 0.03, 0.0, 0.05, 0.0, 0.07, 0.03]

## Tipos disponibles como pincel de terreno en la barra de herramientas (en orden).
const PAINTABLE := [
	Type.SHALLOW_WATER,
	Type.SAND,
	Type.GRASS,
	Type.MOUNTAIN,
	Type.FOREST,
	Type.DEEP_WATER,
]


static func get_name_of(t: int) -> String:
	if t < 0 or t >= COUNT:
		return "Desconocido"
	return NAMES[t]


static func get_color(t: int) -> Color:
	if t < 0 or t >= COUNT:
		return Color.MAGENTA
	return COLORS[t]


static func is_water(t: int) -> bool:
	return t == Type.DEEP_WATER or t == Type.SHALLOW_WATER


static func is_land(t: int) -> bool:
	return not is_water(t)


## Puede arder (el fuego se propaga a estas celdas).
static func is_flammable(t: int) -> bool:
	return t == Type.GRASS or t == Type.FOREST or t == Type.HOUSE


## Celdas que el ElementSystem procesa en cada tick.
static func is_dynamic(t: int) -> bool:
	return t == Type.FIRE or t == Type.BURNT or t == Type.LAVA


## Celdas por las que la lava puede avanzar.
static func lava_can_enter(t: int) -> bool:
	return t == Type.SAND or t == Type.GRASS or t == Type.FOREST \
		or t == Type.BURNT or t == Type.FIRE or t == Type.HOUSE
