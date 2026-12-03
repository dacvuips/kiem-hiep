extends Node
## Mép bản đồ 2D (MapEdge2D): khoá camera + biển mây. Vào map EDGE_MAP (mặc định 20), đặt nhân vật sát mép trên,
## góc trái-trên, rồi thu nhỏ camera -> chụp user://edge_<tên>.png.
##   KIEMHIEP_NO_SAVE=1 godot --path . --resolution 1280x720 res://tests/map_edge_shot.tscn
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
	var map_id := int(OS.get_environment("EDGE_MAP")) if OS.get_environment("EDGE_MAP") != "" else 20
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
	var pl := get_tree().get_first_node_in_group("player") as Node2D
	var map := VltkWorld.current.map
	var d := map.data
	var r := Rect2(float(d["min_x"]) * 512.0, float(d["min_y"]) * 512.0, (float(d["max_x"]) + 1.0 - float(d["min_x"])) * 512.0, (float(d["max_y"]) + 1.0 - float(d["min_y"])) * 512.0)
	r.position += map.global_position
	print("map rect=", r)
	var spots := [["tren", Vector2(r.get_center().x, r.position.y + 150.0)], ["goc", r.position + Vector2(200, 150)]]
	for s in spots:
		pl.global_position = s[1]
		await get_tree().create_timer(5.0).timeout
		var cam := get_viewport().get_camera_2d()
		print(s[0], " cam center=", cam.get_screen_center_position(), " limits=", cam.limit_left, ",", cam.limit_top)
		get_tree().root.get_viewport().get_texture().get_image().save_png("user://edge_%s.png" % s[0])
	pl.set_camera_zoom(0.35)
	await get_tree().create_timer(3.0).timeout
	get_tree().root.get_viewport().get_texture().get_image().save_png("user://edge_xa.png")
	get_tree().quit()
