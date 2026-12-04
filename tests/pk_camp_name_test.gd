extends Node
## Đồ Sát online (luật đã chốt): KHÔNG đổi phe / tên đỏ; chỉ đánh được người KHÁC màu phe, cùng màu phe không đánh nhau.
## Client thật A (Ngũ Độc - Tà phái) + bot B (Ngũ Độc - cùng phe) + bot C (Thiếu Lâm - Chính phái) đứng cạnh nhau.
## Cần server tài khoản + game server thử (GAME_ENET_PORT). In PASS/FAIL, "RESULT x/y".
var runner := false
const API := "http://127.0.0.1:8080"
var PORT := int(OS.get_environment("GAME_ENET_PORT")) if OS.has_environment("GAME_ENET_PORT") else 7917
var bots: Array[BotClient] = []
var _pass := 0
var _fail := 0

func check(name: String, ok: bool, detail: Variant = "") -> void:
	if ok:
		_pass += 1
		print("PASS ", name)
	else:
		_fail += 1
		print("FAIL ", name, "  ", detail)

func _process(_d: float) -> void:
	for b in bots:
		b.poll()

func _ready() -> void:
	if not runner:
		var r = get_script().new()
		r.runner = true
		r.process_mode = Node.PROCESS_MODE_ALWAYS
		get_tree().root.add_child.call_deferred(r)
		return
	GameSettings._load()
	GameSettings._render_choice_pending = false
	AccountApi.base_url = API
	GameModeManager.set_mode(GameModeManager.Mode.ONLINE)
	var user := "na%d" % (Time.get_unix_time_from_system() as int % 10000000)
	await AccountApi.register(user, user + "@example.com", "matkhau1")
	var ap := PlayerProfile.new()
	ap.set_sect(SectRegistry.get_by_id("ngu_doc_giao"))
	ap.display_name = "A" + user.substr(2)
	var ac := await http("/v1/characters", {"server_id": 1, "slot": 0, "name": ap.display_name, "data": ap.to_dict()}, await AccountApi.access_token())
	GameManager.local_profile = PlayerProfile.from_dict(ac.get("data", ap.to_dict()))
	GameManager.local_profile.display_name = ap.display_name
	SaveManager.online_character_id = int(ac.get("id", 0))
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
	var main := get_tree().current_scene
	var prof := GameManager.local_profile
	var my_col := func() -> Color: return (pl._name_label as Label).get_theme_color("font_color")
	var camp_a := prof.get_current_camp()

	var b := await _bot("nb", "ngu_doc_giao", pl.get_ground_position() + Vector2(70, 0))
	var c := await _bot("nc", "thieu_lam", pl.get_ground_position() + Vector2(-70, 0))
	await get_tree().create_timer(1.5).timeout
	var rb := _remote(b.eid)
	var rc := _remote(c.eid)
	check("thấy 2 bot", rb != null and rc != null)
	if rb == null or rc == null:
		_end()
		return

	## A bật Đồ Sát.
	main.set_pk_mode(2)
	await get_tree().create_timer(2.5).timeout
	check("A Đồ Sát: phe giữ nguyên (không thành Sát thủ)", pl.camp == camp_a and prof.camp != Camp.Type.FREE, [pl.camp, prof.camp])
	check("A Đồ Sát: tên A vẫn màu phe, không đỏ", my_col.call() == Camp.get_color(camp_a), my_col.call())
	check("bot B thấy A vẫn phe cũ (server không đổi phe)", int(b.known_camp(NetClient.my_eid)) == camp_a, b.known_camp(NetClient.my_eid))
	check("A Đồ Sát: B cùng phe KHÔNG là kẻ địch", not rb.pk_enemy)
	check("A Đồ Sát: C khác phe LÀ kẻ địch", rc.pk_enemy)

	## Đòn qua server: A (Đồ Sát) đánh B cùng phe -> không tới; đánh C khác phe -> tới.
	b.pvp_hits.clear()
	c.pvp_hits.clear()
	_hit_from_client(b.eid)
	_hit_from_client(c.eid)
	await get_tree().create_timer(1.0).timeout
	check("server: A Đồ Sát đánh B cùng phe -> chặn", b.pvp_hits.is_empty(), b.pvp_hits.size())
	check("server: A Đồ Sát đánh C khác phe -> tới", not c.pvp_hits.is_empty())

	## B, C bật Đồ Sát (FLAG_PK) — tên họ trên máy A giữ màu phe; B cùng phe đánh A không tới, C khác phe đánh A tới.
	main._pk_cooldown_until = 0.0
	main.set_pk_mode(0)
	_move(b, b.feet, NetProto.FLAG_PK)
	_move(c, c.feet, NetProto.FLAG_PK)
	await get_tree().create_timer(2.0).timeout
	var rb_col := (rb._label as Label).get_theme_color("font_color")
	var rc_col := (rc._label as Label).get_theme_color("font_color")
	check("B Đồ Sát: tên B trên máy A màu phe, không đỏ", rb_col == Camp.get_color(rb.get_effective_camp()), rb_col)
	check("C Đồ Sát: tên C trên máy A màu phe, không đỏ", rc_col == Camp.get_color(rc.get_effective_camp()), rc_col)
	check("A Luyện công: B cùng phe Đồ Sát không là kẻ địch", not rb.pk_enemy)
	check("A Luyện công: C khác phe Đồ Sát là kẻ địch (tự vệ)", rc.pk_enemy)
	var got := []
	NetClient.pvp_hit.connect(func(from: int, _h: Dictionary) -> void: got.append(from))
	b.pvp_hit(NetClient.my_eid, 1, 1)
	c.pvp_hit(NetClient.my_eid, 1, 1)
	await get_tree().create_timer(1.0).timeout
	check("server: B Đồ Sát cùng phe đánh A -> chặn", not got.has(b.eid), got)
	check("server: C Đồ Sát khác phe đánh A -> tới", got.has(c.eid), got)
	check("tắt Đồ Sát: tên A màu phe", my_col.call() == Camp.get_color(camp_a), my_col.call())
	_end()

