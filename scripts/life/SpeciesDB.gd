class_name SpeciesDB
extends RefCounted
## Catálogo estático de especies (datos, sin lógica de IA).

enum Species {
	VILLAGER = 0,
	SHEEP = 1,
	WOLF = 2,
}

const COUNT := 3

const NAMES := ["Aldeano", "Oveja", "Lobo"]

const MAX_HP := [60.0, 40.0, 70.0]

## Velocidad base en celdas por segundo (a velocidad de simulación 1x).
const SPEED := [2.2, 1.6, 2.6]

## Hambre que ganan por segundo (escala 0..100).
const HUNGER_RATE := [1.1, 1.0, 1.5]

## Edad mínima (segundos de simulación) para reproducirse.
const ADULT_AGE := [0.0, 25.0, 40.0]

## Límite de población por especie (protege el rendimiento).
const POP_CAP := [300, 250, 60]

## Color principal con el que se dibuja cada especie.
const COLORS := [
	Color(0.85, 0.72, 0.55),
	Color(0.95, 0.95, 0.92),
	Color(0.45, 0.45, 0.48),
]


## Terrenos por los que puede caminar cada especie.
## Ninguna pisa agua, montaña, nieve (salvo lobos), fuego ni lava a propósito.
static func walkable_types(species: int) -> Array:
	match species:
		Species.VILLAGER:
			return [TerrainDB.Type.SAND, TerrainDB.Type.GRASS, TerrainDB.Type.FOREST,
				TerrainDB.Type.BURNT, TerrainDB.Type.ROCK, TerrainDB.Type.HOUSE]
		Species.SHEEP:
			return [TerrainDB.Type.SAND, TerrainDB.Type.GRASS, TerrainDB.Type.FOREST,
				TerrainDB.Type.BURNT]
		Species.WOLF:
			return [TerrainDB.Type.SAND, TerrainDB.Type.GRASS, TerrainDB.Type.FOREST,
				TerrainDB.Type.BURNT, TerrainDB.Type.ROCK, TerrainDB.Type.SNOW]
	return []
