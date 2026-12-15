class_name BrushTool
extends Node2D
## Pincel: clic izquierdo (mantener) para pintar terreno o usar un poder.
##  - Terreno: pinta el tipo elegido (trazo continuo).
##  - Fuego / Lava: se aplican a lo largo del trazo.
##  - Lluvia: cae continuamente mientras se mantiene el clic.
##  - Rayo: un impacto por clic.
##  - Aldeanos / Ovejas / Lobos: invoca un grupo por clic (más grande con más tamaño).
## Dibuja también la vista previa del pincel bajo el cursor.

signal hover_changed(cell: Vector2i, terrain: int)

const MIN_RADIUS := 0
const MAX_RADIUS := 24

@export var preview_color: Color = Color(1, 1, 1, 0.85)

var world: WorldSimulation
var renderer: WorldRenderer
var elements: ElementSystem
var entities: EntityManager

var current_type: int = TerrainDB.Type.GRASS
## Poder activo; PowerDB.Power.NONE = se pinta terreno.
var current_power: int = PowerDB.Power.NONE
var radius: int = 3

var _painting := false
var _last_cell := Vector2i(-99999, -99999)
var _hover_cell := Vector2i(-99999, -99999)
var _hover_terrain := -2


func setup(sim: WorldSimulation, rend: WorldRenderer, elem: ElementSystem, ents: EntityManager) -> void:
	world = sim
	renderer = rend
	elements = elem
	entities = ents
	z_index = 10


func set_terrain_type(t: int) -> void:
	current_type = t
	current_power = PowerDB.Power.NONE
	queue_redraw()


func set_power(p: int) -> void:
	current_power = p
	queue_redraw()


func set_radius(r: int) -> void:
	radius = clampi(r, MIN_RADIUS, MAX_RADIUS)
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var cell := _mouse_cell()
				var species := PowerDB.spawn_species(current_power)
				if species >= 0:
					entities.spawn_group(species, cell, radius)
				elif current_power == PowerDB.Power.LIGHTNING:
					elements.lightning_strike(cell)
				else:
					_painting = true
					_last_cell = cell
					_apply_stroke(cell, cell, 1.0 / 60.0)
			else:
				_painting = false
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if world == null or renderer == null:
		return
	var cell := _mouse_cell()

	# Si el botón se soltó sobre la UI no recibimos el evento: lo detectamos aquí.
	if _painting and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_painting = false

	if _painting:
		if current_power == PowerDB.Power.RAIN:
			elements.rain_area(cell, radius, delta)
		elif current_power == PowerDB.Power.LAVA:
			# La lava sigue manando mientras se mantenga pulsado.
			_apply_stroke(_last_cell, cell, delta)
		elif cell != _last_cell:
			_apply_stroke(_last_cell, cell, delta)
		_last_cell = cell

	var terrain := world.get_cell(cell.x, cell.y)
	if cell != _hover_cell or terrain != _hover_terrain:
		_hover_cell = cell
		_hover_terrain = terrain
		hover_changed.emit(cell, terrain)
		queue_redraw()


## Aplica la herramienta actual a lo largo del segmento from -> to.
func _apply_stroke(from: Vector2i, to: Vector2i, delta: float) -> void:
	if current_power == PowerDB.Power.NONE:
		world.paint_line(from, to, radius, current_type)
		return
	if current_power == PowerDB.Power.RAIN:
		elements.rain_area(to, radius, delta)
		return
	var delta_c := to - from
	var steps := maxi(absi(delta_c.x), absi(delta_c.y))
	var spacing := maxi(1, radius / 2)
	var i := 0
	while true:
		var f := 0.0 if steps == 0 else float(i) / float(steps)
		var p := Vector2i(roundi(lerpf(from.x, to.x, f)), roundi(lerpf(from.y, to.y, f)))
		if current_power == PowerDB.Power.FIRE:
			elements.ignite_area(p, radius)
		elif current_power == PowerDB.Power.LAVA:
			elements.pour_lava(p, radius)
		if i >= steps:
			break
		i = mini(i + spacing, steps)


func _mouse_cell() -> Vector2i:
	return renderer.global_to_cell(get_global_mouse_position())


func _draw() -> void:
	if world == null or renderer == null:
		return
	if not world.in_bounds(_hover_cell.x, _hover_cell.y):
		return
	var cs := float(renderer.cell_size)
	var center := renderer.cell_to_global(_hover_cell)
	var r_px := (float(radius) + 0.5) * cs
	var fill: Color
	if current_power == PowerDB.Power.NONE:
		fill = TerrainDB.get_color(current_type)
	else:
		fill = PowerDB.get_color(current_power)
	if current_power == PowerDB.Power.LIGHTNING:
		# El rayo es puntual: mira de impacto pequeña.
		r_px = 3.5 * cs
		draw_line(center - Vector2(r_px, 0), center + Vector2(r_px, 0), preview_color, -1.0)
		draw_line(center - Vector2(0, r_px), center + Vector2(0, r_px), preview_color, -1.0)
	fill.a = 0.25
	draw_circle(center, r_px, fill)
	# width -1 = línea de 1 píxel de pantalla, independiente del zoom.
	draw_arc(center, r_px, 0.0, TAU, 48, preview_color, -1.0, false)
