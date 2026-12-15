class_name KingdomPanel
extends PanelContainer
## Panel de Reinos (botón "Reinos (K)" o tecla K).
##
## Lista los reinos activos con su color, población, soldados, aldeas, casas y
## territorio. Haz clic en un reino para seleccionarlo: en el resto de filas
## aparece su relación con él (Paz / GUERRA / Tensión) y un botón
## para declarar la guerra o firmar la paz. Debajo, el registro de eventos.
##
## La estructura de filas solo se reconstruye cuando cambian los reinos o las
## guerras; los textos se refrescan varias veces por segundo.

var kingdoms: KingdomManager

var _list: VBoxContainer
var _events: Label
var _hint: Label
var _selected := -1
var _signature := ""
var _rows: Dictionary = {}   # id de reino -> {"info": Label, "rel": Label, "btn": Button}
var _refresh := 0.0


func setup(km: KingdomManager) -> void:
	kingdoms = km
	kingdoms.kingdoms_changed.connect(_on_changed)
	kingdoms.event_logged.connect(func(_t: String) -> void: _update_events())


func _ready() -> void:
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	add_child(margin)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	margin.add_child(vbox)

	var head := HBoxContainer.new()
	vbox.add_child(head)
	var title := Label.new()
	title.text = "Reinos"
	title.add_theme_font_size_override("font_size", 18)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close := Button.new()
	close.text = "X"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func() -> void: visible = false)
	head.add_child(close)

	_hint = Label.new()
	_hint.add_theme_font_size_override("font_size", 12)
	_hint.add_theme_color_override("font_color", Color(0.65, 0.68, 0.75))
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_hint)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 150)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 4)
	scroll.add_child(_list)

	vbox.add_child(HSeparator.new())
	var ev_title := Label.new()
	ev_title.text = "Crónica"
	ev_title.add_theme_color_override("font_color", Color(1, 0.78, 0.45))
	vbox.add_child(ev_title)
	_events = Label.new()
	_events.add_theme_font_size_override("font_size", 12)
	_events.add_theme_color_override("font_color", Color(0.8, 0.82, 0.88))
	_events.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_events.custom_minimum_size = Vector2(0, 90)
	vbox.add_child(_events)
	visible = false


func toggle() -> void:
	visible = not visible
	if visible:
		_signature = ""
		_on_changed()


func _process(delta: float) -> void:
	if not visible or kingdoms == null:
		return
	_refresh -= delta
	if _refresh <= 0.0:
		_refresh = 0.4
		_update_texts()


func _on_changed() -> void:
	if not visible or kingdoms == null:
		return
	var alive := kingdoms.alive_kingdoms()
	if kingdoms.get_kingdom(_selected) == null:
		_selected = alive[0].id if not alive.is_empty() else -1
	var sig := str(_selected) + "|"
	for k in alive:
		sig += str(k.id) + ","
	sig += "|" + str(kingdoms.wars.keys())
	if sig != _signature:
		_signature = sig
		_rebuild(alive)
	_update_texts()
	_update_events()


func _rebuild(alive: Array[Kingdom]) -> void:
	for c in _list.get_children():
		c.queue_free()
	_rows.clear()
	if alive.is_empty():
		_hint.text = "Aún no hay reinos. Invoca aldeanos (Q) junto a un bosque: al construir su primera casa fundan un reino."
		return
	_hint.text = "Clic en un reino para seleccionarlo; los botones declaran guerra o firman paz con el seleccionado."
	for k in alive:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var sw := ColorRect.new()
		sw.color = k.color
		sw.custom_minimum_size = Vector2(14, 14)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(sw)

		var name_btn := Button.new()
		name_btn.flat = k.id != _selected
		name_btn.toggle_mode = false
		name_btn.focus_mode = Control.FOCUS_NONE
		name_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		name_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_btn.clip_text = true
		name_btn.custom_minimum_size = Vector2(150, 0)
		var kid := k.id
		name_btn.pressed.connect(func() -> void:
			_selected = kid
			_signature = ""
			_on_changed())
		row.add_child(name_btn)

		var rel := Label.new()
		rel.custom_minimum_size = Vector2(70, 0)
		row.add_child(rel)
		var btn := Button.new()
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(70, 0)
		btn.pressed.connect(func() -> void: _toggle_war(kid))
		row.add_child(btn)

		var info := Label.new()
		info.add_theme_font_size_override("font_size", 12)
		info.add_theme_color_override("font_color", Color(0.72, 0.75, 0.82))

		var block := VBoxContainer.new()
		block.add_theme_constant_override("separation", 0)
		block.add_child(row)
		block.add_child(info)
		_list.add_child(block)
		_rows[k.id] = {"name": name_btn, "info": info, "rel": rel, "btn": btn}


func _toggle_war(other: int) -> void:
	if _selected < 0 or other == _selected:
		return
	if kingdoms.at_war(_selected, other):
		kingdoms.make_peace(_selected, other, "decreto divino")
	else:
		kingdoms.declare_war(_selected, other, "decreto divino")


func _update_texts() -> void:
	for id in _rows.keys():
		var k := kingdoms.get_kingdom(id)
		if k == null:
			continue
		var r: Dictionary = _rows[id]
		(r["name"] as Button).text = ("» " if id == _selected else "") + k.name
		(r["info"] as Label).text = "    Pob %d (sold. %d) · Aldeas %d · Casas %d · Terr. %d · Madera %d · Piedra %d" % [
			k.population, k.soldiers, k.villages, k.houses, k.territory, k.wood, k.stone]
		var rel := r["rel"] as Label
		var btn := r["btn"] as Button
		if id == _selected:
			rel.text = "—"
			rel.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
			btn.visible = false
			continue
		btn.visible = true
		if kingdoms.at_war(_selected, id):
			rel.text = "GUERRA"
			rel.add_theme_color_override("font_color", Color(1.0, 0.4, 0.35))
			btn.text = "Paz"
		else:
			var tension: int = kingdoms.friction.get(KingdomManager.pair_key(_selected, id), 0)
			rel.text = "Tensión" if tension >= KingdomManager.FRICTION_FOR_WAR else "Paz"
			rel.add_theme_color_override("font_color",
				Color(1.0, 0.8, 0.35) if tension >= KingdomManager.FRICTION_FOR_WAR else Color(0.5, 0.9, 0.55))
			btn.text = "Guerra"


func _update_events() -> void:
	if _events == null or kingdoms == null:
		return
	var lines := kingdoms.events.duplicate()
	lines.reverse()
	_events.text = "\n".join(lines) if not lines.is_empty() else "(sin eventos)"


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo and key.keycode == KEY_K:
			toggle()
			get_viewport().set_input_as_handled()
