class_name EventGuide
## Nút "?" của mỗi sự kiện trong cửa sổ Sự Kiện + khung hướng dẫn: Điều kiện / Quy tắc / Cách chơi / Phần thưởng.
## Nội dung viết tay ở data/events/event_guides.json (khoá = id sự kiện; "_seasonal" = phần chung của Sự kiện Năm,
## chèn vào đầu SeasonalEventUi.open_guide). Sửa luật / thưởng của sự kiện thì sửa file đó cho khớp.

const DATA_PATH := "res://data/events/event_guides.json"
const SEASONAL_KEY := "_seasonal"
## Thứ tự + tiêu đề các mục trong khung.
const SECTIONS := [
	["conditions", "🎯 Điều kiện tham gia"],
	["rules", "📜 Quy tắc"],
	["how", "🕹️ Cách chơi"],
	["rewards", "🎁 Phần thưởng"],
]

static var _data: Dictionary = {}

static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_data = parsed
	return _data

## Hướng dẫn của 1 sự kiện ({} nếu chưa viết).
static func guide_of(event_id: String) -> Dictionary:
	var g: Variant = data().get(event_id, {})
	return g if g is Dictionary else {}

## Nút "?" tròn nhỏ (khung GameUi) — bấm gọi `on_press`.
static func help_button(on_press: Callable) -> Button:
	var b := GameUi.button("?", GameUi.BUTTON)
	b.custom_minimum_size = Vector2(30, 30)
	b.add_theme_font_size_override("font_size", 16)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.tooltip_text = TranslationServer.translate("Hướng dẫn chơi")
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(on_press)
	return b

## Thêm các mục Điều kiện / Quy tắc / Cách chơi / Phần thưởng của `g` vào `box`.
static func add_sections(box: Container, g: Dictionary) -> void:
	for s in SECTIONS:
		var lines: Array = g.get(s[0], [])
		if lines.is_empty():
			continue
		var sec := SocialUi.info_box(s[1]) if s[0] == "rewards" else SocialUi.section(s[1])
		var v: VBoxContainer = sec[1]
		var color := Color(0.75, 0.95, 0.85) if s[0] == "rewards" else SocialUi.TEXT
		for line in lines:
			var l := SocialUi.label("• " + TranslationServer.translate(str(line)), color, 13)
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.custom_minimum_size.x = 1
			v.add_child(l)
		box.add_child(sec[0])

## Khung hướng dẫn 1 sự kiện ngày (event = 1 phần tử EventScheduleWindow.EVENTS_DATA).
static func open(host: Node, event: Dictionary) -> SocialWindow:
	var win := SocialWindow.new("Hướng dẫn — %s" % str(event.get("title", "")), str(event.get("category_name", "")), 640.0)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(1, 460)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	win.body.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.custom_minimum_size.x = 1
	box.add_theme_constant_override("separation", 8)
	scroll.add_child(box)

	var times: Array = event.get("times", [])
	var times_text := "Mở cả ngày" if "all_day" in times else ", ".join(times)
	box.add_child(SocialUi.kv("⏰ Khung giờ:", times_text, GameUi.GOLD))
	box.add_child(SocialUi.kv("📍 Địa điểm:", str(event.get("location", "")), SocialUi.SUBTITLE))
	var desc := SocialUi.label(str(event.get("desc", "")), SocialUi.SUBTITLE, 12)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size.x = 1
	box.add_child(desc)

	var g := guide_of(str(event.get("id", "")))
	if g.is_empty():   ## chưa viết hướng dẫn riêng: dùng yêu cầu / thưởng tóm tắt trên thẻ
		g = {"conditions": [str(event.get("level_req", ""))], "rewards": [str(event.get("rewards", ""))]}
	add_sections(box, g)

	var btn_row := win.add_button_row()
	var close := SocialUi.stone_button("Đã hiểu")
	close.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close.pressed.connect(func() -> void: win.close_requested.emit())
	btn_row.add_child(close)
	return SocialWindow.present(host, win, &"event_guide") as SocialWindow
