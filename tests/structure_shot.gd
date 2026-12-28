extends Node
## Chụp model vật thể map trong chế độ 3D của game: user://struct_<tag>.png
##   KIEMHIEP_NO_SAVE=1 godot --path . --resolution 1280x720 res://tests/structure_shot.tscn
## SHOT_MAP (mặc định 378 - Tống Kim), SHOT_POS="x,y" toạ độ map (px) chỗ nhân vật đứng.
## SHOT_YAWS="45,-45,90,180": chụp thêm các góc xoay -> struct_yaw<độ>.png.
## Chụp: góc mặc định (so với 2D), 1 giây sau (gió lắc tán), camera thấp + xoay (khối + bóng nắng), chiều tà (bóng dài).
var runner := false

func _ready() -> void:
	if not runner:
		var r = get_script().new()
		r.runner = true
		get_tree().root.add_child.call_deferred(r)
		return
	GameSettings._load()
	GameSettings._render_3d = false
	GameManager.game_mode = GameManager.GameMode.MAIN_MAP
	var map_id := int(OS.get_environment("SHOT_MAP")) if OS.get_environment("SHOT_MAP") != "" else 378
	GameManager.field_map = MapCatalog.get_by_id(map_id)
	if GameManager.field_map.is_empty():   ## map chiến trường (378...) không có trong danh mục luyện công
		GameManager.field_map = {"id": map_id, "name": "map_%d" % map_id, "title": "map_%d" % map_id, "kind": "Field",
			"dir": "res://world/maps/map_%d" % map_id, "no_monsters": true, "monster_count": 0, "monsters": []}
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
	await get_tree().create_timer(5.0).timeout
	var pl := get_tree().get_first_node_in_group("player") as Node2D
	var pos_env := OS.get_environment("SHOT_POS")
	if pos_env != "" and pl != null:
		var xy := pos_env.split(",")
		pl.global_position = Vector2(float(xy[0]), float(xy[1])) - Vector2(0, VltkWorld.FEET_OFFSET)
	for pop in get_tree().root.find_children("*", "SocialWindow", true, false):
		pop.queue_free()
	for blk in get_tree().root.find_children("SectBlocker", "", true, false):
		blk.get_parent().queue_free()
	WorldClock.force_minute = 60.0
	WorldClock.force_weather = WorldClock.Weather.TROI_QUANG
	await get_tree().create_timer(4.0).timeout
	await _save("2d")
	GameSettings._render_3d = true
	World3DView.sync()
	await get_tree().create_timer(5.0).timeout
	await _save("3d")
	await get_tree().create_timer(1.0).timeout
	await _save("3d_gio")
	if OS.get_environment("SHOT_YAWS") != "":   ## chỉ chụp các góc xoay (độ) ở độ nghiêng mặc định rồi thoát
		for y in OS.get_environment("SHOT_YAWS").split(","):
			World3DView.cam_yaw = deg_to_rad(float(y))
			await get_tree().create_timer(1.0).timeout
			await _save("yaw%s" % y)
		get_tree().quit()
		return
	World3DView.cam_pitch_deg = 14.0
	World3DView.cam_yaw = 0.6
	await get_tree().create_timer(2.0).timeout
	await _save("3d_thap")
	WorldClock.force_minute = 150.0
	await get_tree().create_timer(2.0).timeout
	await _save("3d_chieu")
	print("models=", _count_models())
	get_tree().quit()

func _count_models() -> int:
	var n := 0
	for mi in get_tree().root.find_children("*_bong", "MeshInstance3D", true, false):
		n += 1
	return n

func _save(tag: String) -> void:
	await RenderingServer.frame_post_draw
	get_tree().root.get_viewport().get_texture().get_image().save_png("user://struct_%s.png" % tag)
	print("shot ", tag)
