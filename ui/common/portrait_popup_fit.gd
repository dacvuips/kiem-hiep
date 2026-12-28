extends Node

## Màn DỌC: popup dựng cho khung ngang 1280x720 (túi đồ, nhân vật, bảng skill, Cài đặt, mọi SocialWindow...) rộng hơn màn
## 720 -> thu nhỏ đều cho vừa màn và đặt giữa. Không sửa từng popup: nghe mọi CanvasLayer mới thêm vào cảnh, chờ khung xếp
## xong rồi đo. Quay lại màn ngang thì trả cỡ cũ. Lớp HUD chính ("UI") không đụng — HUD có bố cục dọc riêng.
## Màn NGANG cũng chạy nhưng chỉ cứu cửa sổ rộng / cao hơn màn (cho chữ dài xuống dòng, vẫn tràn thì thu) — xem _walk.
## GameUiBoot gắn 1 node này lúc mở game.

const MARGIN := 8.0
const MAX_DEPTH := 4
const META_FIT := &"portrait_fit"
const META_WRAP := &"portrait_wrap"
const WRAP_MIN_W := 360.0   ## chữ 1 dòng rộng hơn số này mới cho xuống dòng (tên / số ngắn giữ nguyên)

func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	get_tree().root.size_changed.connect(_refit_all.call_deferred)
	HudLayout.add_listener(_refit_all_deferred)

func _exit_tree() -> void:
	HudLayout.remove_listener(_refit_all_deferred)

func _refit_all_deferred() -> void:
	_refit_all.call_deferred()

func _on_node_added(n: Node) -> void:
	if n is CanvasLayer and n.name != &"UI":
		_fit_layer_later(n as CanvasLayer)

## Chờ 2 khung: DraggableWindow đặt vị trí / container tính cỡ xong mới đo.
func _fit_layer_later(layer: CanvasLayer) -> void:
	for i in 2:
		await get_tree().process_frame
		if not is_instance_valid(layer) or not layer.is_inside_tree():
			return
	fit_layer(layer)

func _refit_all() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	for layer in scene.find_children("*", "CanvasLayer", true, false):
		if layer.name != &"UI":
			fit_layer(layer as CanvasLayer)

static func fit_layer(layer: CanvasLayer) -> void:
	if layer == null or not layer.visible or layer.name.begins_with("PlayerNoticeLayer"):
		return   ## thông báo nổi tự đặt chỗ (Player._place_notice_box), không phải popup để kéo ra giữa màn
	var vp := layer.get_viewport().get_visible_rect().size
	var on := GameSettings.portrait()
	for c in layer.get_children():
		if c is Control:
			_walk(c as Control, vp, on, 0)

## Label 1 dòng rộng hơn min_w -> tự xuống dòng (meta đánh dấu chữ đã đổi).
static func _wrap_long_labels(root: Node, min_w: float) -> int:
	var count := 0
	## Thanh tiêu đề (SocialWindow.header_panel) không cấp bề ngang cho chữ: xuống dòng thì tiêu đề thành từng chữ dọc.
	var header: Variant = root.get("header_panel")
	for n in root.find_children("*", "Label", true, false):
		var l := n as Label
		if l.autowrap_mode != TextServer.AUTOWRAP_OFF or not l.is_visible_in_tree():
			continue
		if header is Node and (header as Node).is_ancestor_of(l):
			continue
		if l.get_combined_minimum_size().x <= min_w:
			continue
		l.set_meta(META_WRAP, true)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		count += 1
		## Trong hàng ngang, label xuống dòng không có bề ngang tối thiểu -> phải giãn ra chiếm chỗ trống
		if l.get_parent() is HBoxContainer:
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			## Cả chuỗi hàng cha cũng phải giãn + chữ có bề ngang tối thiểu, không thì chỉ còn ~0 px -> chữ rớt từng ký tự một dòng
			## (VD "Nhóm: chưa có (tối đa N người...)" ở cửa sổ Lập Nhóm).
			l.custom_minimum_size.x = maxf(l.custom_minimum_size.x, 140.0)
			var up := l.get_parent() as Control
			while up != null and up != root and up.get_parent() is BoxContainer:
				up.size_flags_horizontal |= Control.SIZE_EXPAND_FILL
				up = up.get_parent() as Control
	return count

static func _measure_next_frame(c: Control) -> void:
	await c.get_tree().process_frame
	if not is_instance_valid(c) or not c.is_inside_tree():
		return
	c.size = Vector2.ZERO   ## co về cỡ tối thiểu mới
	await c.get_tree().process_frame
	if is_instance_valid(c) and c.is_inside_tree():
		_walk(c, c.get_viewport().get_visible_rect().size, GameSettings.portrait(), 0)

