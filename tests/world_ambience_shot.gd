extends Node
## Trời trong map (WorldAmbience): chụp user://amb_<tên>.png — ngày Xuân, chiều Thu, đêm Đông (+ chiêu soi sáng), đêm Hạ
## (đom đóm), sương mù 2D (đứng / đi xuyên qua / tràn lại), sương mù 3D, đêm 3D.
##   KIEMHIEP_NO_SAVE=1 godot --path . --resolution 1280x720 res://tests/world_ambience_shot.tscn
## AMB_MANOR=1 vào Sơn Trang. AMB_MAP (mặc định 20), AMB_POS="x,y" (ô 256 px), AMB_CAST="1105,1107" chiêu tung lúc đêm.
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
	var map_id := int(OS.get_environment("AMB_MAP")) if OS.get_environment("AMB_MAP") != "" else 20
	GameManager.field_map = MapCatalog.get_by_id(map_id)
	if OS.get_environment("AMB_MANOR") == "1":   ## Sơn Trang (Nguyệt Ca Đảo) - như nút Sơn Trang ở Hub
		GameManager.field_map = {"id": 1041, "name": "Nguyệt Ca Đảo", "title": "Nguyệt Ca Đảo", "kind": "Field",
			"dir": "res://world/maps/map_1041", "start": [90, 91], "arena_center": [46464, 46976], "no_monsters": true,
			"manor": true, "monster_count": 0, "monsters": []}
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
	var pos_env := OS.get_environment("AMB_POS")
	if pos_env != "" and pl != null:
		var xy := pos_env.split(",")
		pl.global_position = Vector2(float(xy[0]) * 256.0 + 128.0, float(xy[1]) * 256.0 + 128.0) - Vector2(0, VltkWorld.FEET_OFFSET)
		await get_tree().create_timer(6.0).timeout
	for pop in get_tree().root.find_children("*", "SocialWindow", true, false):
		pop.queue_free()
	for blk in get_tree().root.find_children("SectBlocker", "", true, false):
		blk.get_parent().queue_free()
	print("ambience=", WorldAmbience.current, " minute=", WorldClock.minute(), " weather=", WorldClock.weather_name())
	var casts: Array = Array((OS.get_environment("AMB_CAST") if OS.get_environment("AMB_CAST") != "" else "1105,1107").split(",")).map(func(x): return int(x))

	## AMB_SET=mua: chỉ chụp tuyết rơi đất / mưa / mưa sấm (+ quả đất cạnh bản đồ nhỏ).
	if OS.get_environment("AMB_SET") == "mua":
		await _shot("tuyet_ngay", 60.0, WorldClock.Weather.DONG, 6.0)
		await _shot("mua_nho", 60.0, WorldClock.Weather.MUA_NHO, 4.0)
		await _shot("mua_sam_chieu", 150.0, WorldClock.Weather.MUA_SAM, 4.0)
		for k in 900:   ## chờ tới lúc chớp sáng (lịch theo giờ thật)
			if WorldClock.lightning() > 0.6:
				break
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		_save("mua_sam_chop")
		await _shot("mua_sam_dem", 205.0, WorldClock.Weather.MUA_SAM, 2.0)
		## Vệt nước / đốm tuyết nằm trên đất bản đồ: nhân vật chạy thì chúng đứng yên theo đất (đo bằng toạ độ khung hình).
		var sp: SeasonParticles = WorldAmbience.current._particles
		WorldClock.force_minute = 60.0
		WorldClock.force_weather = WorldClock.Weather.MUA_NHO
		await get_tree().create_timer(2.0).timeout
		if pl != null and not sp._splashes.is_empty():
			var g: Vector2 = sp._splashes[0]["g"]
			var ct0 := get_viewport().get_canvas_transform()
			var start := pl.global_position
			for k in 6:
				pl.global_position = start + Vector2(8.0 * (k + 1), 0)
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var ct1 := get_viewport().get_canvas_transform()
			print("splash ground g=", g, " screen0=", ct0 * g, " screen1=", ct1 * g, " cam moved=", ct0.origin - ct1.origin)
		## 3D: xa gần (camera hạ thấp cho thấy rõ phối cảnh).
		GameSettings._render_3d = true
		World3DView.sync()
		World3DView.cam_pitch_deg = 18.0
		await _shot("mua_sam_3d", 150.0, WorldClock.Weather.MUA_SAM, 3.0)
		await _shot("mua_nho_3d", 60.0, WorldClock.Weather.MUA_NHO, 3.0)
		await _shot("tuyet_3d", 60.0, WorldClock.Weather.DONG, 6.0)
		World3DView.cam_yaw = deg_to_rad(70.0)
		await _shot("tuyet_3d_xoay", 60.0, WorldClock.Weather.DONG, 1.5)
		World3DView.cam_yaw = 0.0
		World3DView.cam_pitch_deg = World3DView.PITCH_DEG
		GameSettings._render_3d = false
		World3DView.sync()
		get_tree().quit()
		return
	await _shot("ngay_xuan", 60.0, WorldClock.Weather.XUAN, 2.5)
	await _shot("chieu_thu", 150.0, WorldClock.Weather.THU, 3.0)
	await _shot("dem_dong", 205.0, WorldClock.Weather.DONG, 3.0, pl, casts)
	await _shot("dem_ha", 205.0, WorldClock.Weather.HA, 3.5)
	await _shot("binh_minh", 8.0, WorldClock.Weather.XUAN, 2.0)
	## Sương mù: bỏ đoạn kéo đến cho nhanh.
	WorldClock.force_minute = 60.0
	WorldClock.force_weather = WorldClock.Weather.SUONG_MU
	await get_tree().create_timer(0.5).timeout
	WorldAmbience.current.fog.amount = 1.0
	await get_tree().create_timer(1.5).timeout
	_save("suong_dung")
	## Đi xuyên qua sương: kéo nhân vật sang phải 360 px trong ~1,2 giây.
	if pl != null:
		var start := pl.global_position
		for k in 72:
			pl.global_position = start + Vector2(5.0 * k, 0)
			await get_tree().process_frame
	_save("suong_di")
	if pl != null:
		_cast(pl, casts)
	await get_tree().create_timer(0.5).timeout
	_save("suong_chieu")
	await get_tree().create_timer(5.0).timeout
	_save("suong_tran_lai")
	WorldClock.force_minute = 205.0
	await get_tree().create_timer(2.0).timeout
	_save("suong_dem")
	## 3D
	GameSettings._render_3d = true
	World3DView.sync()
	WorldClock.force_minute = 60.0
	await get_tree().create_timer(3.0).timeout
	_save("suong_3d")
	World3DView.cam_yaw = deg_to_rad(60.0)
	await get_tree().create_timer(1.0).timeout
	_save("suong_3d_xoay")
	World3DView.cam_yaw = 0.0
	WorldClock.force_minute = 205.0
	WorldClock.force_weather = WorldClock.Weather.DONG
	await get_tree().create_timer(1.0).timeout
	if pl != null:
		_cast(pl, casts)
	await get_tree().create_timer(0.4).timeout
	_save("dem_3d")
	GameSettings._render_3d = false
	World3DView.sync()
	get_tree().quit()

func _shot(tag: String, minute: float, w: int, wait: float, pl: Node2D = null, casts: Array = []) -> void:
	WorldClock.force_minute = minute
	WorldClock.force_weather = w
	await get_tree().create_timer(wait).timeout
	if pl != null and not casts.is_empty():
		_cast(pl, casts)
		await get_tree().create_timer(0.4).timeout
	_save(tag)

func _cast(pl: Node2D, casts: Array) -> void:
	for k in casts.size():
		var ctx := VltkCastContext.new()
		ctx.launcher = pl
		ctx.world = VltkWorld.current
		ctx.attacker_stats = pl.get("combat_stats")
		var a := -0.6 + 1.2 * k / maxf(1.0, casts.size() - 1.0)
		VltkSkillCaster.cast(ctx, int(casts[k]), 20, VltkMath.logic_of(pl) + Vector2(cos(a), sin(a)) * 500.0, null)

func _save(tag: String) -> void:
	get_tree().root.get_viewport().get_texture().get_image().save_png("user://amb_%s.png" % tag)
	print("shot ", tag)
