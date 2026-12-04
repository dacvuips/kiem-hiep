extends Node
## Quân Nhu Quan đổi điểm Tống Kim (SongjinExchange): tuần, đổi EXP + giới hạn tuần, đạo cụ (đan ủy thác), An Bang Định Quốc,
## đúc Nhạc Vương Kiếm, thưởng vô song mãnh tướng; bộ đếm tuần chỉ server ghi (ProfileGuard).
## Chạy: KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/songjin_exchange_tests.tscn

var _pass := 0
var _fail := 0

func check(name: String, ok: bool, detail: Variant = "") -> void:
	if ok:
		_pass += 1
		print("PASS ", name)
	else:
		_fail += 1
		print("FAIL ", name, "  ", detail)

func _profile(level := 90, points := 0) -> PlayerProfile:
	var p := PlayerProfile.new()
	p.level = level
	p.songjin_points = points
	return p

func _ready() -> void:
	## Thứ Hai 2026-12-07 00:00 giờ Việt Nam — số tuần phải khớp server tài khoản (account/songjin_rank_test.go: 2971).
	var mon := int(Time.get_unix_time_from_datetime_string("2026-12-07T00:00:00")) - 7 * 3600
	check("tuần thứ Hai 2026-12-07 = 2971 (khớp Go)", SongjinExchange.week_of(mon) == 2971, SongjinExchange.week_of(mon))
	check("Chủ nhật 23:59:59 còn tuần trước", SongjinExchange.week_of(mon - 1) == 2970)
	check("Chủ nhật tuần sau 23:59:59 vẫn tuần 2971", SongjinExchange.week_of(mon + 7 * 86400 - 1) == 2971)

	## Điểm trận: cộng tổng + điểm tuần; sang tuần mới dồn sang "tuần trước".
	var p := _profile(90)
	SongjinExchange.add_battle_points(p, 1200, mon + 3600)
	SongjinExchange.add_battle_points(p, 600, mon + 7200)
	var inf := SongjinExchange.info(p, mon + 9000)
	check("điểm trận: tổng 1800, tuần này 1800", p.songjin_points == 1800 and int(inf["week"]) == 1800, inf)
	inf = SongjinExchange.info(p, mon + 7 * 86400 + 10)
	check("sang tuần sau (chưa đánh): tuần này 0, tuần trước 1800", int(inf["week"]) == 0 and int(inf["last_week"]) == 1800, inf)
	SongjinExchange.add_battle_points(p, 300, mon + 7 * 86400 + 20)
	check("tuần sau đánh tiếp: pw/pp giữ tuần trước", int(p.songjin_week["pp"]) == 1800 and int(p.songjin_week["p"]) == 300 and int(p.songjin_week["w"]) == 2972, p.songjin_week)
	SongjinExchange.add_battle_points(p, 50, mon + 21 * 86400)
	check("cách 2 tuần: tuần trước = 0 (không mang điểm cũ)", int(p.songjin_week["pp"]) == 0 and int(p.songjin_week["pw"]) == 2973, p.songjin_week)

	## Đổi EXP.
	var low := _profile(39, 5000)
	check("dưới cấp 40: không đổi được", not SongjinExchange.exchange_exp(low, 500, mon)["ok"] and low.songjin_points == 5000)
	p = _profile(90, 3000)
	var exp0 := p.current_exp
	var lv0 := p.level
	var r := SongjinExchange.exchange_exp(p, 1000, mon)
	check("đổi 1000 điểm: ok, trừ điểm, +100.000 EXP", r["ok"] and p.songjin_points == 2000 and (p.level > lv0 or p.current_exp == exp0 + 100000), [r, p.current_exp])
	check("đổi quá số điểm đang có: từ chối", not SongjinExchange.exchange_exp(p, 2500, mon)["ok"] and p.songjin_points == 2000)
	r = SongjinExchange.exchange_exp(p, 0, mon)
	check("đổi tất cả điểm (0): hết điểm", r["ok"] and p.songjin_points == 0, r)
	check("không điểm: từ chối", not SongjinExchange.exchange_exp(p, 0, mon)["ok"])
	p = _profile(90, 2_000_000)
	check("giới hạn tuần: 700.000 ok", SongjinExchange.exchange_exp(p, 700000, mon)["ok"])
	check("giới hạn tuần: thêm 1 điểm bị chặn", not SongjinExchange.exchange_exp(p, 1, mon + 100)["ok"] and p.songjin_points == 1_300_000)
	check("tuần sau: đổi lại được", SongjinExchange.exchange_exp(p, 1000, mon + 7 * 86400)["ok"])

	## Đạo cụ.
	p = _profile(90, 4000)
	r = SongjinExchange.buy(p, "6_1_2378", 2)
	check("đổi 2 Tứ Hải Tiêu Diêu Đơn: -2000 điểm, có trong túi", r["ok"] and p.songjin_points == 2000 and SongjinExchange.count_misc(p, "6_1_2378") == 2, r)
	check("món không trong cửa hàng điểm: từ chối", not SongjinExchange.buy(p, "1_0_0_1", 1)["ok"])
	check("thiếu điểm: từ chối", not SongjinExchange.buy(p, "6_1_2397", 2)["ok"] and p.songjin_points == 2000)
	var pill: ItemInstance = null
	for it in p.inventory:
		if it != null and it.misc_id == "6_1_2378":
			pill = it
	var u := UyThac.use(p, pill.ensure_uid() if pill else "")   ## uid gán lúc server gửi hồ sơ (to_dict)
	check("dùng Tứ Hải Tiêu Diêu Đơn: +1 giờ ủy thác x2.5", u["ok"] and int(p.uy_thac_bank.get("2.5", 0)) == 3600, [u, p.uy_thac_bank])
	check("đan Tống Kim KHÔNG bán ở cửa sổ Ủy thác", not UyThac.buy(_profile(90), "6_1_2378", 1)["ok"] and not UyThac.for_sale("6_1_2397") and UyThac.for_sale("6_1_74"))
	var gb := ItemGenerator.generate_misc("6_0_2")
	check("Gia Bào hoàn dùng được (tốc chạy 5 phút)", PotionEffect.usable(gb))
	check("Đại Lực hoàn dùng được", PotionEffect.usable(ItemGenerator.generate_misc("6_0_3")))

	## An Bang / Định Quốc.
	for i in SongjinExchange.GOLD.size():
		check("có món hoàng kim: %s" % SongjinExchange.GOLD[i][0], SongjinExchange.gold_index(i) >= 0)
	p = _profile(90, 60000)
	r = SongjinExchange.exchange_gold(p, 1)
	var got: ItemInstance = null
	for it in p.inventory:
		if it != null and it.gold_index >= 0:
			got = it
	check("đổi Định Quốc Ô Sa Phát Quán: -50.000 điểm, nhận đồ hoàng kim đúng món", r["ok"] and p.songjin_points == 10000 and got != null
		and got.gold_index == SongjinExchange.gold_index(1), [r, p.songjin_points])
	check("thiếu điểm đổi An Bang: từ chối", not SongjinExchange.exchange_gold(p, 5)["ok"] and p.songjin_points == 10000)
	check("chỉ số ngoài bảng: từ chối", not SongjinExchange.exchange_gold(p, 99)["ok"])

	## Nhạc Vương Kiếm.
	p = _profile(90)
	p.jade = 40
	for n in [50, 49]:
		var st := ItemGenerator.generate_misc(SongjinExchange.STONE_ID)
		st.count = n
		p.add_item(st)
	check("99 hồn thạch: chưa đúc được", not SongjinExchange.forge_sword(p)["ok"] and p.jade == 40)
	var st2 := ItemGenerator.generate_misc(SongjinExchange.STONE_ID)
	p.add_item(st2)
	p.jade = 29
	check("đủ hồn thạch nhưng thiếu KNB: không đúc, không mất hồn thạch", not SongjinExchange.forge_sword(p)["ok"] and SongjinExchange.count_misc(p, SongjinExchange.STONE_ID) == 100)
	p.jade = 40
	r = SongjinExchange.forge_sword(p)
	check("đúc Nhạc Vương Kiếm: -100 hồn thạch, -30 KNB, có kiếm", r["ok"] and SongjinExchange.count_misc(p, SongjinExchange.STONE_ID) == 0 and p.jade == 10
		and SongjinExchange.count_misc(p, SongjinExchange.SWORD_ID) == 1, [r, p.jade])

	## Thưởng vô song mãnh tướng (hạng do server tài khoản trả).
	p = _profile(90)
	check("không trong top 3: không thưởng", not SongjinExchange.claim_top(p, 0, mon)["ok"] and not SongjinExchange.claim_top(p, 4, mon)["ok"])
	var lv := p.level
	r = SongjinExchange.claim_top(p, 3, mon)
	check("hạng 3 tuần trước: nhận 200 triệu EXP", r["ok"] and p.level > lv, r)
	check("nhận lần 2 cùng tuần: từ chối", not SongjinExchange.claim_top(p, 3, mon + 3600)["ok"])
	check("info: đã nhận", bool(SongjinExchange.info(p, mon + 60)["claimed"]))
	check("tuần sau nhận tiếp được", SongjinExchange.claim_top(p, 1, mon + 7 * 86400)["ok"])

	## Bộ đếm tuần chỉ server ghi: game gửi bản sửa -> giữ bản server.
	var server := _profile(90, 100)
	server.songjin_week = {"w": 2971, "p": 100, "ex": 700000, "cl": 2970}
	var client := server.to_dict()
	client["songjin_week"] = {"w": 2971, "p": 999999, "ex": 0, "cl": 0}
	var merged := ProfileGuard.merge(server.to_dict(), client)
	check("ProfileGuard giữ songjin_week của server", int(merged["songjin_week"]["p"]) == 100 and int(merged["songjin_week"]["ex"]) == 700000, merged.get("songjin_week"))
	merged = ProfileGuard.merge(server.to_dict(), client, 0, true)
	check("ProfileGuard (chế độ dev) cũng giữ songjin_week", int(merged["songjin_week"]["p"]) == 100, merged.get("songjin_week"))
	var back := PlayerProfile.from_dict(server.to_dict())
	check("lưu / nạp hồ sơ giữ songjin_week", int(back.songjin_week.get("ex", 0)) == 700000 and int(back.songjin_week.get("cl", 0)) == 2970)

	print("RESULT songjin_exchange_tests: %d pass, %d fail" % [_pass, _fail])
	get_tree().quit(1 if _fail > 0 else 0)
