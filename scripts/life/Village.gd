class_name Village
extends RefCounted
## Asentamiento fundado por un grupo de aldeanos.
## Las casas viven en la cuadrícula (TerrainDB.Type.HOUSE); aquí solo se guardan
## sus índices de celda y el almacén común.

var id: int = 0
var name: String = ""
var color: Color = Color.WHITE
var alive: bool = true

## Celda del centro (hoguera / bandera). Allí se deja y se toma comida.
var center: Vector2i = Vector2i.ZERO

## Reino al que pertenece (-1 hasta que construye su primera casa).
var kingdom_id: int = -1
## Tiene castillo (el de la capital se construye al fundar el reino;
## el resto se levanta con piedra y madera).
var has_castle: bool = false

## Almacén común.
var food: int = 0
var wood: int = 0
var stone: int = 0

## Índices de celda de sus casas.
var houses: Array[int] = []
## Nivel de cada casa (índice de celda -> 1 ó 2). Nivel 2 = mejorada con piedra.
var house_level: Dictionary = {}
## Vida de cada casa (índice de celda -> float) para los asedios.
var house_hp: Dictionary = {}
## Soldados vivos (se recalcula en cada tick de IA).
var soldiers: int = 0
var colony_timer: float = 20.0
## Aldeanos que están construyendo ahora mismo (evita gastar madera de más).
var builders: int = 0
## Habitantes vivos (se recalcula en cada tick de IA).
var members: int = 0
var birth_timer: float = 6.0
