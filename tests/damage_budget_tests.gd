extends Node
## Ngân sách sát thương server (DamageBudget): đòn hợp lệ không bị cắt, máy gian báo dồn bị chặn.
##   KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/damage_budget_tests.tscn
var _fail := 0

func check(n: String, c: bool) -> void:
	print("PASS " if c else "FAIL ", n)
	if not c: _fail += 1

## Đánh `seconds` giây, nhịp 18/giây: mỗi nhịp mỗi quái nhận `units_per_sec / 18` đơn vị, `casts_per_sec` chiêu/giây.
## Trả [đơn vị xin, đơn vị được].
func _run(targets: int, units_per_sec: float, casts_per_sec: float, seconds: float) -> Array:
	var b := DamageBudget.new()
	var want := 0.0
	var got := 0.0
	var next_cast := 0.0
	for i in int(seconds * 18):
		var now := 100.0 + i / 18.0
		if casts_per_sec > 0.0 and i / 18.0 >= next_cast:
			next_cast += 1.0 / casts_per_sec
			b.on_cast()
		for t in targets:
			want += units_per_sec / 18.0
			got += b.take(1000 + t, units_per_sec / 18.0, now)
	return [want, got]

func _ready() -> void:
	## Hợp lệ (1 đòn thường ~ 0,28 đơn vị = không chí mạng).
	var r := _run(1, 3.0, 1.0, 30.0)
	check("đánh 1 boss bình thường: không cắt", is_equal_approx(r[0], r[1]))
	r = _run(1, 54 * 0.28, 1.0, 30.0)
	check("skill nhiều nhịp nhất (54 đòn/giây) lên 1 quái: không cắt", is_equal_approx(r[0], r[1]))
	r = _run(30, 4.5 * 0.28, 1.0, 30.0)
	check("đánh bầy 30 quái, 4,5 nhịp/giây: không cắt", is_equal_approx(r[0], r[1]))
	r = _run(1, 5.0, 0.0, 30.0)
	check("chỉ độc / hào quang, không ra chiêu: không cắt", is_equal_approx(r[0], r[1]))

	## Gian: 400 đòn trần/giây.
	r = _run(1, 400.0, 1.0, 10.0)
	check("dồn vào 1 boss bị chặn còn %d đơn vị / 10 giây (xin %d)" % [r[1], r[0]],
			r[1] <= DamageBudget.TARGET_CAP + DamageBudget.TARGET_PER_SEC * 10.0 + 0.01)
	r = _run(20, 20.0, 0.0, 10.0)
	check("không ra chiêu mà đánh cả bầy bị chặn còn %d (xin %d)" % [r[1], r[0]],
			r[1] <= DamageBudget.TOTAL_CAP + DamageBudget.TRICKLE_PER_SEC * 10.0 + 0.01)

	test_server()
	print("RESULT fail=", _fail)
	get_tree().quit(1 if _fail > 0 else 0)

func test_server() -> void:
	var gs: GameServer = load("res://net/server/game_server.gd").new()
	gs.dev_trust_client = false
	gs._now = 50.0
	var c := GameServer.Conn.new()
	c.max_hit = 1000.0
	var total := 0.0
	for i in 400:
		total += gs._limit_damage(c, 7, 1000.0)
	check("server cắt đòn dồn: nhận %d / 400000" % total, is_equal_approx(total, DamageBudget.TARGET_CAP * 1000.0))
	gs.damage_budget_enforced = false
	check("GAME_DAMAGE_BUDGET=0: chỉ ghi nhận, không cắt", gs._limit_damage(c, 7, 1000.0) == 1000.0)
	gs.damage_budget_enforced = true
	c.is_gm = true
	check("GM không bị cắt", gs._limit_damage(c, 7, 1000.0) == 1000.0)
	gs.free()
