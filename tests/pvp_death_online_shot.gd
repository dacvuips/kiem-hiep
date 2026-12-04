extends Node
## Đồ Sát online thật: nạn nhân = client game thật (màn Main, NetWorldSync) ; kẻ giết = BotClient bật FLAG_PK gửi C_PVP_HIT.
## Sau khi chết in trạng thái lớp UI + chụp user://pvp_online_*.png. Cần server tài khoản + game server thử (GAME_ENET_PORT).
var runner := false
const API := "http://127.0.0.1:8080"
var PORT := int(OS.get_environment("GAME_ENET_PORT")) if OS.has_environment("GAME_ENET_PORT") else 7917
var killer: BotClient

func _process(_d: float) -> void:
	if killer:
		killer.poll()

func _ready() -> void:
	if not runner:
		var r = get_script().new()
		r.runner = true
		r.process_mode = Node.PROCESS_MODE_ALWAYS
		get_tree().root.add_child.call_deferred(r)
		return
	GameSettings._load()
	GameSettings._render_3d = OS.get_environment("RENDER3D") == "1"
	GameSettings._render_choice_pending = false
	AccountApi.base_url = API
	GameModeManager.set_mode(GameModeManager.Mode.ONLINE)
	## Nạn nhân: đăng ký qua AccountApi (client thật giữ phiên) + tạo nhân vật.
	var user := "nv%d" % (Time.get_unix_time_from_system() as int % 10000000)
	var reg := await AccountApi.register(user, user + "@example.com", "matkhau1")
	print("register ok=", reg.ok)
	var vp := PlayerProfile.new()
	vp.set_sect(SectRegistry.get_by_element(ElementTypes.ElementType.MOC)[0])
	vp.display_name = "Victim" + user.substr(2)
	vp.gold = 100000
	var vc := await http("POST", "/v1/characters", {"server_id": 1, "slot": 0, "name": vp.display_name, "data": vp.to_dict()}, await AccountApi.access_token())
	print("victim char=", vc.get("id"))
	GameManager.local_profile = PlayerProfile.from_dict(vc.get("data", vp.to_dict()))
	GameManager.local_profile.display_name = vp.display_name
	SaveManager.online_character_id = int(vc.get("id", 0))
	ServerSelectScreen.selected_server = {"id": 1, "name": "Thử", "host": "127.0.0.1", "port": PORT}
	GameManager.game_mode = GameManager.GameMode.MAIN_MAP
	GameManager.field_map = {}
	GameManager.current_stage = null
	GameManager.is_game_over = false
	get_tree().change_scene_to_file.call_deferred("res://Main.tscn")
	await get_tree().create_timer(8.0).timeout
	for pop in get_tree().root.find_children("*", "SocialWindow", true, false):
		pop.queue_free()
	var pl := get_tree().get_first_node_in_group("player") as Node2D
	print("online=", NetClient.is_in_world(), " my_eid=", NetClient.my_eid if "my_eid" in NetClient else -1)
	_dump("TRUOC", pl)
	await _shot("truoc")

	## Kẻ giết: bot tài khoản khác.
	var ku := "nk%d" % (Time.get_unix_time_from_system() as int % 10000000)
	var kr := await http("POST", "/v1/auth/register", {"username": ku, "email": ku + "@example.com", "password": "matkhau1"})
	var kp := PlayerProfile.new()
	kp.set_sect(SectRegistry.get_by_element(ElementTypes.ElementType.KIM)[0])
	var kc := await http("POST", "/v1/characters", {"server_id": 1, "slot": 0, "name": "Killer" + ku.substr(2), "data": kp.to_dict()}, str(kr.get("access_token", "")))
	killer = BotClient.new()
	killer.start("127.0.0.1", PORT, str(kr.get("access_token", "")), int(kc.get("id", 0)))
	for i in 200:
		await get_tree().process_frame
		if killer.in_world:
			break
	print("killer in_world=", killer.in_world)
	## Đứng cạnh nạn nhân, bật Đồ Sát (FLAG_PK).
	var my_eid := 0
	for e in killer.known:
		if str(killer.known[e].get("name", "")) == vp.display_name:
			my_eid = int(e)
	print("victim eid seen by killer=", my_eid)
	var target_feet: Vector2 = pl.get_ground_position() if pl.has_method("get_ground_position") else pl.global_position
	var step := (target_feet - killer.feet)
	var n := int(ceil(step.length() / 10.0))
	for i in n:
		_move(killer.feet + step.limit_length(10.0) if (target_feet - killer.feet).length() > 10.0 else target_feet + Vector2(20, 0))
		step = target_feet - killer.feet
		await get_tree().create_timer(1.0 / 15.0).timeout
	_move(target_feet + Vector2(20, 0))
	await get_tree().create_timer(0.5).timeout
	if my_eid == 0:
		for e in killer.known:
			if str(killer.known[e].get("name", "")) == vp.display_name:
				my_eid = int(e)
	print("killer feet=", killer.feet, " victim feet=", target_feet, " victim eid=", my_eid)
	for i in (0 if OS.get_environment("ALIVE") == "1" else 60 if OS.get_environment("POISON") == "1" else 10):
		if pl.is_dead():
			break
		if OS.get_environment("POISON") == "1":
			_poison_hit(my_eid)
			await get_tree().create_timer(0.55).timeout
		else:
			killer.pvp_hit(my_eid, 99999, 99999)
			await get_tree().create_timer(0.3).timeout
	if OS.get_environment("ALIVE") == "1":   ## chỉ dính độc nhẹ, không chết: xem trạng thái + icon trong lúc bị đánh
		for i in 8:
			_poison_hit(my_eid, 5)
			await get_tree().create_timer(0.55).timeout
		var sc0 := pl.get_node_or_null("StatusEffectController")
		for st in sc0.get_state_display_list():
			print("ALIVE_STATE ", st.meta.get("name"), " icon=", st.meta.get("icon"))
		await _shot("song")
	print("victim dead=", pl.is_dead())
	await get_tree().create_timer(3.0).timeout
	_dump("SAU_CHET", pl)
	await _shot("sau_chet")
	var sc := pl.get_node_or_null("StatusEffectController")
	if sc:
		for st in sc.get_state_display_list():
			print("STATE ", st.meta.get("name"), " icon=", st.meta.get("icon"))
	print("notices killer=", killer.notices)
	killer.close()
	get_tree().quit()

