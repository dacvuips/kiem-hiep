extends CanvasLayer
class_name ItemUsageGuidePopup
## Khung "CÁCH DÙNG" của 1 vật phẩm không phải trang bị — mở từ nút "Cách dùng" trong ItemDetailPopup, nằm ĐÈ lên khung chi tiết
## (đóng khung này thì khung chi tiết vẫn còn). Nội dung: ItemUsageGuide.build (công năng, cách dùng, kết hợp, nguồn, lưu ý).
## Khung / nút / ✕ lấy từ GameUi. Bấm ra ngoài hoặc ✕ / "Đã hiểu" để tắt.

const TouchScrollHelperScript = preload("res://ui/common/touch_scroll_helper.gd")
const WIDTH := 460.0
const BODY_MAX_HEIGHT := 420.0

var _item: ItemInstance
var body: RichTextLabel

static func open(parent: Node, item: ItemInstance) -> ItemUsageGuidePopup:
	var p := ItemUsageGuidePopup.new()
	p._item = item
	parent.add_child(p)
	return p

func _ready() -> void:
	layer = 62   ## trên ItemDetailPopup (61)
	add_to_group(UiPopups.GROUP)
	process_mode = Node.PROCESS_MODE_ALWAYS
	GameUi.apply()

	var dim := ColorRect.new()
	dim.color = GameUi.DIM
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			queue_free())
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var card := GameUi.panel(GameUi.WINDOW)
	center.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	box.add_child(head)
	if _item != null and _item.get_icon() != null:
		var icon := TextureRect.new()
		icon.texture = _item.get_icon()
		icon.custom_minimum_size = Vector2(40, 40)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		head.add_child(icon)
	var titles := VBoxContainer.new()
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_theme_constant_override("separation", 0)
	head.add_child(titles)
	titles.add_child(GameUi.title("Cách dùng"))
	var item_name := str(_item.get_base().get("name", "?")) if _item != null else ""
	var sub := GameUi.subtitle(item_name)
	sub.add_theme_color_override("font_color", Color.html(ItemText.name_color_of(_item)) if _item != null else GameUi.SUBTITLE)
	titles.add_child(sub)
	var close := GameUi.close_button()
	close.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	close.pressed.connect(queue_free)
	head.add_child(close)

	var frame := GameUi.panel(GameUi.SECTION)
	box.add_child(frame)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(WIDTH, 80)
	frame.add_child(scroll)
	body = RichTextLabel.new()
	body.bbcode_enabled = true
	body.fit_content = true
	body.scroll_active = false
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_font_size_override("normal_font_size", GameUi.FONT_TEXT)
	body.add_theme_font_size_override("bold_font_size", GameUi.FONT_TEXT + 1)
	body.text = ItemUsageGuide.build(_item)
	scroll.add_child(body)

	var ok := GameUi.button("Đã hiểu", GameUi.PRIMARY)
	ok.custom_minimum_size = Vector2(140, GameUi.PRIMARY_HEIGHT)
	ok.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ok.pressed.connect(queue_free)
	box.add_child(ok)

	## Cao vừa nội dung, dài quá thì cuộn; màn thấp (điện thoại ngang) thì thu theo khung nhìn.
	await get_tree().process_frame
	if not is_instance_valid(body):
		return
	var max_h := minf(BODY_MAX_HEIGHT, get_viewport().get_visible_rect().size.y - 200.0)
	scroll.custom_minimum_size.y = clampf(body.get_content_height() + 8.0, 80.0, maxf(max_h, 120.0))
	TouchScrollHelperScript.attach(scroll, card)
