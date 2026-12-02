extends Node
## Bảng Kỹ Năng bản web: ô phím số 1-9 + T / P thay cụm nút tròn. Chạy với KIEMHIEP_WEB_HUD=1 KIEMHIEP_NO_SAVE=1.

func _ready() -> void:
	assert(WebHudBar.enabled(), "Cần KIEMHIEP_WEB_HUD=1")
	var hub = (load("res://ui/character_hub/CharacterHub.tscn") as PackedScene).instantiate()
	add_child(hub)
	await get_tree().process_frame
	hub._profile.sect_id = "cai_bang"
	GameManager.local_profile = hub._profile
	var all_skills: Array[SkillDefinition] = hub._load_all_skills()
	var sb := SkillBookView.new(hub._profile, all_skills)
	add_child(sb)
	await get_tree().process_frame
	assert(sb._wheel == null, "Bản web không dựng cụm Wheel")
	assert(sb._web_slots.size() == 11, "Phải có 9 ô số + T + P")

	var a: SkillDefinition = null
	var b: SkillDefinition = null
	for s in sb._skills:
		if s.can_assign_to_hotbar() and WebMouseSkills.is_eligible(s, false):
			if a == null:
				a = s
			elif b == null:
				b = s
	assert(a != null and b != null, "Cần 2 skill gắn được")
	var base := WebHudBar.WEB_BAR_SLOT_BASE
	var from_book := SkillBarUI.make_drag_data(a.id, SkillBarUI.FROM_BOOK)
	assert(sb._can_drop_web(Vector2.ZERO, from_book, base + 0))
	sb._drop_web(Vector2.ZERO, from_book, base + 0)
	assert(WebMouseSkills.bar_skill_id(0) == a.id, "Gắn ô 1")
	sb._drop_web(Vector2.ZERO, SkillBarUI.make_drag_data(b.id, SkillBarUI.FROM_BOOK), base + 4)
	sb._drop_web(Vector2.ZERO, SkillBarUI.make_drag_data(a.id, base + 0), base + 4)
	assert(WebMouseSkills.bar_skill_id(4) == a.id and WebMouseSkills.bar_skill_id(0) == b.id, "Đổi chỗ ô 1 <-> 5")
	print("PASS: gắn / đổi chỗ ô 1-9")

	sb._drop_web(Vector2.ZERO, from_book, SkillBookView.WEB_P)
	assert(hub._profile.main_skill_id == a.id, "Ô P = skill chính")
	assert(sb._web_skill(SkillBookView.WEB_P) == a)
	assert(sb._web_drag_out(SkillBookView.WEB_P) and hub._profile.main_skill_id == "", "Kéo P ra = về đòn vũ khí")
	print("PASS: ô P")

	if WebMouseSkills.is_eligible(b, true):
		sb._drop_web(Vector2.ZERO, SkillBarUI.make_drag_data(b.id, SkillBarUI.FROM_BOOK), SkillBookView.WEB_T)
		assert(WebMouseSkills.left_skill_id() == b.id, "Ô T = skill chuột trái")
		sb._web_drag_out(SkillBookView.WEB_T)
		assert(WebMouseSkills.left_skill_id() == "")
		print("PASS: ô T")
	sb._web_drag_out(base + 4)
	assert(WebMouseSkills.bar_skill_id(4) == "", "Kéo ô ra = gỡ")
	print("PASS: gỡ ô")
	var shot := OS.get_environment("KIEMHIEP_SHOT")
	if shot != "":
		hub.visible = false
		sb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		sb._drop_web(Vector2.ZERO, from_book, base + 2)
		for i in 10:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(shot)
		sb._web_drag_out(base + 2)
	sb._web_drag_out(base + 0)
	print("--- WEB SKILL KEYS OK ---")
	get_tree().quit(0)
