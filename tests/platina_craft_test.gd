extends Node

func _ready() -> void:
	print("=== RUNNING PLATINA CRAFT TEST ===")
	var profile := PlayerProfile.new()
	profile.gold = 200_000_000

	# 1. Tạo món Hoàng Kim Mộng Long Chính Hồng Tăng Mão (row 0 -> pid 1, taskrate 4)
	var g_idx := ItemDatabase.gold_index_of_row(0)
	assert(g_idx >= 0, "Gold row 0 must exist")
	var gold_helm := ItemGenerator.generate_gold(g_idx, 10, 12345)
	assert(gold_helm != null and gold_helm.is_gold() and not gold_helm.is_platina(), "Generated gold helm")
	gold_helm.ensure_uid()
	profile.add_item(gold_helm)

	# 2. Thêm nguyên liệu chế Bạch Kim: 1 Bổ Thiên Thạch (trung), 1 Huyền Tinh cấp 8, 1 Thần bí khoáng thạch
	var bt_mid := ItemGenerator.generate_misc(Compound.BO_THIEN_TRUNG, 1, 0, 1)
	var xj8 := ItemGenerator.generate_misc(Compound.XUANJING, 8, 0, 1)
	var tb := ItemGenerator.generate_misc(Compound.THAN_BI_KHOANG, 1, 0, 1)
	for m in [bt_mid, xj8, tb]:
		m.ensure_uid()
		profile.add_item(m)

	# 3. Kiểm tra plan PLATINA_FORGE -> 100%, phí 1000 vạn
	var p := Compound.plan(profile, Compound.Op.PLATINA_FORGE, [gold_helm, bt_mid, xj8, tb])
	assert(p["ok"], "Platina forge plan must be ok: " + str(p["error"]))
	assert(int(p["cost"]) == 10_000_000, "Cost must be 10,000,000")
	assert(absf(float(p["outcomes"][0]["prob"]) - 1.0) < 0.0001, "Forge prob must be 100%")
	assert(str(p.get("platina_preview", "")) != "", "Platina preview must not be empty")

	# 4. Chạy PLATINA_FORGE
	var res := Compound.run(profile, Compound.Op.PLATINA_FORGE, [gold_helm.uid, bt_mid.uid, xj8.uid, tb.uid])
	assert(res["ok"] and res["success"], "Forge must succeed: " + str(res["message"]))
	assert(profile.gold == 190_000_000, "Gold deducted by 10,000,000")
	assert(profile.inventory.size() == 1, "Only 1 platina item left in inventory")

	var plat: ItemInstance = profile.inventory[0]
	assert(plat.is_platina() and plat.platina_level == 0, "Item must be Platina +0")
	assert(plat.get_display_name().begins_with("[Thiên Tứ]"), "Display name has [Thiên Tứ]: " + plat.get_display_name())
	assert(RarityRing.color_of(plat) == RarityRing.PLATINA, "RarityRing must be PLATINA")

	# 5. Kiểm tra save/load roundtrip
	var reloaded := ItemInstance.from_dict(plat.to_dict())
	assert(reloaded.is_platina() and reloaded.platina_level == 0 and reloaded.platina_ratios.size() == 6, "Save/load roundtrip")

	# 6. Nâng cấp cấp 0 -> 1 với 1 Bổ Thiên Thạch (trung) = 100M / (4 * 20M) = 1.25 -> clamp 1.0 (100%)
	var bt_up := ItemGenerator.generate_misc(Compound.BO_THIEN_TRUNG, 1, 0, 1)
	bt_up.ensure_uid()
	profile.add_item(bt_up)
	var p_up := Compound.plan(profile, Compound.Op.PLATINA_UPGRADE, [plat, bt_up], [])
	assert(p_up["ok"], "Upgrade plan must be ok: " + str(p_up["error"]))
	assert(absf(float(p_up["outcomes"][0]["prob"]) - 1.0) < 0.0001, "100M / 80M = 100%")
	var res_up := Compound.run(profile, Compound.Op.PLATINA_UPGRADE, [plat.uid, bt_up.uid], [])
	assert(res_up["ok"] and res_up["success"], "Upgrade 0->1 must succeed")
	plat = profile.inventory[0]
	assert(plat.platina_level == 1, "Must be Platina +1")
	# Dòng 1 lifemax_v ở cấp 0 (ratio=1.0) = 200, cấp 10 = 300 -> cấp 1 = 210
	assert(int(plat.magic[0]["value"][0]) == 210, "Level 1 lifemax_v should be 210, got %d" % int(plat.magic[0]["value"][0]))

	# 7. Kiểm tra thất bại giữ nguyên đồ (cấp 6 -> 7 thiếu Bắc Đẩu báo lỗi, có Bắc Đẩu Quyển 1 + Bổ Thiên tiểu -> xác suất 20M / (4 * 300M) = 1.67%)
	plat.platina_level = 6
	var bt_small := ItemGenerator.generate_misc(Compound.BO_THIEN_TIEU, 1, 0, 1)
	bt_small.ensure_uid()
	profile.add_item(bt_small)
	var p_no_book := Compound.plan(profile, Compound.Op.PLATINA_UPGRADE, [plat, bt_small], [])
	assert(not p_no_book["ok"], "Level 6->7 without Bac Dau book 1 must fail validation")

	var book1 := ItemGenerator.generate_misc("6_1_2127", 1, 0, 1)
	book1.ensure_uid()
	profile.add_item(book1)
	var p_with_book := Compound.plan(profile, Compound.Op.PLATINA_UPGRADE, [plat, bt_small], [book1])
	assert(p_with_book["ok"], "Level 6->7 with Bac Dau book 1 must be ok: " + str(p_with_book["error"]))
	var expected_prob := 20_000_000.0 / (4.0 * 300_000_000.0)
	assert(absf(float(p_with_book["outcomes"][0]["prob"]) - expected_prob) < 0.0001, "Prob must match formula")

	# Ép seed rng cho thất bại -> giữ nguyên đồ Bạch Kim, mất bt_small + book1
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var res_fail := Compound.run(profile, Compound.Op.PLATINA_UPGRADE, [plat.uid, bt_small.uid], [book1.uid], rng)
	assert(res_fail["ok"], "Run must return ok")
	if not res_fail["success"]:
		assert(profile.inventory.size() == 1 and profile.inventory[0].is_platina() and profile.inventory[0].platina_level == 6,
			"Failed upgrade must preserve platina equip at level 6")

	print("=== ALL PLATINA CRAFT TESTS PASSED! ===")
	get_tree().quit(0)
