extends Node
## Chế độ 3D: bấm vào quái ở MỌI góc camera (thấp nhất / mặc định / cao nhất, xoay 0/90/200°) phải chọn đúng con đó.
## Cần GPU:  KIEMHIEP_NO_SAVE=1 godot --path . --resolution 1280x720 res://tests/world_3d_pick_test.tscn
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
	await get_tree().create_timer(7.0).timeout
	var p := get_tree().get_first_node_in_group("player")
	var v := World3DView.current
	var total_ok := 0
	var total := 0
	for cfg in [[World3DView.PITCH_MIN, 0.0], [World3DView.PITCH_MIN, PI * 0.5], [World3DView.PITCH_MIN, 3.5],
			[World3DView.PITCH_DEG, 0.0], [World3DView.PITCH_MAX, 1.2]]:
		World3DView.cam_pitch_deg = cfg[0]
		World3DView.cam_yaw = cfg[1]
		for i in 6:
			await get_tree().process_frame
		var ok := 0
		var old_ok := 0
		var n := 0
		var vp_size := v._vp.size
		for id in v._dynamic:
			var e: Dictionary = v._dynamic[id]
			var src = e["src"]
			if e["kind"] != "actor" or not is_instance_valid(src) or not src.is_in_group("enemies"):
				continue
			var n3: Node3D = e["node"]
			if not n3.visible or v._cam.is_position_behind(n3.global_position):
				continue
			var half: Vector3 = e["half"]
			var sp: Vector2 = v._cam.unproject_position(n3.global_position + Vector3(0, half.y, 0))
			if sp.x < 20 or sp.y < 20 or sp.x > vp_size.x - 20 or sp.y > vp_size.y - 20:
				continue
			## Bấm giữa thân + lệch: gần đỉnh đầu, sát chân, lệch ngang 18 px (người bấm thật hiếm khi trúng tâm).
			var sf: Vector2 = v._cam.unproject_position(n3.global_position)
			var st: Vector2 = v._cam.unproject_position(n3.global_position + Vector3(0, half.y * 2.0, 0))
			for pt in [sp, st.lerp(sf, 0.1), st.lerp(sf, 0.92) + Vector2(0, 6), sp + Vector2(18, 0), sp - Vector2(18, 0)]:
				n += 1
				if _old_pick(v, p, pt) == src:
					old_ok += 1
				if p.pick_target_at(World3DView.screen_to_world(pt, get_viewport())) == src:
					ok += 1
		print("pitch=", cfg[0], " yaw=", cfg[1], " -> chon dung ", ok, "/", n, "  (cach cu: ", old_ok, ")")
		total_ok += ok
		total += n
	print("TONG: ", total_ok, "/", total)
	World3DView.cam_yaw = 0.0
	World3DView.cam_pitch_deg = World3DView.PITCH_DEG
	get_tree().quit()

## Cách chọn CŨ (tia vào hộp 3D mỏng theo trục thế giới, trượt thì lấy điểm mặt đất) — chỉ để so sánh.
func _old_pick(v: World3DView, p: Node, sp: Vector2) -> Node2D:
	var from := v._cam.project_ray_origin(sp)
	var dir := v._cam.project_ray_normal(sp)
	var best_t := INF
	var best: Node2D = null
	for id in v._dynamic:
		var e: Dictionary = v._dynamic[id]
		if e["kind"] != "actor" or not is_instance_valid(e["src"]) or not (e["node"] as Node3D).visible:
			continue
		var half: Vector3 = e["half"]
		var t := World3DView._ray_box(from, dir, (e["node"] as Node3D).position + Vector3(0, half.y, 0), half * 1.25)
		if t < best_t:
			best_t = t
			best = e["src"]
	if best != null:
		return p.pick_target_at(best.global_position)
	var hit := from + dir * maxf(-from.y / dir.y, 0.0)
	return p.pick_target_at(World3DView.to2d(hit) - Vector2(0, VltkWorld.FEET_OFFSET))
