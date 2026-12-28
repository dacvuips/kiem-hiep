extends Node

func _ready() -> void:
	print("\n=================================================================")
	print("=== KIỂM THỬ: LỌC SKILL THEO VŨ KHÍ & 12 SURVIVOR PERKS (5 TẦNG) ===")
	print("=================================================================\n")

	_test_weapon_filtering_and_support_skills_hidden()
	_test_ranged_first_in_training_maps()
	_test_no_non_damage_skills_offered()
	_test_weapon_required_to_enter()
	_test_3d_name_hp_ignores_state_layers()
	_test_luyen_map_progression()
	_test_offline_stage_exp_x10()
	_test_12_survivor_perks_5_tiers()
	_test_bullet_mechanics()

	print("\n=================================================================")
	print(">>> TẤT CẢ CÁC BƯỚC KIỂM THỬ ĐÃ ĐẠT 100% THÀNH CÔNG! <<<")
	print("=================================================================\n")
	get_tree().quit(0)

func _test_weapon_filtering_and_support_skills_hidden() -> void:
	print("[*] BƯỚC 1: Kiểm thử lọc kỹ năng Cái Bang theo vũ khí & Ẩn skill hỗ trợ")

	# Trường hợp A: Cái Bang KHÔNG cầm bổng (tay không: weapon_class = -1)
	SurvivorManager.init_pool("cai_bang", -1)
	print("  -> Số lượng skill tấn công khi KHÔNG cầm bổng: %d" % SurvivorManager.pool_skills.size())
	for s in SurvivorManager.pool_skills:
		assert(s.weapon_limit != 2, "Khi không cầm bổng thì tuyệt đối KHÔNG được có skill đòi bổng (weapon_limit == 2): %s" % s.skill_name)
		assert(not s.is_aura, "Không được chứa skill hào quang: %s" % s.skill_name)
		assert(s.category == SkillDefinition.SkillCategory.ACTIVE, "Phải là skill chủ động ACTIVE: %s" % s.skill_name)
		assert(not SectSkillController.is_self_buff(s), "Không được chứa skill buff bản thân: %s" % s.skill_name)
		assert(s.target_enemy or s.is_main_attack or s.base_damage > 0.0 or not s.damage_types.is_empty(), "Skill phải là skill tấn công gây dame: %s" % s.skill_name)
	print("  => Cái Bang không cầm bổng: Đã ẩn toàn bộ skill bổng và skill hỗ trợ: PASS")

	# Trường hợp B: Cái Bang CÓ CẦM BỔNG (weapon_class = 2)
	SurvivorManager.init_pool("cai_bang", 2)
	print("  -> Số lượng skill tấn công khi CÓ CẦM BỔNG: %d" % SurvivorManager.pool_skills.size())
	var has_stick_skill := false
	for s in SurvivorManager.pool_skills:
		if s.weapon_limit == 2:
			has_stick_skill = true
		assert(s.weapon_limit == 2 or s.weapon_limit == -2, "Chỉ được chứa skill bổng (2) hoặc không hạn chế (-2): %s" % s.skill_name)
		assert(not s.is_aura and s.category == SkillDefinition.SkillCategory.ACTIVE and not SectSkillController.is_self_buff(s), "Không được chứa skill hỗ trợ: %s" % s.skill_name)
	assert(has_stick_skill, "Khi cầm bổng phải xuất hiện skill bổng (ví dụ Bổng Đả Ác Cẩu, Đả Cẩu Bổng...)")
	print("  => Cái Bang cầm bổng: Hiển thị đúng các skill bổng và ẩn skill hỗ trợ: PASS")

	# Trường hợp C: Võ Đang kiếm vs quyền
	SurvivorManager.init_pool("vo_dang", 0) # Kiếm
	print("  -> Võ Đang Cầm Kiếm (weapon_class = 0): %d skill" % SurvivorManager.pool_skills.size())
	for s in SurvivorManager.pool_skills:
		assert(s.weapon_limit == 0 or s.weapon_limit == -2, "Võ Đang Kiếm chỉ chứa skill kiếm hoặc không hạn chế: %s" % s.skill_name)
	print("  => Lọc kỹ năng theo vũ khí: PASS!\n")

