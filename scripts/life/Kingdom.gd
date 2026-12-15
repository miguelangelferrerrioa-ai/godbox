class_name Kingdom
extends RefCounted
## Reino: agrupa una o varias aldeas (Village) bajo un nombre y un color.
## El territorio vive en KingdomManager.territory (array plano por celda).

var id: int = 0
var name: String = ""
var color: Color = Color.WHITE
var alive: bool = true
## Aldea capital (la que fundó el reino).
var capital_village: int = -1
## Segundos de simulación desde la fundación.
var age: float = 0.0

# Estadísticas (recalculadas por KingdomManager).
var population: int = 0
var soldiers: int = 0
var villages: int = 0
var houses: int = 0
var territory: int = 0
var food: int = 0
var wood: int = 0
var stone: int = 0
