class_name StatsPanel
extends PanelContainer
## HUD de estadísticas (esquina superior derecha): población y aldeas en tiempo real.
## Recibe EntityManager.stats_changed (4 veces por segundo).

@onready var _label: Label = %StatsLabel


func update_stats(stats: Dictionary) -> void:
	_label.text = "\n".join([
		"Aldeanos:  %d" % int(stats.get("villagers", 0)),
		"Soldados:  %d" % int(stats.get("soldiers", 0)),
		"Ovejas:    %d" % int(stats.get("sheep", 0)),
		"Lobos:     %d" % int(stats.get("wolves", 0)),
		"Aldeas:    %d" % int(stats.get("villages", 0)),
		"Casas:     %d" % int(stats.get("houses", 0)),
		"Comida:    %d" % int(stats.get("food", 0)),
		"Reinos:    %d" % int(stats.get("kingdoms", 0)),
		"Guerras:   %d" % int(stats.get("wars", 0)),
	])