## Vượt Ải / Luyện chỉ đưa ra chiêu gây sát thương: không bùa chú trạng thái (VD Hỏa Liên Phần Hoa — Thiên Nhẫn,
## target_enemy nhưng chỉ có meleedamagereturn_p) ở bất kỳ phái / vũ khí nào.
func _test_no_non_damage_skills_offered() -> void:
	print("[*] Kiểm thử loại skill không gây sát thương khỏi lựa chọn Vượt Ải / Luyện")
	var huolian: SkillDefinition = null
	for s in SectRegistry.get_by_id("thien_nhan_giao").skills:
		if s != null and s.id == "thien_nhan_huolian_fenhua":
			huolian = s
	assert(huolian != null, "Thiếu skill Hỏa Liên Phần Hoa trong dữ liệu Thiên Nhẫn")
	assert(huolian.target_enemy and huolian.is_state_skill(), "Hỏa Liên Phần Hoa phải là bùa trạng thái (không có thuộc tính sát thương)")
	assert(not SurvivorManager.is_damage_attack(huolian), "Hỏa Liên Phần Hoa không gây sát thương -> không được đưa ra lựa chọn")
	for field in [{}, {"survivor_mode": true}]:
		GameManager.field_map = field
		for sect in SectRegistry.load_all():
			for weapon in [-1, 0, 1, 2, 3, 4, 7, 8, 100, 101, 102]:
				SurvivorManager.init_pool(sect.id, weapon)
				for s in SurvivorManager.pool_skills:
					assert(not s.is_state_skill(), "%s / vũ khí %d: skill trạng thái không gây sát thương lọt vào lựa chọn: %s" % [sect.id, weapon, s.skill_name])
					assert(s.id != huolian.id, "Hỏa Liên Phần Hoa lọt vào lựa chọn (%s, vũ khí %d)" % [sect.id, weapon])
	GameManager.field_map = {}
	print("  => Không còn skill trạng thái / buff không gây sát thương trong lựa chọn: PASS\n")

## Vào Vượt Ải / Luyện offline phải cầm vũ khí chưa hỏng (Hub / cửa sổ chọn map chặn lại, báo người chơi đi trang bị).
func _test_weapon_required_to_enter() -> void:
	print("[*] Kiểm thử bắt cầm vũ khí trước khi vào Vượt Ải / Luyện")
	var old_mode = GameModeManager.current_mode
	GameModeManager.current_mode = GameModeManager.Mode.OFFLINE
	var p := PlayerProfile.new()
	assert(SurvivorManager.weapon_required_reason(p) != "", "Tay không phải bị chặn vào Vượt Ải / Luyện")
	var weapon := ItemGenerator.generate(ItemDatabase.Detail.MELEE, 0, 3, 0, [], 0, 11)
	p.equipment[Equipment.Part.WEAPON] = weapon
	assert(SurvivorManager.weapon_required_reason(p) == "", "Cầm vũ khí thì được vào")
	if ItemDurability.has_durability(weapon):
		weapon.durability = 0
		assert(SurvivorManager.weapon_required_reason(p) != "", "Vũ khí hỏng (độ bền 0) phải bị chặn")
	assert(SurvivorManager.entry_needs_weapon({"survivor_mode": true}), "Map Luyện survivor_mode cần vũ khí")
	assert(SurvivorManager.entry_needs_weapon({"stage": StageData.new()}), "Vượt Ải theo ải cần vũ khí")
	assert(not SurvivorManager.entry_needs_weapon({"id": 1}), "Map thường không cần vũ khí")
	GameModeManager.current_mode = GameModeManager.Mode.ONLINE
	assert(not SurvivorManager.entry_needs_weapon({"survivor_mode": true}), "Online không áp dụng")
	GameModeManager.current_mode = old_mode
	print("  => Bắt cầm vũ khí trước khi vào: PASS\n")

## 3D: tên + thanh máu đặt theo đỉnh lớp THÂN — hình trạng thái (lửa Hỏa Liên Phần Hoa...), bóng / vòng dưới chân động
## cao thấp mỗi frame không được làm tên nhảy lên xuống.
func _test_3d_name_hp_ignores_state_layers() -> void:
	print("[*] Kiểm thử 3D: đỉnh tên / thanh máu bỏ qua hình trạng thái")
	assert(ActorFrames3D.is_body_layer({}), "Lớp thân phải tính đỉnh")
	assert(not ActorFrames3D.is_body_layer({"soft": true}), "Hình trạng thái (soft) không tính đỉnh")
	assert(not ActorFrames3D.is_body_layer({"soft": true, "ground": true}), "Vòng dưới chân không tính đỉnh")
	assert(not ActorFrames3D.is_body_layer({"ground": true}), "Bóng dưới chân không tính đỉnh")
	print("  => Đỉnh tên / thanh máu 3D chỉ theo lớp thân: PASS\n")

