extends Node

## Trên điện thoại (hoặc đang bật màn dọc): mọi nút ✕ đóng to gấp đôi cho dễ bấm (user chốt 2026-12-10). Nút NỔI đè lên góc
## khung (phóng bằng scale), KHÔNG đổi cỡ trong bố cục nên khung / thanh tiêu đề giữ nguyên. Mép dưới + mép phải
## đứng yên, nút nở LÊN và sang TRÁI: không che nội dung bên dưới.
## Không nâng z_index: nút của cửa sổ phía sau sẽ lòi lên trên cửa sổ đang mở.
## Không sửa từng popup: nghe mọi nút mới thêm vào cây + đi lại cả cây khi đổi màn / đổi hướng.
## Nút ✕ mang nghĩa XOÁ (tooltip "Xóa…") không đụng. GameUiBoot gắn 1 node này lúc mở game.

const FACTOR := 2.0
const META := &"phone_close_bump"
const STYLES: Array[StringName] = [&"normal", &"hover", &"pressed"]
const CLOSE_TEXTS: Array[String] = ["✕", "✖", "×", "X"]

var _on := false

func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	get_tree().scene_changed.connect(_sync_all)
	HudLayout.add_listener(_sync_all)
	_sync_all.call_deferred()

func _exit_tree() -> void:
	HudLayout.remove_listener(_sync_all)

static func wanted() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios") or GameSettings.portrait()

static func is_close_button(b: BaseButton) -> bool:
	if b.tooltip_text.begins_with("Xóa") or b.tooltip_text.begins_with("Xoá"):
		return false
	if b is Button:
		return (b as Button).theme_type_variation == GameUi.CLOSE or CLOSE_TEXTS.has((b as Button).text.strip_edges())
	return b is TextureButton and (b.name == &"CloseButton" or b.tooltip_text == "Đóng")

func _on_node_added(n: Node) -> void:
	if _on and n is BaseButton:
		_bump_later.call_deferred(n)   ## chờ code dựng nút đặt xong chữ / cỡ

func _bump_later(n: Variant) -> void:   ## Variant: nút có thể đã bị xoá trước lượt gọi trễ
	if is_instance_valid(n) and (n as Node).is_inside_tree() and _on:
		_apply(n as BaseButton, true)

func _sync_all() -> void:
	_on = wanted()
	for n in get_tree().root.find_children("*", "BaseButton", true, false):
		_apply(n as BaseButton, _on)

static func _apply(b: BaseButton, on: bool) -> void:
	if on == b.has_meta(META) or (on and not is_close_button(b)):
		return
	var parent := b.get_parent()
	var refloat := _float.bind(b)
	if not on:
		var old: Dictionary = b.get_meta(META)
		b.remove_meta(META)
		b.resized.disconnect(refloat)
		if parent is Container and (parent as Container).sort_children.is_connected(refloat):
			(parent as Container).sort_children.disconnect(refloat)
		b.scale = Vector2.ONE
		b.pivot_offset = Vector2.ZERO
		for st in old.styled:
			b.remove_theme_stylebox_override(st)
		return
	var styled: Array[StringName] = []
	## Nút ✕ chuẩn không có nền: đè lên viền khung thì thêm nền cho rõ
	if b.theme_type_variation == GameUi.CLOSE:
		for st in STYLES:
			if not b.has_theme_stylebox_override(st):
				b.add_theme_stylebox_override(st, GameUi.box(GameUi.BG, GameUi.BORDER_ACTIVE, 8, 1, 0))
				styled.append(st)
	b.set_meta(META, {"styled": styled})
	b.resized.connect(refloat)
	if parent is Container:   ## Container xếp lại con thì trả scale về 1 -> phóng lại
		(parent as Container).sort_children.connect(refloat)
	_float(b)
	refloat.call_deferred()

static func _float(b: Variant) -> void:
	if not is_instance_valid(b) or not (b as BaseButton).is_inside_tree() or not (b as BaseButton).has_meta(META):
		return
	var c := b as BaseButton
	## Nút sát mép trên màn hình: hạ bớt tâm phóng để không lòi ra ngoài
	var top := c.get_global_rect().position.y
	c.pivot_offset = Vector2(c.size.x, clampf(top / (FACTOR - 1.0), 0.0, c.size.y))
	c.scale = Vector2(FACTOR, FACTOR)
