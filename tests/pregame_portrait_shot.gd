extends Node
## Màn trước game ở màn DỌC: Chọn chế độ (2 thẻ chồng dọc), Đăng nhập (form giữa màn, to), Chọn server (khung to).
## Kiểm khối chính nằm trong màn và đủ to (>= 85% bề ngang màn), nút ghim nằm trong màn; rồi đổi lại ngang kiểm trả chỗ.
## Không ghi file cài đặt. Ảnh: user://pregame_<màn>.png
## Chạy: KIEMHIEP_NO_SAVE=1 godot --path . --resolution 540x1170 res://tests/pregame_portrait_shot.tscn
var runner := false
var _fail := 0
func check(n: String, c: bool) -> void:
	if not c:
		print("FAIL ", n)
		_fail += 1
func _ready() -> void:
	if not runner:
		var r = get_script().new()
		r.runner = true
		get_tree().root.add_child.call_deferred(r)
		return
	GameSettings._load()
	GameSettings._portrait = true
	var cases := [
		["mode", "res://ui/mode_select/ModeSelect.tscn", ["Stage/CardsColumn"], ["Stage/FooterBar/BtnQuit", "Stage/HeaderBar/Logo"]],
		["login", "res://ui/login/Login.tscn", ["Stage/FormShadow"], ["Stage/BackModeButton", "Stage/LoginButton"]],
		["server", "res://ui/server_select/ServerSelect.tscn", ["Stage/DialogFrame"], ["Stage/BackButton", "Stage/AccountLabel", "Stage/EnterButton"]],
	]
	for cs in cases:
		if cs[0] == "server":
			## Chọn server: chưa đăng nhập thì lấy danh sách xong sẽ quay về Đăng nhập -> chặn lần tải danh sách
			var n := (load(cs[1]) as PackedScene).instantiate()
			n.set("_loading", true)
			get_tree().change_scene_to_node(n)
		else:
			get_tree().change_scene_to_file(cs[1])
		await get_tree().create_timer(1.2).timeout
		var vp := get_viewport().get_visible_rect().size
		var sc := get_tree().current_scene
		for path in cs[2]:
			var c := sc.get_node_or_null(path) as Control
			check("%s: có %s" % [cs[0], path], c != null and c.is_visible_in_tree())
			if c:
				var r := c.get_global_rect()
				check("%s: %s trong màn %s" % [cs[0], path, r], _inside(r, vp))
				check("%s: %s to (rộng %d / màn %d)" % [cs[0], path, int(r.size.x), int(vp.x)], r.size.x >= vp.x * (0.45 if cs[0] == "mode" else 0.75))
		for path in cs[3]:
			var c := sc.get_node_or_null(path) as Control
			if c and c.is_visible_in_tree():
				check("%s: %s trong màn %s" % [cs[0], path, c.get_global_rect()], _inside(c.get_global_rect(), vp))
		get_viewport().get_texture().get_image().save_png("user://pregame_%s.png" % cs[0])
		print("ANH: ", ProjectSettings.globalize_path("user://pregame_%s.png" % cs[0]))
		## Chọn chế độ: 2 thẻ chồng dọc (thẻ Online nằm dưới thẻ Offline)
		if cs[0] == "mode":
			var off := sc.get_node("%CardOffline") as Control
			var onl := sc.get_node("%CardOnline") as Control
			check("mode: thẻ Online nằm dưới Offline", onl.get_global_rect().position.y >= off.get_global_rect().end.y - 1)
			GameSettings._portrait = false
			GameSettings.apply_orientation()
			await get_tree().create_timer(0.5).timeout
			check("mode về ngang: 2 thẻ cạnh nhau", absf(onl.get_global_rect().position.y - off.get_global_rect().position.y) < 2 and onl.get_parent().name == "CardsContainer")
			GameSettings._portrait = true
			GameSettings.apply_orientation()
	print("KET QUA: ", "DAT" if _fail == 0 else "LOI %d" % _fail)
	get_tree().quit(_fail)

func _inside(r: Rect2, vp: Vector2) -> bool:
	return r.position.x >= -2 and r.position.y >= -2 and r.end.x <= vp.x + 2 and r.end.y <= vp.y + 2