## Luyện offline: trong 1 nhóm cấp, map 1 mở sẵn, map sau mở khi đã hạ boss cuối map trước; máu quái x1, x2, x3...;
## map đã qua vẫn vào lại được; sao tốt nhất được giữ.
func _test_luyen_map_progression() -> void:
	print("[*] Kiểm thử mở khoá lần lượt map Luyện 1x")
	var old_mode = GameModeManager.current_mode
	GameModeManager.current_mode = GameModeManager.Mode.OFFLINE
	var maps: Array = MapCatalog.in_tier(1).filter(func(m: Dictionary) -> bool: return MapCatalog.is_playable(m))
	assert(maps.size() >= 2, "Nhóm 1x phải có ít nhất 2 map chơi được")
	var p := PlayerProfile.new()
	assert(SurvivorManager.luyen_unlocked(p, maps[0]), "Map đầu nhóm luôn mở")
	assert(not SurvivorManager.luyen_unlocked(p, maps[1]), "Map 2 khoá khi chưa qua map 1")
	assert(SurvivorManager.luyen_hp_mult(maps[1]) > SurvivorManager.luyen_hp_mult(maps[0]), "Map sau máu quái cao hơn")
	assert(SurvivorManager.luyen_hp_mult(MapCatalog.in_tier(1)[0]) == 1, "Map 1 máu x1")
	p.set_luyen_stars(int(maps[0]["id"]), 2)
	assert(SurvivorManager.luyen_unlocked(p, maps[1]), "Qua map 1 thì mở map 2")
	assert(SurvivorManager.luyen_unlocked(p, maps[0]), "Map đã qua vẫn vào lại được")
	if maps.size() >= 3:
		assert(not SurvivorManager.luyen_unlocked(p, maps[2]), "Map 3 vẫn khoá khi chưa qua map 2")
	p.set_luyen_stars(int(maps[0]["id"]), 1)
	assert(p.get_luyen_stars(int(maps[0]["id"])) == 2, "Giữ sao tốt nhất")
	var p2 := PlayerProfile.from_dict(p.to_dict())
	assert(p2.get_luyen_stars(int(maps[0]["id"])) == 2, "Sao Luyện phải được lưu / nạp lại")
	GameModeManager.current_mode = GameModeManager.Mode.ONLINE
	assert(SurvivorManager.luyen_unlocked(PlayerProfile.new(), maps[1]), "Online không khoá map")
	GameModeManager.current_mode = old_mode
	print("  => Mở khoá lần lượt map Luyện + sao: PASS\n")

## Vượt Ải offline: kinh nghiệm thưởng x10 so với online.
func _test_offline_stage_exp_x10() -> void:
	print("[*] Kiểm thử EXP Vượt Ải offline x10")
	var old_mode = GameModeManager.current_mode
	GameModeManager.current_mode = GameModeManager.Mode.ONLINE
	var online_range := StageRewards.get_exp_range(3)
	GameModeManager.current_mode = GameModeManager.Mode.OFFLINE
	assert(StageRewards.offline_exp_mult() == 10, "Offline nhân EXP x10")
	assert(StageRewards.get_exp_range(3) == online_range * 10, "Khoảng EXP ải offline phải gấp 10 online")
	var r1 := SurvivorManager.luyen_rewards(1, true, 1)
	var r2 := SurvivorManager.luyen_rewards(1, true, 2)
	var r5 := SurvivorManager.luyen_rewards(1, true, 5)
	assert(int(r2["exp"]) > int(r1["exp"]) and int(r5["exp"]) > int(r2["exp"]), "Map càng sau EXP càng cao")
	assert(int(r5["exp"]) == int(round(int(r1["exp"]) * 1.8)), "Map 5 EXP x1.8 so với map 1")
	GameModeManager.current_mode = old_mode
	print("  => EXP Vượt Ải offline x10: PASS\n")

## Luyện / Tinh anh offline: có chiêu đánh xa hợp vũ khí thì danh sách chỉ gồm đánh xa + bay nhảy, không có thì giữ chiêu cận chiến.
func _test_ranged_first_in_training_maps() -> void:
	print("[*] Kiểm thử ưu tiên chiêu đánh xa ở map Luyện / Tinh anh")
	GameModeManager.current_mode = GameModeManager.Mode.OFFLINE
	for sect in SectRegistry.load_all():
		var melee_only: Array[int] = []
		var empty: Array[int] = []
		for weapon in [-1, 0, 1, 2, 3, 4, 7, 8, 100, 101, 102]:
			GameManager.field_map = {}
			SurvivorManager.init_pool(sect.id, weapon)
			var all := SurvivorManager.pool_skills.duplicate()
			GameManager.field_map = {"survivor_mode": true}
			SurvivorManager.init_pool(sect.id, weapon)
			var pool := SurvivorManager.pool_skills.duplicate()
			var ranged := all.filter(SurvivorManager.is_ranged_attack)
			var want := all.filter(func(sk): return SurvivorManager.is_ranged_attack(sk) or SurvivorManager.is_dash_attack(sk))
			assert(pool == (want if not ranged.is_empty() else all), "%s vũ khí %d: danh sách chiêu sai" % [sect.id, weapon])
			if all.is_empty():
				empty.append(weapon)
			elif ranged.is_empty():
				melee_only.append(weapon)
		print("  -> %s: chỉ đánh gần với vũ khí %s%s" % [sect.id, melee_only, (", KHÔNG có chiêu với %s" % [empty]) if not empty.is_empty() else ""])
	GameManager.field_map = {}
	print("  => Ưu tiên đánh xa: PASS\n")

