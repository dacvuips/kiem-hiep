extends Node
## FieldClient mất phòng giữa chừng: không chuyển ngoại tuyến, tự thử lại; vào phòng người khác bị đóng -> đổi sang mở phòng riêng;
## hết lượt -> hiện nút Kết nối lại / Về thành; nhận "room" -> hết trạng thái kết nối lại.
## Chạy: KIEMHIEP_NO_SAVE=1 godot --headless --path . tests/field_reconnect_test.tscn

var _fails := 0

func _check(ok: bool, name: String) -> void:
	print(("PASS " if ok else "FAIL ") + name)
	if not ok:
		_fails += 1

func _ready() -> void:
	var fc := FieldClient.create({"server": {}, "action": {"op": "join", "room": "123456", "map_id": 1, "tier": 0, "via_id": true, "password": "abc"}})
	add_child(fc)
	await get_tree().process_frame
	## Đã vào phòng người khác thành công.
	fc._on_message({"op": "room", "id": "123456", "map_id": 1, "name": "Map", "host": "Chu", "members": ["Chu", "Toi"], "max": 8})
	_check(fc._joined_successfully and fc.room_id == "123456", "vào phòng thành công")
	## Chủ phòng rời -> field_end.
	fc._on_disconnected("field_end", "Chủ phòng Chu đã rời — phòng #123456 đóng.")
	var action: Dictionary = fc.field["action"]
	_check(fc._recovering and fc._recover_in > 0.0, "field_end -> đang tự kết nối lại (không ngoại tuyến)")
	_check(str(action.op) == "create" and str(action.password) == "" and str(action.room) == "", "đổi sang mở phòng riêng cùng map")
	_check(not fc._leaving, "không rời map")
	_check(not fc._retry_box.visible, "chưa hiện nút khi còn lượt")
	## Bị từ chối liên tục tới hết lượt.
	for i in FieldClient.MAX_RECOVER:
		fc._on_message({"op": "reject", "msg": "Máy chủ chưa có bản đồ này."})
	_check(fc._retry_box.visible and fc._recover_in < 0.0, "hết lượt -> hiện Kết nối lại / Về thành, dừng tự thử")
	## Bấm Kết nối lại -> thử tiếp.
	fc._on_retry_pressed()
	_check(not fc._retry_box.visible and fc._recover_tries == 1 and fc._recover_in > 0.0, "bấm Kết nối lại -> thử lại từ đầu")
	## Server trả phòng mới -> xong.
	fc._on_message({"op": "room", "id": "234567", "map_id": 1, "name": "Map", "host": "Toi", "members": ["Toi"], "max": 8})
	_check(not fc._recovering and fc._recover_tries == 0 and fc.room_id == "234567" and fc.can_show_room_id(), "nhận phòng mới -> hết kết nối lại, mình làm chủ")
	## Lần đầu vào phòng người khác bị từ chối vẫn về Hub như cũ (không tự mở phòng).
	var fc2 := FieldClient.create({"server": {}, "action": {"op": "join", "room": "999999", "map_id": 1, "tier": 0}})
	add_child(fc2)
	await get_tree().process_frame
	fc2._on_message({"op": "reject", "msg": "Không có phòng #999999."})
	_check(fc2._leaving and not fc2._recovering, "lần đầu vào phòng bị từ chối -> về Hub")
	print("KẾT QUẢ: %s" % ("TẤT CẢ ĐẠT" if _fails == 0 else "%d LỖI" % _fails))
	get_tree().quit(1 if _fails > 0 else 0)
