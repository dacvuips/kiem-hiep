class_name SurvivalMapPicker
extends VBoxContainer
## Khung CHỌN BẢN ĐỒ cho PUBG / Lộn Xộn: mỗi map 1 thẻ (ảnh bản đồ + tên + ô tích), tích được NHIỀU map.
## Vào trận chỉ bốc ngẫu nhiên trong các map đã tích (SurvivalMaps.selection — lưu trên máy, gửi lên server kèm lệnh tìm trận / vào host).
## Luôn phải còn ít nhất 1 map được tích.

signal selection_changed(ids: Array)

const COLUMNS := 4
const CARD_W := 200.0
const IMG_H := 112.0

var _checks := {}       ## map id -> CheckBox
var _cards := {}        ## map id -> PanelContainer
var _count_label: Label
var _hint: Label
var _columns := COLUMNS
var _card_w := CARD_W

## `columns` / `card_w`: chỉnh theo bề ngang cửa sổ.
static func create(columns := COLUMNS, card_w := CARD_W) -> SurvivalMapPicker:
	var p := SurvivalMapPicker.new()
	p._columns = columns
	p._card_w = card_w
	if SocialWindow.portrait_on():
		## Màn dọc (khung 700): 3 thẻ mỗi hàng, thẻ không quá 196 rộng
		p._columns = mini(columns, 3)
		p._card_w = minf(card_w, 196.0)
	return p

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	add_child(head)
	var title := GameUi.label("🗺️ CHỌN BẢN ĐỒ — vào trận chỉ bốc ngẫu nhiên trong các map đã tích", GameUi.GOLD, 15)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_count_label = GameUi.label("", GameUi.TEXT, 14)
	head.add_child(_count_label)
	var all_btn := GameUi.button("Chọn hết")
	all_btn.focus_mode = Control.FOCUS_NONE
	all_btn.pressed.connect(func() -> void: _apply(SurvivalMaps.ids()))
	head.add_child(all_btn)

	var grid := GridContainer.new()
	grid.columns = _columns
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	add_child(grid)
	var sel := SurvivalMaps.selection()
	for m in SurvivalMaps.MAPS:
		grid.add_child(_make_card(int(m.id), str(m.name), sel.has(int(m.id))))

	_hint = GameUi.label("", GameUi.WARN, 13)
	_hint.visible = false
	add_child(_hint)
	_refresh()

func _make_card(id: int, map_name: String, on: bool) -> Control:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(_card_w, 0)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_toggle(id, not (_checks[id] as CheckBox).button_pressed))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(v)

	var img := TextureRect.new()
	img.texture = SurvivalMaps.minimap_texture(id)
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	img.custom_minimum_size = Vector2(_card_w - 12.0, IMG_H)
	img.clip_contents = true
	img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(img)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(row)
	var cb := CheckBox.new()
	cb.button_pressed = on
	cb.focus_mode = Control.FOCUS_NONE
	cb.toggled.connect(func(p: bool) -> void: _toggle(id, p))
	row.add_child(cb)
	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 0)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(info)
	var name_lbl := GameUi.label(map_name, GameUi.TEXT, 14)
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(name_lbl)
	var cat := MapCatalog.get_by_id(id)
	var lv := int(cat.get("level", 0))
	var sub := GameUi.label("Quái cấp %d" % lv if lv > 0 else "", GameUi.MUTED, 12)
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(sub)

	_checks[id] = cb
	_cards[id] = card
	return card

func _toggle(id: int, on: bool) -> void:
	var sel := selected()
	if on and not sel.has(id):
		sel.append(id)
	elif not on:
		sel.erase(id)
	if sel.is_empty():
		_hint.text = "Phải chọn ít nhất 1 bản đồ."
		_hint.visible = true
		_refresh()   ## trả ô tích về như cũ
		return
	_apply(sel)

func _apply(list: Array) -> void:
	SurvivalMaps.set_selection(list)
	_hint.visible = false
	_refresh()
	selection_changed.emit(SurvivalMaps.selection())

## Các map đang tích (theo thứ tự SurvivalMaps.MAPS).
func selected() -> Array:
	return SurvivalMaps.selection()

func _refresh() -> void:
	var sel := SurvivalMaps.selection()
	for id in _checks:
		var on := sel.has(int(id))
		(_checks[id] as CheckBox).set_pressed_no_signal(on)
		(_cards[id] as PanelContainer).add_theme_stylebox_override("panel", GameUi.box(
			GameUi.ACTIVE_BG if on else GameUi.BG_INNER, GameUi.BORDER_ACTIVE if on else GameUi.BORDER, GameUi.RADIUS_PANEL, 2 if on else 1, 6))
		(_cards[id] as PanelContainer).modulate = Color.WHITE if on else Color(0.85, 0.85, 0.85)
	_count_label.text = "Đã chọn %d/%d" % [sel.size(), SurvivalMaps.MAPS.size()]
