extends Node
## Kiểm thử LOGIC GmServer (bảng GM online) bằng GameServer GIẢ — không cần server tài khoản / mạng:
## tìm theo ID nhân vật 9 số trên cả server (không chỉ người đứng gần), từ chối người không phải GM, bay đến / kéo lại / kích kẹt,
## sửa hồ sơ THẬT của người được chọn (cấp, lãnh đạo, điểm, skill, HKMP, rương, phe) chứ không phải hồ sơ GM, cấm chat / khoá nick
## qua server tài khoản, ngắt kết nối, kéo hàng loạt.
## Chạy: KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/gm_server_tests.tscn

var _pass := 0
var _fail := 0

func check(name: String, cond: bool, detail: Variant = "") -> void:
	if cond:
		_pass += 1
		print("PASS ", name)
	else:
		_fail += 1
		print("FAIL ", name, "  ", detail)

class FakeConn:
	var key := ""
	var character_id := 0
	var account_id := 0
	var username := ""
	var hub := false
	var is_gm := false
	var pubg_match := 0
	var lonxon_host := 0
	var trade = null
	var muted_until := 0.0
	var profile: PlayerProfile
	var data: Dictionary = {}
	var entity: ServerEntity
	var gm_msgs: Array = []
	var notices: Array = []
	var kicked := ""
	var connected := true

	func last(op: String) -> Dictionary:
		for i in range(gm_msgs.size() - 1, -1, -1):
			if str(gm_msgs[i].get("op")) == op:
				return gm_msgs[i]
		return {}

class FakeGrid:
	func in_bounds(_p: Vector2) -> bool:
		return true
	func is_blocked(_p: Vector2) -> bool:
		return false
	func free_near(p: Vector2) -> Vector2:
		return p
	func default_center() -> Vector2:
		return Vector2(5000, 5000)
	func open_spawn_near(p: Vector2) -> Vector2:
		return p + Vector2(1, 1)

class FakeAccount:
	var calls: Array = []
	var ok := true
	func gm_sanction(account_id: int, action: String, minutes: int, reason: String, by: String) -> Dictionary:
		calls.append({"account_id": account_id, "action": action, "minutes": minutes, "reason": reason, "by": by})
		return {"ok": ok, "message": "lỗi giả"}

class FakeGs:
	var conns: Array = []
	var account := FakeAccount.new()
	var auction = null
	var grid := FakeGrid.new()

	func all_player_conns() -> Array:
		return conns.filter(func(c) -> bool: return c.connected)
	func is_connected_conn(c) -> bool:
		return c != null and c.connected
	func process_label() -> String:
		return "Thế giới"
	func send_gm(c, d: Dictionary) -> void:
		## đi qua đúng đường mã hoá của gói S_GM
		var w := NetProto.writer(NetProto.S_GM)
		NetProto.put_json(w, d)
		var r := NetProto.reader(w.data_array)
		r.get_u8()
		c.gm_msgs.append(NetProto.get_json(r))
	func notice(c, text: String) -> void:
		c.notices.append(text)
	func kick(c, code: String, _msg: String) -> void:
		c.kicked = code
		c.connected = false
	func teleport(c, p: Vector2) -> void:
		c.entity.pos = p
	func profile_changed(c) -> void:
		c.data = c.profile.to_dict()
	func set_camp(c, camp_id: int) -> void:
		c.profile.camp = camp_id
		c.entity.camp = camp_id
		profile_changed(c)
	func grid_of(_e) -> FakeGrid:
		return grid

var gs := FakeGs.new()
var gm: GmServer

func _conn(cid: int, nm: String, level: int, pos: Vector2, is_gm := false) -> FakeConn:
	var c := FakeConn.new()
	c.key = nm
	c.character_id = cid
	c.account_id = cid + 1
	c.username = nm.to_lower()
	c.is_gm = is_gm
	c.profile = PlayerProfile.new()
	c.profile.id = cid
	c.profile.display_name = nm
	c.profile.level = level
	c.profile.sect_id = "nga_mi" if SectRegistry.get_by_id("nga_mi") != null else ""
	c.entity = ServerEntity.new()
	c.entity.eid = 1000 + gs.conns.size()
	c.entity.name = nm
	c.entity.level = level
	c.entity.pos = pos
	gs.conns.append(c)
	return c

func _act(c, act: String, id: int, extra := {}) -> Dictionary:
	var d := extra.duplicate()
	d["op"] = "gm_act"
	d["act"] = act
	d["id"] = str(id)
	await gm.on_event(c, d)
	return c.last("done")

