class_name BrushTool
extends Node2D
## Pincel de terreno: clic izquierdo (mantener) para pintar.
## Dibuja también la vista previa del pincel bajo el cursor.

signal hover_changed(cell: Vector2i, terrain: int)

const MIN_RADIUS := 0
const MAX_RADIUS := 24

@export var preview_color: Color = Color(1, 1, 1, 0.85)

var world: WorldSimulation
var renderer: WorldRenderer

var current_type: int = TerrainDB.Type.GRASS
var radius: int = 3

var _painting := false
var _last_cell := Vector2i(-99999, -99999)
var _hover_cell := Vector2i(-99999, -99999)
var _hover_terrain := -2


func setup(sim: WorldSimulation, rend: WorldRenderer) -> void:
	world = sim
	renderer = rend
	z_index = 10


func set_terrain_type(t: int) -> void:
	current_type = t
	queue_redraw()


func set_radius(r: int) -> void:
	radius = clampi(r, MIN_RADIUS, MAX_RADIUS)
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_painting = true
				_last_cell = _mouse_cell()
				world.paint_circle(_last_cell, radius, current_type)
			else:
				_painting = false
			get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if world == null or renderer == null:
		return
	var cell := _mouse_cell()

	# Si el botón se soltó sobre la UI no recibimos el evento: lo detectamos aquí.
	if _painting and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_painting = false

	if _painting and cell != _last_cell:
		world.paint_line(_last_cell, cell, radius, current_type)
		_last_cell = cell

	var terrain := world.get_cell(cell.x, cell.y)
	if cell != _hover_cell or terrain != _hover_terrain:
		_hover_cell = cell
		_hover_terrain = terrain
		hover_changed.emit(cell, terrain)
		queue_redraw()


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
	var fill := TerrainDB.get_color(current_type)
	fill.a = 0.25
	draw_circle(center, r_px, fill)
	# width -1 = línea de 1 píxel de pantalla, independiente del zoom.
	draw_arc(center, r_px, 0.0, TAU, 48, preview_color, -1.0, false)
