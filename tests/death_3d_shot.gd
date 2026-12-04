extends Node
## Chết ở chế độ 3D: thân nhân vật còn hiện không? Chụp user://death3d_<truoc|sau>.png, in trạng thái hình 3D của nhân vật.
##   KIEMHIEP_NO_SAVE=1 godot --path . --resolution 1280x720 res://tests/death_3d_shot.tscn
var runner := false

func _ready() -> void:
	if not runner:
		var r = get_script().new()
		r.runner = true
		get_tree().root.add_child.call_deferred(r)
		return
	GameSettings._load()
	GameSettings._render_3d = true
	GameSettings._render_choice_pending = false
	GameManager.game_mode = GameManager.GameMode.MAIN_MAP
	GameManager.field_map = MapCatalog.get_by_id(int(OS.get_environment("MAP_ID")) if OS.get_environment("MAP_ID") != "" else 20)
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
	for pop in get_tree().root.find_children("*", "SocialWindow", true, false):
		pop.queue_free()
	for blk in get_tree().root.find_children("SectBlocker", "", true, false):
		blk.get_parent().queue_free()
	var pl := get_tree().get_first_node_in_group("player") as Node2D
	print("3d active=", World3DView.is_active())
	_dump(pl, "TRUOC")
	await _shot("truoc")
	## Người chơi khác đứng cạnh (như NetWorldSync tạo khi online).
	var rp := RemotePlayer.new()
	VltkWorld.current.map.objects_root.add_child(rp)
	rp.setup({"eid": 777, "name": "VuHonRemote", "level": 90, "camp": Camp.Type.EVIL, "nation": Nation.Type.NONE,
		"pos": pl.get_ground_position() + Vector2(120, 0), "look": GameServer.look_from_profile(prof.to_dict()), "flags": 0, "hp": 100})
	rp.set_process(false)   ## không có server: tự áp trạng thái bằng _apply
	rp._apply({"flags": 0, "action": NetProto.action_index("stand"), "dir": 0, "hp": 100, "z": 0})
	await get_tree().create_timer(1.5).timeout
	_dump(rp, "REMOTE_SONG")
	await _shot("remote_song")
	rp._apply({"flags": NetProto.FLAG_PK, "action": NetProto.action_index("stand"), "dir": 0, "hp": 100, "z": 0})
	rp.set_pk_enemy(true)   ## Đồ Sát: thành kẻ địch (nhóm "enemies")
	await get_tree().create_timer(1.5).timeout
	_dump(rp, "REMOTE_PK")
	await _shot("remote_pk")
	## Trúng Vô Hình Độc (gói thật bắt từ hào quang cấp 20): mình + người chơi khác mang trạng thái 100006.
	var atk := CombatantStats.new()
	atk.attack_rating = 9999
	var m := CombatFormulas.HitModifiers.new()
	m.extra_damages = {CombatFormulas.DamageType.POISON: Vector2i(25, 25)}
	m.poison_time_frames = 20
	m.poison_interval_frames = 25
	m.poison_tick_damage = 25
	m.state_source_id = "ngu_doc_vo_hinh_doc"
	m.state_attribs = {"poisondamage_v": Vector3i(25, 0, 0)}
	m.state_seconds = 1.11111111111111
	m.state_meta = {"name": "Vô Hình Độc", "is_debuff": true, "state_id": 100006}
	var hit: Dictionary = PvpHit.decode(PvpHit.encode(atk, 0, 0, 0, ElementTypes.ElementType.MOC, m))
	var look2: Dictionary = rp._look.duplicate()
	look2["states"] = [100006]
	rp.set_look(look2)
	for i in 4:
		PvpHit.apply(pl, hit, rp)
		await get_tree().create_timer(0.3).timeout
	_dump(pl, "MINH_TRUNG_DOC")
	_dump(rp, "REMOTE_TRUNG_DOC")
	await _shot("trung_doc")
	## Người kia bật hào quang Vô Hình Độc (look aura_skill 69).
	var look3: Dictionary = rp._look.duplicate()
	look3["aura_skill"] = 69
	look3["aura_level"] = 20
	rp.set_look(look3)
	await get_tree().create_timer(1.0).timeout
	_dump(rp, "REMOTE_BAT_VHD")
	await _shot("remote_bat_vhd")
	## Người kia đang bị đánh: động tác hurt liên tục.
	for i in 6:
		rp._apply({"flags": NetProto.FLAG_PK, "action": NetProto.action_index("hurt"), "dir": 0, "hp": 80, "z": 0})
		await get_tree().create_timer(0.15).timeout
		_dump(rp, "REMOTE_HURT%d" % i)
		var lv := []
		for id in rp.avatar._layers:
			var sp: Sprite2D = rp.avatar._layers[id]
			lv.append("%s:%s:%s" % [rp.avatar._layer_part[id], sp.visible, sp.texture != null])
		print("  vltk_action=", rp.avatar._vltk_action, " frame=", rp.avatar._frame, " fpd=", rp.avatar._frames_per_dir, " layers=", lv)
		if i == 2:
			await _shot("remote_hurt")
		rp._apply({"flags": NetProto.FLAG_PK, "action": NetProto.action_index("stand"), "dir": 0, "hp": 80, "z": 0})
		await get_tree().create_timer(0.15).timeout
	## Mình đánh trúng người kia liên tục (như hào quang Vô Hình Độc mỗi ~0,55 s): máy mình tự phát "hurt".
	rp.set_pk_enemy(true)
	for i in 6:
		rp.take_damage_from(atk, 10, 10, 0, ElementTypes.ElementType.MOC, m)
		await get_tree().create_timer(0.55).timeout
		_dump(rp, "REMOTE_BI_DANH%d" % i)
	await _shot("remote_bi_danh")
	await get_tree().create_timer(2.0).timeout
	_dump(rp, "REMOTE_SAU_DANH")
	print("  av_action=", rp.avatar.action, " _action=", rp._action)
	rp._apply({"flags": NetProto.FLAG_DEAD, "action": NetProto.action_index("sit"), "dir": 0, "hp": 0, "z": 0})
	await get_tree().create_timer(1.5).timeout
	_dump(rp, "REMOTE_CHET")
	await _shot("remote_chet")
	pl.die()
	await get_tree().create_timer(2.0).timeout
	for p in get_tree().root.find_children("*", "DeathPopup", true, false):
		p.queue_free()
	await get_tree().create_timer(0.5).timeout
	_dump(pl, "SAU")
	await _shot("sau")
	get_tree().quit()

func _dump(pl: Node, tag: String) -> void:
	var v := World3DView.current
	if v == null:
		print(tag, " no 3d")
		return
	for id in v._dynamic:
		var e: Dictionary = v._dynamic[id]
		if e["src"] == pl:
			var fr: ActorFrames3D = e["frames"]
			var vis := 0
			for sp in fr._pool:
				if sp.visible:
					vis += 1
			print(tag, " kind=", e["kind"], " node_vis=", (e["node"] as Node3D).visible, " frames_vis=", fr.visible, " empty=", fr.empty,
				" sprites_vis=", vis, " action=", pl.avatar.action, " av_vis=", pl.avatar.visible, " av_mod=", pl.avatar.modulate, " node2d_vis=", pl.is_visible_in_tree(),
				" pivot=", e["pivot"], " mode=", e["pivot"].get("mode"), " body_hidden=", e.get("body_hidden"))

func _shot(tag: String) -> void:
	await RenderingServer.frame_post_draw
	get_tree().root.get_viewport().get_texture().get_image().save_png("user://death3d_%s.png" % tag)
