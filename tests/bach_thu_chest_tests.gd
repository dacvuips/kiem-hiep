extends Node
## Rương Bách Thú lúc online do server mở; thú mua ở cửa hàng cho đúng mã thịt đổi được.
##   KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/bach_thu_chest_tests.tscn

const MeatExchange := preload("res://systems/son_trang/meat_exchange.gd")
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

func _ready() -> void:
	var gs := GameServer.new()   ## không vào cây: không mở cổng
	var c := GameServer.Conn.new()
	c.gone = true
	c.hub = true
	c.saving = true   ## không gọi server tài khoản
	c.profile = PlayerProfile.new()
	c.profile.level = 150
	c.profile.add_item(ItemGenerator.generate_misc(MeatExchange.CHEST_ID, 0, 0, 3))
	c.data = c.profile.to_dict()
	var uid: String = c.profile.inventory[0].uid
	var gold := c.profile.gold
	gs._on_item_op(c, JSON.stringify({"op": "chest_open", "uid": "sai"}))
	check("sai uid: không mở", chests(c.profile) == 3 and c.profile.gold == gold)
	gs._on_item_op(c, JSON.stringify({"op": "chest_open", "uid": uid}))
	check("mở 1: trừ 1 rương, có đồ, lượng, EXP", chests(c.profile) == 2 and c.profile.inventory.size() >= 2 and c.profile.gold - gold >= 1000 and c.profile.gold - gold <= 3000
		and c.profile.current_exp >= 20000 and c.profile.current_exp <= 50000, [chests(c.profile), c.profile.inventory.size(), c.profile.gold - gold, c.profile.current_exp])
	check("mở xong lưu ngay", c.save_queued)
	## Về Hub: máy gửi lại hồ sơ vừa nhận -> server giữ đủ đồ (trước đây đồ lạ bị bỏ).
	var merged := ProfileGuard.merge(c.data, c.profile.to_dict())
	check("ra Hub: đồ trong rương còn nguyên", (merged["inventory"] as Array).size() == c.profile.inventory.size() and int(merged["gold"]) == c.profile.gold)
	check("EXP rương tính vào giới hạn ngày", int(c.profile.farm_meat["_x"]) == c.profile.current_exp, c.profile.farm_meat)
	check("bán rương cho NPC 500 lượng", ItemGenerator.generate_misc(MeatExchange.CHEST_ID, 0, 0, 1).get_sale_price() == 500)
	var full := PlayerProfile.new()
	MeatExchange.take_exp(full, MeatExchange.EXP_PER_DAY, int(Time.get_unix_time_from_system()))
	full.level = 150
	var fr := ItemConsumer.open_ruong_bach_thu(full)
	check("đủ 3 triệu: rương vẫn cho đồ, không cho EXP", fr["ok"] and fr["exp"] == 0 and full.current_exp == 0 and not full.inventory.is_empty() and "giới hạn" in fr["message"], fr)
	## Tỉ lệ trong rương.
	var golds := 0
	for i in 3000:
		var g := PlayerProfile.new()
		ItemConsumer.open_ruong_bach_thu(g)
		for it in g.inventory:
			golds += 1 if it.gold_index > 0 else 0
	check("Hoàng Kim ~3%", golds > 50 and golds < 135, golds)
	## Túi đầy.
	while c.profile.add_item(ItemGenerator.generate_misc("6_1_1476", 0, 0, 1)):
		pass
	gold = c.profile.gold
	var size := c.profile.inventory.size()
	gs._on_item_op(c, JSON.stringify({"op": "chest_open", "uid": uid}))
	check("túi đầy: giữ rương, không nhận nửa chừng", chests(c.profile) == 2 and c.profile.gold == gold and c.profile.inventory.size() == size)
	gs.free()

	GameManager.network_mode = GameManager.NetworkMode.OFFLINE
	var p := PlayerProfile.new()
	p.add_item(ItemGenerator.generate_misc(MeatExchange.CHEST_ID, 0, 0, 1))
	var r := ItemConsumer.use_item(p, p.inventory[0])
	check("offline: vẫn mở trên máy", r["ok"] and chests(p) == 0 and p.inventory.size() >= 1 and p.gold > 0, r)
	GameManager.network_mode = GameManager.NetworkMode.ONLINE
	p.add_item(ItemGenerator.generate_misc(MeatExchange.CHEST_ID, 0, 0, 1))
	for it in p.inventory.duplicate():
		if it.misc_id == MeatExchange.CHEST_ID:
			r = ItemConsumer.use_item(p, it)
	check("online mất kết nối: không mở, không mất rương", not r["ok"] and r["message"] != "" and chests(p) == 1, r)
	GameManager.network_mode = GameManager.NetworkMode.OFFLINE

	## Thú mua ở cửa hàng.
	var found := {}
	_collect(FarmNPCShop.SHOP_CATALOG, found)
	check("cửa hàng có đủ 4 loài", found.has_all(MeatExchange.ANIMAL_MEAT.keys()), found.keys())
	var lm := LivestockManager.new()
	for id in MeatExchange.ANIMAL_MEAT:
		var item: Dictionary = found[id]
		lm.animals.clear()
		lm.adopt_animal(item)
		var a = lm.animals[0]
		a.state = LivestockManager.AnimalState.READY
		var h := lm.harvest_animal(0)
		check("mua %s -> %s" % [id, h["product_name"]], not MeatExchange.recipe(h["product_id"]).is_empty() and h["product_name"] == MeatExchange.recipe(h["product_id"])["name"], h)
	lm.animals.clear()
	lm.adopt_animal({"animal_id": "bear", "name": "Gấu", "harvest_prod": "Mật Gấu"})
	check("thú khác giữ nguyên sản phẩm", lm.animals[0].product_id == "prod_bear" and lm.animals[0].product_name == "Mật Gấu")
	var old := LivestockManager.AnimalInfo.new()
	old.from_dict({"animal_id": "pig", "product_id": "prod_pig", "product_name": "Thịt Heo Sạch"})
	check("thú cũ đang nuôi được sửa mã", old.product_id == "produce_pork")
	var keep: Dictionary = FarmManager.to_dict().duplicate(true)
	var d := keep.duplicate(true)
	d["chest_produce"] = {"prod_pig": 2, "produce_pork": 1, "lua_vang": 4}
	FarmManager.from_dict(d)
	check("thịt mã cũ trong rương được gộp", FarmManager.farm_chest_produce == {"produce_pork": 3, "lua_vang": 4}, FarmManager.farm_chest_produce)
	FarmManager.from_dict(keep)
	print("RESULT pass=%d fail=%d" % [_pass, _fail])
	get_tree().quit(1 if _fail else 0)

func _collect(v: Variant, out: Dictionary) -> void:
	if v is Dictionary:
		if v.has("animal_id"):
			out[v["animal_id"]] = v
		for x in v.values():
			_collect(x, out)
	elif v is Array:
		for x in v:
			_collect(x, out)
