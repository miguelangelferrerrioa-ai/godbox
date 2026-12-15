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

## Almacén común.
var food: int = 0
var wood: int = 0

## Índices de celda de sus casas.
var houses: Array[int] = []
## Aldeanos que están construyendo ahora mismo (evita gastar madera de más).
var builders: int = 0
## Habitantes vivos (se recalcula en cada tick de IA).
var members: int = 0
var birth_timer: float = 6.0
