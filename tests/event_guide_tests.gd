extends Node
## Kiểm thử nút "?" hướng dẫn sự kiện (EventGuide) trong cửa sổ Sự Kiện: mọi sự kiện ngày đủ 4 mục, mọi thẻ (ngày + năm) có nút ?,
## bấm ? mở khung hướng dẫn. Chạy: Godot --headless res://tests/event_guide_tests.tscn (KIEMHIEP_NO_SAVE=1).

var _pass := 0
var _fail := 0

func _ready() -> void:
	_test_data_complete()
	await _test_buttons()
	print("RESULT event_guide_tests: %d pass, %d fail" % [_pass, _fail])
	get_tree().quit(0 if _fail == 0 else 1)

func _check(ok: bool, msg: String) -> void:
	if ok:
		_pass += 1
	else:
		_fail += 1
		print("FAIL ", msg)

func _test_data_complete() -> void:
	_check(not EventGuide.data().is_empty(), "đọc được event_guides.json")
	for ev in EventScheduleWindow.EVENTS_DATA:
		var id := str(ev["id"])
		var g := EventGuide.guide_of(id)
		for s in EventGuide.SECTIONS:
			_check(not (g.get(s[0], []) as Array).is_empty(), "%s thiếu mục %s" % [id, s[0]])
	var sg := EventGuide.guide_of(EventGuide.SEASONAL_KEY)
	for k in ["conditions", "rules", "how"]:
		_check(not (sg.get(k, []) as Array).is_empty(), "_seasonal thiếu mục %s" % k)
	## khoá thừa (sự kiện đã bỏ) -> nhắc xoá
	var ids := EventScheduleWindow.EVENTS_DATA.map(func(e: Dictionary) -> String: return str(e["id"]))
	for k in EventGuide.data():
		if not str(k).begins_with("_"):
			_check(k in ids, "event_guides.json có khoá thừa %s" % k)

func _help_buttons(root: Node) -> Array:
	var out: Array = []
	for n in root.find_children("*", "Button", true, false):
		if (n as Button).text == "?":
			out.append(n)
	return out

func _guide_windows() -> Array:
	return get_tree().get_nodes_in_group("social_windows").filter(func(w: Node) -> bool:
		return w is SocialWindow and (w as SocialWindow).kind == &"event_guide" and not w.is_queued_for_deletion())

func _close_guides() -> void:
	for w in _guide_windows():
		(w as SocialWindow).close_requested.emit()
	await get_tree().process_frame
	await get_tree().process_frame

func _test_buttons() -> void:
	var win := EventScheduleWindow.open(self)
	await get_tree().process_frame
	await get_tree().process_frame
	var btns := _help_buttons(win)
	_check(btns.size() == EventScheduleWindow.EVENTS_DATA.size(), "tab Ngày: %d nút ? / %d sự kiện" % [btns.size(), EventScheduleWindow.EVENTS_DATA.size()])
	if not btns.is_empty():
		(btns[0] as Button).pressed.emit()
		await get_tree().process_frame
		var gw := _guide_windows()
		_check(gw.size() == 1, "bấm ? mở 1 khung hướng dẫn (có %d)" % gw.size())
		if gw.size() == 1:
			var texts := (gw[0] as Node).find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
			var joined := "\n".join(texts)
			for s in EventGuide.SECTIONS:
				_check(joined.contains(str(s[1])), "khung có mục %s" % s[1])
		await _close_guides()

	win._select_main(1)
	await get_tree().process_frame
	await get_tree().process_frame
	var rows := SeasonalEvents.sorted_events(SeasonalEvents.now_unix())
	var ybtns := _help_buttons(win)
	_check(rows.size() > 0 and ybtns.size() == rows.size(), "tab Năm: %d nút ? / %d sự kiện" % [ybtns.size(), rows.size()])
	if not ybtns.is_empty():
		(ybtns[0] as Button).pressed.emit()
		await get_tree().process_frame
		var gw2 := _guide_windows()
		_check(gw2.size() == 1, "tab Năm: bấm ? mở khung hướng dẫn")
		if gw2.size() == 1:
			var joined2 := "\n".join((gw2[0] as Node).find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text))
			_check(joined2.contains("Điều kiện tham gia") and joined2.contains("Công thức ép"), "tab Năm: khung có Điều kiện + Công thức ép")
		await _close_guides()
