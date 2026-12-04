extends Node
## Chiến trường Tống Kim, CLIENT THẬT (Main + BattleClient): chọn phe xong phải đứng TRONG doanh trại (hậu doanh) phe mình,
## không đứng giữa map (điểm xuất phát của map). Kiểm cả phe Tống lẫn Kim (KIEMHIEP_TEST_SIDE=jin).
## Cần server tài khoản + battle server thử ĐANG báo danh, cấp tối thiểu 1:
##   GAME_TEST_MODE=1 GAME_BATTLE_MIN_LEVEL=1 GAME_ENET_PORT=7957 GAME_WS_PORT=7958 GODOT=... bash server/run_battle_server.sh
##   KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/battle_spawn_test.tscn   (GAME_ENET_PORT=7957)
## In PASS/FAIL, cuối cùng "RESULT x/y".
var runner := false
var SIDE := OS.get_environment("KIEMHIEP_TEST_SIDE") if OS.has_environment("KIEMHIEP_TEST_SIDE") else "song"
const API := "http://127.0.0.1:8080"
var PORT := int(OS.get_environment("GAME_ENET_PORT")) if OS.has_environment("GAME_ENET_PORT") else 7957
var bots: Array[BotClient] = []
var _tokens := {}   ## BotClient -> access token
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
	var user := "ta%d" % (Time.get_unix_time_from_system() as int % 10000000)
	await AccountApi.register(user, user + "@example.com", "matkhau1")
	var ap := PlayerProfile.new()
	ap.set_sect(SectRegistry.get_by_id("ngu_doc_giao"))
	ap.display_name = "A" + user.substr(2)
	var ac := await http("/v1/characters", {"server_id": 1, "slot": 0, "name": ap.display_name, "data": ap.to_dict()}, await AccountApi.access_token())
	GameManager.local_profile = PlayerProfile.from_dict(ac.get("data", ap.to_dict()))
	GameManager.local_profile.display_name = ap.display_name
	SaveManager.online_character_id = int(ac.get("id", 0))
	var prof := GameManager.local_profile
	var home_camp := prof.get_current_camp()
	var raw_camp := prof.camp
	var server := {"host": "127.0.0.1", "port": PORT, "ws_url": "", "name": "Chiến trường thử"}
	ServerSelectScreen.selected_server = {"id": 1, "name": "Thử", "host": "127.0.0.1", "port": PORT}
	GameManager.game_mode = GameManager.GameMode.MAIN_MAP
	GameManager.field_map = {"id": 378, "name": "Chiến Trường Tống Kim", "dir": "res://world/maps/map_378",
		"battle": {"side": SIDE, "server": server}}
	GameManager.current_stage = null
	GameManager.is_game_over = false
	get_tree().change_scene_to_file.call_deferred("res://Main.tscn")
	await get_tree().create_timer(9.0).timeout
	for pop in get_tree().root.find_children("*", "SocialWindow", true, false):
		pop.queue_free()
	var pl := get_tree().get_first_node_in_group("player") as Node2D
	if pl == null or not NetClient.is_in_world():
		check("A vào chiến trường", false, [pl, NetClient.status])
		_end()
		return
	var my_col := func() -> Color: return (pl._name_label as Label).get_theme_color("font_color")
	var my_text := func() -> String: return (pl._name_label as Label).text

	## Gói "joined" -> BattleClient biết khu trại phe mình; sau đó server kéo nhân vật về hậu doanh (S_CORRECT).
	var bcs := get_tree().root.find_children("*", "BattleClient", true, false)
	check("có BattleClient", not bcs.is_empty())
	if bcs.is_empty():
		_end()
		return
	var bcl: BattleClient = bcs[0]
	await wait_until(func() -> bool: return bcl._joined, 6.0)
	check("báo danh %s: nhận gói joined" % SIDE, bcl._joined, bcl.side)
	var rect := _camp_rect(bcl.area)
	var feet := func() -> Vector2: return pl.global_position + Vector2(0, RemotePlayer.FEET_OFFSET)
	await wait_until(func() -> bool: return rect.has_point(feet.call()), 4.0)
	check("chọn phe %s: nhân vật đứng TRONG doanh trại phe mình (khu %s)" % [SIDE, bcl.area], rect.has_point(feet.call()), [feet.call(), rect])
	## Đứng yên vài giây vẫn ở trong trại (không bị gói khác kéo ra giữa map).
	await get_tree().create_timer(3.0).timeout
	check("vài giây sau vẫn ở trong doanh trại", rect.has_point(feet.call()), feet.call())

	## Quân nhu quan: đứng gần -> nút hiện; bấm nút / bấm thẳng vào dấu trên map -> Hiệu Thuốc (PotionShopWindow, có tab Dược Điếm).
	var doctor: Vector2 = bcl._camps[bcl.area]["doctor"]
	pl.global_position = doctor + Vector2(60, 0) - Vector2(0, RemotePlayer.FEET_OFFSET)
	await get_tree().process_frame
	await get_tree().process_frame
	check("đứng gần Quân nhu quan: hiện nút", bcl.near_quartermaster())
	bcl._shop_button.pressed.emit()
	await get_tree().process_frame
	var shops := get_tree().root.find_children("*", "PotionShopWindow", true, false)
	check("bấm nút Quân nhu quan: mở Hiệu Thuốc (Dược Điếm)", shops.size() == 1 and shops[0]._tab_buttons[0].text == "Dược Điếm", shops.size())
	for w in shops:
		w.close_requested.emit()
	await get_tree().create_timer(0.5).timeout
	check("đóng Hiệu Thuốc", get_tree().root.find_children("*", "PotionShopWindow", true, false).is_empty())
	## Bấm chuột trái lên dấu Quân nhu quan trên map.
	await get_tree().create_timer(2.0).timeout   ## camera bám theo nhân vật vừa dời tới
	## Server kéo vị trí tự dời ở client về chỗ cũ -> đặt lại ngay trước khi bấm (camera đã ở gần đó).
	pl.global_position = doctor + Vector2(60, 0) - Vector2(0, RemotePlayer.FEET_OFFSET)
	await get_tree().process_frame
	var vp := get_viewport()
	var screen: Vector2 = vp.get_canvas_transform() * doctor
	var mv := InputEventMouseMotion.new()
	mv.position = screen
	mv.global_position = screen
	vp.push_input(mv, true)
	await get_tree().process_frame
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = screen
	ev.global_position = screen
	var hit_at := World3DView.screen_to_world(screen, vp, false)
	check("bấm trúng dấu trên map (toạ độ)", bcl.quartermaster_hit(hit_at), [hit_at, doctor])
	vp.push_input(ev, true)   ## toạ độ trong viewport (không qua phép co giãn cửa sổ)
	await get_tree().process_frame
	shops = get_tree().root.find_children("*", "PotionShopWindow", true, false)
	check("bấm vào Quân nhu quan trên map: mở Hiệu Thuốc", shops.size() == 1, shops.size())
	## Mua qua server chiến trường (C_SHOP_BUY): có thông báo trả về (mua được / không đủ tiền).
	if shops.size() == 1:
		var got := [""]
		NetClient.server_notice.connect(func(t: String) -> void: got[0] = t)
		shops[0]._buy(PotionShop.items()[0], 1)
		await wait_until(func() -> bool: return got[0] != "", 5.0)
		check("mua thuốc trong chiến trường: server trả lời", got[0] != "", got[0])
		print("  (server: %s)" % got[0])
	_end()

