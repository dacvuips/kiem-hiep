extends Node
## ĐO THẬT độ trễ máu PvP online: 2 client game thật (Main.tscn) + server thế giới thử (GAME_ENET_PORT, mặc định 7917).
##   ROLE=victim   : nạn nhân, đứng yên ở điểm hồi sinh; ghi giờ đạn VẼ LẠI chạm mình (S_CAST replay) và giờ máu tụt.
##   ROLE=attacker : người đánh Đồ Sát, ra chiêu chính liên tục vào người chơi khác gần nhất; ghi giờ đạn mình trúng.
## Giờ là ms đồng hồ hệ thống (2 tiến trình cùng máy so được). Kết quả: user://pvp_latency_<role>.txt + in ra màn hình.
##   KIEMHIEP_NO_SAVE=1 ROLE=victim godot --path . res://tests/pvp_hit_latency.tscn
var runner := false
const API := "http://127.0.0.1:8080"
var PORT := int(OS.get_environment("GAME_ENET_PORT")) if OS.has_environment("GAME_ENET_PORT") else 7917
var ROLE := OS.get_environment("ROLE") if OS.has_environment("ROLE") else "victim"
var SECONDS := float(OS.get_environment("SECONDS")) if OS.has_environment("SECONDS") else 25.0
var _pl: Node2D
var _seen_missiles := {}   ## instance id đạn vẽ lại đã chạm mình
var _log: Array[String] = []

static func now_ms() -> int:
	return int(Time.get_unix_time_from_system() * 1000.0)

func _ready() -> void:
	if not runner:
		var r = get_script().new()
		r.runner = true
		r.process_mode = Node.PROCESS_MODE_ALWAYS
		get_tree().root.add_child.call_deferred(r)
		return
	GameSettings._load()
	GameSettings._render_3d = false
	GameSettings._render_choice_pending = false
	AccountApi.base_url = API
	GameModeManager.set_mode(GameModeManager.Mode.ONLINE)
	var user := "lt%s%d" % [ROLE.substr(0, 1), Time.get_unix_time_from_system() as int % 1000000]
	await AccountApi.register(user, user + "@example.com", "matkhau1")
	var kp := PlayerProfile.new()
	kp.set_sect(SectRegistry.get_by_id(OS.get_environment("SECT") if OS.has_environment("SECT") else ("nga_mi" if ROLE == "attacker" else "ngu_doc_giao")))
	kp.display_name = ("Danh" if ROLE == "attacker" else "BiDanh") + user.substr(3)
	kp.level = int(OS.get_environment("LEVEL")) if OS.has_environment("LEVEL") else 110
	var kc := await http("/v1/characters", {"server_id": 1, "slot": 0, "name": kp.display_name, "data": kp.to_dict()}, await AccountApi.access_token())
	GameManager.local_profile = PlayerProfile.from_dict(kc.get("data", kp.to_dict()))
	GameManager.local_profile.display_name = kp.display_name
	SaveManager.online_character_id = int(kc.get("id", 0))
	ServerSelectScreen.selected_server = {"id": 1, "name": "Thử", "host": "127.0.0.1", "port": int(OS.get_environment("CLIENT_PORT")) if OS.has_environment("CLIENT_PORT") else PORT}
	GameManager.game_mode = GameManager.GameMode.MAIN_MAP
	GameManager.field_map = {}
	GameManager.current_stage = null
	GameManager.is_game_over = false
	get_tree().change_scene_to_file.call_deferred("res://Main.tscn")
	await get_tree().create_timer(8.0).timeout
	for cls in ["SocialWindow", "RenderModeChooser"]:
		for pop in get_tree().root.find_children("*", cls, true, false):
			pop.queue_free()
	_pl = get_tree().get_first_node_in_group("player") as Node2D
	print("[%s] sect=%s camp=%s in_world=%s" % [ROLE, GameManager.local_profile.sect_id, _pl.get_effective_camp() if _pl.has_method("get_effective_camp") else "?", NetClient.is_in_world()])
	if ROLE == "victim":
		await _run_victim()
	else:
		await _run_attacker()
	var f := FileAccess.open("user://pvp_latency_%s.txt" % ROLE, FileAccess.WRITE)
	f.store_string("\n".join(_log))
	f.close()
	get_tree().quit()

func _note(s: String) -> void:
	var line := "%d %s" % [now_ms(), s]
	_log.append(line)
	print("[%s] %s" % [ROLE, line])

# ------------------------------------------------------------------ nạn nhân

