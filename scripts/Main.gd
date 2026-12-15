extends Node2D
## Punto de entrada: conecta simulación, elementos, renderer, efectos, cámara,
## pincel, vida (aldeanos y fauna) y UI. Cada sistema es independiente; Main solo cablea señales.

@onready var world: WorldSimulation = $WorldSimulation
@onready var elements: ElementSystem = $ElementSystem
@onready var renderer: WorldRenderer = $WorldRenderer
@onready var effects: EffectsLayer = $EffectsLayer
@onready var entities: EntityManager = $EntityManager
@onready var brush: BrushTool = $BrushTool
@onready var camera: CameraController = $Camera
@onready var toolbar: Toolbar = $UI/Toolbar
@onready var time_controls: TimeControls = $UI/TimeControls
@onready var stats_panel: StatsPanel = $UI/StatsPanel


func _ready() -> void:
	randomize()
	renderer.setup(world)
	elements.setup(world)
	effects.setup(world, renderer)
	entities.setup(world, renderer, elements)
	brush.setup(world, renderer, elements, entities)

	toolbar.brush_selected.connect(brush.set_terrain_type)
	toolbar.power_selected.connect(brush.set_power)
	toolbar.brush_size_changed.connect(brush.set_radius)
	toolbar.regenerate_requested.connect(_regenerate)
	brush.hover_changed.connect(toolbar.set_hover_info)

	time_controls.speed_changed.connect(elements.set_speed)
	elements.ticked.connect(time_controls.set_tick_info)
	elements.set_speed(1.0)
	entities.stats_changed.connect(stats_panel.update_stats)

	world.generate()
	toolbar.set_seed(world.current_seed)
	toolbar.set_state(brush.current_type, brush.radius)
	camera.set_world_bounds(Rect2(Vector2.ZERO, renderer.get_world_size()))


func _regenerate() -> void:
	world.generate()
	toolbar.set_seed(world.current_seed)
