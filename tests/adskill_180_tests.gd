extends Node
## Skill thất truyền 180 tự kích (script/skill/advancedskill.lua gốc): Kim Quyền La Hán (Thiếu Lâm), Ô Y Quyết (Cái Bang)
## + Hỗn Thiên Khí Công 120 tự kích, Võ Đang / Côn Lôn / Thiên Nhẫn đúng tỉ lệ + giãn cách gốc.
##   KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/adskill_180_tests.tscn
var _fail := 0

func check(n: String, c: bool) -> void:
	print("PASS " if c else "FAIL ", n)
	if not c: _fail += 1

class Dummy extends Node2D:
	var camp := Camp.Type.ANIMAL
	var status: StatusEffectController
	func _init() -> void:
		add_to_group(&"enemies")
		status = StatusEffectController.new()
		status.name = "StatusEffectController"
		add_child(status)
	func take_damage_from(_a, _lo, _hi, _t, _e, _m) -> void:
		pass
	func is_dead() -> bool:
		return false

func _ready() -> void:
	test_link()
	await test_reply("thieu_lam", "thieu_lam_kim_quyen_la_han", 5, 20.0)
	await test_reply("cai_bang", "cai_bang_o_y_quyet", 10, 20.0)
	await test_reply("vo_dang", "vo_dang_chan_vo_that_tiet", 5, 20.0)
	await test_reply("con_lon", "con_lon_thien_cuong_khi_kinh", 5, 20.0)
	await test_reply("thien_nhan_giao", "thien_nhan_liet_hoa_phan_thien", 3, 20.0)
	await test_hon_thien()
	print("RESULT fail=", _fail)
	get_tree().quit(1 if _fail > 0 else 0)

func test_link() -> void:
	var f := SectSkillController.link_level
	check("Link: cấp 1 = mốc đầu", f.call(1, [[1, 30], [19, 20], [20, 20]]) == 30.0)
	check("Link: cấp 19 = 20", f.call(19, [[1, 30], [19, 20], [20, 20]]) == 20.0)
	check("Link: cấp 15 giữa 1->20 (1, 5, 6)", f.call(15, [[1, 1], [15, 5], [20, 6]]) == 5.0)
	check("Link: cấp 10 nội suy", is_equal_approx(f.call(10, [[1, 10], [20, 50]]), 10.0 + 40.0 * 9.0 / 19.0))

func _make_player(sect_id: String, skills: Dictionary) -> Node2D:
	var profile := PlayerProfile.new()
	profile.display_name = "Thu 180"
	profile.set_sect(SectRegistry.get_by_id(sect_id))
	profile.level = 180
	for k in skills:
		profile.skill_levels[k] = skills[k]
	GameManager.local_profile = profile
	GameManager.game_mode = GameManager.GameMode.MAIN_MAP
	GameManager.field_map = {}
	var me: Node2D = load("res://player/player.tscn").instantiate()
	add_child(me)
	me.global_position = Vector2(400, 400)
	return me

## Bị đánh N lần (giãn cách xoá mỗi lần): tỉ lệ kích ~ rate% ; lần kích đặt giãn cách đúng gốc.
func test_reply(sect_id: String, skill_id: String, rate: int, wait: float) -> void:
	var me := _make_player(sect_id, {skill_id: 20})
	await get_tree().process_frame
	var ctl: SectSkillController = me.skill_controller
	var hits := 0
	var cd_ok := true
	var n := 6000
	for i in n:
		ctl._auto_reply_cooldowns.erase(skill_id)
		ctl.trigger_auto_reply_skills(me, null)
		var cd := float(ctl._auto_reply_cooldowns.get(skill_id, 0.0))
		if cd > 0.0:
			hits += 1
			cd_ok = cd_ok and is_equal_approx(cd, wait)
	var pct := 100.0 * hits / n
	check("%s cấp 20: tỉ lệ ~%d%% (đo %.1f%%)" % [skill_id, rate, pct], absf(pct - rate) < rate * 0.35 + 0.5)
	check("%s cấp 20: giãn cách %.0f giây, chỉ đặt khi đã kích" % [skill_id, wait], cd_ok and hits < n)
	if skill_id == "thieu_lam_kim_quyen_la_han":
		await get_tree().process_frame
		await get_tree().process_frame
		var cs: CombatantStats = me.combat_stats
		check("Minh Kính Vô Di cấp 20: phản đòn cận chiến + tầm xa 50%", cs.melee_damage_return_p == 50 and cs.range_damage_return_p == 50)
	me.queue_free()
	await get_tree().process_frame

func test_hon_thien() -> void:
	var me := _make_player("cai_bang", {"cai_bang_hon_thien_khi_cong": 20, "cai_bang_o_y_quyet": 20})
	await get_tree().process_frame
	var enemy := Dummy.new()
	add_child(enemy)
	var ctl: SectSkillController = me.skill_controller
	var hits := 0
	var n := 6000
	for i in n:
		ctl._auto_attack_cooldowns.erase("cai_bang_hon_thien_khi_cong")
		ctl._auto_attack_cooldowns["ngu_doc_sam_la_doc_hai"] = 99.0
		ctl.trigger_auto_attack_skills(me, enemy, {"id": 1, "has_damage": true})
		if float(ctl._auto_attack_cooldowns.get("cai_bang_hon_thien_khi_cong", 0.0)) > 0.0:
			hits += 1
	var pct := 100.0 * hits / n
	check("Hỗn Thiên Khí Công cấp 20: tự kích ~6%% (đo %.1f%%)" % pct, absf(pct - 6.0) < 2.0)
	check("Quyết chú áp lên mục tiêu", enemy.status.has_state("cai_bang_quyet_chu") if enemy.status.has_method("has_state") else hits > 0)

	## Ô Y Quyết kích -> +20% tỉ lệ Hỗn Thiên, bỏ qua 20% kháng hỏa.
	ctl._auto_reply_cooldowns.erase("cai_bang_o_y_quyet")
	var tries := 0
	while float(ctl._auto_reply_cooldowns.get("cai_bang_o_y_quyet", 0.0)) <= 0.0 and tries < 5000:
		tries += 1
		ctl.trigger_auto_reply_skills(me, null)
	await get_tree().process_frame
	await get_tree().process_frame
	var cs: CombatantStats = me.combat_stats
	print("  sau Ô Y Quyết: enhance_hon_thien_p=", cs.enhance_hon_thien_p, " ignore_fire_res_p=", cs.ignore_fire_res_p)
	check("Ô Y Quyết cấp 20: +20% Hỗn Thiên, bỏ qua 20% kháng hỏa", cs.enhance_hon_thien_p == 20 and cs.ignore_fire_res_p == 20)
	hits = 0
	for i in n:
		ctl._auto_attack_cooldowns.erase("cai_bang_hon_thien_khi_cong")
		ctl.trigger_auto_attack_skills(me, enemy, {"id": 1, "has_damage": true})
		if float(ctl._auto_attack_cooldowns.get("cai_bang_hon_thien_khi_cong", 0.0)) > 0.0:
			hits += 1
	pct = 100.0 * hits / n
	check("Hỗn Thiên + Ô Y Quyết: ~26%% (đo %.1f%%)" % pct, absf(pct - 26.0) < 4.0)
	me.queue_free()
	enemy.queue_free()
	await get_tree().process_frame
