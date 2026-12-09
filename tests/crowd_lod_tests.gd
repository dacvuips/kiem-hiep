extends Node
## Gửi vị trí theo khoảng cách (server) + vẽ giản lược khi đông (máy). Kèm đo băng thông vị trí.
##   godot --headless --path . res://tests/crowd_lod_tests.tscn

var _fail := 0
var _pass := 0

func check(label: String, ok: bool, extra: Variant = "") -> void:
	if ok:
		_pass += 1
	else:
		_fail += 1
	print(("PASS " if ok else "FAIL ") + label + ("" if ok else "  " + str(extra)))

func _ready() -> void:
	_server()
	_client()
	print("RESULT %d đạt, %d hỏng" % [_pass, _fail])
	get_tree().quit(1 if _fail > 0 else 0)

func _world(n: int, spread: float) -> GameServer:
	var gs := GameServer.new()
	seed(7)
	for i in n:
		var c := GameServer.Conn.new()
		c.state = GameServer.ConnState.IN_WORLD
		var e := ServerEntity.new()
		e.eid = i + 1
		e.pos = Vector2(5120 + 512, 5120 + 512) + Vector2(randf_range(-spread, spread), randf_range(-spread, spread))
		c.entity = e
		gs.aoi.update(e)
		gs._entities[e.eid] = e
		gs._players_by_eid[e.eid] = c
		gs._conns[str(i)] = c
	gs._send_snapshots()
	gs._m_bytes = 0
	return gs

## KB/s mỗi máy khi mọi người cùng chạy 5 giây.
func _rate(n: int, spread: float, tiered: bool) -> float:
	var gs := _world(n, spread)
	if not tiered:
		gs.far_rate_min_players = 1 << 30
	var t0 := Time.get_ticks_usec()
	for tick in NetProto.TICK_RATE * 5:
		for e: ServerEntity in gs._entities.values():
			e.pos.x += 1.0 if (tick / 18) % 2 == 0 else -1.0
			e.touch()
		gs._send_snapshots()
	var kbs := gs._m_bytes / 1024.0 / 5.0 / n
	print("   %3d người: %6.1f KB/s mỗi máy, server gửi %5.1f MB/s, CPU %.0f%% 1 nhân" % [n, kbs, kbs * n / 1024.0, (Time.get_ticks_usec() - t0) / 5.0 / 10000.0])
	gs.free()
	return kbs

func _server() -> void:
	for spread: float in [1000.0, 1500.0]:
		print("người dồn trong vùng %d x %d px:" % [spread * 2, spread * 2])
		for n: int in [100, 300, 500]:
			print("  gửi đủ:")
			var before := _rate(n, spread, false)
			print("  gửi theo khoảng cách:")
			var after := _rate(n, spread, true)
			if n == 500:
				check("500 người: gửi theo khoảng cách nhẹ hơn gửi đủ", after < before * 0.95, [before, after])
	## Người ở xa đứng lại vẫn tới được vị trí cuối trong FAR_EVERY nhịp.
	var gs := _world(120, 1000.0)
	var mover: ServerEntity = gs._entities[1]
	var watcher: GameServer.Conn = gs._players_by_eid[2]
	watcher.entity.pos = Vector2(5130, 5130)
	gs.aoi.update(watcher.entity)
	mover.pos = Vector2(7000, 7000)
	gs.aoi.update(mover)
	mover.touch()
	var sent := false
	for tick in GameServer.FAR_EVERY + 1:
		gs._send_snapshots()
		sent = sent or not gs._pend_far.has(mover.eid)
	check("người xa đổi 1 lần rồi đứng vẫn được gửi", sent)
	gs.free()

func _remote(i: int, x: float) -> RemotePlayer:
	var r := RemotePlayer.new()
	add_child(r)
	r.setup({"eid": i, "name": "p%d" % i, "camp": 1, "pos": Vector2(x, 0), "look": {"gender": 0, "helm": -1, "armor": -1, "weapon": -1, "horse": -1},
		"dir": 0, "action": 0, "z": 0, "flags": 0, "hp": 100})
	r.process_mode = Node.PROCESS_MODE_DISABLED
	r.position = Vector2(x, 0)
	return r

func _count(list: Array, lod: int) -> int:
	return list.filter(func(r: RemotePlayer) -> bool: return r.lod == lod).size()

func _client() -> void:
	var list: Array = []
	for i in 80:
		list.append(_remote(i + 1, 5.0 * i))
	list.append(_remote(200, 3000.0))
	var view := Rect2(-600, -330, 1200, 660)
	CrowdLod.update(list, Vector2.ZERO, view, null, 50)
	check("50 người gần nhất vẽ đủ", _count(list, CrowdLod.FULL) == 50, _count(list, CrowdLod.FULL))
	check("người thứ 51 trở đi: bóng + tên", _count(list, CrowdLod.SIMPLE) == 30 and (list[60] as RemotePlayer).lod == CrowdLod.SIMPLE)
	check("ngoài khung hình: không vẽ", (list[80] as RemotePlayer).lod == CrowdLod.OFF and not (list[80] as RemotePlayer).visible)
	check("bóng: ẩn hình người, còn hiện tên", not (list[60] as RemotePlayer).avatar.visible and (list[60] as RemotePlayer).visible)
	(list[80] as RemotePlayer).set_meta(CrowdLod.HIT_META, Time.get_ticks_msec())
	CrowdLod.update(list, Vector2.ZERO, view, list[70], 50)
	check("người vừa đánh trúng mình và mục tiêu đang chọn luôn vẽ đủ", (list[80] as RemotePlayer).lod == CrowdLod.FULL
		and (list[70] as RemotePlayer).lod == CrowdLod.FULL and _count(list, CrowdLod.FULL) == 50, _count(list, CrowdLod.FULL))
	## Chống nhấp nháy: người hạng 47 lùi xuống ngoài 50 một chút vẫn giữ.
	var edge: RemotePlayer = list[45]
	edge.position.x = 5.0 * 53 + 1.0
	CrowdLod.update(list, Vector2.ZERO, view, null, 50)
	check("tụt hạng nhẹ vẫn giữ vẽ đủ", edge.lod == CrowdLod.FULL and _count(list, CrowdLod.FULL) == 50, edge.lod)
	CrowdLod.update(list, Vector2.ZERO, view, null, 20)
	check("mức 20", _count(list, CrowdLod.FULL) == 20, _count(list, CrowdLod.FULL))
	CrowdLod.update(list, Vector2.ZERO, view, null, 0)
	check("Tất cả: vẽ đủ mọi người", _count(list, CrowdLod.FULL) == list.size() and not CrowdLod.crowded)
	check("mặc định 50", GameSettings.DEFAULT_CROWD_LIMIT == 50)
	for r in list:
		r.free()
