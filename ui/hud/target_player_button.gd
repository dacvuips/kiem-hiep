extends Button
class_name TargetPlayerButton
## NÚT MỤC TIÊU NGƯỜI CHƠI — nằm phía trên, bên trái mini map (MiniMap tự gắn): [Chân dung][Tên].
## Bấm vào người chơi khác trên map chỉ CHỌN họ (vòng đỏ dưới chân) và hiện nút này; bấm nút mới mở menu tương tác
## (Xem thông tin / Tán gẫu / Tổ đội / Cừu sát ... — PlayerMenu). Bỏ chọn / người đó rời đi thì nút tự ẩn.

const HEIGHT := 46.0
const AVATAR := 38.0
const NAME_WIDTH := 128.0
const GAP := 6.0   ## khoảng hở với nút Cài đặt bên trái mini map

var _player: Node2D
var _target: RemotePlayer
var _face: Control
var _name: Label

func setup(player: Node2D) -> void:
	_player = player
	theme_type_variation = GameUi.BUTTON
	GameUi.apply()
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(AVATAR + NAME_WIDTH + 16.0, HEIGHT)
	size = custom_minimum_size
	tooltip_text = "Bấm để mở menu tương tác với người chơi này"
	visible = false
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 4
	row.offset_right = -6
	add_child(row)
	_face = Control.new()
	_face.custom_minimum_size = Vector2(AVATAR, AVATAR)
	_face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_face.clip_contents = true
	_face.draw.connect(_draw_face)
	row.add_child(_face)
	_name = GameUi.label("", GameUi.TITLE, 13)
	_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_name.clip_text = true
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name.add_theme_color_override("font_outline_color", Color.BLACK)
	_name.add_theme_constant_override("outline_size", 3)
	row.add_child(_name)
	pressed.connect(_on_pressed)

## Mục tiêu đang chọn nếu là người chơi khác còn hợp lệ; không thì null. Đọc thẳng biến (không gọi get_selected_target
## để khỏi tự bỏ chọn ngoài ý muốn).
func _current_target() -> RemotePlayer:
	if _player == null or not is_instance_valid(_player):
		return null
	var t: Variant = _player.get("selected_target")
	if t == null or not is_instance_valid(t) or not (t is RemotePlayer):
		return null
	var rp := t as RemotePlayer
	return rp if rp.is_inside_tree() else null

func _process(_delta: float) -> void:
	var t := _current_target()
	if t != _target:
		_target = t
		visible = t != null
		if t == null and PlayerMenu.current != null and is_instance_valid(PlayerMenu.current) and PlayerMenu.current.from_button:
			PlayerMenu.close_current()
	if _target == null:
		return
	var n := _target.display_name
	if _name.text != n:
		_name.text = n
	_face.queue_redraw()   ## chân dung theo frame đang hiện (đổi trang bị / ngựa / hướng)

func _draw_face() -> void:
	var r := Rect2(Vector2.ZERO, _face.size)
	_face.draw_rect(r, Color(0, 0, 0, 0.45))
	if _target != null and is_instance_valid(_target) and _target.avatar != null:
		_target.avatar.draw_portrait(_face, r.grow(-1.0))
	_face.draw_rect(r, GameUi.TITLE.darkened(0.35), false, 1.0)

func _on_pressed() -> void:
	var t := _current_target()
	if t == null:
		return
	if PlayerMenu.current != null and is_instance_valid(PlayerMenu.current) and PlayerMenu.current.from_button:
		PlayerMenu.close_current()   ## bấm lại = đóng menu
		return
	## Menu mở ngay dưới nút, canh mép phải nút (sát mini map).
	var rect := get_global_transform() * Rect2(Vector2.ZERO, size)   ## tính cả tỉ lệ HUD của mini map
	var m := PlayerMenu.open(_player, t, Vector2(rect.position.x - 12.0, rect.end.y + 26.0))
	if m != null:
		m.from_button = true
