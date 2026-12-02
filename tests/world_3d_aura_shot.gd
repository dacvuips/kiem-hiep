extends Node
## So vòng hào quang dưới chân (VltkStateSprite loại Foot) giữa 2D và 3D: gắn trạng thái W3D_AURA (mặc định 149),
## chụp user://aura_2d.png (tắt 3D) và user://aura_3d.png (bật 3D, góc mặc định) — cắt quanh nhân vật.
##   KIEMHIEP_NO_SAVE=1 godot --path . --resolution 1280x720 res://tests/world_3d_aura_shot.tscn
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
	await get_tree().create_timer(6.0).timeout
	var pl := get_tree().get_first_node_in_group("player") as Node2D
	var sid := int(OS.get_environment("W3D_AURA")) if OS.get_environment("W3D_AURA") != "" else 149
	var st := VltkStateSprite.attach(pl, sid)
	print("aura ", sid, " -> ", st)
	for pop in get_tree().root.find_children("*", "SocialWindow", true, false):
		pop.queue_free()
	for blk in get_tree().root.find_children("SectBlocker", "", true, false):
		blk.get_parent().queue_free()
	await get_tree().create_timer(1.0).timeout
	World3DView.cam_yaw = 0.0
	World3DView.cam_pitch_deg = World3DView.PITCH_DEG
	var pitch := OS.get_environment("W3D_PITCH")
	if pitch != "":
		World3DView.cam_pitch_deg = float(pitch)
	var yaw := OS.get_environment("W3D_YAW")
	if yaw != "":
		World3DView.cam_yaw = deg_to_rad(float(yaw))
	await get_tree().create_timer(0.5).timeout
	var cam := World3DView.current._vp.get_camera_3d() if World3DView.current != null else null
	print("yaw=", World3DView.cam_yaw, " pitch=", World3DView.cam_pitch_deg, " cam_basis=", cam.global_basis if cam else null)
	for f in World3DView.current._vp.find_children("*", "", true, false):
		if f is ActorFrames3D and (f as ActorFrames3D).src == pl:
			for s in (f as ActorFrames3D)._pool:
				if s.visible:
					print("stand region=", s.region_rect, " off=", s.offset, " scale=", s.scale)
			for s in (f as ActorFrames3D)._flat:
				if s.visible:
					print("flat region=", s.region_rect, " basis=", s.global_basis, " off=", s.offset, " scale=", s.scale, " bb=", s.billboard, " mat=", s.material_override)
	get_tree().root.get_viewport().get_texture().get_image().save_png("user://aura_3d.png")
	World3DView.cam_yaw = 0.0
	World3DView.cam_pitch_deg = World3DView.PITCH_DEG
	GameSettings._render_3d = false
	World3DView.sync()
	await get_tree().create_timer(1.0).timeout
	get_tree().root.get_viewport().get_texture().get_image().save_png("user://aura_2d.png")
	print("done 3d_active=", World3DView.is_active())
	get_tree().quit()
