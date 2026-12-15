class_name Toolbar
extends PanelContainer
## Barra de herramientas (vive en un CanvasLayer, no se mueve con la cámara).
## Los botones de pincel se generan desde TerrainDB.PAINTABLE (data-driven).
##
## Atajos: 1..6 = pinceles, [ ] o - + = tamaño, G = nuevo mundo.

signal brush_selected(terrain: int)
signal brush_size_changed(radius: int)
signal regenerate_requested

@onready var _brush_grid: GridContainer = %BrushGrid
@onready var _size_slider: HSlider = %SizeSlider
@onready var _size_value: Label = %SizeValue
@onready var _regen_button: Button = %RegenButton
@onready var _seed_label: Label = %SeedLabel
@onready var _info_label: Label = %InfoLabel
@onready var _fps_label: Label = %FpsLabel

var _buttons: Array[Button] = []
var _group := ButtonGroup.new()


func _ready() -> void:
	_build_brush_buttons()
	_size_slider.min_value = BrushTool.MIN_RADIUS
	_size_slider.max_value = BrushTool.MAX_RADIUS
	_size_slider.step = 1
	_size_slider.value_changed.connect(_on_size_changed)
	_regen_button.pressed.connect(func() -> void: regenerate_requested.emit())
	_info_label.text = "-"


func _build_brush_buttons() -> void:
	for child in _brush_grid.get_children():
		child.queue_free()
	_buttons.clear()
	var index := 1
	for t in TerrainDB.PAINTABLE:
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = _group
		b.text = "%d %s" % [index, TerrainDB.get_name_of(t)]
		b.icon = _make_swatch(TerrainDB.get_color(t))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(150, 0)
		b.tooltip_text = "Pincel: %s (tecla %d)" % [TerrainDB.get_name_of(t), index]
		var terrain_id: int = t
		b.pressed.connect(func() -> void: brush_selected.emit(terrain_id))
		_brush_grid.add_child(b)
		_buttons.append(b)
		index += 1


func _make_swatch(c: Color) -> ImageTexture:
	var img := Image.create(14, 14, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 1))
	img.fill_rect(Rect2i(1, 1, 12, 12), c)
	return ImageTexture.create_from_image(img)


## Sincroniza la UI con el estado del pincel (sin re-emitir señales).
func set_state(terrain: int, radius: int) -> void:
	_highlight_button(TerrainDB.PAINTABLE.find(terrain))
	_size_slider.set_value_no_signal(radius)
	_size_value.text = str(radius)


## Marca visualmente un botón de pincel sin emitir señales.
func _highlight_button(index: int) -> void:
	for j in _buttons.size():
		_buttons[j].set_pressed_no_signal(j == index)


func set_seed(seed_value: int) -> void:
	_seed_label.text = "Semilla: %d" % seed_value


func set_hover_info(cell: Vector2i, terrain: int) -> void:
	if terrain < 0:
		_info_label.text = "-"
	else:
		_info_label.text = "(%d, %d)  %s" % [cell.x, cell.y, TerrainDB.get_name_of(terrain)]


func _process(_delta: float) -> void:
	_fps_label.text = "FPS: %d" % Engine.get_frames_per_second()


func _on_size_changed(value: float) -> void:
	_size_value.text = str(int(value))
	brush_size_changed.emit(int(value))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed or key.echo:
			return
		var digit: int = int(key.keycode) - int(KEY_1)
		if digit >= 0 and digit < _buttons.size():
			_highlight_button(digit)
			brush_selected.emit(TerrainDB.PAINTABLE[digit])
			get_viewport().set_input_as_handled()
			return
		match key.keycode:
			KEY_BRACKETLEFT, KEY_MINUS, KEY_KP_SUBTRACT:
				_size_slider.value -= 1
				get_viewport().set_input_as_handled()
			KEY_BRACKETRIGHT, KEY_PLUS, KEY_EQUAL, KEY_KP_ADD:
				_size_slider.value += 1
				get_viewport().set_input_as_handled()
			KEY_G:
				regenerate_requested.emit()
				get_viewport().set_input_as_handled()
