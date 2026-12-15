class_name CameraController
extends Camera2D
## Cámara del sandbox:
##  - Rueda del ratón: zoom centrado en el cursor.
##  - Botón central o derecho + arrastrar: desplazar.
##  - WASD / flechas: desplazar con teclado.
##  - Tecla Home (Inicio): encuadrar el mapa completo.

@export var min_zoom: float = 0.35
@export var max_zoom: float = 10.0
@export var zoom_step: float = 1.15
@export var zoom_smoothness: float = 14.0
@export var keyboard_pan_speed: float = 900.0

## Límites del mundo (en coordenadas globales). Se fijan con set_world_bounds().
var world_rect := Rect2()

var _target_zoom: float = 1.0
var _dragging := false
var _zoom_anchor_screen := Vector2.ZERO
var _zoom_anchor_world := Vector2.ZERO
var _anchor_active := false


func _ready() -> void:
	_target_zoom = zoom.x
	make_current()


func set_world_bounds(rect: Rect2) -> void:
	world_rect = rect
	fit_to_world()


## Encuadra el mapa completo en la ventana.
func fit_to_world() -> void:
	if world_rect.size == Vector2.ZERO:
		return
	var vp := get_viewport_rect().size
	var z := minf(vp.x / world_rect.size.x, vp.y / world_rect.size.y) * 0.95
	z = clampf(z, min_zoom, max_zoom)
	_target_zoom = z
	zoom = Vector2(z, z)
	_anchor_active = false
	global_position = world_rect.get_center()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					_zoom_at(get_viewport().get_mouse_position(), zoom_step)
					get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					_zoom_at(get_viewport().get_mouse_position(), 1.0 / zoom_step)
					get_viewport().set_input_as_handled()
			MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT:
				_dragging = mb.pressed
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		global_position -= mm.relative / zoom.x
		_anchor_active = false
		_clamp_position()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo and key.keycode == KEY_HOME:
			fit_to_world()
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	# Si se soltó el botón encima de la UI, el evento no llega: lo corregimos aquí.
	if _dragging and not (Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE) \
			or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)):
		_dragging = false

	# Pan con teclado.
	var dir := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		dir.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		dir.x += 1.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		dir.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		dir.y += 1.0
	if dir != Vector2.ZERO:
		global_position += dir.normalized() * keyboard_pan_speed * delta / zoom.x
		_anchor_active = false
		_clamp_position()

	# Zoom suave manteniendo fijo el punto bajo el cursor.
	if not is_equal_approx(zoom.x, _target_zoom):
		var t := 1.0 - exp(-zoom_smoothness * delta)
		var z := lerpf(zoom.x, _target_zoom, t)
		if absf(z - _target_zoom) < 0.0005:
			z = _target_zoom
		zoom = Vector2(z, z)
		if _anchor_active:
			_keep_anchor()
		_clamp_position()


func _zoom_at(screen_pos: Vector2, factor: float) -> void:
	_target_zoom = clampf(_target_zoom * factor, min_zoom, max_zoom)
	_zoom_anchor_screen = screen_pos
	_zoom_anchor_world = _screen_to_world(screen_pos)
	_anchor_active = true


func _keep_anchor() -> void:
	# Tras cambiar el zoom, recolocar la cámara para que el punto del mundo
	# que estaba bajo el cursor siga bajo el cursor.
	var vp_center := get_viewport_rect().size * 0.5
	global_position = _zoom_anchor_world - (_zoom_anchor_screen - vp_center) / zoom.x


func _screen_to_world(screen_pos: Vector2) -> Vector2:
	var vp_center := get_viewport_rect().size * 0.5
	return global_position + (screen_pos - vp_center) / zoom.x


## Mantiene el centro de la cámara dentro del mapa (con algo de margen).
func _clamp_position() -> void:
	if world_rect.size == Vector2.ZERO:
		return
	var margin := world_rect.size * 0.25
	var r := world_rect.grow_individual(margin.x, margin.y, margin.x, margin.y)
	global_position = global_position.clamp(r.position, r.end)
