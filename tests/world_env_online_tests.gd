extends Node
## Trời & Mùa GM ONLINE: 2 nhân vật thật (1 GM, 1 thường) trên game server thế giới + server tài khoản đang chạy.
##   KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/world_env_online_tests.tscn   (GAME_ENET_PORT, mặc định 7777)
## Cấp GM cho tài khoản bot bằng `docker exec <account> /account set-gm` (ENV WE_ACCOUNT_CONTAINER, mặc định server-account-1).
## Kiểm: S_WELCOME kèm giờ Unix, S_WORLD_ENV lúc vào, GM đổi -> người khác nhận NGAY + thông báo, người thường bị chặn,
## người vào sau nhận cấu hình đã lưu, Về mặc định. Cuối bài trả trời về mặc định.
const API := "http://127.0.0.1:8080"
const HOST := "127.0.0.1"
var PORT := int(OS.get_environment("GAME_ENET_PORT")) if OS.has_environment("GAME_ENET_PORT") else 7777
var _pass := 0
var _fail := 0
var _bots: Array[BotClient] = []

func check(name: String, cond: bool, detail: Variant = "") -> void:
	if cond:
		_pass += 1
		print("  PASS ", name)
	else:
		_fail += 1
		print("  FAIL ", name, "  ", detail)

func _process(_d: float) -> void:
	for b in _bots:
		b.poll()

func _ready() -> void:
	await run()
	for b in _bots:
		b.close()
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

func bot(token: String, character_id: int) -> BotClient:
	var b := BotClient.new()
	b.start(HOST, PORT, token, character_id)
	_bots.append(b)
	return b

func make_player(tag: String) -> Array:
	var user := "we%s%d" % [tag, Time.get_unix_time_from_system() as int % 10000000]
	var r := await http("/v1/auth/register", {"username": user, "email": user + "@example.com", "password": "matkhau1"})
	var token := str(r.get("access_token", ""))
	var p := PlayerProfile.new()
	p.set_sect(SectRegistry.get_by_element(ElementTypes.ElementType.KIM)[0])
	var c := await http("/v1/characters", {"server_id": 1, "slot": 0, "name": "Bot " + user.substr(2), "data": p.to_dict()}, token)
	return [token, int(c.get("id", 0)), user]

func http(path: String, body: Dictionary, token := "") -> Dictionary:
	for attempt in 30:
		var h := HTTPRequest.new()
		add_child(h)
		var headers := ["Content-Type: application/json"]
		if token != "":
			headers.append("Authorization: Bearer " + token)
		h.request(API + path, headers, HTTPClient.METHOD_POST, JSON.stringify(body))
		var res: Array = await h.request_completed
		h.queue_free()
		if int(res[1]) == 429:
			await get_tree().create_timer(2.0).timeout
			continue
		var d: Variant = JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())
		return d if d is Dictionary else {}
	return {}

## Buổi người chơi đang thấy theo cấu hình server gửi (tính như máy chơi: giờ server + lệch).
func _phase_of(b: BotClient) -> int:
	var offs := float(b.server_unix) - Time.get_unix_time_from_system() if b.server_unix > 0 else 0.0
	var t := Time.get_unix_time_from_system() + offs + float(b.world_env.get("shift", 0))
	return WorldClock.phase(fposmod(t, float(WorldClock.CYCLE_SEC)) / 60.0)

func _heard(b: BotClient, part: String) -> bool:
	for n in b.notices:
		if str(n).contains(part):
			return true
	return false

