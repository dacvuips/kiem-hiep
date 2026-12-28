extends Node
## Chụp so sánh vật nhỏ dưới nền: tấm hình cũ (cu_*) / model 3D (moi_*) ở cùng chỗ, 4 góc camera; in số lưới + tốc độ khung.
##   W3D_MAP=20 W3D_POS=448,375 KIEMHIEP_NO_SAVE=1 godot --path . --resolution 1280x720 res://tests/world_3d_small_props_shot.tscn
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
	if GameManager.field_map.is_empty():   ## map ngoài danh mục luyện công: mượn mục của map 164, trỏ sang thư mục map cần chụp
		var fm := MapCatalog.get_by_id(164)
		fm["id"] = map_id
		fm["dir"] = "res://world/maps/map_%d" % map_id
		fm["folder"] = fm["dir"]
		GameManager.field_map = fm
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
	var tag := str(map_id)
	for flag in [false, true]:
		World3DView.nature_3d = flag
		v._statics.clear()
		v._ground.clear()
		v._cover_cards.clear()
		v._faded.clear()
		for root in [v._static_root, v._ground_root]:
			for c in root.get_children():
				c.queue_free()
		await get_tree().process_frame
		var t0 := Time.get_ticks_usec()
		v._scan_statics()
		v._scan_ground()
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		for a in [[0.0, 30.0], [45.0, 30.0], [90.0, 25.0], [180.0, 30.0]]:
			World3DView.cam_yaw = deg_to_rad(a[0])
			World3DView.cam_pitch_deg = a[1]
			await get_tree().create_timer(0.5).timeout
			v._vp.get_texture().get_image().save_png("user://props_%s_%s_%d.png" % [tag, "moi" if flag else "cu", int(a[0])])
		World3DView.cam_yaw = 0.0
		await get_tree().create_timer(0.3).timeout
		var props := get_tree().root.find_children("*", "MeshInstance3D", true, false).filter(func(m): return m.has_meta("nature")).size()
		var f0 := Engine.get_frames_drawn()
		var t1 := Time.get_ticks_usec()
		await get_tree().create_timer(2.0).timeout
		print("RESULT map=%s 3d=%s vat=%d dung=%.0fms khung/giay=%.0f lenh_ve=%d" % [tag, flag, props, ms, (Engine.get_frames_drawn() - f0) * 1e6 / (Time.get_ticks_usec() - t1), RenderingServer.viewport_get_render_info(v._vp.get_viewport_rid(), RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)])
	World3DView.nature_3d = false
	get_tree().quit()
