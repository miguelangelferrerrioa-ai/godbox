class_name TerrainDB
extends RefCounted
## Catálogo estático de tipos de terreno.
## Cada celda del mundo guarda solo un byte (el ID); aquí vive todo lo demás
## (nombre, color, si es agua, si es pintable...). Las fases siguientes
## añadirán aquí nuevos tipos (lava, roca volcánica, tierra quemada...).

enum Type {
	DEEP_WATER = 0,
	SHALLOW_WATER = 1,
	SAND = 2,
	GRASS = 3,
	FOREST = 4,
	MOUNTAIN = 5,
	SNOW = 6,
}

const COUNT := 7

const NAMES := [
	"Agua profunda",
	"Agua poco profunda",
	"Arena",
	"Pasto",
	"Bosque",
	"Montaña",
	"Nieve",
]

## Colores base (sRGB). El renderer les aplica una ligera variación por celda.
const COLORS := [
	Color(0.110, 0.247, 0.471),   # DEEP_WATER
	Color(0.184, 0.435, 0.710),  # SHALLOW_WATER
	Color(0.878, 0.812, 0.541), # SAND
	Color(0.373, 0.627, 0.251),   # GRASS
	Color(0.184, 0.420, 0.165),   # FOREST
	Color(0.502, 0.478, 0.455), # MOUNTAIN
	Color(0.925, 0.941, 0.961), # SNOW
]

## Intensidad de la variación de color por celda (0 = plano).
const COLOR_JITTER := [0.04, 0.05, 0.06, 0.08, 0.10, 0.10, 0.03]

## Tipos disponibles como pincel en la barra de herramientas (en orden).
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
