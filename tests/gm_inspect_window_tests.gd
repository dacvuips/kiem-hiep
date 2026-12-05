extends Node
## Kiểm thử cửa sổ GM "Xem Tài Khoản" (GmInspectWindow): dựng đủ 6 trang, online (hồ sơ server gửi) mới có nút Trừ tiền / Xoá / Tháo,
## hồ sơ tạm PUBG và hồ sơ trên máy chỉ xem; nhận gói S_GM "inspect" / "logs" / "done" thì vẽ lại đúng người.
## Chạy: KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/gm_inspect_window_tests.tscn

var _pass := 0
var _fail := 0

func check(name: String, cond: bool, detail: Variant = "") -> void:
	if cond:
		_pass += 1
		print("PASS ", name)
	else:
		_fail += 1
		print("FAIL ", name, "  ", detail)

func _texts(n: Node, out: Array) -> Array:
	if n is Label:
		out.append((n as Label).text)
	elif n is Button:
		out.append((n as Button).text)
	for c in n.get_children():
		_texts(c, out)
	return out

func _has(win: Node, part: String) -> bool:
	return _texts(win, []).any(func(t: String) -> bool: return t.contains(part))

func _settle() -> void:
	await get_tree().process_frame
	await get_tree().process_frame

func _ready() -> void:
	var p := PlayerProfile.new()
	p.id = 731004218
	p.display_name = "XaTit"
	p.level = 120
	p.gold = 123456
	p.xu = 50
	p.jade = 7
	var data := p.to_dict()
	var win := GmInspectWindow.open_data(self, data, {"id": "731004218", "name": "XaTit", "where": "Thế giới", "temp": false})
	await _settle()
	check("online: sửa được", win.can_edit())
	check("trang Thông Tin: có nút Trừ Ngân lượng / Xu / KNB", _has(win, "Trừ Ngân lượng") and _has(win, "Trừ Tiền Xu") and _has(win, "Trừ Kim Nguyên Bảo"))
	for i in GmInspectWindow.PAGE_NAMES.size():
		win._page = i
		win._render()
		await _settle()
		check("dựng trang %s" % GmInspectWindow.PAGE_NAMES[i], win._content.get_child_count() > 0, i)
	## nhật ký về
	NetClient.gm_message.emit({"op": "logs", "id": "731004218", "ok": true, "logs": [
		{"id": 5, "character_id": 731004218, "character_name": "XaTit", "action": "money_take", "reason": "hack tiền", "gm": "HoaNhan",
			"detail": {"field": "gold", "field_name": "Ngân lượng", "amount": 23456, "before": 123456}, "created_at": "2026-12-04T13:06:23.09Z"}]})
	await _settle()
	check("trang Nhật Ký GM: hiện dòng trừ tiền + lý do", _has(win, "Trừ 2 vạn 3456 Ngân lượng") and _has(win, "hack tiền") and _has(win, "HoaNhan"), _texts(win._content, []))
	check("nhật ký: giờ đã đổi sang giờ máy", not GmInspectWindow.local_time("2026-12-04T13:06:23.09Z").contains("T"))
	## server gửi lại hồ sơ mới (sau khi trừ) -> vẽ lại cùng cửa sổ
	p.gold = 100000
	NetClient.gm_message.emit({"op": "inspect", "id": "731004218", "name": "XaTit", "where": "Thế giới", "temp": false, "data": p.to_dict()})
	win._page = GmInspectWindow.Page.INFO
	win._render()
	await _settle()
	check("hồ sơ mới: số lượng cập nhật", win._p.gold == 100000 and _has(win, GmInspectWindow._fmt(100000)))
	NetClient.gm_message.emit({"op": "done", "act": "money", "ok": true, "msg": "Đã trừ 23.456 Ngân lượng"})
	check("kết quả lệnh hiện ở dòng trạng thái", win._status.text.contains("Đã trừ"))
	NetClient.gm_message.emit({"op": "inspect", "id": "999", "name": "Khac", "temp": false, "data": PlayerProfile.new().to_dict()})
	await _settle()
	check("gói inspect người khác không đè cửa sổ đang xem", win._p.gold == 100000)
	## mở lại cho người khác: dùng chung cửa sổ, đổi người
	var q := PlayerProfile.new()
	q.display_name = "NguoiKhac"
	q.gold = 5
	var win2 := GmInspectWindow.open_data(self, q.to_dict(), {"id": "600000001", "name": "NguoiKhac", "temp": true})
	await _settle()
	check("mở người khác: cùng 1 cửa sổ, đã đổi người", win2 == win and win._p.display_name == "NguoiKhac" and win._logs.is_empty())
	check("hồ sơ tạm PUBG: chỉ xem", not win.can_edit() and not _has(win, "Trừ Ngân lượng"))
	win.close_requested.emit()
	await _settle()
	var local := GmInspectWindow.open_profile(self, p, {"id": "1", "name": "Minh"})
	await _settle()
	check("hồ sơ trên máy (offline): chỉ xem", not local.can_edit() and not _has(local, "Trừ Ngân lượng"))
	print("gm_inspect_window_tests: %d đạt, %d hỏng" % [_pass, _fail])
	get_tree().quit(1 if _fail > 0 else 0)