func run() -> void:
	var gm_info := await make_player("g")
	var pl_info := await make_player("p")
	check("tạo 2 tài khoản + nhân vật", gm_info[1] > 0 and pl_info[1] > 0, [gm_info, pl_info])
	var container := OS.get_environment("WE_ACCOUNT_CONTAINER") if OS.has_environment("WE_ACCOUNT_CONTAINER") else "server-account-1"
	var out := []
	var code := OS.execute("docker", ["exec", container, "/account", "set-gm", str(gm_info[2])], out, true)
	check("cấp GM bằng account set-gm", code == 0, out)

	var gm := bot(gm_info[0], gm_info[1])
	var pl := bot(pl_info[0], pl_info[1])
	await wait_until(func(): return gm.in_world and pl.in_world and gm.world_env_count > 0 and pl.world_env_count > 0, 10.0)
	check("2 nhân vật vào thế giới", gm.in_world and pl.in_world, [gm.error_code, pl.error_code])
	check("S_WELCOME kèm giờ Unix server", absf(pl.server_unix - Time.get_unix_time_from_system()) < 30.0, pl.server_unix)
	check("vào map nhận S_WORLD_ENV", pl.world_env.has("enabled") and pl.world_env.has("weather") and pl.world_env.has("shift"), pl.world_env)

	## Người thường thử đổi -> bị chặn, không ai nhận gói mới.
	var c0 := gm.world_env_count
	pl.event("gm_world_env", {"enabled": false, "weather": 1, "phase": -1})
	await wait_until(func(): return _heard(pl, "Chỉ GM"), 4.0)
	check("người thường bị chặn", _heard(pl, "Chỉ GM") and gm.world_env_count == c0, pl.notices)

	## GM: Ban đêm + Sương mù -> người kia nhận ngay.
	var c1 := pl.world_env_count
	var t0 := Time.get_ticks_msec()
	gm.event("gm_world_env", {"enabled": true, "weather": WorldClock.Weather.SUONG_MU, "phase": WorldClock.Phase.NIGHT})
	await wait_until(func(): return pl.world_env_count > c1, 5.0)
	var ms := Time.get_ticks_msec() - t0
	print("    người chơi nhận sau %d ms: %s" % [ms, pl.world_env])
	check("GM đặt đêm + sương mù -> người khác nhận", int(pl.world_env.get("weather", -9)) == WorldClock.Weather.SUONG_MU
		and bool(pl.world_env.get("enabled", false)), pl.world_env)
	check("người khác đang ở Ban đêm", _phase_of(pl) == WorldClock.Phase.NIGHT, _phase_of(pl))
	check("nhận ngay (< 2 giây)", ms < 2000, ms)
	await wait_until(func(): return _heard(pl, "GM đổi trời"), 3.0)
	check("người khác có thông báo", _heard(pl, "GM đổi trời"), pl.notices)

	## Người vào sau nhận cấu hình đã lưu.
	var late_info := await make_player("l")
	var late := bot(late_info[0], late_info[1])
	await wait_until(func(): return late.in_world and late.world_env_count > 0, 10.0)
	check("người vào sau nhận cấu hình GM", int(late.world_env.get("weather", -9)) == WorldClock.Weather.SUONG_MU
		and _phase_of(late) == WorldClock.Phase.NIGHT, late.world_env)

	## Tắt.
	var c2 := pl.world_env_count
	gm.event("gm_world_env", {"enabled": false, "weather": WorldClock.Weather.SUONG_MU, "phase": -1})
	await wait_until(func(): return pl.world_env_count > c2, 5.0)
	check("GM tắt -> người khác nhận tắt", pl.world_env.get("enabled", true) == false, pl.world_env)
	check("tắt giữ nguyên buổi (không đổi lệch)", _phase_of(pl) == WorldClock.Phase.NIGHT, pl.world_env)

	## Chọn Ban ngày, hiệu ứng ngẫu nhiên.
	var c3 := pl.world_env_count
	gm.event("gm_world_env", {"enabled": true, "weather": -1, "phase": WorldClock.Phase.DAY})
	await wait_until(func(): return pl.world_env_count > c3, 5.0)
	check("GM chọn Ban ngày + ngẫu nhiên", _phase_of(pl) == WorldClock.Phase.DAY and int(pl.world_env.get("weather", 9)) == -1, pl.world_env)

	## Mưa nhỏ / Mưa sấm chớp / Trời quang phải tới đúng số (không bị kẹp thành Sương mù).
	for w in [WorldClock.Weather.MUA_NHO, WorldClock.Weather.MUA_SAM, WorldClock.Weather.TROI_QUANG]:
		var cw := pl.world_env_count
		gm.event("gm_world_env", {"enabled": true, "weather": w, "phase": -1})
		await wait_until(func(): return pl.world_env_count > cw, 5.0)
		check("GM chọn " + WorldClock.weather_name(w), int(pl.world_env.get("weather", -9)) == w, pl.world_env)

	## Về mặc định.
	var c4 := pl.world_env_count
	gm.event("gm_world_env", {"enabled": true, "weather": -1, "phase": -1, "shift": 0})
	await wait_until(func(): return pl.world_env_count > c4, 5.0)
	check("Về mặc định", pl.world_env.get("enabled") == true and int(pl.world_env.get("weather", 9)) == -1 and int(pl.world_env.get("shift", 9)) == 0, pl.world_env)
	OS.execute("docker", ["exec", container, "/account", "set-gm", str(gm_info[2]), "false"], [], true)
