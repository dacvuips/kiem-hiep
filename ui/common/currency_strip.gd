extends HBoxContainer
class_name CurrencyStrip

## Dải tiền tệ (Lượng / Xu / Kim Nguyên Bảo) đặt ngay DƯỚI mọi khung Hành trang — 1 chỗ dùng chung cho Hub,
## Giao Dịch, Bày Bán... Bản offline chỉ hiện Lượng (Xu/KNB là tiền online).
## Tự cập nhật khi SaveManager.profile_changed và mỗi 0,5 giây lúc đang hiện (chỉ gán text khi số đổi → rẻ).
## Nút "+" mở Tiền Trang (Lượng, KNB) / Kỳ Trân Các (Xu).

const TEX_GOLD := preload("res://assets/ui/bo_icon_nhan_vat/tai_nguyen/dong_tien_vang_va_nut_cong.png")
const TEX_XU := preload("res://assets/ui/bo_icon_nhan_vat/tai_nguyen/xu_vang_va_nut_cong.png")
const TEX_JADE := preload("res://assets/ui/bo_icon_nhan_vat/tai_nguyen/ngoc_xanh_va_nut_cong.png")
const FONT := preload("res://assets/fonts/BeVietnamPro-Regular.ttf")
const PILL_SIZE := Vector2(140, 40)

## Trả về PlayerProfile hiện tại (cửa sổ có thể đổi profile khi nhận bản mới từ server).
var _get_profile: Callable
## Gọi sau khi nạp/mua xong ở Tiền Trang / Kỳ Trân Các (để cửa sổ chủ vẽ lại túi).
var on_changed: Callable

var _gold_lbl: Label
var _xu_lbl: Label
var _jade_lbl: Label
var _xu_pill: Control
var _jade_pill: Control
var _last := [-1, -1, -1]

var _k := 1.0

## scale < 1 cho khung hẹp (Giao Dịch / Bày Bán): 0.72 → 3 ô ≈ 320px.
func _init(get_profile: Callable = Callable(), changed: Callable = Callable(), scale_k := 1.0, with_plus := true) -> void:
	_k = scale_k
	_get_profile = get_profile
	on_changed = changed
	alignment = BoxContainer.ALIGNMENT_BEGIN
	add_theme_constant_override("separation", roundi(8 * _k))
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var gold := _make_pill(TEX_GOLD, with_plus, _open_tien_trang)
	_gold_lbl = gold[1]
	var xu := _make_pill(TEX_XU, with_plus, _open_ky_tran_cac)
	_xu_pill = xu[0]
	_xu_lbl = xu[1]
	var jade := _make_pill(TEX_JADE, with_plus, _open_tien_trang)
	_jade_pill = jade[0]
	_jade_lbl = jade[1]

func _ready() -> void:
	var online := GameModeManager == null or not GameModeManager.is_offline()
	_xu_pill.visible = online
	_jade_pill.visible = online
	if SaveManager != null and SaveManager.has_signal("profile_changed"):
		SaveManager.profile_changed.connect(func(_p: Variant) -> void: refresh())
	var t := Timer.new()
	t.wait_time = 0.5
	t.autostart = true
	t.timeout.connect(func() -> void:
		if is_visible_in_tree():
			refresh())
	add_child(t)
	visibility_changed.connect(refresh)
	refresh()

func refresh() -> void:
	var p := _profile()
	if p == null:
		return
	var vals := [p.gold, p.xu, maxi(p.jade, 0)]
	if vals == _last:
		return
	_last = vals
	## Lượng ghi kiểu rương ("2533 vạn 9485", không chữ "lượng"); Xu / KNB giữ số chấm nghìn.
	_set_pill(_gold_lbl, InventoryPopup.format_money(vals[0]))
	_set_pill(_xu_lbl, _fmt(vals[1]))
	_set_pill(_jade_lbl, _fmt(vals[2]))

func _set_pill(lbl: Label, text: String) -> void:
	(lbl.get_parent() as Pill).set_value(text)

## Đang hiện số gì ở ô Lượng (kiểm thử / chỗ khác đọc).
func gold_text() -> String:
	return _gold_lbl.text

func _profile() -> PlayerProfile:
	if _get_profile.is_valid():
		var p: Variant = _get_profile.call()
		if p is PlayerProfile:
			return p
	return GameManager.local_profile if GameManager != null else null

func _make_pill(tex: Texture2D, with_plus: bool, on_plus: Callable) -> Array:
	var pill := Pill.new(tex, _k, with_plus)
	add_child(pill)
	if with_plus:
		pill.plus.pressed.connect(on_plus)
	return [pill, pill.label]

