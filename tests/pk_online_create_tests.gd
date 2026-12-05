extends Node
## Popup PK khi chơi ONLINE: không được lặng lẽ tạo phòng cục bộ (chỉ máy mình thấy) khi chưa tải được trạng thái đấu trường.
##   KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/pk_online_create_tests.tscn
var _fail := 0
var _entries: Array = []

func check(n: String, c: bool, info: Variant = "") -> void:
	print("PASS " if c else "FAIL ", n, "  ", info)
	if not c: _fail += 1

func _profile() -> PlayerProfile:
	var p := PlayerProfile.new()
	p.display_name = "ThuPk"
	p.level = 100
	p.sect_id = "hoa_son"
	return p

func _ready() -> void:
	var old_mode := GameModeManager.current_mode
	var old_acc: Dictionary = AccountApi.account
	GameModeManager.current_mode = GameModeManager.Mode.ONLINE
	AccountApi.account = {"id": 1, "username": "thu"}
	var host := Control.new()
	add_child(host)

	## 1) Online, đấu trường chưa mở / tải lỗi -> không tạo phòng cục bộ, không vào trận, báo lỗi.
	var w := PkWindow.open(host, _profile(), func(e: Dictionary) -> void: _entries.append(e))
	await get_tree().process_frame
	w._mode = PkRules.Mode.LIEN_DAU
	w._arena = {}
	var before := PkLobby.rooms().size()
	await w._create_room("", 1)
	check("online + đấu trường chưa mở: không tạo phòng cục bộ", PkLobby.rooms().size() == before, PkLobby.rooms().size())
	check("online + đấu trường chưa mở: không vào trận", _entries.is_empty(), _entries)
	check("online + đấu trường chưa mở: báo lỗi", w._status != null and w._status.visible and "chưa mở" in w._status.text,
		w._status.text if w._status else "")

	## 2b) Phòng online server báo về (GET /v1/arena) phải hiện trong danh sách: tab Tất cả + đúng tab chế độ.
	while w._fetching:
		await get_tree().process_frame
	w._fetching = true   ## chặn lần tải nền (không có server thật) ghi đè dữ liệu giả
	w._arena = {"open": true, "host": "127.0.0.1", "port": 7797, "ws_url": "", "rooms": [
		{"id": "123456", "mode": PkRules.Mode.LIEN_DAU, "team_size": 1, "host": "NguoiKhac", "level": 90, "sect_name": "Thiếu Lâm",
			"locked": false, "state": "waiting", "fighters": ["NguoiKhac"], "spectators": 0, "left": 0}]}
	for m in [PkWindow.MODE_ALL, PkRules.Mode.LIEN_DAU]:
		w._mode = m
		w._state_filter = ""
		w._refresh_lists()
		await get_tree().process_frame
		var shown := 0
		for c in w._room_list.get_children():
			if not c.is_queued_for_deletion() and c is PanelContainer:
				shown += 1
		check("phòng online hiện ở tab %d" % m, shown == 1, [shown, w._room_list.get_children().map(func(c): return [c.get_class(), c.is_queued_for_deletion()]), w._online()])

	w._fetching = false

	## 2) Online, đấu trường mở -> vào arena server tạo phòng (người khác thấy qua /v1/arena).
	w._arena = {"open": true, "host": "127.0.0.1", "port": 7797, "ws_url": "", "rooms": []}
	await w._create_room("", 1)
	check("online + đấu trường mở: vào arena server", _entries.size() == 1 and bool((_entries[0] as Dictionary).get("pk", {}).get("online", false)),
		_entries)
	check("online + đấu trường mở: không tạo phòng cục bộ", PkLobby.rooms().size() == before)

	## 2c) Lộn Xộn online: phòng lên arena server (trước đây luôn tạo phòng cục bộ, người khác không thấy), đúng map đã chọn.
	_entries.clear()
	var w3 := PkWindow.new(_profile(), func(e: Dictionary) -> void: _entries.append(e))
	host.add_child(w3)
	await get_tree().process_frame
	while w3._fetching:
		await get_tree().process_frame
	w3._fetching = true
	w3._mode = PkRules.Mode.LON_XON
	w3._arena = {"open": true, "host": "127.0.0.1", "port": 7797, "ws_url": "", "rooms": []}
	await w3._create_lon_xon_room("", "solo", 1, 341, 20)
	var e3: Dictionary = _entries[0] if _entries.size() == 1 else {}
	check("Lộn Xộn online: vào arena server", bool(e3.get("pk", {}).get("online", false)), e3)
	check("Lộn Xộn online: gửi thông số phòng", str(e3.get("pk", {}).get("action", {}).get("brawl_type", "")) == "solo"
		and int(e3.get("pk", {}).get("action", {}).get("map_id", 0)) == 341, e3.get("pk", {}).get("action", {}))
	check("Lộn Xộn online: không tạo phòng cục bộ", PkLobby.rooms().size() == before)

	## 3) Offline -> phòng cục bộ (đánh với máy) như cũ.
	GameModeManager.current_mode = GameModeManager.Mode.OFFLINE
	AccountApi.account = {}
	var w2 := PkWindow.new(_profile(), func(e: Dictionary) -> void: _entries.append(e))
	host.add_child(w2)
	await get_tree().process_frame
	w2._mode = PkRules.Mode.LIEN_DAU
	await w2._create_room("", 1)
	check("offline: tạo phòng cục bộ", PkLobby.rooms().size() > before, PkLobby.rooms().size())

	GameModeManager.current_mode = old_mode
	AccountApi.account = old_acc
	print("RESULT fail=", _fail)
	get_tree().quit(1 if _fail > 0 else 0)
