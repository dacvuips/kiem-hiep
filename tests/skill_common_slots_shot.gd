extends Node
## Đánh thường + Khinh công luôn có trong bảng Kỹ năng và gắn được vào ô; bảng Kỹ năng màn dọc xếp ô 1 hàng như ngoài trận.
## Chạy: KIEMHIEP_NO_SAVE=1 godot --path . --resolution 540x1170 res://tests/skill_common_slots_shot.tscn
## Ảnh: user://skillbook_portrait.png, user://skillbook_landscape.png
var runner := false
var _fail := 0

func check(n: String, c: bool) -> void:
	print("PASS " if c else "FAIL ", n)
	if not c:
		_fail += 1

func _ready() -> void:
	if not runner:
		var r = get_script().new()
		r.runner = true
		get_tree().root.add_child.call_deferred(r)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	GameSettings._load()
	GameSettings._render_3d = false
	GameSettings._portrait = true
	GameSettings.apply_orientation()
	GameManager.game_mode = GameManager.GameMode.MAIN_MAP
	GameManager.field_map = MapCatalog.get_by_id(20)
	GameManager.current_stage = null
	GameManager.is_game_over = false
	get_tree().change_scene_to_file.call_deferred("res://Main.tscn")
	for i in 120:
		await get_tree().process_frame
		if GameManager.local_profile != null:
			break
	var prof := GameManager.local_profile
	if prof.needs_sect():
		for sect in SectRegistry.load_all():
			if prof.join_sect(sect):
				break
	await get_tree().create_timer(4.0).timeout
	GameSettings.apply_orientation(true)
	await get_tree().create_timer(0.5).timeout
	var player = get_tree().get_first_node_in_group("player")
	var ctl: SectSkillController = player.skill_controller
	if player.is_riding():
		player.toggle_ride()
		await get_tree().create_timer(1.0).timeout

	var jump := SectRegistry.jump_skill()
	prof.set_hotbar_slot(0, jump.id)
	prof.set_hotbar_slot(1, "basic_attack")
	check("ô 1 = khinh công", ctl.get_sub_skills()[0] == jump)
	check("ô 2 = đánh thường hợp vũ khí", ctl.get_sub_skills()[1] == SectRegistry.basic_attack_for(prof.equipment))
	check("bấm ô khinh công thì bay", ctl.try_cast_skill(0, player, null) and player._is_jumping)
	await get_tree().create_timer(3.0).timeout
	prof.set_main_skill(jump.id)
	check("nút chính hiện khinh công", ctl.get_right_skill() == jump)
	check("Auto / đuổi đánh vẫn dùng đòn đánh", ctl.get_main_skill().is_basic_attack)
	player.use_main_skill()
	check("bấm nút chính thì bay", player._is_jumping)
	await get_tree().create_timer(3.0).timeout
	prof.set_main_skill("")
	prof.set_hotbar_slot(0, "")
	prof.set_hotbar_slot(0, jump.id)
	get_tree().call_group(SkillBarUI.GROUP, "refresh_sub_skills")

	var sect := SectRegistry.get_by_id(prof.sect_id)
	var book := SkillBookScreen.open(get_tree().current_scene, prof, sect.skills, func() -> void: pass)
	await get_tree().create_timer(0.8).timeout
	check("bảng có đánh thường + khinh công ở đầu", book._skills[0].is_basic_attack and book._skills[1] == jump)
	var vp := get_viewport().get_visible_rect().size
	var frame := book.get_node("Center/Frame") as Control
	check("dọc: bảng nằm trọn trong màn %s" % frame.get_global_rect(), frame.get_global_rect().end.x <= vp.x + 2 and frame.get_global_rect().end.y <= vp.y + 2)
	var main_slot: Control = book._wheel_slots[SkillBookScreen.MAIN_SLOT]
	var sub: Control = book._wheel_slots[0]
	check("dọc: ô phụ cùng hàng ngang với nút chính", absf((main_slot.position.y + main_slot.size.y * 0.5) - (sub.position.y + sub.size.y * 0.5)) < 1.0)
	var close := book.get_node("%CloseButton") as Button
	var header := close.get_parent().get_parent() as Control
	check("dọc: nút đóng nổi to gấp đôi %s" % close.scale, close.scale.is_equal_approx(Vector2(2, 2)))
	check("dọc: thanh tiêu đề không bị đẩy cao %s" % header.size, header.size.y < 50.0)
	_shot("skillbook_portrait.png")
	## Bấm thật vào góc phần nổi (ngoài khung gốc của nút) -> bảng phải đóng
	var big := close.get_global_transform() * Vector2(4, 4)
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		ev.position = big
		ev.global_position = big
		get_viewport().push_input(ev, true)
		await get_tree().process_frame
	await get_tree().create_timer(0.4).timeout
	check("dọc: bấm phần nổi của nút thì đóng bảng", not is_instance_valid(book))
	if is_instance_valid(book):
		book.queue_free()

	get_tree().current_scene.call("_toggle_inventory_window")
	await get_tree().create_timer(0.6).timeout
	var found := 0
	for n in get_tree().root.find_children("CloseButton", "TextureButton", true, false):
		if (n as Control).is_visible_in_tree():
			found += 1
			check("dọc: nút đóng Hành trang to gấp đôi %s" % (n as Control).scale, (n as Control).scale.is_equal_approx(Vector2(2, 2)))
	check("có nút đóng Hành trang để kiểm", found > 0)
	_shot("inventory_portrait.png")
	get_tree().current_scene.call("_toggle_inventory_window")
	GameSettings._portrait = false
	GameSettings.apply_orientation(true)
	await get_tree().create_timer(0.8).timeout
	book = SkillBookScreen.open(get_tree().current_scene, prof, sect.skills, func() -> void: pass)
	await get_tree().create_timer(0.8).timeout
	main_slot = book._wheel_slots[SkillBookScreen.MAIN_SLOT]
	sub = book._wheel_slots[1]
	check("ngang: giữ cụm tròn kiểu mobile", absf((main_slot.position.y + main_slot.size.y * 0.5) - (sub.position.y + sub.size.y * 0.5)) > 10.0)
	close = book.get_node("%CloseButton") as Button
	check("ngang trên máy tính: nút đóng cỡ cũ %s" % close.scale, close.scale.is_equal_approx(Vector2.ONE))
	_shot("skillbook_landscape.png")
	print("KET QUA: ", "DAT" if _fail == 0 else "LOI %d" % _fail)
	get_tree().quit(_fail)

func _shot(file: String) -> void:
	get_viewport().get_texture().get_image().save_png("user://" + file)
	print("ANH: ", ProjectSettings.globalize_path("user://" + file))