## 1 ô tiền CO GIÃN theo số: ảnh khung cắt 3 phần — đầu trái (biểu tượng) và đầu phải (nút +) giữ đúng tỉ lệ, phần giữa kéo dài
## theo chiều rộng chữ (tối thiểu như ô cũ 140 × 40). Số dài (VD "2533 vạn 9485") không bị cắt mà ô tự nở ra.
class Pill extends Control:
	## Mốc cắt trên ảnh gốc 215 × 61: [0, LEFT) = biểu tượng, [RIGHT, hết) = nút +, giữa = nền trơn kéo dài được.
	const SRC_LEFT := 58.0
	const SRC_RIGHT := 158.0
	const MIN_MID := 68.0       ## bề rộng phần giữa tối thiểu (đơn vị ô chuẩn k = 1) — bằng ô cũ
	const PAD := 8.0
	var tex: Texture2D
	var k := 1.0
	var label: Label
	var plus: Button
	var _ends := false

	func _init(t: Texture2D, scale_k: float, with_plus: bool) -> void:
		tex = t
		k = scale_k
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		label = Label.new()
		var ls := LabelSettings.new()
		ls.font = CurrencyStrip.FONT
		ls.font_size = maxi(10, roundi(13 * k))
		ls.font_color = Color.WHITE
		ls.outline_size = 3
		ls.outline_color = Color(0, 0, 0, 0.85)
		label.label_settings = ls
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.text = "0"
		add_child(label)
		if with_plus:
			plus = Button.new()
			plus.flat = true
			plus.focus_mode = Control.FOCUS_NONE
			plus.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			add_child(plus)
		_relayout()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			_place_children()

	## Chiều cao ô và bề rộng 2 đầu (theo tỉ lệ ảnh).
	func _h() -> float:
		return roundf(CurrencyStrip.PILL_SIZE.y * k)

	func _s() -> float:
		return _h() / float(tex.get_height())

	func _left_w() -> float:
		return roundf(SRC_LEFT * _s())

	func _right_w() -> float:
		return roundf((tex.get_width() - SRC_RIGHT) * _s())

	## Đổi số: gán chữ rồi nở / co bề rộng tối thiểu theo chữ (HBox cha tự xếp lại).
	func set_value(text: String) -> void:
		label.text = text
		_relayout()

	func _relayout() -> void:
		var ls := label.label_settings
		var text_w := ls.font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, ls.font_size).x + ls.outline_size * 2
		var mid := maxf(MIN_MID * k, ceilf(text_w + PAD * k))
		custom_minimum_size = Vector2(_left_w() + mid + _right_w(), _h())
		_place_children()

	func _place_children() -> void:
		var lw := _left_w()
		var rw := _right_w()
		label.position = Vector2(lw, 0)
		label.size = Vector2(maxf(0.0, size.x - lw - rw), size.y)
		if plus != null:
			plus.position = Vector2(size.x - rw, 0)
			plus.size = Vector2(rw, size.y)
		queue_redraw()

	func _draw() -> void:
		if tex == null:
			return
		var th := float(tex.get_height())
		var tw := float(tex.get_width())
		var lw := _left_w()
		var rw := _right_w()
		var h := size.y
		draw_texture_rect_region(tex, Rect2(0, 0, lw, h), Rect2(0, 0, SRC_LEFT, th))
		draw_texture_rect_region(tex, Rect2(lw, 0, maxf(0.0, size.x - lw - rw), h), Rect2(SRC_LEFT, 0, SRC_RIGHT - SRC_LEFT, th))
		draw_texture_rect_region(tex, Rect2(size.x - rw, 0, rw, h), Rect2(SRC_RIGHT, 0, tw - SRC_RIGHT, th))

func _after_shop() -> void:
	_last = [-1, -1, -1]
	refresh()
	if on_changed.is_valid():
		on_changed.call()

func _open_tien_trang() -> void:
	TienTrangWindow.open(_host(), _after_shop, _profile())

func _open_ky_tran_cac() -> void:
	KyTranCacWindow.open(_host(), _after_shop, _profile())

func _host() -> Node:
	var scene := get_tree().current_scene
	return scene if scene != null else get_tree().root

static func _fmt(value: int) -> String:
	var digits := str(absi(value))
	var result := ""
	while digits.length() > 3:
		result = "." + digits.substr(digits.length() - 3) + result
		digits = digits.substr(0, digits.length() - 3)
	return ("-" if value < 0 else "") + digits + result
