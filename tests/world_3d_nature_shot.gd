extends Node
## Cỏ / đá / hoa / nước trong chế độ 3D: vào map W3D_MAP (mặc định 20), dịch tới W3D_POS="x,y" (ô mini map, 1 ô = 256 px)
## nếu có, chụp user://nat_<tên>.png ở vài góc camera: mặc định, xoay 60°, xoay 150°, hạ thấp 12°.
##   KIEMHIEP_NO_SAVE=1 godot --path . --resolution 1280x720 res://tests/world_3d_nature_shot.tscn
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
	var pl := get_tree().get_first_node_in_group("player") as Node2D
	var pos_env := OS.get_environment("W3D_POS")
	if pos_env != "" and pl != null:
		var xy := pos_env.split(",")
		pl.global_position = Vector2(float(xy[0]) * 256.0 + 128.0, float(xy[1]) * 256.0 + 128.0) - Vector2(0, VltkWorld.FEET_OFFSET)
		await get_tree().create_timer(8.0).timeout
	## W3D_ZOOM: mức zoom thử (3D cho tới GameSettings.ZOOM_MIN_3D).
	if OS.get_environment("W3D_ZOOM") != "" and pl != null:
		pl.set_camera_zoom(float(OS.get_environment("W3D_ZOOM")))
		await get_tree().create_timer(2.0).timeout
		print("zoom=", pl.get_camera_zoom())
	## W3D_DROPS=1: rải vài vật rớt (tiền, đồ thường, đồ hoàng kim, bí kíp) quanh nhân vật — đánh dấu "đã vứt" để không tự nhặt.
	if OS.get_environment("W3D_DROPS") != "" and pl != null:
		var feet := pl.global_position + Vector2(0, VltkWorld.FEET_OFFSET)
		var list := [{"type": "money", "amount": 5000}, {"type": "money", "amount": 80},
			{"type": "item", "item": ItemGenerator.random_equipment(40, 50), "discarded": true},
			{"type": "item", "item": ItemGenerator.random_equipment(20), "discarded": true},
			{"type": "item", "item": ItemGenerator.generate_gold_random(1), "discarded": true},
			{"type": "item", "item": ItemGenerator.generate_misc("6_1_206"), "discarded": true}]
		for i in list.size():
			var ang := TAU * i / list.size()
			GroundDrop.spawn_drops(pl.get_parent(), feet + Vector2(cos(ang) * 120.0, sin(ang) * 60.0), [list[i]])
		await get_tree().create_timer(2.0).timeout
	for pop in get_tree().root.find_children("*", "SocialWindow", true, false):
		pop.queue_free()
	for blk in get_tree().root.find_children("SectBlocker", "", true, false):
		blk.get_parent().queue_free()
	var views := [["a", 0.0, 30.0], ["b", 60.0, 30.0], ["c", 150.0, 30.0], ["d", 0.0, 12.0]]
	## W3D_CAST="22,186": tung các chiêu này (cấp 20) về bên phải trước mỗi tấm chụp (bóng vật đặc / vầng sáng chiêu).
	## W3D_CAST_DIST: khoảng cách tung (px logic, mặc định 500).
	var casts: Array = []
	if OS.get_environment("W3D_CAST") != "":
		casts = Array(OS.get_environment("W3D_CAST").split(",")).map(func(x): return int(x))
	for v in views:
		World3DView.cam_yaw = deg_to_rad(float(v[1]))
		World3DView.cam_pitch_deg = float(v[2])
		if not casts.is_empty() and pl != null:
			await get_tree().create_timer(0.3).timeout
			for k in casts.size():
				var ctx := VltkCastContext.new()
				ctx.launcher = pl
				ctx.world = VltkWorld.current
				ctx.attacker_stats = pl.get("combat_stats")
				var a := -0.6 + 1.2 * k / maxf(1.0, casts.size() - 1.0)
				VltkSkillCaster.cast(ctx, int(casts[k]), 20, VltkMath.logic_of(pl) + Vector2(cos(a), sin(a)) * (float(OS.get_environment("W3D_CAST_DIST")) if OS.get_environment("W3D_CAST_DIST") != "" else 500.0), null)
			await get_tree().create_timer(float(OS.get_environment("W3D_CAST_WAIT")) if OS.get_environment("W3D_CAST_WAIT") != "" else 0.35).timeout
		else:
			await get_tree().create_timer(0.6).timeout
		get_tree().root.get_viewport().get_texture().get_image().save_png("user://nat_%s.png" % v[0])
		print("shot ", v[0])
		## W3D_PROBE="x,y[;x,y]" (px màn hình 1280x720): liệt kê lưới 3D có khung bao cắt tia camera qua điểm đó.
		if OS.get_environment("W3D_PROBE") != "" and v[0] == OS.get_environment("W3D_PROBE_SHOT"):
			var cam := get_viewport().get_camera_3d()
			for v3 in get_tree().root.find_children("*", "SubViewport", true, false):
				if (v3 as SubViewport).get_camera_3d() != null:
					cam = (v3 as SubViewport).get_camera_3d()
			for pt in OS.get_environment("W3D_PROBE").split(";"):
				var xy := pt.split(",")
				var sp := Vector2(float(xy[0]), float(xy[1])) * Vector2(cam.get_viewport().size) / Vector2(1280, 720)
				var o := cam.project_ray_origin(sp)
				var d := cam.project_ray_normal(sp)
				for mi in cam.get_tree().root.find_children("*", "MeshInstance3D", true, false):
					var m := mi as MeshInstance3D
					if not m.is_visible_in_tree() or m.mesh == null:
						continue
					var ab: AABB = m.global_transform * m.get_aabb()
					if ab.intersects_ray(o, d) != null:
						var mats := []
						for i in m.mesh.get_surface_count():
							var mt := m.get_active_material(i)
							mats.append(mt.get_class() + ("/" + str((mt as BaseMaterial3D).transparency) if mt is BaseMaterial3D else "") + "/p" + str(mt.render_priority) if mt else "null")
						print("PROBE ", pt, " ", m.get_path(), " y=", snappedf(ab.position.y, 0.001), "..", snappedf(ab.end.y, 0.001), " ", mats, " tex=", m.get_meta("tex").resource_path if m.has_meta("tex") and m.get_meta("tex") else "")
	World3DView.cam_yaw = 0.0
	World3DView.cam_pitch_deg = World3DView.PITCH_DEG
	GameSettings._render_3d = false
	World3DView.sync()
	await get_tree().create_timer(1.0).timeout
	get_tree().root.get_viewport().get_texture().get_image().save_png("user://nat_2d.png")
	print("player=", pl.global_position if pl else null)
	get_tree().quit()
