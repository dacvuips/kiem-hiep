extends Node
## Trời & Mùa GM: WorldClock (lệch theo buổi, ép hiệu ứng, tắt) + tab "10. Trời & Mùa" của bảng GM bấm thật (offline).
##   KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/world_env_gm_tests.tscn
var _fail := 0

func check(name: String, ok: bool, info: Variant = "") -> void:
	print(("PASS " if ok else "FAIL ") + name + ("" if ok else "  " + str(info)))
	if not ok:
		_fail += 1

func _ready() -> void:
	var backup := FileAccess.get_file_as_string(WorldClock.LOCAL_FILE) if FileAccess.file_exists(WorldClock.LOCAL_FILE) else ""
	WorldClock.apply_config({"enabled": true, "weather": -1, "shift": 0})
	for p in [WorldClock.Phase.DAY, WorldClock.Phase.AFTERNOON, WorldClock.Phase.NIGHT]:
		WorldClock.apply_config({"enabled": true, "weather": -1, "shift": WorldClock.shift_for_phase(p)})
		check("chọn buổi %s -> đúng buổi" % WorldClock.phase_name(p), WorldClock.phase() == p, [WorldClock.minute(), WorldClock.phase()])
	## Chọn đêm (phút 200.1): +41p -> ngày (phút 1.1), +221p -> chiều (phút 181.1), +241p -> đêm (phút 201.1).
	WorldClock.apply_config({"enabled": true, "weather": -1, "shift": WorldClock.shift_for_phase(WorldClock.Phase.NIGHT)})
	var t0 := WorldClock.world_unix()
	var seq := []
	for mins in [0, 41, 221, 241]:
		seq.append(WorldClock.phase(WorldClock.minute(t0 + mins * 60.0)))
	check("đêm -> ngày -> chiều -> đêm", seq == [WorldClock.Phase.NIGHT, WorldClock.Phase.DAY,
		WorldClock.Phase.AFTERNOON, WorldClock.Phase.NIGHT], seq)
	WorldClock.apply_config({"enabled": true, "season": WorldClock.Weather.THU, "weather": WorldClock.Weather.SUONG_MU, "shift": 0})
	check("mix Mùa Thu + Sương mù", WorldClock.season() == WorldClock.Weather.THU and WorldClock.weather() == WorldClock.Weather.SUONG_MU)
	WorldClock.apply_config({"enabled": false, "season": 9, "weather": 9, "shift": -5})
	check("tắt + kẹp giá trị", not WorldClock.is_enabled() and WorldClock.gm_season == WorldClock.Weather.DONG and WorldClock.gm_weather == WorldClock.WEATHER_COUNT - 1 and WorldClock.gm_shift == WorldClock.CYCLE_SEC - 5)

	## Bảng GM, tab Trời & Mùa (offline).
	WorldClock.set_local_config({"enabled": true, "season": -1, "weather": -1, "shift": 0})
	var win = load("res://ui/gm/gm_control_window.gd").new()
	add_child(win)
	await get_tree().process_frame
	win._current_tab = win.Tab.WORLD
	win._render_tab()
	await get_tree().process_frame
	_press(win, "Ban đêm")
	check("GM bấm Ban đêm", WorldClock.phase() == WorldClock.Phase.NIGHT and WorldClock.is_enabled(), WorldClock.config())
	await get_tree().process_frame
	_press(win, "Mùa Đông")
	check("GM bấm Mùa Đông", WorldClock.season() == WorldClock.Weather.DONG and WorldClock.phase() == WorldClock.Phase.NIGHT)
	await get_tree().process_frame
	_press(win, "Sương mù")
	check("GM mix Mùa Đông + Sương mù (giữ buổi đêm)", WorldClock.season() == WorldClock.Weather.DONG and WorldClock.weather_mask() == WorldClock.FLAG_SUONG_MU and WorldClock.phase() == WorldClock.Phase.NIGHT)
	await get_tree().process_frame
	_press(win, "Mưa nhỏ")
	check("GM bật song song Sương mù + Mưa nhỏ", WorldClock.weather_mask() == (WorldClock.FLAG_SUONG_MU | WorldClock.FLAG_MUA_NHO)
		and WorldClock.has_weather(WorldClock.FLAG_SUONG_MU) and WorldClock.has_weather(WorldClock.FLAG_MUA_NHO), WorldClock.config())
	await get_tree().process_frame
	_press(win, "Tắt")
	check("GM bấm Tắt", not WorldClock.is_enabled())
	WorldClock.use_local_config()
	check("lưu trên máy (offline)", not WorldClock.is_enabled() and WorldClock.gm_season == WorldClock.Weather.DONG and WorldClock.gm_weather_mask == (WorldClock.FLAG_SUONG_MU | WorldClock.FLAG_MUA_NHO))
	await get_tree().process_frame
	_press(win, "Mưa sấm chớp")
	check("GM bật cả 3 hiệu ứng song song", WorldClock.weather_mask() == WorldClock.MASK_ALL and WorldClock.is_enabled()
		and WorldClock.weather_mask_name() == "Sương mù + Mưa nhỏ + Mưa sấm chớp", WorldClock.config())
	await get_tree().process_frame
	_press(win, "Mưa nhỏ")
	check("GM tắt riêng Mưa nhỏ (giữ Sương mù + Mưa sấm)", WorldClock.weather_mask() == (WorldClock.FLAG_SUONG_MU | WorldClock.FLAG_MUA_SAM), WorldClock.config())
	await get_tree().process_frame
	_press(win, "Trời quang")
	check("GM bấm Trời quang (xóa hết hiệu ứng)", WorldClock.weather_mask() == 0 and WorldClock.weather() == WorldClock.Weather.TROI_QUANG and WorldClock.is_enabled())
	_press(win, "Tắt")
	await get_tree().process_frame
	_press(win, "Về mặc định")
	check("Về mặc định", WorldClock.is_enabled() and WorldClock.gm_season == -1 and WorldClock.gm_weather == -1 and WorldClock.gm_weather_mask == -1 and WorldClock.gm_shift == 0, WorldClock.config())
	## trả file cũ
	if backup != "":
		var f := FileAccess.open(WorldClock.LOCAL_FILE, FileAccess.WRITE)
		f.store_string(backup)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(WorldClock.LOCAL_FILE))
	print("DONE fail=", _fail)
	get_tree().quit(1 if _fail > 0 else 0)

func _press(win: Node, text: String) -> void:
	for b in win.find_children("*", "Button", true, false):
		if (b as Button).text == text and not (b as Button).disabled:
			(b as Button).pressed.emit()
			return
	check("có nút " + text, false)
