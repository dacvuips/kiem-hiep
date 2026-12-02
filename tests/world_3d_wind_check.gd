extends Node
## Cây lắc theo gió (World3DView.tree_wind): vào Giang Tân Thôn (map 20) offline, bật 3D, tắt auto, đứng yên; chụp lớp 3D
## 2 lần cách 0,7 s -> đếm điểm ảnh khác nhau. Bật gió phải khác nhiều hơn hẳn tắt gió. Lưu user://w3d_wind_*.png. Cần GPU:
##   KIEMHIEP_NO_SAVE=1 godot --path . --resolution 1280x720 res://tests/world_3d_wind_check.tscn
var runner := false
func _ready() -> void:
	if not runner:
		var r = get_script().new()
		r.runner = true
		get_tree().root.add_child.call_deferred(r)
		return
	GameSettings._load()
	GameSettings._render_3d = true
	GameManager.game_mode = GameManager.GameMode.MAIN_MAP
	## W3D_MAP = id map (mặc định 20 Giang Tân Thôn), W3D_POS = "x,y" ô mini map (256 px), W3D_PITCH = góc camera (độ).
	var map_id := int(OS.get_environment("W3D_MAP")) if OS.get_environment("W3D_MAP") != "" else 20
	GameManager.field_map = MapCatalog.get_by_id(map_id)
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
	await get_tree().create_timer(6.0).timeout
	for pop in get_tree().root.find_children("*", "SocialWindow", true, false):
		pop.queue_free()
	for blk in get_tree().root.find_children("SectBlocker", "", true, false):
		blk.get_parent().queue_free()
	## Dừng mọi thứ chuyển động trừ gió: quái / người / camera đứng im (dừng cây xử lý của map 2D).
	var v := World3DView.current
	if v == null:
		print("FAIL khong co World3DView")
		get_tree().quit(1)
		return
	var pos_env := OS.get_environment("W3D_POS")
	if pos_env != "":
		var pl := get_tree().get_first_node_in_group("player") as Node2D
		var xy := pos_env.split(",")
		pl.global_position = Vector2(float(xy[0]) * 256.0 + 128.0, float(xy[1]) * 256.0 + 128.0) - Vector2(0, VltkWorld.FEET_OFFSET)
		await get_tree().create_timer(8.0).timeout
	if OS.get_environment("W3D_PITCH") != "":
		World3DView.cam_pitch_deg = float(OS.get_environment("W3D_PITCH"))
	await get_tree().create_timer(1.5).timeout   ## camera + vùng nạp thêm theo góc mới
	v._world.process_mode = Node.PROCESS_MODE_DISABLED
	var trees := 0
	for id in v._statics:
		for c in (v._statics[id] as Node3D).get_meta("cards", []):
			if (c as MeshInstance3D).has_meta("billboard"):
				trees += 1
	print("cay=", trees)
	var diffs := {}
	for wind in [true, false]:
		World3DView.tree_wind = wind
		v._statics.clear()   ## dựng lại tấm hình theo cờ gió
		for c in v._static_root.get_children():
			c.queue_free()
		v._scan_statics()
		await get_tree().create_timer(0.5).timeout
		var a := v._vp.get_texture().get_image()
		await get_tree().create_timer(0.7).timeout
		var b := v._vp.get_texture().get_image()
		a.save_png("user://w3d_wind_%s_a.png" % wind)
		b.save_png("user://w3d_wind_%s_b.png" % wind)
		var n := 0
		for y in range(0, a.get_height(), 2):
			for x in range(0, a.get_width(), 2):
				var ca := a.get_pixel(x, y)
				var cb := b.get_pixel(x, y)
				if absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b) > 0.15:
					n += 1
		diffs[wind] = n
		print("gio=", wind, " diem khac=", n)
	World3DView.tree_wind = true
	var ok: bool = diffs[true] > diffs[false] * 3 + 200
	print("PASS" if ok else "FAIL", " cay lac theo gio")
	get_tree().quit(0 if ok else 1)
