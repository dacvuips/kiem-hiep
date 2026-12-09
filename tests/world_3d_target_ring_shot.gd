extends Node
## Chế độ 3D: chọn quái -> vòng đỏ 3D nằm dưới chân, bỏ chọn -> mất. Chụp ảnh user://target_ring_3d.png.
## Cần GPU:  KIEMHIEP_NO_SAVE=1 godot --path . --resolution 1280x720 res://tests/world_3d_target_ring_shot.tscn
var runner := false
var _fail := 0
func check(n: String, c: bool) -> void:
	print("PASS " if c else "FAIL ", n)
	if not c: _fail += 1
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
	check("có World3DView", v != null)
	if v == null:
		get_tree().quit(1)
		return
	check("chưa chọn: vòng 3D ẩn", not v._target_ring3d.visible)
	## Quái gần người chơi nhất (đã có hình 3D)
	var best: Node2D = null
	var best_d := INF
	for id in v._dynamic:
		var e: Dictionary = v._dynamic[id]
		var src = e["src"]
		if e["kind"] == "actor" and is_instance_valid(src) and src.is_in_group("enemies"):
			var d: float = (src as Node2D).global_position.distance_to(p.global_position)
			if d < best_d:
				best_d = d
				best = src
	check("có quái để chọn", best != null)
	if best == null:
		get_tree().quit(1)
		return
	## Đặt người chơi cạnh quái để vòng nằm giữa màn hình
	p.global_position = best.global_position + Vector2(-60, 0)
	p.set_target(best, true)
	for i in 8:
		await get_tree().process_frame
	check("chọn quái: vòng 3D hiện", v._target_ring3d.visible)
	var want := World3DView.to3d(VltkMath.ground_of(best), 2.0)
	check("vòng 3D ở chân quái", v._target_ring3d.position.distance_to(want) < 0.05)
	var a0: float = v._target_arcs3d.rotation.y
	await get_tree().create_timer(0.3).timeout
	check("cung đỏ xoay", not is_equal_approx(a0, v._target_arcs3d.rotation.y))
	var img := get_viewport().get_texture().get_image()
	img.save_png("user://target_ring_3d.png")
	print("ANH: ", ProjectSettings.globalize_path("user://target_ring_3d.png"))
	p.clear_target()
	for i in 3:
		await get_tree().process_frame
	check("bỏ chọn: vòng 3D ẩn", not v._target_ring3d.visible)
	p.set_target(best, true)
	await get_tree().process_frame
	best.queue_free()
	for i in 3:
		await get_tree().process_frame
	check("mục tiêu biến mất: vòng 3D ẩn", not v._target_ring3d.visible)
	print("KET QUA: ", "DAT" if _fail == 0 else "LOI %d" % _fail)
	get_tree().quit(_fail)
