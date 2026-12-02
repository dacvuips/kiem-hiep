extends Node

const TuQuaNhaiChallenge = preload("res://systems/challenge/tu_qua_nhai_challenge.gd")
const MapSelectWindow = preload("res://ui/map_select/map_select_window.gd")

func _ready() -> void:
	print("--- BẮT ĐẦU TEST TƯ QUÁ NHAI THẠCH QUẬT ---")

	# 1. Test map_entry, tọa độ 218/212 và dữ liệu map_985
	var entry := TuQuaNhaiChallenge.map_entry()
	assert(int(entry.get("id", 0)) == 985, "Map ID phải là 985")
	assert(entry.get("tu_qua_nhai", false) == true, "Phải có cờ tu_qua_nhai")
	assert(str(entry.get("dir", "")) == "res://world/maps/map_985", "Đường dẫn map phải là res://world/maps/map_985")
	assert(TuQuaNhaiChallenge.SAFE_CENTER == Vector2(55936.0, 54400.0), "Vùng an toàn phải ở tọa độ VLTK 218/212")
	assert(FileAccess.file_exists("res://world/maps/map_985/map.json"), "map_985/map.json phải tồn tại")
	print("✓ PASS: 1. map_entry, vùng an toàn 218/212 và dữ liệu map_985 hợp lệ.")

	# 2. Test vào map trực tiếp không cần mảnh bản đồ
	var p := PlayerProfile.new()
	p.display_name = "TuQuaNhaiTester"
	p.level = 1
	p.gold = 0
	p.inventory.clear()
	assert(TuQuaNhaiChallenge.check_entry(p) == "", "Phải vào map được ngay không cần mảnh bản đồ hay lệ phí")
	print("✓ PASS: 2. Kiểm tra vào map không cần mảnh bản đồ thành công.")

	# 3. Test quái bản gốc (Linh Điệp, Kiêu Điệp, Mê Điệp, Tinh Anh, Đăng Điệp) và skill người chơi
	for tpl in TuQuaNhaiChallenge.MONSTER_TPLS + TuQuaNhaiChallenge.ELITE_TPLS + [TuQuaNhaiChallenge.BOSS_TPL]:
		var m := MonsterData.monster(tpl)
		assert(not m.is_empty(), "Quái %d phải tồn tại trong monsters.json" % tpl)
	for sid in TuQuaNhaiChallenge.NORMAL_PLAYER_SKILLS + [362, 357, 336, TuQuaNhaiChallenge.BOSS_PLAYER_SKILL]:
		var sk := VltkSkillData.skill(sid, 5)
		assert(not sk.is_empty(), "Skill người chơi %d phải tồn tại" % sid)
	print("✓ PASS: 3. Toàn bộ quái Điệp bản gốc và skill người chơi đều hợp lệ.")

	# 4. Test logic 10 phút, Vùng An Toàn 218/212 & Phòng Phong Thảo giảm thời gian
	var chal := TuQuaNhaiChallenge.new()
	chal.process_left = 120.0
	chal.in_safe_zone = false
	chal.pending_than_bi = 5
	chal.pending_tu_qua = 2
	var herb := {"pos": Vector2(100, 100), "node": null, "active": true, "respawn": 0.0}
	var fp := Node2D.new()
	fp.position = Vector2(100, 100)
	chal._player = fp
	chal._herbs = [herb]
	chal._tick_herbs(0.1)
	assert(not chal._channel_herb.is_empty(), "Đứng gần Phòng Phong Thảo phải bắt đầu chạy thời gian nhặt 10s")
	assert(herb["active"] == true, "Chưa đủ 10s thì bông chưa được thu thập")
	chal._tick_herbs(5.0)
	assert(herb["active"] == true and is_equal_approx(chal.process_left, 120.0), "Đang nhặt 5s chưa trừ thời gian xử lý")
	chal._tick_herbs(5.1)
	assert(herb["active"] == false, "Đủ 10s phải thu thập xong Phòng Phong Thảo")
	assert(is_equal_approx(chal.process_left, 90.0), "Phòng Phong Thảo sau khi nhặt 10s phải giảm 30 giây thời gian xử lý")
	fp.free()

	chal._complete_processing()
	assert(chal.pending_than_bi == 0 and chal.pending_tu_qua == 0, "Xử lý xong phải chuyển hết mảnh đang xử lý")
	assert(chal.verified_than_bi == 5 and chal.verified_tu_qua == 2, "Mảnh đã xử lý xong phải sang Đã Kiểm Định")
	assert(is_equal_approx(chal.process_left, TuQuaNhaiChallenge.PROCESS_TIME_SEC), "Sau khi hoàn tất đồng hồ đặt lại 10:00")

	chal.process_left = 200.0
	chal.in_safe_zone = false
	chal._on_return_safe_zone()
	assert(chal.in_safe_zone == true, "Phải ở trong vùng an toàn")
	assert(is_equal_approx(chal.process_left, TuQuaNhaiChallenge.PROCESS_TIME_SEC), "Về vùng an toàn thời gian phải quay lại 10:00")
	chal.free()
	print("✓ PASS: 4. Logic 10 phút, Vùng An Toàn 218/212 và Phòng Phong Thảo hoạt động chính xác.")

	# 5. Test lưu mảnh & giao nộp qua NPC Phong Thái Linh
	TuQuaNhaiChallenge.save_fragments(p, {
		"pending_than_bi": 3, "pending_tu_qua": 2, "pending_shxt": 0,
		"verified_than_bi": 4, "verified_tu_qua": 1, "verified_shxt": 1,
	})
	var f := TuQuaNhaiChallenge.get_fragments(p)
	assert(int(f["pending_than_bi"]) == 3 and int(f["verified_shxt"]) == 1, "Lưu/đọc số lượng mảnh phải khớp")
	var sub := TuQuaNhaiChallenge.submit_verified_fragments(p)
	assert(sub.get("ok", false) == true and int(sub.get("count", 0)) == 6, "Giao nộp mảnh đã kiểm định phải thành công")
	var f_after := TuQuaNhaiChallenge.get_fragments(p)
	assert(int(f_after["verified_than_bi"]) == 0 and int(f_after["verified_shxt"]) == 0, "Sau giao nộp mảnh đã kiểm định phải về 0")
	print("✓ PASS: 5. Lưu trữ & giao nộp mảnh với NPC Phong Thái Linh hoạt động chính xác.")

	print("--- HOÀN TẤT TEST TƯ QUÁ NHAI THẠCH QUẬT ---")
	get_tree().quit(0)
