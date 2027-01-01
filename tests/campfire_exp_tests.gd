extends Node
## EXP sưởi lửa Sơn Trang phải GIỮ ĐƯỢC sau khi rời map (từng bị: cộng trên máy, ra Hub nhận hồ sơ server là tụt cấp).
##   KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/campfire_exp_tests.tscn

const ManorSession := preload("res://net/client/manor_session.gd")
var _pass := 0
var _fail := 0

func check(test_name: String, ok: bool, info: Variant = "") -> void:
	print(("PASS " if ok else "FAIL ") + test_name + ("" if ok else "  " + str(info)))
	if ok:
		_pass += 1
	else:
		_fail += 1

func total_exp(p: PlayerProfile) -> int:
	var q := PlayerProfile.new()
	var sum := p.current_exp
	for lv in range(1, p.level):
		q.level = lv
		sum += q.get_exp_to_next_level()
	return sum

func make_profile() -> PlayerProfile:
	var p := PlayerProfile.new()
	p.level = 21
	return p

func _ready() -> void:
	FarmTimeSystem.set_weather(FarmTimeSystem.Weather.SUNNY)
	GameManager.field_map = {"manor": true}
	_test_offline()
	_test_online_client()
	_test_server()
	FarmTimeSystem.clear_test_weather()
	GameManager.field_map = {}
	GameManager.local_profile = null
	print("RESULT pass=%d fail=%d" % [_pass, _fail])
	get_tree().quit(1 if _fail else 0)

func _test_offline() -> void:
	GameManager.network_mode = GameManager.NetworkMode.OFFLINE
	var p := make_profile()
	GameManager.local_profile = p
	var before := total_exp(p)
	FarmManager._tick_campfire_reward()
	check("offline: +2000 EXP", total_exp(p) - before == 2000, total_exp(p) - before)
	check("offline: EXP được hẹn lưu", SaveManager._pending_exp_profile == p)
	SaveManager._exp_save_timer.stop()
	SaveManager._pending_exp_profile = null

func _test_online_client() -> void:
	GameManager.network_mode = GameManager.NetworkMode.ONLINE
	var p := make_profile()
	GameManager.local_profile = p
	var before := total_exp(p)
	FarmManager._tick_campfire_reward()
	check("online: máy KHÔNG tự cộng EXP", total_exp(p) == before)
	check("online chưa nối server: không báo nhận EXP", not FarmManager.can_receive_campfire_exp())
	var s: Node = ManorSession.create(null)   ## không vào cây: chỉ thử áp S_PROGRESS
	s._on_progress(2000, 22, 55)
	check("online: áp đúng cấp + EXP server báo", p.level == 22 and p.current_exp == 55, [p.level, p.current_exp])
	s.free()
	SaveManager._exp_save_timer.stop()
	SaveManager._pending_exp_profile = null
	GameManager.network_mode = GameManager.NetworkMode.OFFLINE

func _test_server() -> void:
	var gs := GameServer.new()   ## không vào cây: không mở cổng
	gs.exp_mult = 5.0
	var c := GameServer.Conn.new()
	c.gone = true   ## không gửi gói
	c.hub = true
	c.profile = make_profile()
	c.data = c.profile.to_dict()
	var start := total_exp(c.profile)
	var ask := JSON.stringify({"op": "campfire"})
	for i in 60:
		gs._now = 100.0 + i
		gs._on_item_op(c, ask)
	check("server: 60 giây = 60 x 2000, không nhân hệ số hạ quái", total_exp(c.profile) - start == 120000, total_exp(c.profile) - start)
	check("server: đánh dấu cần lưu", c.dirty)
	var mid := total_exp(c.profile)
	for i in 500:
		gs._on_item_op(c, ask)
	check("server: gửi dồn không được thêm quá 1 lượt dư", total_exp(c.profile) - mid <= 2000, total_exp(c.profile) - mid)
	## Rời Sơn Trang: máy gửi bản cũ, server vẫn giữ cấp + EXP đã cộng.
	var merged := ProfileGuard.merge(c.data, make_profile().to_dict())
	check("ra khỏi Sơn Trang: cấp + EXP còn nguyên", int(merged["level"]) == c.profile.level and int(merged["exp"]) == c.profile.current_exp,
		[merged["level"], merged["exp"]])
	c.hub = false
	gs._now += 50.0
	mid = total_exp(c.profile)
	gs._on_item_op(c, ask)
	check("server: trong map thường không xin được", total_exp(c.profile) == mid)
	gs.free()