func _run_victim() -> void:
	_pl.global_position += Vector2(float(OS.get_environment("DIST")) if OS.has_environment("DIST") else 220.0, 40.0)
	GameManager.local_profile.level = int(OS.get_environment("LEVEL")) if OS.has_environment("LEVEL") else 110
	_pl.refresh_combat_stats()
	_pl.health = _pl.max_health
	_note("level=%d hp=%d/%d" % [GameManager.local_profile.level, int(_pl.health), int(_pl.max_health)])
	var st := {}
	var last_hp := {"v": _pl.health}
	_pl.health_changed.connect(func(h: float, _m: float) -> void:
		if h < float(last_hp.v):
			var la: Variant = _pl.get("last_attacker")
			_note("HP %d -> %d by=%s" % [int(last_hp.v), int(h), (la as Node).name if la is Node and is_instance_valid(la) else str(la)])
		last_hp.v = h)
	NetClient.pvp_hit.connect(func(_a: int, hit: Dictionary) -> void:
		_note("S_PVP_HIT min=%s max=%s" % [hit.get("min"), hit.get("max")]))
	NetClient.player_cast.connect(func(_c: int, sid: int, _lv: int, _cf: int, _t: int, _aim: Vector2, fd: float, pv: Dictionary) -> void:
		_note("S_CAST skill=%d fire_delay=%.2f pvp=%s" % [sid, fd, not pv.is_empty()]))
	var t := 0.0
	var move := OS.get_environment("MOVE") == "1"
	var home: Vector2 = _pl.get_ground_position() if _pl.has_method("get_ground_position") else _pl.global_position
	var leg := 0.0
	var sign := 1.0
	while t < SECONDS:
		await get_tree().process_frame
		t += get_process_delta_time()
		if move and t - leg > 1.5:
			leg = t
			sign = -sign
			_pl.walk_to_feet(home + Vector2(0, 120.0 * sign))
		var cur := _missiles()
		var flying: Dictionary = st.get("flying", {})
		for fid in flying.keys():
			var still := false
			for m in cur:
				if m.get_instance_id() == fid and (m as VltkMissile).status == 1:
					still = true
			if not still:
				_note("VISUAL_END missile=%d last_dist=%d" % [fid, int(flying[fid])])
				flying.erase(fid)
		st["flying"] = flying
		for m in cur:
			var vm := m as VltkMissile
			if vm.ctx == null or vm.ctx.stats != null:
				continue
			var id := vm.get_instance_id()
			if vm.status == 1:
				flying[id] = vm.global_position.distance_to(_pl.global_position)
			if int(st.get(id, -1)) != vm.status:
				st[id] = vm.status
				_note("MISSILE %d status=%d dist=%d" % [id, vm.status, int(vm.global_position.distance_to(_pl.global_position))])
			var key := "%d_%d" % [id, int(st.get("gen_%d" % id, 0))]
			if vm.status == 0:
				st["gen_%d" % id] = int(st.get("gen_%d" % id, 0)) + (1 if not st.has("w_%d" % id) else 0)
				st["w_%d" % id] = true
			else:
				st.erase("w_%d" % id)
			if vm.status == 1 and not _seen_missiles.has(key) and vm.global_position.distance_to(_pl.global_position) < 40.0:
				_seen_missiles[key] = true
				_note("VISUAL_NEAR missile=%d" % id)
			if _seen_missiles.has(id):
				continue
			if vm._hit_nodes.has(_pl):
				_seen_missiles[id] = true
				_note("VISUAL_HIT missile=%d" % id)

# ------------------------------------------------------------------ người đánh

func _run_attacker() -> void:
	get_tree().current_scene.set_pk_mode(2)
	var sid := OS.get_environment("SKILL") if OS.has_environment("SKILL") else "nga_mi_phieu_tuyet_xuyen_van"
	GameManager.local_profile.skill_levels[sid] = 20
	GameManager.local_profile.main_skill_id = sid
	_pl.refresh_combat_stats()
	var sc = _pl.skill_controller
	var sk: SkillDefinition = sc.get_main_skill()
	print("[attacker] main skill=%s vltk=%d form=%d" % [sk.id if sk else "-", sk.vltk_skill_id if sk else 0, sk.vltk_missle_form if sk else -1])
	var t := 0.0
	var rp: Node2D = null
	while t < SECONDS:
		await get_tree().process_frame
		t += get_process_delta_time()
		for r in get_tree().root.find_children("*", "RemotePlayer", true, false):
			r.update_pk_relation()
			if r.pk_enemy:
				rp = r
		if rp == null or not is_instance_valid(rp):
			continue
		_pl.mana = 999999.0 if "mana" in _pl else 0.0
		if sc.try_cast_main(_pl, rp):
			_note("CAST dist=%d" % int(_pl.global_position.distance_to(rp.global_position)))
		for m in _missiles():
			var vm := m as VltkMissile
			if vm.ctx == null or vm.ctx.stats == null or _seen_missiles.has(vm.get_instance_id()):
				continue
			if vm._hit_nodes.has(rp):
				_seen_missiles[vm.get_instance_id()] = true
				_note("MY_HIT missile=%d" % vm.get_instance_id())

func _missiles() -> Array:
	var out: Array = []
	for n in get_tree().current_scene.find_children("*", "Node2D", true, false):
		if n is VltkMissile and n.visible:
			out.append(n)
	return out

func http(path: String, body: Dictionary, token := "") -> Dictionary:
	var h := HTTPRequest.new()
	add_child(h)
	var headers := ["Content-Type: application/json"]
	if token != "":
		headers.append("Authorization: Bearer " + token)
	h.request(API + path, headers, HTTPClient.METHOD_POST, JSON.stringify(body))
	var res: Array = await h.request_completed
	h.queue_free()
	var v: Variant = JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())
	return v if v is Dictionary else {}
