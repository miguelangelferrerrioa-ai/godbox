extends Node2D
## Punto de entrada: conecta simulación, renderer, cámara, pincel y UI.
## Cada sistema es independiente; Main solo cablea señales.

@onready var world: WorldSimulation = $WorldSimulation
@onready var renderer: WorldRenderer = $WorldRenderer
@onready var brush: BrushTool = $BrushTool
@onready var camera: CameraController = $Camera
@onready var toolbar: Toolbar = $UI/Toolbar


func _ready() -> void:
	randomize()
	renderer.setup(world)
	brush.setup(world, renderer)

	toolbar.brush_selected.connect(brush.set_terrain_type)
	toolbar.brush_size_changed.connect(brush.set_radius)
	toolbar.regenerate_requested.connect(_regenerate)
	brush.hover_changed.connect(toolbar.set_hover_info)

	world.generate()
	toolbar.set_seed(world.current_seed)
	toolbar.set_state(brush.current_type, brush.radius)
	camera.set_world_bounds(Rect2(Vector2.ZERO, renderer.get_world_size()))


func _regenerate() -> void:
	world.generate()
	toolbar.set_seed(world.current_seed)