## Đòn độc kiểu Vô Hình Độc: không sát thương thường, chỉ Độc sát + trúng độc (mỗi 0,5s rút máu).
func _poison_hit(target: int, dmg := 40) -> void:
	var a := CombatantStats.new()
	a.attack_rating = 9999
	var m := CombatFormulas.HitModifiers.new()
	## Y như gói thật hào quang Vô Hình Độc cấp 20 (tests/pvp_aura_capture.gd), chỉ tăng lượng độc cho nhanh chết.
	m.extra_damages = {CombatFormulas.DamageType.POISON: Vector2i(dmg, dmg)}
	m.poison_time_frames = 20
	m.poison_interval_frames = 25
	m.poison_tick_damage = dmg
	m.state_source_id = "ngu_doc_vo_hinh_doc"
	m.state_attribs = {"poisondamage_v": Vector3i(dmg, 0, 0)}
	m.state_seconds = 1.11111111111111
	m.state_meta = {"icon": load("res://icon.png"), "name": "Vô Hình Độc", "is_debuff": true, "state_id": 100006}
	var raw := PvpHit.encode(a, 0, 0, CombatFormulas.DamageType.PHYSICS, ElementTypes.ElementType.MOC, m)
	if OS.get_environment("OLD_WIRE") == "1":   ## gói như bản client cũ: state_meta.icon còn là Object (Texture2D)
		var d: Dictionary = bytes_to_var(raw)
		d["mods"]["state_meta"]["icon"] = load("res://icon.png")
		raw = var_to_bytes(d)
	var b := NetProto.writer(NetProto.C_PVP_HIT)
	b.put_u32(target)
	b.put_u32(raw.size())
	b.put_data(raw)
	killer._send(b, NetProto.CH_RELIABLE)

func _move(p: Vector2) -> void:
	killer.feet = p
	var b := NetProto.writer(NetProto.C_MOVE)
	b.put_float(p.x)
	b.put_float(p.y)
	b.put_u8(0)
	b.put_u8(NetProto.action_index("run"))
	b.put_u8(0)
	b.put_u8(NetProto.FLAG_PK)
	killer._send(b, NetProto.CH_RELIABLE)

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

func _dump(tag: String, pl: Node) -> void:
	var sc := get_tree().current_scene
	print("=== ", tag, " player_valid=", is_instance_valid(pl), " paused=", get_tree().paused, " scene=", sc.name if sc else "null")
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		var cl := n as CanvasLayer
		if cl.get_child_count() == 0:
			continue
		print("  CL ", cl.get_path(), " layer=", cl.layer, " visible=", cl.visible)
	var ui := sc.get_node_or_null("UI") if sc else null
	if ui:
		for c in ui.get_children():
			if c is CanvasItem:
				print("  UI/", c.name, " visible=", (c as CanvasItem).visible, " vis_tree=", (c as CanvasItem).is_visible_in_tree())

func _shot(tag: String) -> void:
	await RenderingServer.frame_post_draw
	get_tree().root.get_viewport().get_texture().get_image().save_png("user://pvp_online%s%s_%s.png" % [OS.get_environment("POISON"), "_3d" if GameSettings._render_3d else "", tag])
