extends Node
## Bóng quái trong chế độ 3D: vào map W3D_MAP (mặc định 20), đứng cạnh con quái gần nhất, chụp user://msh_<góc>.png
## (3D: mặc định, xoay 60°, hạ thấp 12°) và user://msh_2d.png (2D) để so bóng dưới chân. MSH_DEBUG=1: in tấm đổ bóng.
##   KIEMHIEP_NO_SAVE=1 godot --path . --resolution 1280x720 res://tests/world_3d_monster_shadow_shot.tscn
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
	var best: Node2D = null
	for e in get_tree().get_nodes_in_group("enemies"):
		if OS.get_environment("MSH_NAME") != "" and e is VltkMonster 				and not str((e as VltkMonster).data.get("name", "")).contains(OS.get_environment("MSH_NAME")):
			continue
		if e is VltkMonster and (best == null or (e as Node2D).global_position.distance_to(pl.global_position) \
				< best.global_position.distance_to(pl.global_position)):
			best = e
	if best != null and pl != null:
		pl.global_position = best.global_position + Vector2(-160, 40)
		pl.set("invincible", true)
		await get_tree().create_timer(4.0).timeout
	for pop in get_tree().root.find_children("*", "SocialWindow", true, false):
		pop.queue_free()
	for blk in get_tree().root.find_children("SectBlocker", "", true, false):
		blk.get_parent().queue_free()
	if OS.get_environment("MSH_DEBUG") != "" and best != null:
		var v3 := World3DView.current
		for id in v3._dynamic:
			var e: Dictionary = v3._dynamic[id]
			if e["src"] == best:
				var fr: ActorFrames3D = e["frames"]
				print("monster ", best.name, " res=", fr._msprite.res_name, " sh=", fr._msprite._shadow.texture, " reg=", fr._msprite._shadow.region_rect, " pos=", fr._msprite._shadow.position, " body reg=", fr._msprite._sprite.region_rect, " pos=", fr._msprite._sprite.position)
				var cam := v3._vp.get_camera_3d()
				print("cam near=", cam.near, " far=", cam.far, " dist=", cam.global_position.distance_to(fr.global_position), " proj=", cam.projection)
				for i in fr._flat.size():
					var f: Sprite3D = fr._flat[i]
					print(" flat", i, " vis=", f.visible, " reg=", f.region_rect, " off=", f.offset, " sc=", f.scale, " pos=", f.global_position, " cut=", f.alpha_cut, " mod=", f.modulate)
				print(" shift=", fr._camera_shift(), " proxy=", fr._proxy != null, " pose=", fr._msprite.pose_action, " d=", fr._msprite.pose_dir64)
				for i in fr._pool.size():
					var q: Sprite3D = fr._pool[i]
					print(" stand", i, " vis=", q.visible, " reg=", q.region_rect, " off=", q.offset, " sc=", q.scale, " px=", q.pixel_size, " pos=", q.global_position)
				print(" vp size=", v3._vp.size, " cam size=", cam.size, " fov=", cam.fov)
				for c in fr._casters:
					print(" caster vis=", c.is_visible_in_tree(), " pos=", c.global_position, " sc=", c.scale, " rot=", c.rotation, " tex=", (c.material_override as StandardMaterial3D).albedo_texture, " uv=", (c.material_override as StandardMaterial3D).uv1_offset, (c.material_override as StandardMaterial3D).uv1_scale)
	## MSH_SEQ=n: KHÔNG đóng băng, zoom W3D_ZOOM, chụp n tấm 3D liên tiếp (msh_s<i>.png) bám theo con quái đang đi.
	if OS.get_environment("MSH_SEQ") != "" and best != null:
		if OS.get_environment("W3D_ZOOM") != "":
			pl.set_camera_zoom(float(OS.get_environment("W3D_ZOOM")))
		best.set("aggro_range", 0.0)
		await get_tree().create_timer(1.5).timeout
		for k in int(OS.get_environment("MSH_SEQ")):
			await get_tree().create_timer(0.13).timeout
			get_tree().root.get_viewport().get_texture().get_image().save_png("user://msh_s%d.png" % k)
			print("seq ", k, " ", best.get_global_transform_with_canvas().origin, " act=", (best as VltkMonster)._action)
		get_tree().quit()
		return
	## Đóng băng mọi quái (giữ nguyên tư thế) để ảnh 3D và 2D so được cùng frame.
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).process_mode = Node.PROCESS_MODE_DISABLED
	if best != null:
		print("best_screen=", best.get_global_transform_with_canvas().origin)
	## MSH_LAYERS=1: dừng cập nhật 3D, chụp riêng từng tấm của con quái (msh_L_<tên>.png) để biết lớp nào sai.
	if OS.get_environment("MSH_LAYERS") != "" and best != null:
		var vv := World3DView.current
		await get_tree().create_timer(0.5).timeout
		vv.process_mode = Node.PROCESS_MODE_DISABLED
		var fr2: ActorFrames3D = null
		for id in vv._dynamic:
			if vv._dynamic[id]["src"] == best:
				fr2 = vv._dynamic[id]["frames"]
		var all: Array = []
		for c in fr2.get_children():
			if c is Sprite3D and (c as Sprite3D).visible:
				all.append(c)
				var q := c as Sprite3D
				print("L ", all.size() - 1, " flat=", q.billboard == BaseMaterial3D.BILLBOARD_DISABLED, " reg=", q.region_rect, " off=", q.offset, " sc=", q.scale, " pos=", q.position, " rot=", q.rotation, " cut=", q.alpha_cut, " mat=", q.material_override)
		for k in all.size():
			for j in all.size():
				(all[j] as Sprite3D).visible = j == k
			await get_tree().process_frame
			await get_tree().process_frame
			get_tree().root.get_viewport().get_texture().get_image().save_png("user://msh_L_%d.png" % k)
		for j in all.size():
			(all[j] as Sprite3D).visible = true
		vv.process_mode = Node.PROCESS_MODE_INHERIT
	for v in [["a", 0.0, 30.0], ["b", 60.0, 30.0], ["c", 0.0, 12.0], ["u", 33.55, 18.25], ["r", -168.4, 10.25], ["h", 26.1, 6.5]]:
		World3DView.cam_yaw = deg_to_rad(float(v[1]))
		World3DView.cam_pitch_deg = float(v[2])
		await get_tree().create_timer(0.6).timeout
		get_tree().root.get_viewport().get_texture().get_image().save_png("user://msh_%s.png" % v[0])
		print("shot ", v[0])
	World3DView.cam_yaw = 0.0
	World3DView.cam_pitch_deg = World3DView.PITCH_DEG
	GameSettings._render_3d = false
	World3DView.sync()
	await get_tree().create_timer(1.0).timeout
	get_tree().root.get_viewport().get_texture().get_image().save_png("user://msh_2d.png")
	get_tree().quit()

