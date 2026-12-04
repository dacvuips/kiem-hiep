extends "res://tests/net_tests.gd"
## Quân Nhu Quan đổi điểm Tống Kim ONLINE với server thật (bash server/dev.sh up): bot vào SẢNH như màn chọn map, đặt cấp 90 bằng bản
## hồ sơ (cần GAME_DEV_TRUST_CLIENT=1 máy dev), đặt điểm Tống Kim + điểm TUẦN TRƯỚC thật cao trong DB (docker compose exec postgres),
## rồi gửi C_SONGJIN: đổi EXP, đạo cụ, An Bang Định Quốc, nhận thưởng top tuần trước (server tài khoản /internal/game/songjin_top).
## Chạy: KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/songjin_online_tests.tscn

const SERVER_REPO := "../kiem-hiep-server"

func songjin(b: BotClient, op: String, args := {}) -> void:
	var a: Dictionary = args.duplicate()
	a["op"] = op
	var w := NetProto.writer(NetProto.C_SONGJIN)
	NetProto.put_str(w, JSON.stringify(a))
	b._send(w, NetProto.CH_RELIABLE)

func _psql(sql: String) -> bool:
	var out := []
	var code := OS.execute("docker", ["compose", "--project-directory", ProjectSettings.globalize_path("res://").path_join(SERVER_REPO),
		"exec", "-T", "postgres", "psql", "-U", "kiemhiep", "-d", "kiemhiep", "-c", sql], out, true)
	print("  psql: ", str(out).strip_edges())
	return code == 0 and str(out).contains("UPDATE 1")

func _enter(token: String, cid: int) -> BotClient:
	var b := bot(token, cid)
	b.start(HOST, PORT, token, cid, true)
	await wait_until(func() -> bool: return b.in_world and not b.profile.is_empty(), 8.0)
	return b

func _last_notice(b: BotClient, n0: int) -> String:
	return str(b.notices[b.notices.size() - 1]) if b.notices.size() > n0 else ""

## Gửi 1 thao tác, chờ thông báo mới của server.
func _do(b: BotClient, op: String, args := {}) -> String:
	var n0 := b.notices.size()
	songjin(b, op, args)
	await wait_until(func() -> bool: return b.notices.size() > n0, 6.0)
	await get_tree().create_timer(0.4).timeout   ## S_PROFILE tới cùng lúc
	return _last_notice(b, n0)

func run() -> void:
	var user := "sjx%d" % (Time.get_unix_time_from_system() as int % 10000000)
	var reg := await http("POST", "/v1/auth/register", {"username": user, "email": user + "@example.com", "password": "matkhau1"})
	var token := str(reg.get("access_token", ""))
	var p := PlayerProfile.new()
	p.set_sect(SectRegistry.get_by_element(ElementTypes.ElementType.KIM)[0])
	var name := "Sj%s" % user.substr(3)
	var c := await http("POST", "/v1/characters", {"server_id": 1, "slot": 0, "name": name, "data": p.to_dict()}, token)
	var cid := int(c.get("id", 0))
	check("tạo nhân vật", token != "" and cid > 0, c)
	if cid == 0:
		return

	## Cấp 1: chưa đổi được (từ cấp 40).
	var b := await _enter(token, cid)
	check("vào sảnh", b.in_world)
	var msg := await _do(b, "exp", {"points": 500})
	check("cấp 1 đổi EXP: bị từ chối (cấp 40)", msg.contains("40"), msg)
	## Cấp 90 (hồ sơ gửi lên — chỉ máy dev tin), rồi thoát để sửa điểm trong DB.
	var prof: Dictionary = b.profile.duplicate(true)
	prof["level"] = 90
	b.send_profile(prof)
	await get_tree().create_timer(1.0).timeout
	b.close()
	await get_tree().create_timer(2.0).timeout
	var week := SongjinExchange.week_of(int(Time.get_unix_time_from_system()))
	check("DB: đặt 60.000 điểm + 5.000.000 điểm tuần trước", _psql(
		"UPDATE characters SET data = data || jsonb_build_object('songjin_points', 60000, 'level', 90, 'songjin_week', jsonb_build_object('w', %d, 'p', 5000000)) WHERE id = %d" % [week - 1, cid]))

	b = await _enter(token, cid)
	check("vào lại: 60.000 điểm, cấp 90", int(b.profile.get("songjin_points", 0)) == 60000 and int(b.profile.get("level", 0)) == 90,
		[b.profile.get("songjin_points"), b.profile.get("level")])
	msg = await _do(b, "exp", {"points": 1000})
	check("đổi 1000 điểm lấy EXP", msg.contains("100.000") and int(b.profile.get("songjin_points", 0)) == 59000, [msg, b.profile.get("songjin_points")])
	msg = await _do(b, "buy", {"mid": "6_1_2378", "n": 1})
	check("đổi Tứ Hải Tiêu Diêu Đơn (1000 điểm)", msg.contains("Tứ Hải") and int(b.profile.get("songjin_points", 0)) == 58000, [msg, b.profile.get("songjin_points")])
	msg = await _do(b, "buy", {"mid": "1_0_0_1", "n": 1})
	check("món ngoài cửa hàng điểm: từ chối", int(b.profile.get("songjin_points", 0)) == 58000, msg)
	msg = await _do(b, "gold", {"i": 0})
	check("đổi Định Quốc Thanh sa Trường sam (20.000 điểm)", msg.contains("Định Quốc") and int(b.profile.get("songjin_points", 0)) == 38000, [msg, b.profile.get("songjin_points")])
	var golds := (b.profile.get("inventory", []) as Array).filter(func(it: Variant) -> bool: return it is Dictionary and int(it.get("gold", it.get("gold_index", -1))) >= 0)
	check("có món hoàng kim trong hành trang", not golds.is_empty(), b.profile.get("inventory"))

	## Bảng vô song mãnh tướng: nhân vật này đứng đầu tuần trước.
	var rk := await http("GET", "/v1/rankings?server_id=1", {}, token)
	var last: Array = rk.get("songjin_last", []) if rk.get("songjin_last") is Array else []
	check("/v1/rankings có bảng tuần trước, mình hạng 1", not last.is_empty() and str(last[0].get("name", "")) == name and int(last[0].get("points", 0)) == 5000000, last.slice(0, 3))
	check("/v1/rankings có bảng tuần này", rk.get("songjin_week") is Array, rk.keys())
	var lv0 := int(b.profile.get("level", 0))
	msg = await _do(b, "claim")
	check("nhận thưởng hạng 1: 400 triệu EXP", msg.contains("hạng 1") and int(b.profile.get("level", 0)) > lv0, [msg, lv0, b.profile.get("level")])
	msg = await _do(b, "claim")
	check("nhận lần 2: từ chối", msg.contains("nhận thưởng rồi"), msg)
	b.close()
	await get_tree().create_timer(2.0).timeout
	## Dọn: điểm tuần trước về 0 để không chiếm bảng xếp hạng máy dev.
	_psql("UPDATE characters SET data = jsonb_set(jsonb_set(data, '{songjin_week,p}', '0'), '{songjin_week,pp}', '0') WHERE id = %d" % cid)
