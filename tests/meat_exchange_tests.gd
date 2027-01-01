extends Node
## Đổi thịt ở Trù Thần lúc online: server giữ số thịt + trao EXP, lượng, rương; máy người chơi không tự sửa được.
##   KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/meat_exchange_tests.tscn

const MeatExchange := preload("res://systems/son_trang/meat_exchange.gd")
const PORK := "produce_pork"
var _pass := 0
var _fail := 0

func check(test_name: String, ok: bool, info: Variant = "") -> void:
	print(("PASS " if ok else "FAIL ") + test_name + ("" if ok else "  " + str(info)))
	if ok:
		_pass += 1
	else:
		_fail += 1

func chests(p: PlayerProfile) -> int:
	var n := 0
	for it in p.inventory:
		if it.misc_id == MeatExchange.CHEST_ID:
			n += it.count
	return n

func op(gs: GameServer, c: GameServer.Conn, o: String, id: String, n: int) -> void:
	gs._on_item_op(c, JSON.stringify({"op": o, "id": id, "n": n}))

func _ready() -> void:
	var gs := GameServer.new()   ## không vào cây: không mở cổng
	gs.exp_mult = 5.0
	var c := GameServer.Conn.new()
	c.gone = true   ## không gửi gói
	c.hub = true
	c.saving = true   ## không gọi server tài khoản: lần lưu chỉ xếp hàng
	c.profile = PlayerProfile.new()
	c.profile.level = 100
	c.data = c.profile.to_dict()
	var gold := c.profile.gold
	op(gs, c, "meat_exchange", PORK, 1)
	check("không có thịt: không đổi được", c.profile.gold == gold and chests(c.profile) == 0)
	op(gs, c, "meat_add", PORK, 3)
	check("nhập 3 miếng", MeatExchange.count_of(c.profile, PORK) == 3 and int(c.data["farm_meat"][PORK]) == 3)
	for bad in [["hack", 1], [PORK, 6], [PORK, 0], [PORK, -5]]:
		op(gs, c, "meat_add", bad[0], bad[1])
	op(gs, c, "meat_exchange", PORK, -1)
	op(gs, c, "meat_exchange", PORK, 4)
	check("loại lạ / số sai / đổi quá số có: bị từ chối", MeatExchange.count_of(c.profile, PORK) == 3 and not c.profile.farm_meat.has("hack") and c.profile.gold == gold)
	var exp0 := c.profile.current_exp
	var lv := c.profile.level
	op(gs, c, "meat_exchange", PORK, 2)
	check("đổi 2: +400 lượng, tối đa 2 rương, còn 1 thịt", c.profile.gold == gold + 400 and chests(c.profile) <= 2 and MeatExchange.count_of(c.profile, PORK) == 1,
		[c.profile.gold - gold, chests(c.profile), c.profile.farm_meat])
	var need := PlayerProfile.new()
	need.level = lv
	check("đổi 2: +10000 EXP, không nhân hệ số hạ quái", c.profile.current_exp + (need.get_exp_to_next_level() if c.profile.level > lv else 0) == exp0 + 10000, [c.profile.level, c.profile.current_exp])
	check("đổi xong lưu ngay", c.save_queued)
	## Máy gửi hồ sơ tự sửa số thịt: server giữ bản của nó, kể cả chế độ tin máy.
	var hacked := c.profile.to_dict()
	hacked["farm_meat"] = {PORK: 999}
	for trust in [false, true]:
		check("ProfileGuard giữ số thịt (trust=%s)" % trust, int(ProfileGuard.merge(c.data, hacked, 0, trust)["farm_meat"][PORK]) == 1)
	check("nhân vật mới không mang thịt vào", (ProfileGuard.sanitize_new(hacked)["farm_meat"] as Dictionary).is_empty())
	## Hạn mức: không bơm thịt vô hạn, không reset khi vào lại (nằm trong hồ sơ).
	var p := PlayerProfile.new()
	var ok := 0
	for i in 200:
		p = PlayerProfile.from_dict(p.to_dict())
		if MeatExchange.deposit(p, PORK, 5, 1000) == "":
			ok += 1
	check("nhập dồn tối đa 240 miếng", ok * 5 == 240, ok * 5)
	check("chờ 5 giây nhập thêm được 5", MeatExchange.deposit(p, PORK, 5, 1005) == "" and MeatExchange.deposit(p, PORK, 1, 1005) != "")
	## Túi đầy: không mất gì.
	while p.add_item(ItemGenerator.generate_misc("6_1_1476", 0, 0, 1)):
		pass
	gold = p.gold
	var r := MeatExchange.exchange(p, PORK, 10, 1005)
	check("túi đầy: từ chối, giữ nguyên thịt + lượng", r["error"] != "" and MeatExchange.count_of(p, PORK) == 245 and p.gold == gold, r)
	## Tỉ lệ ra rương.
	for rec in MeatExchange.RECIPES:
		var rate := MeatExchange.roll_chests(rec, 50000) / 50000.0
		check("%s: ra rương ~%d%%" % [rec["name"], roundi(rec["chest"] * 100)], absf(rate - rec["chest"]) < 0.01, rate)
	## Giới hạn 3 triệu EXP / ngày, tính theo giờ Việt Nam, nằm trong hồ sơ nên vào lại không reset.
	var q := PlayerProfile.new()
	q.farm_meat = {PORK: 1000}
	var noon := 20000 * 86400 - 7 * 3600 + 43200
	var total := 0
	for i in 7:
		q = PlayerProfile.from_dict(JSON.parse_string(JSON.stringify(q.to_dict())))
		total += int(MeatExchange.exchange(q, PORK, 100, noon + i)["exp"])
	check("7 x 100 miếng heo: nhận đúng 3.000.000 EXP", total == 3000000, total)
	gold = q.gold
	r = MeatExchange.exchange(q, PORK, 1, noon + 43199)
	check("hết giới hạn: EXP 0, vẫn nhận lượng, có báo", r["error"] == "" and r["exp"] == 0 and q.gold == gold + 200 and "giới hạn" in r["text"], r)
	check("qua 0 giờ VN: tính lại", MeatExchange.exchange(q, PORK, 1, noon + 43200)["exp"] == 5000)
	c.hub = false
	op(gs, c, "meat_exchange", PORK, 1)
	check("ngoài kết nối sảnh: không đổi", MeatExchange.count_of(c.profile, PORK) == 1)
	gs.free()
	## Offline: vẫn dùng rương trên máy như cũ.
	GameManager.network_mode = GameManager.NetworkMode.OFFLINE
	var keep: Dictionary = FarmManager.farm_chest_produce.duplicate()
	FarmManager.farm_chest_produce = {}
	FarmManager.store_animal_product(PORK, 2)
	check("offline: thịt vào rương trên máy", FarmManager.get_meat_count(PORK) == 2 and int(FarmManager.farm_chest_produce[PORK]) == 2)
	FarmManager.farm_chest_produce = keep
	print("RESULT pass=%d fail=%d" % [_pass, _fail])
	get_tree().quit(1 if _fail else 0)