func _end() -> void:
	for b in bots:
		b.close()
	print("RESULT %d/%d" % [_pass, _pass + _fail])
	get_tree().quit(1 if _fail > 0 else 0)

## Gói đòn từ máy A (client thật) vào người chơi `eid`.
func _hit_from_client(eid: int) -> void:
	var a := CombatantStats.new()
	a.attack_rating = 999
	NetClient.send_pvp_hit(eid, PvpHit.encode(a, 1, 1, CombatFormulas.DamageType.PHYSICS, 0, null))

func _remote(eid: int) -> RemotePlayer:
	for r in get_tree().root.find_children("*", "RemotePlayer", true, false):
		if (r as RemotePlayer).eid == eid:
			return r
	return null

func _bot(tag: String, sect: String, at: Vector2) -> BotClient:
	var u := "%s%d" % [tag, Time.get_unix_time_from_system() as int % 10000000]
	var r := await http("/v1/auth/register", {"username": u, "email": u + "@example.com", "password": "matkhau1"})
	var p := PlayerProfile.new()
	p.set_sect(SectRegistry.get_by_id(sect))
	var ch := await http("/v1/characters", {"server_id": 1, "slot": 0, "name": "Bot" + u, "data": p.to_dict()}, str(r.get("access_token", "")))
	var b := BotClient.new()
	b.start("127.0.0.1", PORT, str(r.get("access_token", "")), int(ch.get("id", 0)))
	bots.append(b)
	for i in 200:
		await get_tree().process_frame
		if b.in_world:
			break
	for i in 400:
		if b.feet.distance_to(at) < 2.0:
			break
		_move(b, b.feet + (at - b.feet).limit_length(10.0), 0)
		await get_tree().create_timer(1.0 / 15.0).timeout
	return b

func _move(b: BotClient, p: Vector2, flags: int) -> void:
	b.feet = p
	var w := NetProto.writer(NetProto.C_MOVE)
	w.put_float(p.x)
	w.put_float(p.y)
	w.put_u8(0)
	w.put_u8(NetProto.action_index("stand"))
	w.put_u8(0)
	w.put_u8(flags)
	b._send(w, NetProto.CH_RELIABLE)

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
