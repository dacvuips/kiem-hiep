@tool
extends Control
## Co node Stage (toạ độ mockup 1672x941) vừa khít node cha và căn giữa — chạy cả trong editor
## nên cảnh trong editor trùng với lúc chạy game. Chỉnh bố cục: kéo các node con của Stage như bình thường.

const STAGE_SIZE := Vector2(1672, 941)
@export var design_size := STAGE_SIZE
@export var expand_horizontal := false
## > 0: màn DỌC — khớp BỀ NGANG = portrait_width (toạ độ thiết kế), chiều cao ảo giãn theo máy (Hub nhân vật đặt khi dọc).
var portrait_width := 0.0
const PORTRAIT_MIN_H := 1280.0
## Màn DỌC cho màn trước game (đăng nhập, chọn server, chọn chế độ): phóng riêng VÙNG CHÍNH này (toạ độ thiết kế) cho vừa
## bề ngang màn, đặt giữa màn. Rỗng = co cả khung như cũ (nhỏ xíu ở màn dọc).
@export var portrait_focus := Rect2()
## Node con trực tiếp của Stage nằm ngoài vùng chính -> ghim vào góc màn khi dọc: tên node -> "tl" / "tr" / "bl" / "br" / "bc".
@export var portrait_pins: Dictionary = {}
const PIN_MARGIN := 12.0
var _pin_snapshot := {}

## Đang ở màn dọc (không tính lúc chạy trong editor).
func _portrait_on() -> bool:
	return not Engine.is_editor_hint() and GameSettings.portrait()

signal layout_adapted(virtual_width: float, virtual_height: float, extra_w: float)

func _ready() -> void:
	var parent := get_parent() as Control
	if parent:
		parent.resized.connect(_on_resized)
	if get_viewport():
		get_viewport().size_changed.connect(_on_resized)
	if not Engine.is_editor_hint():
		HudLayout.add_listener(_on_resized)   ## đổi ngang <-> dọc
		tree_exiting.connect(func() -> void: HudLayout.remove_listener(_on_resized))
	_fit.call_deferred()

func _on_resized() -> void:
	_fit.call_deferred()

func _fit() -> void:
	if not is_inside_tree():
		return
	var parent := get_parent() as Control
	if parent == null:
		return
	var p_size := parent.size
	if p_size.x <= 0.0 or p_size.y <= 0.0:
		if get_viewport():
			p_size = get_viewport_rect().size
	if p_size.x <= 0.0 or p_size.y <= 0.0:
		return
	var target := design_size if design_size != Vector2.ZERO else STAGE_SIZE

	if portrait_width > 0.0:
		## Máy dài (<= 9:16): khớp bề ngang. Máy bè hơn (tablet): giữ cao tối thiểu PORTRAIT_MIN_H, căn giữa theo ngang.
		var sw := minf(p_size.x / portrait_width, p_size.y / PORTRAIT_MIN_H)
		if sw <= 0.0:
			return
		scale = Vector2(sw, sw)
		position = Vector2((p_size.x - portrait_width * sw) * 0.5, 0.0)
		size = Vector2(portrait_width, p_size.y / sw)
		layout_adapted.emit(portrait_width, size.y, 0.0)
		return

	if expand_horizontal and p_size.y > 0.0:
		var s := p_size.y / target.y
		if s <= 0.0:
			return
		scale = Vector2(s, s)
		position = Vector2.ZERO
		var virtual_w := p_size.x / s
		size = Vector2(virtual_w, target.y)
		var extra_w := maxf(0.0, virtual_w - target.x)
		layout_adapted.emit(virtual_w, target.y, extra_w)
		return

	size = target
	if portrait_focus.has_area() and _portrait_on():
		var sf := minf(p_size.x * 0.97 / portrait_focus.size.x, p_size.y * 0.97 / portrait_focus.size.y)
		if sf <= 0.0:
			return
		scale = Vector2(sf, sf)
		position = (p_size * 0.5 - portrait_focus.get_center() * sf).round()
		_apply_pins(p_size, sf)
		return
	_restore_pins()
	var s := minf(p_size.x / target.x, p_size.y / target.y)
	if s <= 0.0:
		return
	scale = Vector2(s, s)
	position = (p_size - target * s) * 0.5

func _apply_pins(p_size: Vector2, sf: float) -> void:
	for n in portrait_pins:
		var c := get_node_or_null(NodePath(str(n))) as Control
		if c == null:
			continue
		if not _pin_snapshot.has(c):
			_pin_snapshot[c] = [c.offset_left, c.offset_top, c.offset_right, c.offset_bottom]
		var o: Array = _pin_snapshot[c]
		var sz := Vector2(o[2] - o[0], o[3] - o[1])
		var vis := sz * sf
		var m := PIN_MARGIN
		var at := Vector2(m, m)
		match str(portrait_pins[n]):
			"tr":
				at = Vector2(p_size.x - m - vis.x, m)
			"bl":
				at = Vector2(m, p_size.y - m - vis.y)
			"br":
				at = Vector2(p_size.x - m - vis.x, p_size.y - m - vis.y)
			"bc":
				at = Vector2((p_size.x - vis.x) * 0.5, p_size.y - m - vis.y)
		var local := (at - position) / sf
		c.offset_left = local.x
		c.offset_top = local.y
		c.offset_right = local.x + sz.x
		c.offset_bottom = local.y + sz.y

func _restore_pins() -> void:
	for c in _pin_snapshot:
		if is_instance_valid(c):
			var o: Array = _pin_snapshot[c]
			c.offset_left = o[0]
			c.offset_top = o[1]
			c.offset_right = o[2]
			c.offset_bottom = o[3]
	_pin_snapshot.clear()