func _camp_rect(area: String) -> Rect2:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/battle/map_378.json"))
	if not d["areas"].has(area):
		return Rect2()
	var r: Array = d["areas"][area]["camp_rect"]
	return Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3]))

func _end() -> void:
	for b in bots:
		b.close()
	NetClient.disconnect_from_server()
	print("RESULT %d/%d" % [_pass, _pass + _fail])
	get_tree().quit(1 if _fail > 0 else 0)

func wait_until(cond: Callable, timeout := 5.0) -> bool:
	var t := 0.0
	while t < timeout:
		if cond.call():
			return true
		await get_tree().process_frame
		t += get_process_delta_time()
	return cond.call()

func _remote(eid: int) -> RemotePlayer:
	for r in get_tree().root.find_children("*", "RemotePlayer", true, false):
		if (r as RemotePlayer).eid == eid:
			return r
	return null

## Bot vào chiến trường rồi báo danh phe `side` ngay (chưa chọn phe quá 20 giây bị ngắt).
func _bot(tag: String, sect: String, side: String) -> BotClient:
	var u := "%s%d" % [tag, Time.get_unix_time_from_system() as int % 10000000]
	var r := await http("/v1/auth/register", {"username": u, "email": u + "@example.com", "password": "matkhau1"})
	var p := PlayerProfile.new()
	p.set_sect(SectRegistry.get_by_id(sect))
	var token := str(r.get("access_token", ""))
	var ch := await http("/v1/characters", {"server_id": 1, "slot": 0, "name": "Bot" + u, "data": p.to_dict()}, token)
	var b := BotClient.new()
	b.start("127.0.0.1", PORT, token, int(ch.get("id", 0)))
	bots.append(b)
	_tokens[b] = token
	for i in 300:
		await get_tree().process_frame
		if b.in_world:
			break
	b.battle(BattleServer.OP_JOIN, {"side": side})
	await wait_until(func() -> bool:
		for m in b.battle_msgs:
			if m.get("op") in ["joined", "reject"]:
				return true
		return false, 5.0)
	check("bot %s báo danh %s" % [tag, side], b.battle_msgs.any(func(m: Dictionary) -> bool: return m.get("op") == "joined"), b.battle_msgs)
	return b

func http(path: String, body: Dictionary, token := "") -> Dictionary:
	return await _req(path, HTTPClient.METHOD_POST, JSON.stringify(body), token)

func http_get(path: String, token := "") -> Dictionary:
	return await _req(path, HTTPClient.METHOD_GET, "", token)

func _req(path: String, method: int, body: String, token: String) -> Dictionary:
	var h := HTTPRequest.new()
	add_child(h)
	var headers := ["Content-Type: application/json"]
	if token != "":
		headers.append("Authorization: Bearer " + token)
	h.request(API + path, headers, method, body)
	var res: Array = await h.request_completed
	h.queue_free()
	var v: Variant = JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())
	return v if v is Dictionary else {}
