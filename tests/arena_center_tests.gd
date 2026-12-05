extends Node
## Tâm sân Đấu trường PK (ArenaServer._arena_center) — trước đây gọi grid.dir (MapGrid không có) -> lỗi script lúc khởi động,
## tâm sân rơi về (0,0), người đấu / khán giả đặt sai chỗ.
##   KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/arena_center_tests.tscn
var _fail := 0

func check(n: String, c: bool, info: Variant = "") -> void:
	print("PASS " if c else "FAIL ", n, "  ", info)
	if not c: _fail += 1

func _ready() -> void:
	var g := MapGrid.load_from(PkRules.ARENA_DIR)
	check("nạp map đấu trường 397", g != null)
	if g != null:
		check("MapGrid.map_dir() trả thư mục map", g.map_dir() == PkRules.ARENA_DIR, g.map_dir())
		var c := ArenaServer._arena_center(g)
		check("map 397: tâm sân = ARENA_CENTER gốc", c == PkRules.ARENA_CENTER, c)
		for s in [g.free_near(c - Vector2(ArenaServer.FIGHTER_GAP, 0)), g.free_near(c + Vector2(ArenaServer.FIGHTER_GAP, 0)),
				g.free_near(c + ArenaServer.SPECTATOR_OFFSET)]:
			check("chỗ đứng gần tâm sân + đi được", s != Vector2.ZERO and s.distance_to(c) < 600.0 and not g.is_blocked(s), s)
	var other := MapGrid.load_from(GameServer.DEFAULT_MAP_DIR)
	if other != null:
		var c2 := ArenaServer._arena_center(other)
		check("map khác: dùng tâm mặc định của map", c2 == other.default_center() and c2 != Vector2.ZERO, c2)
	print("RESULT fail=", _fail)
	get_tree().quit(1 if _fail > 0 else 0)
