class_name Toolbar
extends PanelContainer
## Barra de herramientas (vive en un CanvasLayer, no se mueve con la cámara).
## Los botones se generan desde TerrainDB.PAINTABLE y PowerDB.LIST (data-driven).
##
## Atajos: 1..6 = terreno, 7 8 9 0 = poderes, Q E R = vida, [ ] o - + = tamaño,
## G = nuevo mundo, B = mostrar/ocultar fronteras.

signal brush_selected(terrain: int)
signal power_selected(power: int)
signal brush_size_changed(radius: int)
signal regenerate_requested
signal borders_toggled(shown: bool)

@onready var _brush_grid: GridContainer = %BrushGrid
@onready var _power_grid: GridContainer = %PowerGrid
@onready var _life_grid: GridContainer = %LifeGrid
@onready var _size_slider: HSlider = %SizeSlider
@onready var _size_value: Label = %SizeValue
@onready var _regen_button: Button = %RegenButton
@onready var _seed_label: Label = %SeedLabel
@onready var _info_label: Label = %InfoLabel
@onready var _fps_label: Label = %FpsLabel

var _buttons: Array[Button] = []        # terreno
var _power_buttons: Array[Button] = []  # poderes y vida, indexados por id de poder
var _group := ButtonGroup.new()         # compartido: solo una herramienta activa
var _borders_button: Button


func _ready() -> void:
	_build_brush_buttons()
	_build_power_buttons()
	_size_slider.min_value = BrushTool.MIN_RADIUS
	_size_slider.max_value = BrushTool.MAX_RADIUS
	_size_slider.step = 1
	_size_slider.value_changed.connect(_on_size_changed)
	_regen_button.pressed.connect(func() -> void: regenerate_requested.emit())
	_info_label.text = "-"
	# Botón de fronteras, justo debajo de "Nuevo mundo".
	_borders_button = Button.new()
	_borders_button.toggle_mode = true
	_borders_button.button_pressed = true
	_borders_button.focus_mode = Control.FOCUS_NONE
	_borders_button.tooltip_text = "Mostrar u ocultar las fronteras de los reinos (tecla B)"
	_borders_button.toggled.connect(_on_borders_toggled)
	var parent := _regen_button.get_parent()
	parent.add_child(_borders_button)
	parent.move_child(_borders_button, _regen_button.get_index() + 1)
	_on_borders_toggled(true)


func _on_borders_toggled(shown: bool) -> void:
	_borders_button.text = "Ocultar fronteras (B)" if shown else "Mostrar fronteras (B)"
	borders_toggled.emit(shown)


func _build_brush_buttons() -> void:
	for child in _brush_grid.get_children():
		child.queue_free()
	_buttons.clear()
	var index := 1
	for t in TerrainDB.PAINTABLE:
		var b := _make_button("%d %s" % [index, TerrainDB.get_name_of(t)], TerrainDB.get_color(t))
		b.tooltip_text = "Pincel: %s (tecla %d)" % [TerrainDB.get_name_of(t), index]
		var terrain_id: int = t
		b.pressed.connect(func() -> void: brush_selected.emit(terrain_id))
		_brush_grid.add_child(b)
		_buttons.append(b)
		index += 1


func _build_power_buttons() -> void:
	for grid in [_power_grid, _life_grid]:
		for child in (grid as GridContainer).get_children():
			child.queue_free()
	_power_buttons.clear()
	_power_buttons.resize(PowerDB.NAMES.size())
	for p: int in PowerDB.LIST:
		_power_grid.add_child(_make_power_button(p))
	for p: int in PowerDB.LIFE_LIST:
		_life_grid.add_child(_make_power_button(p))


func _make_power_button(p: int) -> Button:
	var key: String = PowerDB.SHORTCUTS[p]
	var b := _make_button("%s %s" % [key, PowerDB.get_name_of(p)], PowerDB.get_color(p))
	b.tooltip_text = "%s (tecla %s)" % [PowerDB.get_name_of(p), key]
	b.pressed.connect(func() -> void: power_selected.emit(p))
	_power_buttons[p] = b
	return b


func _make_button(text: String, color: Color) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.button_group = _group
	b.text = text
	b.icon = _make_swatch(color)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(150, 0)
	return b


func _make_swatch(c: Color) -> ImageTexture:
	var img := Image.create(14, 14, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 1))
	img.fill_rect(Rect2i(1, 1, 12, 12), c)
	return ImageTexture.create_from_image(img)


## Sincroniza la UI con el estado del pincel (sin re-emitir señales).
func set_state(terrain: int, radius: int) -> void:
	_highlight(_buttons, TerrainDB.PAINTABLE.find(terrain))
	_size_slider.set_value_no_signal(radius)
	_size_value.text = str(radius)


## Marca visualmente un botón (de terreno o de poder) y desmarca el resto.
func _highlight(list: Array[Button], index: int) -> void:
	for b in _buttons:
		b.set_pressed_no_signal(false)
	for b in _power_buttons:
		if b != null:
			b.set_pressed_no_signal(false)
	if index >= 0 and index < list.size() and list[index] != null:
		list[index].set_pressed_no_signal(true)


func set_seed(seed_value: int) -> void:
	_seed_label.text = "Semilla: %d" % seed_value


func set_hover_info(cell: Vector2i, terrain: int, owner_name: String = "") -> void:
	if terrain < 0:
		_info_label.text = "-"
	else:
		_info_label.text = "(%d, %d)  %s" % [cell.x, cell.y, TerrainDB.get_name_of(terrain)]
		if owner_name != "":
			_info_label.text += "\n" + owner_name


func _process(_delta: float) -> void:
	_fps_label.text = "FPS: %d" % Engine.get_frames_per_second()


func _on_size_changed(value: float) -> void:
	_size_value.text = str(int(value))
	brush_size_changed.emit(int(value))


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	# 1..6 -> terreno
	var digit: int = int(key.keycode) - int(KEY_1)
	if digit >= 0 and digit < _buttons.size():
		_highlight(_buttons, digit)
		brush_selected.emit(TerrainDB.PAINTABLE[digit])
		get_viewport().set_input_as_handled()
		return
	# 7 8 9 0 -> poderes, Q E R -> vida
	var pk := PowerDB.KEYS.find(key.keycode)
	if pk >= 0 and pk < _power_buttons.size():
		_highlight(_power_buttons, pk)
		power_selected.emit(pk)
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
		KEY_B:
			_borders_button.button_pressed = not _borders_button.button_pressed
			get_viewport().set_input_as_handled()
