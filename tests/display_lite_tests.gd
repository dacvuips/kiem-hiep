extends Node
## Cài đặt giảm tải (GameSettings.hide_players / hide_monsters / hide_skill_fx): ẩn đúng hình, tên + máu không bị ảnh hưởng.
## Chạy: KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/display_lite_tests.tscn
## Trả lại giá trị cài đặt cũ khi xong.

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  OK  ", msg)
	else:
		_fails += 1
		print("  FAIL ", msg)

func _ready() -> void:
	var old_p := GameSettings.hide_players()
	var old_m := GameSettings.hide_monsters()
	var old_f := GameSettings.hide_skill_fx()
	GameSettings.set_hide_players(false)
	GameSettings.set_hide_monsters(false)
	GameSettings.set_hide_skill_fx(false)

	var holder := Node2D.new()
	add_child(holder)
	var body_p := Node2D.new()
	var name_p := Label.new()
	var body_m := MonsterSprite.new()
	holder.add_child(body_p)
	holder.add_child(name_p)
	holder.add_child(body_m)
	GameSettings.mark_player_body(body_p)
	GameSettings.mark_monster_body(body_m)
	_check(body_p.visible and body_m.visible, "mặc định hiện hình người + quái")

	GameSettings.set_hide_players(true)
	_check(not body_p.visible, "tắt ảnh người -> ẩn hình người")
	_check(body_m.visible, "tắt ảnh người không đụng hình quái")
	_check(name_p.visible, "tên vẫn hiện")
	_check(GameSettings.body_hidden(body_p) and not GameSettings.body_hidden(body_m), "body_hidden đúng nhóm")

	GameSettings.set_hide_monsters(true)
	_check(not body_m.visible, "tắt ảnh quái -> ẩn hình quái")
	_check(body_m.set_pose("stand", 0, 0.0), "quái ẩn vẫn nhận tư thế")

	var late := Node2D.new()
	holder.add_child(late)
	GameSettings.mark_player_body(late)
	_check(not late.visible, "hình người sinh SAU khi tắt cũng ẩn")

	GameSettings.set_hide_players(false)
	GameSettings.set_hide_monsters(false)
	_check(body_p.visible and late.visible and body_m.visible, "bật lại -> hiện lại")

	GameSettings.set_hide_skill_fx(true)
	_check(VltkEffect.spawn(holder, {"anim": "x"}, Vector2.ZERO, 0.0, 0) == null, "tắt hiệu ứng -> không sinh VltkEffect")

	## Cửa sổ Cài đặt dựng được 3 công tắc, bấm công tắc đổi đúng cài đặt.
	GameSettings.set_hide_skill_fx(false)
	var win := SettingsWindow.new(false)
	add_child(win)
	_check(win._hide_players_check != null and win._hide_monsters_check != null and win._hide_fx_check != null,
		"Cài đặt có 3 công tắc giảm tải")
	if win._hide_fx_check != null:
		win._hide_fx_check.button_pressed = true
		_check(GameSettings.hide_skill_fx(), "bấm công tắc -> bật tắt hiệu ứng skill")
	win.queue_free()

	GameSettings.set_hide_players(old_p)
	GameSettings.set_hide_monsters(old_m)
	GameSettings.set_hide_skill_fx(old_f)
	holder.queue_free()
	print("display_lite_tests: ", "PASS" if _fails == 0 else "FAIL (%d)" % _fails)
	get_tree().quit(0 if _fails == 0 else 1)
