extends Node
## Hình trạng thái loại "Head" (trên đầu) gắn lên NGƯỜI CHƠI KHÁC (RemotePlayer) phải nằm ở mốc tên trên đầu,
## không rơi xuống chân (lỗi cũ: CharacterAvatar.get_height() là độ cao đang nhảy = 0 -> hình đặt ở chân).
## Chạy: KIEMHIEP_NO_SAVE=1 Godot --headless res://tests/state_sprite_head_tests.tscn

var _fail := 0

func _check(ok: bool, msg: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + msg)
	if not ok:
		_fail += 1

func _ready() -> void:
	var sid := 10   ## states.json: loại "Head"
	_check(str(VltkSkillData.state(sid).get("type", "")) == "Head", "Trạng thái %d là loại Head" % sid)
	var rp := RemotePlayer.new()
	add_child(rp)
	rp.setup({"eid": 5, "name": "Thu", "level": 90, "camp": 1, "look": {}, "pos": Vector2.ZERO, "dir": 0, "action": "stand", "flags": 0, "z": 0.0, "hp": 100})
	var spr := VltkStateSprite.attach(rp, sid)
	_check(spr != null, "Gắn được hình trạng thái Head %d lên RemotePlayer" % sid)
	if spr != null:
		await get_tree().process_frame
		spr._update()
		var label_y: float = rp.chat_anchor_y()
		print("state pos=", spr.position, " label_y=", label_y, " feet_y=", RemotePlayer.FEET_OFFSET)
		_check(spr.position.y < -40.0, "Hình nằm trên đầu (y < -40), không ở chân")
		_check(is_equal_approx(spr.position.y, label_y), "Hình nằm đúng mốc tên như nhân vật mình")
	print("DONE fail=%d" % _fail)
	get_tree().quit(1 if _fail > 0 else 0)
