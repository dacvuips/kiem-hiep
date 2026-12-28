extends Node
## Chế độ Offline không có nút / chức năng GM, kể cả bản debug hoặc đang đăng nhập tài khoản GM.
##   KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/offline_no_gm_tests.tscn
var _fail := 0

func check(n: String, c: bool) -> void:
	print("PASS " if c else "FAIL ", n)
	if not c: _fail += 1

func _ready() -> void:
	GameModeManager.current_mode = GameModeManager.Mode.OFFLINE
	check("offline, chưa đăng nhập: không có quyền GM", not AccountApi.has_gm_permission() and not AccountApi.is_gm())
	AccountApi.account = {"id": 1, "username": "gm", "is_gm": true}
	check("offline, phiên tài khoản GM còn đó: vẫn không có GM", not AccountApi.is_gm() and not GmManager.is_gm())
	check("offline: không bật lại được GM", not AccountApi.toggle_gm_mode())
	GameModeManager.current_mode = GameModeManager.Mode.ONLINE
	check("online, tài khoản GM: có GM", AccountApi.is_gm())
	AccountApi.account = {"id": 2, "username": "p", "is_gm": false}
	check("online, tài khoản thường: không có GM", not AccountApi.is_gm())
	GmManager.is_god_mode = true
	GmManager.speed_mult = 3.0
	GameModeManager.set_mode(GameModeManager.Mode.OFFLINE)
	check("sang offline: tắt bất tử và tăng tốc", not GmManager.is_god_mode and GmManager.speed_mult == 1.0)
	AccountApi.account = {}
	print("RESULT fail=", _fail)
	get_tree().quit(1 if _fail > 0 else 0)