static func _recenter(c: Control) -> void:
	if not is_instance_valid(c) or not c.is_inside_tree() or not GameSettings.portrait():
		return
	_walk(c, c.get_viewport().get_visible_rect().size, true, 0)

static func _refit_one(c: Control) -> void:
	if not is_instance_valid(c) or not c.is_inside_tree() or not c.has_meta(META_FIT):
		return
	_walk(c, c.get_viewport().get_visible_rect().size, GameSettings.portrait(), 0)

static func _walk(c: Control, vp: Vector2, on: bool, depth: int) -> void:
	if c.has_meta(META_FIT):
		## Đã thu trước đó: trả cỡ gốc rồi đo lại (đổi ngang <-> dọc, đổi cỡ cửa sổ).
		c.scale = c.get_meta(META_FIT)
		c.remove_meta(META_FIT)
	if not c.visible:
		return
	var full := c.anchor_left <= 0.0 and c.anchor_right >= 1.0 and c.anchor_top <= 0.0 and c.anchor_bottom >= 1.0
	if full:
		if depth < MAX_DEPTH:
			for k in c.get_children():
				if k is Control:
					_walk(k as Control, vp, on, depth + 1)
		return
	## Màn NGANG: chỉ cứu cửa sổ (DraggableWindow) rộng / cao hơn màn — VD chữ to thêm 2 px (PortraitFontBump) làm Công
	## Thành dài quá 1280. Khung vừa màn giữ nguyên chỗ cũ; khung khác (không phải cửa sổ) không đụng.
	## Chữ đã cho xuống dòng (ở dọc) giữ nguyên khi về ngang: bỏ xuống dòng thì khung có thể lại tràn.
	if not on and not (c is DraggableWindow):
		return
	var room := vp - Vector2(MARGIN, MARGIN) * 2.0
	## Cửa sổ dựng cho màn ngang có dòng chữ dài 1 hàng ép khung rộng: cho chữ tự xuống dòng trước, đo lại rồi mới tính thu.
	if c is DraggableWindow and c.get_combined_minimum_size().x * c.scale.x > room.x:
		if _wrap_long_labels(c, WRAP_MIN_W) > 0:
			_measure_next_frame(c)   ## chữ xuống dòng chỉ đo lại được ở khung hình sau
			return
	var sz := c.size * c.scale
	if sz.x <= room.x and sz.y <= room.y:
		if not on:
			return   ## ngang: vừa màn thì để đúng chỗ cửa sổ tự đặt
		## Cửa sổ nổi (DraggableWindow) vừa màn: đặt giữa màn — nội dung nạp sau làm khung cao thêm thì đặt lại.
		if c is DraggableWindow and not c.get("is_docked") and not (c.get_parent() is Container):
			c.global_position = ((vp - sz) * 0.5).round()
			if not c.resized.is_connected(_recenter.bind(c)):
				c.resized.connect(_recenter.bind(c), CONNECT_DEFERRED)
			return
		## Vừa màn nhưng đặt theo toạ độ màn ngang (lọt ra ngoài mép phải / dưới): kéo vào trong.
		if not (c.get_parent() is Container):
			var r := c.get_global_rect()
			var p := r.position.clamp(Vector2(MARGIN, MARGIN), vp - r.size - Vector2(MARGIN, MARGIN))
			if p != r.position:
				c.global_position += p - r.position
		return   ## con nằm trong khung này, không cần đo tiếp
	var k := minf(room.x / maxf(sz.x, 1.0), room.y / maxf(sz.y, 1.0))
	c.set_meta(META_FIT, c.scale)
	## Khung nằm trong CenterContainer (VD bảng Kỹ năng 1200 px): container đã căn GIỮA theo cỡ chưa thu, nên thu quanh TÂM
	## (không thì khung co về góc trên-trái và lệch ra mép trái màn).
	c.pivot_offset = c.size * 0.5 if c.get_parent() is CenterContainer else Vector2.ZERO
	c.scale = c.scale * k
	if not (c.get_parent() is Container):
		## Góc trên-trái làm gốc thu: đặt sao cho khung ĐÃ THU nằm giữa màn.
		c.global_position = ((vp - c.size * c.scale) * 0.5).round()
	## Nội dung nạp sau (tab, danh sách tải mạng) làm khung to ra: đo lại, không thì khung trôi lệch / tràn mép.
	if not c.resized.is_connected(_refit_one.bind(c)):
		c.resized.connect(_refit_one.bind(c), CONNECT_DEFERRED)
