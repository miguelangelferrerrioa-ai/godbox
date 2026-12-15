class_name TimeControls
extends PanelContainer
## Controles de tiempo: Pausa / 1x / 2x / 4x. Espacio alterna pausa.
## Muestra el tick actual y cuántas celdas dinámicas hay activas.

signal speed_changed(speed: float)
signal kingdoms_requested

const SPEEDS := [0.0, 1.0, 2.0, 4.0]
const LABELS := ["Pausa", "1x", "2x", "4x"]

@onready var _row: HBoxContainer = %SpeedRow
@onready var _tick_label: Label = %TickLabel

var _buttons: Array[Button] = []
var _group := ButtonGroup.new()
var _speed: float = 1.0
var _last_running_speed: float = 1.0


func _ready() -> void:
	for k in SPEEDS.size():
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = _group
		b.text = LABELS[k]
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(52, 0)
		b.tooltip_text = "Pausa (Espacio)" if k == 0 else "Velocidad %s" % LABELS[k]
		var s: float = SPEEDS[k]
		b.pressed.connect(func() -> void: set_speed(s))
		_row.add_child(b)
		_buttons.append(b)
	var sep := VSeparator.new()
	_row.add_child(sep)
	var kb := Button.new()
	kb.text = "Reinos (K)"
	kb.focus_mode = Control.FOCUS_NONE
	kb.tooltip_text = "Panel de reinos y diplomacia"
	kb.pressed.connect(func() -> void: kingdoms_requested.emit())
	_row.add_child(kb)
	_row.move_child(_tick_label, _row.get_child_count() - 1)
	set_speed(1.0)


func set_speed(s: float) -> void:
	_speed = s
	if s > 0.0:
		_last_running_speed = s
	var idx := SPEEDS.find(s)
	for k in _buttons.size():
		_buttons[k].set_pressed_no_signal(k == idx)
	speed_changed.emit(s)


func toggle_pause() -> void:
	if _speed > 0.0:
		set_speed(0.0)
	else:
		set_speed(_last_running_speed)


func set_tick_info(tick: int, active_count: int) -> void:
	_tick_label.text = "Tick %d · activas %d" % [tick, active_count]


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo and key.keycode == KEY_SPACE:
			toggle_pause()
			get_viewport().set_input_as_handled()
