extends Node
## Luật Quả Huy Hoàng (HuyHoang): lịch búp / quả, hái, ăn, Trân Lộ. Chạy: godot --headless tests/test_huy_hoang.tscn

var _fail := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		_fail += 1
	print(("  ok  " if ok else "  FAIL ") + what)

func _ready() -> void:
	check(HuyHoang.maps().size() == 15, "đủ 15 map")
	for m in HuyHoang.maps():
		var grid := MapGrid.load_from(str(HuyHoang.map_entry(int(m["id"]))["dir"]))
		var near := 0
		var rect: Array = grid.data.get("rect", [0, 0, 0, 0])   ## vùng 512 px: [trái, trên, phải, dưới]
		var box := Rect2(rect[0] * 512, rect[1] * 512, (rect[2] - rect[0] + 1) * 512, (rect[3] - rect[1] + 1) * 512)
		for p in m["points"]:
			var v := Vector2(p[0], p[1])
			if box.has_point(v) and grid.open_spawn_near(v).distance_to(v) <= HuyHoang.REACH:
				near += 1
		check(grid != null and near == (m["points"] as Array).size(), "map %d: %d/%d điểm đứng hái được" % [m["id"], near, (m["points"] as Array).size()])

	## 12:00 giờ Việt Nam ngày 2026-12-09 = 05:00 UTC
	var noon := int(Time.get_unix_time_from_datetime_string("2026-12-09T05:00:00"))
	var picked := {}
	check(HuyHoang.session(340, noon - 1).is_empty(), "11:59 chưa mở")
	check(HuyHoang.point_state(340, 0, picked, noon + 10) == HuyHoang.BUD, "12:00 là búp")
	check(HuyHoang.point_state(340, 0, picked, noon + 300) == HuyHoang.FRUIT, "12:05 ra quả")
	check(HuyHoang.point_state(340, 0, picked, noon + 600) == HuyHoang.FRUIT, "quả chưa hái còn sang lượt sau")
	check(HuyHoang.session(340, noon + 1800).is_empty(), "12:30 đóng")
	check(HuyHoang.session(959, noon + 8 * 3600).is_empty(), "Chiến Long Động không có đợt 20h")
	check(not HuyHoang.session(340, noon + 8 * 3600).is_empty(), "20h có đợt")

	var profile := PlayerProfile.new()
	profile.level = 125
	profile.sect_id = "thieu_lam"
	var p0: Array = HuyHoang.map_info(340)["points"][0]
	var pos := Vector2(p0[0], p0[1])
	var st := {}
	var r := HuyHoang.try_pick(profile, 340, 0, pos, st, picked, noon + 300)
	check(not r.ok and float(r.get("wait", 0)) == HuyHoang.PICK_WAIT, "bấm lần 1 phải chờ 10 giây")
	r = HuyHoang.try_pick(profile, 340, 0, pos, st, picked, noon + 305)
	check(not r.ok, "bấm sớm chưa được")
	r = HuyHoang.try_pick(profile, 340, 0, pos, st, picked, noon + 310)
	check(r.ok and r.item.misc_id == "6_1_906", "bấm lần 2 nhận quả cao cấp")
	check(HuyHoang.point_state(340, 0, picked, noon + 320) == HuyHoang.NONE, "quả đã hái biến mất")
	check(HuyHoang.point_state(340, 0, picked, noon + 600) == HuyHoang.BUD, "lượt sau mọc búp lại")
	check(not HuyHoang.try_pick(profile, 322, 0, pos, {}, {}, noon + 300).ok, "sai bậc không hái được")

	var exp0 := profile.current_exp + profile.level * 1000000000000
	var u := HuyHoang.use(profile, r.item.uid, noon + 400)
	check(u.ok and profile.current_exp + profile.level * 1000000000000 > exp0, "ăn quả được kinh nghiệm: " + str(u.message))
	for i in 5:
		var it := ItemGenerator.generate_misc("6_1_906")
		profile.inventory.append(it)
		u = HuyHoang.use(profile, it.ensure_uid(), noon + 400)
	check(not u.ok, "quả thứ 6 bị chặn")

	var dew := ItemGenerator.generate_misc("6_1_2268")
	profile.inventory.append(dew)
	check(HuyHoang.use(profile, dew.ensure_uid(), noon + 400).ok, "uống Vạn Niên Trân Lộ")
	st = {}
	var p1: Array = HuyHoang.map_info(340)["points"][1]
	HuyHoang.try_pick(profile, 340, 1, Vector2(p1[0], p1[1]), st, picked, noon + 400)
	r = HuyHoang.try_pick(profile, 340, 1, Vector2(p1[0], p1[1]), st, picked, noon + 411)
	check(r.ok and r.item.misc_id == "6_1_2271", "hái ra quả Vạn Niên")

	var g0: Array = HuyHoang.map_info(959)["points"][0]
	var gpos := Vector2(g0[0], g0[1])
	st = {}
	HuyHoang.try_pick(profile, 959, 0, gpos, st, {}, noon + 300)
	check(not HuyHoang.try_pick(profile, 959, 0, gpos + Vector2(60, 0), st, {}, noon + 309).ok, "Hoàng Kim: di chuyển là đứt đoạn")
	r = HuyHoang.try_pick(profile, 959, 0, gpos + Vector2(60, 0), st, {}, noon + 318)
	check(r.ok and r.item.misc_id == "6_1_907", "Hoàng Kim: đứng yên 8 giây thì được")

	print("HUY HOANG: %s" % ("ĐẠT" if _fail == 0 else "%d LỖI" % _fail))
	get_tree().quit(1 if _fail else 0)
