extends Node

## Cả màn NGANG lẫn DỌC (Hub, map chơi, popup — trừ màn trước game, xem _want): mọi chữ trên giao diện to thêm BUMP px
## (user chốt 2026-12-08: dọc rồi ngang "chữ to lên tầm 2px"). Không sửa từng màn: nghe mọi Control mới thêm vào cây + đi lại
## cả cây mỗi lần đổi màn / đổi hướng. Cỡ chữ đang dùng (kể cả lấy từ theme) + BUMP ghi thành override; meta META giữ
## override cũ để trả lại khi sang màn trước game.
## Chữ trong thế giới (số sát thương, tên trên đầu — Control nằm dưới Node2D) không đụng. Code nào tự đặt lại cỡ chữ sau đó
## thì chữ đó mất phần cộng thêm (không cộng 2 lần).
## GameUiBoot gắn 1 node này lúc mở game.

const BUMP := 2
const META := &"portrait_font_bump"
## Tên cỡ chữ trong theme theo loại Control (RichTextLabel có nhiều kiểu chữ).
const RICH_KEYS: Array[StringName] = [&"normal_font_size", &"bold_font_size", &"italics_font_size", &"bold_italics_font_size", &"mono_font_size"]
const PLAIN_KEYS: Array[StringName] = [&"font_size"]

var _on := false

func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	get_tree().scene_changed.connect(_sync_all)
	HudLayout.add_listener(_sync_all)
	_sync_all.call_deferred()

func _exit_tree() -> void:
	HudLayout.remove_listener(_sync_all)

func _on_node_added(n: Node) -> void:
	if _on and n is Control:
		## chờ code dựng nút đặt xong cỡ chữ riêng rồi mới cộng
		_bump_later.call_deferred(n)

func _bump_later(n: Variant) -> void:   ## Variant: nút có thể đã bị xoá trước lượt gọi trễ
	if is_instance_valid(n) and (n as Node).is_inside_tree() and _on:
		_apply(n as Control, true)

## Màn trước game (chọn chế độ / đăng nhập / chọn server…) dựng chữ theo ảnh mẫu, ô đặt cứng -> không cộng thêm
## (chữ to thêm thì đè nhau, VD "Lưu tài khoản" chạm "Đăng ký").
func _want() -> bool:
	var scene := get_tree().current_scene
	return scene != null and not GameUi.is_pregame_scene(scene)

## Đổi ngang <-> dọc (HudLayout báo) / đổi màn / mở game: đi cả cây.
func _sync_all() -> void:
	var on := _want()
	if on == _on and not on:
		return
	_on = on
	for n in get_tree().root.find_children("*", "Control", true, false):
		_apply(n as Control, on)

static func _keys(c: Control) -> Array[StringName]:
	if c is RichTextLabel:
		return RICH_KEYS
	if c is Label or c is BaseButton or c is LineEdit or c is TextEdit or c is ItemList or c is Tree or c is TabBar or c is SpinBox:
		return PLAIN_KEYS
	return []

## Chữ nằm trong thế giới (cha / ông là Node2D / Node3D) thì bỏ qua.
static func _in_world(c: Control) -> bool:
	var p := c.get_parent()
	while p != null:
		if p is Node2D or p is Node3D:
			return true
		if p is CanvasLayer or p is Window:
			return false
		p = p.get_parent()
	return false

static func _apply(c: Control, on: bool) -> void:
	var keys := _keys(c)
	if keys.is_empty():
		return
	if on:
		if c.has_meta(META) or _in_world(c):
			return
		var old := {}
		for k in keys:
			var had := c.has_theme_font_size_override(k)
			old[k] = [had, c.get_theme_font_size(k) if had else 0]
			c.add_theme_font_size_override(k, c.get_theme_font_size(k) + BUMP)
		c.set_meta(META, old)
	elif c.has_meta(META):
		var old: Dictionary = c.get_meta(META)
		for k in old:
			var rec: Array = old[k]
			if rec[0]:
				c.add_theme_font_size_override(k, int(rec[1]))
			else:
				c.remove_theme_font_size_override(k)
		c.remove_meta(META)