func _test_12_survivor_perks_5_tiers() -> void:
	print("[*] BƯỚC 2: Kiểm thử 12 Kỹ năng Bổ trợ (Survivor Perks) nâng 5 tầng")
	SurvivorPerks.reset()
	assert(SurvivorPerks.PERK_DEFINITIONS.size() == 12, "Phải có đầy đủ 12 loại perk")

	var dummy_player = CharacterBody2D.new()
	dummy_player.set("max_health", 1000.0)
	dummy_player.set("health", 1000.0)
	dummy_player.set("base_max_health", 1000.0)
	dummy_player.set("speed", 250.0)
	dummy_player.set("base_speed", 250.0)

	for perk_key in SurvivorPerks.PERK_DEFINITIONS.keys():
		var icon_tex := SurvivorPerks.get_perk_icon(perk_key)
		assert(icon_tex != null, "Icon của perk [%s] phải được nạp thành công (Texture2D)" % perk_key)
		var def = SurvivorPerks.PERK_DEFINITIONS[perk_key]
		assert(SurvivorPerks.get_perk_level(perk_key) == 0, "Ban đầu perk %s ở cấp 0" % perk_key)
		assert(def.desc_levels.size() == 5, "Mỗi perk phải có mô tả cho cả 5 tầng nâng cấp: %s" % perk_key)

		# Nâng từ tầng 1 đến tầng 5
		for tier in range(1, 6):
			var res_tier := SurvivorPerks.upgrade_perk(perk_key, dummy_player)
			assert(res_tier == tier, "Nâng perk %s lên tầng %d" % [perk_key, tier])
			assert(SurvivorPerks.get_perk_level(perk_key) == tier, "Cấp hiện tại phải là %d" % tier)

		assert(SurvivorPerks.is_perk_maxed(perk_key), "Đạt tầng 5 phải được đánh dấu max tầng")
		# Thử nâng tiếp tầng 6 -> vẫn giữ ở tầng 5
		var over_tier := SurvivorPerks.upgrade_perk(perk_key, dummy_player)
		assert(over_tier == 5, "Không thể vượt quá tầng 5")
		print("  -> Perk [%s - %s]: 5 tầng nâng cấp thành công" % [def.name, def.subtitle])

	print("  => Toàn bộ 12 perks nâng 5 tầng: PASS!\n")

func _test_bullet_mechanics() -> void:
	print("[*] BƯỚC 3: Kiểm thử các hàm tính toán cơ chế đạn & phòng vệ")
	# 1. Hút máu (Life leech)
	assert(is_equal_approx(SurvivorPerks.get_life_leech_ratio(), 0.025), "Cấp 5 hút máu 2.5% (= 0.025)")

	# 2. Đạn dội (Bounce): cấp 5 dội 5 lần
	assert(SurvivorPerks.get_bounce_count() == 5, "Cấp 5 dội 5 lần")

	# 3. Đạn xuyên (Pierce): cấp 5 xuyên vô hạn (999)
	assert(SurvivorPerks.get_pierce_count() == 999, "Cấp 5 xuyên vô hạn")

	# 4. Kích thước đạn: cấp 5 gấp đôi (+100% -> scale 2.0)
	assert(is_equal_approx(SurvivorPerks.get_bullet_scale(), 2.0), "Cấp 5 scale đạn = 2.0")

	# 5. Đạn sau lưng: cấp 5 bắn 5 tia
	assert(SurvivorPerks.get_rear_bullet_count() == 5, "Cấp 5 bắn 5 tia sau lưng")

	# 6. Đòn đánh nối tiếp: cấp 5 tỉ lệ 100%
	assert(is_equal_approx(SurvivorPerks.get_combo_cast_chance(), 1.0), "Cấp 5 tỉ lệ combo cast = 100%")

	# 7. Tầm đánh & Sát thương
	assert(is_equal_approx(PlayerStats.range_multiplier, 1.75), "Cấp 5 tầm đánh +75% (= 1.75)")
	assert(is_equal_approx(PlayerStats.damage_multiplier, 2.0), "Cấp 5 sát thương +100% (= 2.0)")

	print("  => Kiểm thử cơ chế đạn, hút máu, khiên phòng vệ: PASS!\n")
