extends Node
## Màn dọc: vào map ở màn NGANG rồi bấm đổi sang DỌC giữa chừng (đúng luồng người chơi), kiểm HUD nằm trọn trong màn,
## mở Cài đặt + Hành trang xem có tự thu vừa màn không, đổi lại NGANG kiểm HUD + popup trả cỡ cũ. Không ghi file cài đặt.
## Chạy: KIEMHIEP_NO_SAVE=1 godot --path . --resolution 540x1170 res://tests/portrait_hud_shot.tscn
## Ảnh: user://hud_landscape.png, user://hud_portrait.png, user://hud_portrait_popup.png
var runner := false
var _fail := 0
func check(n: String, c: bool) -> void:
	if not c:
		print("FAIL ", n)
		_fail += 1
func _ready() -> void:
	if not runner:
		var r = get_script().new()
		r.runner = true
		get_tree().root.add_child.call_deferred(r)
		return
	GameSettings._load()
	GameSettings._render_3d = OS.get_environment("KIEMHIEP_SHOT_3D") == "1"
	GameSettings._portrait = false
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
	if prof != null and prof.needs_sect():
		for sect in SectRegistry.load_all():
			if prof.join_sect(sect):
				break
	await get_tree().create_timer(4.0).timeout
	_check_hud("ngang")
	_shot("hud_landscape.png")
	## Bấm đổi sang dọc (như nút Cài đặt, bỏ phần ghi file)
	GameSettings._portrait = true
	GameSettings.apply_orientation(true)
	await get_tree().create_timer(0.5).timeout
	var vp := get_viewport().get_visible_rect().size
	print("VIEWPORT doc: ", vp)
	check("khung dọc rộng 720", is_equal_approx(vp.x, 720.0))
	_check_hud("dọc")
	## Khung chat căn lề trái, không che nút Ngựa / Nhảy
	var chat := ChatBox.current
	if chat != null and is_instance_valid(chat):
		var cr := chat.get_global_rect()
		check("dọc: khung chat sát lề trái %s" % cr, cr.position.x <= 16.0)
		var nodes: Dictionary = (get_tree().get_first_node_in_group(SkillBarUI.GROUP) as SkillBarUI)._layout_nodes()
		for key in ["horse", "jump"]:
			var br: Rect2 = (nodes[key] as Control).get_global_rect()
			check("dọc: khung chat không che nút %s %s" % [key, br], not cr.intersects(br))
		print("DBG chat ", cr)
	else:
		print("DBG không có khung chat (offline)")
	## Khung phòng train (FieldClient) + huy hiệu phòng PK: không đè thanh máu góc trên-trái
	var fc := FieldClient.new()
	get_tree().current_scene.add_child(fc)
	var ui_node := get_tree().current_scene.get_node("UI")
	var badge := PkRoomBadge.attach(ui_node, "016365", 0)
	await get_tree().create_timer(0.4).timeout
	var tsb: Control = null
	for n in get_tree().current_scene.find_children("*", "TopStatusBar", true, false):
		tsb = n
	if tsb and fc._panel:
		var tr0 := tsb.get_global_rect()
		tr0.size *= tsb.scale
		print("DBG thanh mau ", tr0, " phong ", fc._panel.get_global_rect(), " pk ", badge.get_global_rect())
		check("dọc: khung phòng không đè thanh máu", not fc._panel.get_global_rect().intersects(tr0))
		check("dọc: huy hiệu PK không đè thanh máu", not badge.get_global_rect().intersects(tr0))
	_shot("hud_portrait_room.png")
	fc.queue_free()
	badge.queue_free()
	_shot("hud_portrait.png")
	var main := get_tree().current_scene
	var sw := SettingsWindow.open(main)
	main.call("_toggle_inventory_window")
	await get_tree().create_timer(0.6).timeout
	_check_popups("dọc")
	_shot("hud_portrait_popup.png")
	## Quay lại ngang: popup trả cỡ, HUD về chỗ cũ
	GameSettings._portrait = false
	GameSettings.apply_orientation(true)
	await get_tree().create_timer(0.5).timeout
	check("khung ngang lại 720 cao", is_equal_approx(get_viewport().get_visible_rect().size.y, 720.0))
	_check_hud("ngang lại")
	check("Cài đặt trả cỡ gốc", is_instance_valid(sw) and sw.scale.is_equal_approx(Vector2.ONE))
	print("KET QUA: ", "DAT" if _fail == 0 else "LOI %d" % _fail)
	get_tree().quit(_fail)

func _shot(name: String) -> void:
	get_viewport().get_texture().get_image().save_png("user://" + name)
	print("ANH: ", ProjectSettings.globalize_path("user://" + name))

## Mọi Control nhìn thấy trực tiếp dưới UI (và nút skill) nằm trọn trong màn, không phần nào chồng nút khác quá nhiều.
func _check_hud(tag: String) -> void:
	var vp := get_viewport().get_visible_rect().size
	var ui := get_tree().current_scene.get_node_or_null("UI")
	var n := 0
	for c in ui.get_children():
		if c is Control and (c as Control).is_visible_in_tree():
			var r: Rect2 = (c as Control).get_global_rect()
			if r.size.x <= 1.0 or r.size.y <= 1.0 or r.size.x >= vp.x - 1 and r.size.y >= vp.y - 1:
				continue
			n += 1
			check("%s: %s trong màn %s" % [tag, c.name, r], _inside(r, vp))
	var bar := get_tree().get_first_node_in_group(SkillBarUI.GROUP) as SkillBarUI
	var rects: Array = []
	for key in bar._layout_nodes():
		var b: Control = bar._layout_nodes()[key]
		if b.is_visible_in_tree():
			var r := b.get_global_rect()
			check("%s: nút %s trong màn %s" % [tag, key, r], _inside(r, vp))
			rects.append([key, r])
	for i in rects.size():
		for j in range(i + 1, rects.size()):
			var a: Rect2 = rects[i][1]
			var b2: Rect2 = rects[j][1]
			var ov := a.intersection(b2).get_area()
			check("%s: nút %s không đè %s" % [tag, rects[i][0], rects[j][0]], ov < 0.15 * minf(a.get_area(), b2.get_area()))
	print("%s: %d khối HUD, %d nút" % [tag, n, rects.size()])

func _check_popups(tag: String) -> void:
	var vp := get_viewport().get_visible_rect().size
	var seen := 0
	for w in get_tree().get_nodes_in_group(DraggableWindow.GROUP):
		var c := w as Control
		if c.is_visible_in_tree():
			seen += 1
			check("%s: popup %s vừa màn %s" % [tag, c.name, c.get_global_rect()], _inside(c.get_global_rect(), vp))
	for layer in get_tree().current_scene.find_children("*", "CanvasLayer", true, false):
		if layer.name == "UI":
			continue
		for c in layer.get_children():
			if c is Control and (c as Control).is_visible_in_tree() and not (c.anchor_right >= 1.0 and c.anchor_left <= 0.0):
				seen += 1
				check("%s: popup %s/%s vừa màn %s" % [tag, layer.name, c.name, c.get_global_rect()], _inside(c.get_global_rect(), vp))
	print("%s: %d popup" % [tag, seen])
	check("có popup để kiểm", seen > 0)

func _inside(r: Rect2, vp: Vector2) -> bool:
	return r.position.x >= -2 and r.position.y >= -2 and r.end.x <= vp.x + 2 and r.end.y <= vp.y + 2
