extends Node
## Chụp các màn ở chế độ NGANG (1280x720) để so bản trước/sau khi thêm màn dọc.
## Không đụng biến màn dọc nên chạy được cả trên bản cũ. Không ghi file cài đặt.
## Ảnh: user://cmp_<KIEMHIEP_SHOT_TAG>_<màn>.png
## Chạy: KIEMHIEP_NO_SAVE=1 KIEMHIEP_SHOT_TAG=new godot --path . --resolution 1280x720 res://tests/landscape_compare_shot.tscn
var runner := false
var _tag := "new"
func _ready() -> void:
	if not runner:
		var r = get_script().new()
		r.runner = true
		get_tree().root.add_child.call_deferred(r)
		return
	if OS.get_environment("KIEMHIEP_SHOT_TAG") != "":
		_tag = OS.get_environment("KIEMHIEP_SHOT_TAG")
	GameSettings._load()
	## Máy có thể đang bật màn dọc trong settings.cfg: tắt trong bộ nhớ (bản cũ không có biến này thì bỏ qua)
	var gs := load("res://systems/game_settings.gd") as GDScript
	if "_portrait" in gs.get_script_property_list().map(func(p): return p.name) or gs.get("_portrait") != null:
		gs.set("_portrait", false)
		gs.call("apply_orientation", true)
		DisplayServer.window_set_size(Vector2i(1280, 720))
		await get_tree().create_timer(0.3).timeout
	print("VIEWPORT ", get_viewport().get_visible_rect().size, " WIN ", DisplayServer.window_get_size())
	for cs in [["mode", "res://ui/mode_select/ModeSelect.tscn"], ["login", "res://ui/login/Login.tscn"], ["server", "res://ui/server_select/ServerSelect.tscn"]]:
		if cs[0] == "server":
			var n := (load(cs[1]) as PackedScene).instantiate()
			n.set("_loading", true)
			get_tree().change_scene_to_node(n)
		else:
			get_tree().change_scene_to_file(cs[1])
		await get_tree().create_timer(1.5).timeout
		_shot(cs[0])
	get_tree().change_scene_to_file("res://ui/character_hub/CharacterHub.tscn")
	await get_tree().create_timer(2.5).timeout
	var hub := get_tree().current_scene
	var prof: PlayerProfile = hub._profile
	if prof != null and prof.needs_sect():
		for sect in SectRegistry.load_all():
			if prof.join_sect(sect):
				break
		hub._all_skills = hub._load_all_skills()
	if OS.get_environment("KIEMHIEP_SHOT_NO_POPUP") == "1":   ## đóng hộp Gia nhập phái che Hub
		await get_tree().create_timer(0.5).timeout
		for w in get_tree().get_nodes_in_group("social_windows"):
			if not w.is_docked:
				w.close_requested.emit()
	for v in ["character", "equipment", "crafting", "skills", "settings"]:
		hub._set_view(v)
		await get_tree().create_timer(0.8).timeout
		print("MOUSE ", v, " ", get_viewport().get_mouse_position())
		_shot("hub_" + v)
	## Giao dịch: chụp cả 4 trang (bản offline chặn -> bật chế độ test)
	hub._is_test_mode = true
	hub._set_view("social")
	await get_tree().create_timer(0.8).timeout
	if hub._market_view != null:
		for t in 4:
			(hub._market_view._tab_buttons[t] as Button).pressed.emit()
			await get_tree().create_timer(0.5).timeout
			_shot("hub_market_%d" % t)
	hub._set_view("character")
	var noop := func(_a = null) -> void: pass
	var modals := {
		"m_vuot_ai": func() -> Node: return MapSelectWindow.open(hub, prof, noop),
		"m_pk": func() -> Node: return PkWindow.open(hub, prof, noop),
		"m_cong_thanh": func() -> Node: return CityWarWindow.open(hub, prof, noop),
		"m_da_tau": func() -> Node: return DaTauWindow.open(hub, prof, noop),
		"m_pubg": func() -> Node: return PubgWindow.open(hub, prof, noop),
		"m_lon_xon": func() -> Node: return LonXonWindow.open(hub, prof, noop),
		"m_gia_nhap_phai": func() -> Node: return SectChoiceWindow.open(hub, prof),
	}
	for n in modals:
		var w = (modals[n] as Callable).call()
		await get_tree().create_timer(1.5).timeout
		_shot(n)
		if w is SocialWindow and is_instance_valid(w):
			w.close_requested.emit()
		await get_tree().create_timer(0.3).timeout
	GameManager.game_mode = GameManager.GameMode.MAIN_MAP
	GameManager.field_map = MapCatalog.get_by_id(20)
	GameManager.current_stage = null
	GameManager.is_game_over = false
	get_tree().change_scene_to_file("res://Main.tscn")
	await get_tree().create_timer(5.0).timeout
	var cam := get_viewport().get_camera_2d()
	print("CAM ", cam.zoom if cam else null, " gs_zoom ", GameSettings.camera_zoom())
	_shot("map_hud")
	print("XONG")
	get_tree().quit(0)

func _shot(n: String) -> void:
	var p := "user://cmp_%s_%s.png" % [_tag, n]
	get_viewport().get_texture().get_image().save_png(p)
	print("ANH: ", ProjectSettings.globalize_path(p))
