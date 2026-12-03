extends CanvasLayer
class_name RenderModeChooser
## Vừa tạo nhân vật, lần đầu vào map: 2 thẻ lớn giữa màn hình "2D" / "3D" cho người chơi chọn cách hiển thị map đánh quái.
## Bấm thẻ nào là áp dụng ngay (GameSettings.finish_render_choice -> World3DView.sync) rồi đóng. Muốn đổi lại thì vào Cài đặt.
## Offline thì dừng game trong lúc chọn; online không dừng (server vẫn chạy, chỉ là bảng che màn hình vài giây).

signal chosen(on_3d: bool)

const CARD_SIZE := Vector2(280, 300)

var _paused_by_me := false

static func open(host: Node) -> RenderModeChooser:
	var c := RenderModeChooser.new()
	host.add_child(c)
	return c

func _ready() -> void:
	layer = 130   ## trên HUD và trên lớp Hướng dẫn tân thủ (125)
	process_mode = Node.PROCESS_MODE_ALWAYS
	if GameModeManager.is_offline() and not get_tree().paused:
		get_tree().paused = true
		_paused_by_me = true

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 18)
	center.add_child(col)

	var title := GameUi.label("Chọn chế độ hiển thị", GameUi.TITLE, 28, HORIZONTAL_ALIGNMENT_CENTER)
	title.add_theme_color_override("font_outline_color", Color.BLACK)
	title.add_theme_constant_override("outline_size", 6)
	col.add_child(title)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 40)
	col.add_child(row)
	row.add_child(_card("2D", "Cổ điển như bản gốc\nNhẹ máy, nhìn từ trên xuống", false))
	row.add_child(_card("3D", "Góc nhìn nghiêng, xoay được camera\n(thử nghiệm)", true))

	var note := GameUi.label("Có thể đổi lại bất cứ lúc nào trong Cài đặt.", GameUi.SUBTITLE, 15, HORIZONTAL_ALIGNMENT_CENTER)
	col.add_child(note)

func _card(big: String, desc: String, on_3d: bool) -> Button:
	var b := Button.new()
	b.custom_minimum_size = CARD_SIZE
	b.focus_mode = Control.FOCUS_NONE
	var normal := GameUi.box(Color(0.05, 0.08, 0.07, 0.95), GameUi.BORDER_LIGHT, 14, 3, 12)
	var hover := GameUi.box(GameUi.ACTIVE_BG, GameUi.BORDER_ACTIVE, 14, 4, 12)
	for st in ["normal", "focus"]:
		b.add_theme_stylebox_override(st, normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)

	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 14)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(box)

	var big_l := GameUi.label(big, GameUi.GOLD, 96, HORIZONTAL_ALIGNMENT_CENTER)
	big_l.add_theme_color_override("font_outline_color", Color.BLACK)
	big_l.add_theme_constant_override("outline_size", 10)
	big_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(big_l)

	var desc_l := GameUi.label(desc, GameUi.TEXT, 16, HORIZONTAL_ALIGNMENT_CENTER)
	desc_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_l.custom_minimum_size.x = CARD_SIZE.x - 30
	desc_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(desc_l)

	b.pressed.connect(_pick.bind(on_3d))
	return b

func _pick(on_3d: bool) -> void:
	GameSettings.finish_render_choice(on_3d)
	if _paused_by_me:
		_paused_by_me = false
		get_tree().paused = false
	chosen.emit(on_3d)
	queue_free()

func _exit_tree() -> void:
	if _paused_by_me and is_inside_tree() and get_tree().paused:
		get_tree().paused = false