func _ready() -> void:
	gm = GmServer.new(gs)
	var admin := _conn(425410567, "HoaNhan", 200, Vector2(100, 100), true)
	var far := _conn(731004218, "XaTit", 90, Vector2(70000, 80000))   ## đứng rất xa GM — trước đây không tìm thấy
	var hub := _conn(512345678, "OSanh", 50, Vector2.ZERO)
	hub.hub = true
	var normal := _conn(600000001, "DanThuong", 30, Vector2(200, 200))

	## Không phải GM: bị từ chối, không trả danh sách
	check("không phải GM: op GM vẫn được nhận (không lọt xuống sự kiện)", gm.on_event(normal, {"op": "gm_find", "q": ""}))
	check("không phải GM: không có danh sách", normal.last("players").is_empty() and normal.notices.size() == 1, normal.notices)
	check("op khác không phải của GM", not gm.on_event(admin, {"op": "craft"}))

	## Tìm
	gm.on_event(admin, {"op": "gm_find", "q": ""})
	var all: Array = admin.last("players").get("list", [])
	check("hiện tất cả: đủ 4 người (cả người ở xa + ở Sảnh)", all.size() == 4, all.size())
	gm.on_event(admin, {"op": "gm_find", "q": "731004218"})
	var one: Array = admin.last("players").get("list", [])
	check("tìm theo ID nhân vật 9 số: ra đúng người ở xa", one.size() == 1 and str(one[0]["id"]) == "731004218" and one[0]["name"] == "XaTit", one)
	check("dòng tìm được có toạ độ + nơi đứng", one.size() == 1 and int(one[0]["x"]) == 70000 and str(one[0]["map"]) == "Thế giới", one)
	gm.on_event(admin, {"op": "gm_find", "q": " xatit "})
	check("tìm theo đúng tên (không phân biệt hoa thường)", admin.last("players").get("list", []).size() == 1)
	gm.on_event(admin, {"op": "gm_find", "q": "73100"})
	check("ID thiếu số: không khớp bừa", admin.last("players").get("list", []).is_empty())
	gm.on_event(admin, {"op": "gm_find", "q": str(far.entity.eid)})
	check("tìm theo mã thực thể (eid) vẫn được", admin.last("players").get("list", []).size() == 1)
	gm.on_event(admin, {"op": "gm_find", "q": "512345678"})
	var h: Array = admin.last("players").get("list", [])
	check("người ở Sảnh: ghi rõ Sảnh", h.size() == 1 and bool(h[0]["hub"]) and str(h[0]["map"]).contains("Sảnh"), h)

	## Bay đến / kéo / kích kẹt
	var r := await _act(admin, "goto", 731004218)
	check("bay đến: GM tới cạnh người ở xa", r.get("ok", false) and admin.entity.pos.distance_to(far.entity.pos) < 64, [r, admin.entity.pos])
	admin.entity.pos = Vector2(100, 100)
	r = await _act(admin, "summon", 731004218)
	check("kéo lại đây: người chơi tới cạnh GM", r.get("ok", false) and far.entity.pos.distance_to(admin.entity.pos) < 64, [r, far.entity.pos])
	check("người bị kéo nhận thông báo", far.notices.size() > 0)
	r = await _act(admin, "summon", 512345678)
	check("kéo người ở Sảnh: báo lỗi rõ", not r.get("ok", true) and str(r.get("msg")).contains("Sảnh"), r)
	far.entity.room_id = 123456
	r = await _act(admin, "goto", 731004218)
	check("khác phòng train: không bay được", not r.get("ok", true) and admin.entity.pos == Vector2(100, 100), r)
	r = await _act(admin, "stuck", 731004218)
	check("kích kẹt: về điểm an toàn của map người đó", r.get("ok", false) and far.entity.pos == Vector2(5001, 5001), [r, far.entity.pos])
	far.entity.room_id = 0

	## Sửa hồ sơ của ĐÚNG người được chọn (trước đây sửa nhầm hồ sơ GM)
	var gm_level := admin.profile.level
	var gm_pot := admin.profile.potential_points
	r = await _act(admin, "level", 731004218, {"value": 10, "abs": false})
	check("+10 cấp cho người chọn", r.get("ok", false) and far.profile.level == 100 and far.entity.level == 100, [r, far.profile.level])
	check("hồ sơ GM không bị đụng", admin.profile.level == gm_level)
	check("dòng trả về có cấp mới", int(r.get("player", {}).get("level", 0)) == 100, r)
	r = await _act(admin, "level", 731004218, {"value": 120, "abs": true})
	check("đặt thẳng cấp 120", far.profile.level == 120, far.profile.level)
	r = await _act(admin, "lead", 731004218, {"value": 20, "abs": true})
	check("lãnh đạo cấp 20", far.profile.lead_level == 20, far.profile.lead_level)
	r = await _act(admin, "lead", 731004218, {"value": 5, "abs": false})
	check("lãnh đạo +5", far.profile.lead_level == 25, far.profile.lead_level)
	var pot0 := far.profile.potential_points
	r = await _act(admin, "points", 731004218, {"potential": 500, "skill": 50})
	check("+500 tiềm năng cho người chọn, GM giữ nguyên", far.profile.potential_points == pot0 + 500 and admin.profile.potential_points == gm_pot)
	far.profile.security_hash = "abc"
	far.profile.security_locked = true
	r = await _act(admin, "unlock", 731004218)
	check("mở khoá rương", far.profile.security_hash == "" and not far.profile.security_locked)
	r = await _act(admin, "camp", 731004218, {"camp": 2})
	check("đổi phe", far.profile.camp == 2 and far.entity.camp == 2, r)
	if far.profile.sect_id != "":
		r = await _act(admin, "skills", 731004218)
		check("học full skill phái", r.get("ok", false) and far.profile.skill_levels.size() > 0, r)
		r = await _act(admin, "hkmp", 731004218)
		check("cấp HKMP vào túi người chọn", r.get("ok", false), r)
	r = await _act(admin, "reset", 731004218)
	check("tẩy tủy", r.get("ok", false), r)
	r = await _act(admin, "rename", 731004218)
	check("đổi tên online: báo làm ở web Admin", not r.get("ok", true) and str(r.get("msg")).contains("web Admin"), r)
	far.pubg_match = 7
	r = await _act(admin, "level", 731004218, {"value": 1})
	check("hồ sơ tạm PUBG: không sửa", not r.get("ok", true) and far.profile.level == 120, r)
	far.pubg_match = 0
	r = await _act(admin, "level", 999999999, {"value": 1})
	check("ID không online: báo rõ", not r.get("ok", true) and str(r.get("msg")).contains("999999999"), r)

	## Cấm chat / khoá nick qua server tài khoản
	r = await _act(admin, "mute", 731004218, {"minutes": 30})
	var call: Dictionary = gs.account.calls.back() if not gs.account.calls.is_empty() else {}
	check("cấm chat: gọi server tài khoản đúng tài khoản", call.get("action") == "mute" and int(call.get("account_id")) == far.account_id and int(call.get("minutes")) == 30, call)
	check("cấm chat: áp ngay trên server", far.muted_until > Time.get_unix_time_from_system() + 60 and r.get("ok", false), r)
	r = await _act(admin, "unmute", 731004218)
	check("mở chat", far.muted_until == 0.0 and r.get("ok", false), r)
	gs.account.ok = false
	r = await _act(admin, "mute", 731004218, {"minutes": 30})
	check("server tài khoản lỗi: báo lỗi, không cấm", not r.get("ok", true) and far.muted_until == 0.0, r)
	gs.account.ok = true
	r = await _act(admin, "mute", 425410567, {"minutes": 30})
	check("không tự cấm chính mình", not r.get("ok", true), r)

	## Kéo hàng loạt
	far.entity.pos = Vector2(9000, 9000)
	normal.entity.pos = Vector2(8000, 8000)
	gm.on_event(admin, {"op": "gm_mass", "x": 300, "y": 400, "scope": "all"})
	r = admin.last("done")
	check("kéo hàng loạt: người trên map tới điểm, người ở Sảnh không bị đụng", far.entity.pos == Vector2(300, 400) and normal.entity.pos == Vector2(300, 400)
		and hub.entity.pos == Vector2.ZERO and r.get("ok", false), r)

	## Ngắt / khoá nick
	r = await _act(admin, "kick", 600000001)
	check("kích đăng xuất", normal.kicked == "gm_kick" and r.get("ok", false), r)
	r = await _act(admin, "ban", 731004218, {"minutes": 4320})
	check("khoá nick 3 ngày: ghi tài khoản + đá ra", far.kicked == "banned" and gs.account.calls.back().get("action") == "ban" and r.get("ok", false), r)
	gm.on_event(admin, {"op": "gm_find", "q": ""})
	check("sau khi đá: danh sách còn 2 người", admin.last("players").get("list", []).size() == 2)

	print("gm_server_tests: %d đạt, %d hỏng" % [_pass, _fail])
	get_tree().quit(1 if _fail > 0 else 0)
