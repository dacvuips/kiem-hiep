extends Node
## Client thật Ngũ Độc bật hào quang Vô Hình Độc + Đồ Sát, bot đứng cạnh: ghi lại nguyên các gói đòn PvP thật bot nhận được
## -> user://vhd_hits.txt (để phát lại vào nạn nhân là client thật: tests/pvp_death_online_shot.gd REPLAY=1).
var runner := false
const API := "http://127.0.0.1:8080"
var PORT := int(OS.get_environment("GAME_ENET_PORT")) if OS.has_environment("GAME_ENET_PORT") else 7917
var victim: BotClient
var tag := "3d" if OS.get_environment("RENDER3D") == "1" else "2d"

func _process(_d: float) -> void:
	if victim:
		victim.poll()

func _ready() -> void:
	if not runner:
		var r = get_script().new()
		r.runner = true
		r.process_mode = Node.PROCESS_MODE_ALWAYS
		get_tree().root.add_child.call_deferred(r)
		return
	GameSettings._load()
	GameSettings._render_3d = tag == "3d"
	GameSettings._render_choice_pending = false
	AccountApi.base_url = API
	GameModeManager.set_mode(GameModeManager.Mode.ONLINE)
	var user := "nq%d" % (Time.get_unix_time_from_system() as int % 10000000)
	await AccountApi.register(user, user + "@example.com", "matkhau1")
	var kp := PlayerProfile.new()
	kp.set_sect(SectRegistry.get_by_id("ngu_doc_giao"))
	kp.display_name = "Killer" + user.substr(2)
	var kc := await http("POST", "/v1/characters", {"server_id": 1, "slot": 0, "name": kp.display_name, "data": kp.to_dict()}, await AccountApi.access_token())
	GameManager.local_profile = PlayerProfile.from_dict(kc.get("data", kp.to_dict()))
	GameManager.local_profile.display_name = kp.display_name
	SaveManager.online_character_id = int(kc.get("id", 0))
	ServerSelectScreen.selected_server = {"id": 1, "name": "Thử", "host": "127.0.0.1", "port": PORT}
	GameManager.game_mode = GameManager.GameMode.MAIN_MAP
	GameManager.field_map = {}
	GameManager.current_stage = null
	GameManager.is_game_over = false
	get_tree().change_scene_to_file.call_deferred("res://Main.tscn")
	await get_tree().create_timer(8.0).timeout
	for pop in get_tree().root.find_children("*", "SocialWindow", true, false):
		pop.queue_free()
	for pop in get_tree().root.find_children("*", "RenderModeChooser", true, false):
		pop.queue_free()
	var pl := get_tree().get_first_node_in_group("player") as Node2D
	get_tree().current_scene.set_pk_mode(2)
	var prof := GameManager.local_profile
	print("sect=", prof.sect_id)
	prof.skill_levels["ngu_doc_vo_hinh_doc"] = 20
	prof.active_aura_id = "ngu_doc_vo_hinh_doc"
	pl.refresh_combat_stats()

	var vu := "nr%d" % (Time.get_unix_time_from_system() as int % 10000000)
	var vr := await http("POST", "/v1/auth/register", {"username": vu, "email": vu + "@example.com", "password": "matkhau1"})
	var vp := PlayerProfile.new()
	vp.set_sect(SectRegistry.get_by_element(ElementTypes.ElementType.KIM)[0])
	var vc := await http("POST", "/v1/characters", {"server_id": 1, "slot": 0, "name": "Victim" + vu.substr(2), "data": vp.to_dict()}, str(vr.get("access_token", "")))
	victim = BotClient.new()
	victim.start("127.0.0.1", PORT, str(vr.get("access_token", "")), int(vc.get("id", 0)))
	for i in 200:
		await get_tree().process_frame
		if victim.in_world:
			break
	var target: Vector2 = pl.get_ground_position() + Vector2(90, 10)
	for i in 400:
		if victim.feet.distance_to(target) < 2.0:
			break
		_move(victim.feet + (target - victim.feet).limit_length(10.0), "run", 0)
		await get_tree().create_timer(1.0 / 15.0).timeout
	_move(target, "stand", 0)
	await get_tree().create_timer(2.0).timeout
	for r in get_tree().root.find_children("*", "RemotePlayer", true, false):
		r.update_pk_relation()
	victim.pvp_hits.clear()
	await get_tree().create_timer(5.0).timeout
	print("hits received=", victim.pvp_hits.size(), " my_pk=", get_tree().current_scene._pk_mode, " aura=", GameManager.local_profile.active_aura_id, " lvl=", GameManager.local_profile.get_skill_level("ngu_doc_vo_hinh_doc"))
	for r in get_tree().root.find_children("*", "RemotePlayer", true, false):
		print("REMOTE ", r.name, " pk_enemy=", r.pk_enemy, " dist=", (r as Node2D).global_position.distance_to(pl.global_position), " camp=", r.get_effective_camp(), " in_enemies=", r.is_in_group("enemies"))
	var out: Array = []
	for h in victim.pvp_hits.slice(0, 6):
		out.append(h.hit)
		print("HIT min=", h.hit.get("min"), " max=", h.hit.get("max"), " type=", h.hit.get("type"), " mods=", h.hit.get("mods"))
	var f := FileAccess.open("user://vhd_hits.txt", FileAccess.WRITE)
	f.store_string(var_to_str(out))
	f.close()
	victim.close()
	get_tree().quit()

func _dump_remote() -> void:
	for r in get_tree().root.find_children("*", "RemotePlayer", true, false):
		var rp := r as RemotePlayer
		print("REMOTE ", rp.display_name if "display_name" in rp else rp.name, " visible=", rp.visible, " action=", rp._action,
			" flags=", rp.flags, " avatar_vis=", rp.avatar.visible if rp.avatar else null, " modulate=", rp.modulate, " avatar_mod=", rp.avatar.modulate if rp.avatar else null)

func _move(p: Vector2, action: String, flags: int) -> void:
	victim.feet = p
	var b := NetProto.writer(NetProto.C_MOVE)
	b.put_float(p.x)
	b.put_float(p.y)
	b.put_u8(0)
	b.put_u8(NetProto.action_index(action))
	b.put_u8(0)
	b.put_u8(flags)
	victim._send(b, NetProto.CH_RELIABLE)

func http(method: String, path: String, body: Dictionary, token := "") -> Dictionary:
	var h := HTTPRequest.new()
	add_child(h)
	var headers := ["Content-Type: application/json"]
	if token != "":
		headers.append("Authorization: Bearer " + token)
	h.request(API + path, headers, HTTPClient.METHOD_POST if method == "POST" else HTTPClient.METHOD_GET, JSON.stringify(body))
	var res: Array = await h.request_completed
	h.queue_free()
	var v: Variant = JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())
	return v if v is Dictionary else {}

func _shot(t: String) -> void:
	await RenderingServer.frame_post_draw
	get_tree().root.get_viewport().get_texture().get_image().save_png("user://pvp_kill_%s_%s.png" % [tag, t])
