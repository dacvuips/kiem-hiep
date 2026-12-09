extends "res://tests/net_tests.gd"
## GM tăng tốc chạy (bảng GM, tới 5x) không được server kéo về; người chơi thường chạy nhanh như vậy vẫn bị kéo về.
## Cần server thử có GM_ACCOUNTS=ngmspeedtest:
##   GAME_ENET_PORT=7917 GAME_WS_PORT=7918 GM_ACCOUNTS=ngmspeedtest godot --headless --path . res://net/server/game_server.tscn
##   GAME_ENET_PORT=7917 godot --headless --path . res://tests/gm_speed_net_tests.tscn

const GM_USER := "ngmspeedtest"

func run() -> void:
	var gm_info := await _gm_player()
	var normal_info := await make_player("spd")
	check("tạo người chơi thử", gm_info[1] > 0 and normal_info[1] > 0, [gm_info, normal_info])
	if gm_info[1] == 0 or normal_info[1] == 0:
		return
	var gm := bot(gm_info[0], gm_info[1])
	var normal := bot(normal_info[0], normal_info[1])
	var ok := await wait_until(func() -> bool: return gm.in_world and normal.in_world)
	check("2 bot vào map", ok, [gm.error_code, normal.error_code])
	if not ok:
		return
	for mult in [3.0, 5.0]:
		var n := await _run_fast(gm, 150.0 * mult)
		check("GM chạy %.0fx không bị kéo về" % mult, n == 0, "S_CORRECT %d lần" % n)
	var m := await _run_fast(normal, 750.0)
	check("người thường chạy 750 px/giây vẫn bị kéo về", m > 0, m)

## Tài khoản GM cố định (tên nằm trong GM_ACCOUNTS của server thử): có rồi thì đăng nhập.
func _gm_player() -> Array:
	var r := await http("POST", "/v1/auth/register", {"username": GM_USER, "email": GM_USER + "@example.com", "password": "matkhau1"})
	if str(r.get("access_token", "")) == "":
		r = await http("POST", "/v1/auth/login", {"username": GM_USER, "password": "matkhau1"})
	var token := str(r.get("access_token", ""))
	var p := PlayerProfile.new()
	p.set_sect(SectRegistry.get_by_element(ElementTypes.ElementType.KIM)[0])
	var c := await http("POST", "/v1/characters", {"server_id": 1, "slot": 0, "name": "Bot gmspeed", "data": p.to_dict()}, token)
	var id := int(c.get("id", 0))
	if id == 0:
		var list := await http("GET", "/v1/characters?server_id=1", {}, token)
		for ch in list.get("characters", []):
			id = int(ch.get("id", 0))
	return [token, id]

## Chạy qua lại 3 giây ở `speed` px/giây, gửi vị trí 18 lần / giây như game thật. Trả số lần bị kéo về.
func _run_fast(p: BotClient, speed: float) -> int:
	await get_tree().create_timer(1.5).timeout
	var before := p.corrections
	var home := p.feet
	var dir := 1.0
	var last := Time.get_ticks_msec()
	var end := last + 3000
	while last < end:
		await get_tree().create_timer(1.0 / 18.0).timeout
		var now := Time.get_ticks_msec()
		var step := speed * (now - last) / 1000.0
		last = now
		if absf(p.feet.x + dir * step - home.x) > 200.0:
			dir = -dir
		p.move_to(p.feet + Vector2(dir * step, 0))
	await get_tree().create_timer(0.5).timeout
	return p.corrections - before
