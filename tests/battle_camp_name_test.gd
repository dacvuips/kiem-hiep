extends Node
## Chiến trường Tống Kim: báo danh phe -> đổi PHE (camp) + MÀU TÊN theo phe trận (gốc marshal/head.lua sf_join SetCurCamp:
## Tống = Chính phái tên cam, Kim = Tà phái tên tím), cả mình lẫn RemotePlayer; hồ sơ KHÔNG đổi; rời trận trả về phe cũ.
## Client thật A (Main + BattleClient, Ngũ Độc báo danh Tống) + bot C (Ngũ Độc, Tống) cùng trại với A + bot B (Thiếu Lâm, Kim)
## và bot D (Ngũ Độc, Kim) ở trại Kim — 2 trại cách xa nhau nên phe Kim kiểm qua B/D thấy nhau.
## Cần server tài khoản + battle server thử ĐANG báo danh, cấp tối thiểu 1:
##   GAME_TEST_MODE=1 GAME_BATTLE_MIN_LEVEL=1 GAME_ENET_PORT=7957 GAME_WS_PORT=7958 GODOT=... bash server/run_battle_server.sh
##   KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/battle_camp_name_test.tscn   (GAME_ENET_PORT=7957)
## In PASS/FAIL, cuối cùng "RESULT x/y".
var runner := false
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
	check("A ngoài trận: Ngũ Độc = Tà phái", home_camp == Camp.Type.EVIL, home_camp)
	var server := {"host": "127.0.0.1", "port": PORT, "ws_url": "", "name": "Chiến trường thử"}
	ServerSelectScreen.selected_server = {"id": 1, "name": "Thử", "host": "127.0.0.1", "port": PORT}
	GameManager.game_mode = GameManager.GameMode.MAIN_MAP
	GameManager.field_map = {"id": 378, "name": "Chiến Trường Tống Kim", "dir": "res://world/maps/map_378",
		"battle": {"side": "song", "server": server}}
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

	## A (BattleClient) tự báo danh Tống khi vào map.
	await wait_until(func() -> bool: return pl.camp == Camp.Type.JUSTICE, 6.0)
	check("A báo danh Tống: phe = Chính phái", pl.camp == Camp.Type.JUSTICE, pl.camp)
	check("A báo danh Tống: nation = Tống", pl.nation == Nation.Type.SONG, pl.nation)
	check("A báo danh Tống: tên màu Chính phái (cam)", my_col.call() == Camp.get_color(Camp.Type.JUSTICE), my_col.call())
	check("A báo danh Tống: tên có (Tống)", str(my_text.call()).begins_with("(Tống)"), my_text.call())
	check("A báo danh Tống: hồ sơ KHÔNG đổi phe", prof.camp == raw_camp and prof.get_current_camp() == home_camp, [prof.camp, raw_camp])
	check("A báo danh Tống: get_effective_camp = Chính phái", pl.get_effective_camp() == Camp.Type.JUSTICE, pl.get_effective_camp())

	## Hai doanh trại cách nhau ~14000px, lúc báo danh bị giữ trong trại -> phe Kim kiểm bằng 2 bot Kim thấy nhau.
	## C: Ngũ Độc (Tà) báo danh Tống -> Chính phái, đứng cùng trại với A. B: Thiếu Lâm (Chính) báo danh Kim -> Tà phái. D: Ngũ Độc báo danh Kim.
	var c := await _bot("tc", "ngu_doc_giao", "song")
	var d := await _bot("td", "ngu_doc_giao", "jin")
	var b := await _bot("tb", "thieu_lam", "jin")
	await get_tree().create_timer(2.5).timeout
	var rc := _remote(c.eid)
	check("A thấy bot C cùng trại Tống", rc != null)
	if rc != null:
		check("C (Tống, phái Tà) trên máy A: đổi sang Chính phái + nation Tống", rc.camp == Camp.Type.JUSTICE and rc.nation == Nation.Type.SONG, [rc.camp, rc.nation])
		check("C (Tống) trên máy A: tên cam Chính phái + (Tống)", rc._label.get_theme_color("font_color") == Camp.get_color(Camp.Type.JUSTICE) and rc._label.text.begins_with("(Tống)"), [rc._label.get_theme_color("font_color"), rc._label.text])
		check("C cùng phe Tống: đồng minh (Camp.relation)", Camp.relation(pl.get_effective_camp(), rc.get_effective_camp(), true) == Camp.Relation.ALLY)
		## RemotePlayer nhận S_CAMP hết trận (nation NONE) -> về phe gốc Ngũ Độc.
		rc.set_camp(Camp.Type.EVIL, Nation.Type.NONE)
		check("RemotePlayer hết phe trận: tên về màu Tà phái, bỏ (Tống)", rc._label.get_theme_color("font_color") == Camp.get_color(Camp.Type.EVIL) and not rc._label.text.begins_with("("), [rc._label.get_theme_color("font_color"), rc._label.text])
		rc.set_camp(Camp.Type.JUSTICE, Nation.Type.SONG)
	check("bot C thấy A phe Chính phái + Tống", c.known_camp(NetClient.my_eid) == Camp.Type.JUSTICE and int(c.known.get(NetClient.my_eid, {}).get("nation", 0)) == Nation.Type.SONG, c.known.get(NetClient.my_eid, {}))
	check("bot D (Kim) thấy B (Thiếu Lâm báo danh Kim) phe Tà phái + Kim", d.known_camp(b.eid) == Camp.Type.EVIL and int(d.known.get(b.eid, {}).get("nation", 0)) == Nation.Type.JIN, d.known.get(b.eid, {}))
	check("bot B thấy D phe Tà phái + Kim", b.known_camp(d.eid) == Camp.Type.EVIL and int(b.known.get(d.eid, {}).get("nation", 0)) == Nation.Type.JIN, b.known.get(d.eid, {}))
	check("A không thấy bot Kim (trại khác) — đúng giữ trại lúc báo danh", _remote(b.eid) == null)

	## Bot C rời trận: hồ sơ lưu trên server vẫn phe cũ (Tà phái / camp -1), không dính phe trận.
	var c_token: String = _tokens[c]
	c.close()
	bots.erase(c)
	await get_tree().create_timer(3.0).timeout
	var lst := await http_get("/v1/characters?server_id=1", c_token)
	var c_data: Dictionary = {}
	for ch in lst.get("characters", []):
		c_data = ch.get("data", {})
	var c_prof := PlayerProfile.from_dict(c_data)
	check("C rời trận: hồ sơ server giữ phe cũ (Tà phái)", not c_data.is_empty() and c_prof.get_current_camp() == Camp.Type.EVIL and int(c_data.get("camp", -1)) != Camp.Type.JUSTICE, c_data.get("camp"))
	## Bot B (Thiếu Lâm) rời trận: hồ sơ vẫn Chính phái, không thành Tà phái.
	var b_token: String = _tokens[b]
	b.close()
	bots.erase(b)
	await get_tree().create_timer(3.0).timeout
	var b_data: Dictionary = {}
	for ch in (await http_get("/v1/characters?server_id=1", b_token)).get("characters", []):
		b_data = ch.get("data", {})
	check("B rời trận: hồ sơ server giữ phe cũ (Chính phái)", not b_data.is_empty() and PlayerProfile.from_dict(b_data).get_current_camp() == Camp.Type.JUSTICE, b_data.get("camp"))

	## A rời trận (BattleClient rời cây): phe + màu tên + tên trả về phe cũ.
	var bc := get_tree().root.find_children("*", "BattleClient", true, false)
	check("A có BattleClient", not bc.is_empty())
	for n in bc:
		n.get_parent().remove_child(n)
		n.queue_free()
	await get_tree().process_frame
	check("A rời trận: phe về Tà phái", pl.camp == home_camp and pl.battle_camp == -1, [pl.camp, pl.battle_camp])
	check("A rời trận: tên màu Tà phái", my_col.call() == Camp.get_color(home_camp), my_col.call())
	check("A rời trận: bỏ (Tống) khỏi tên", not str(my_text.call()).begins_with("("), my_text.call())
	check("A rời trận: hồ sơ vẫn phe cũ", prof.camp == raw_camp, prof.camp)
	## Server báo hết phe trận (nation NONE) cũng trả về phe cũ.
	pl.set_battle_camp(Camp.Type.JUSTICE, Nation.Type.SONG)
	pl.set_battle_camp(home_camp, Nation.Type.NONE)
	check("S_CAMP nation NONE: phe về phe hồ sơ", pl.camp == home_camp and my_col.call() == Camp.get_color(home_camp), pl.camp)
	_end()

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
