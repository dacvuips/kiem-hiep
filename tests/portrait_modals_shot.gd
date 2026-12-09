extends Node
## Màn DỌC: mở lần lượt các modal chế độ chơi ở Hub (Vượt Ải, PK, Công Thành, Dã Tẩu, PUBG, Lộn Xộn) + bảng Gia nhập môn phái.
## Kiểm khung nằm trọn trong màn, không bị thu quá nhỏ (chữ còn đọc được). Không ghi file cài đặt. Ảnh: user://pmodal_<tên>.png
## Chạy: KIEMHIEP_NO_SAVE=1 godot --path . --resolution 540x1170 res://tests/portrait_modals_shot.tscn
var runner := false
var _fail := 0
const MIN_SCALE := 0.8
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
	GameSettings.apply_orientation()
	get_tree().change_scene_to_file.call_deferred("res://ui/character_hub/CharacterHub.tscn")
	await get_tree().create_timer(2.5).timeout
	var hub := get_tree().current_scene
	var prof: PlayerProfile = hub._profile
	var noop := func(_a = null) -> void: pass
	var cases := {
		"vuot_ai": func() -> Node: return MapSelectWindow.open(hub, prof, noop),
		"pk": func() -> Node: return PkWindow.open(hub, prof, noop),
		"cong_thanh": func() -> Node: return CityWarWindow.open(hub, prof, noop),
		"da_tau": func() -> Node: return DaTauWindow.open(hub, prof, noop),
		"pubg": func() -> Node: return PubgWindow.open(hub, prof, noop),
		"lon_xon": func() -> Node: return LonXonWindow.open(hub, prof, noop),
		"gia_nhap_phai": func() -> Node: return SectChoiceWindow.open(hub, prof),
	}
	var only := OS.get_environment("KIEMHIEP_SHOT_ONLY")
	for n in cases:
		if only != "" and n != only:
			continue
		var w = (cases[n] as Callable).call()
		await get_tree().create_timer(1.5).timeout
		var vp := get_viewport().get_visible_rect().size
		if w is Control and is_instance_valid(w):
			var c := w as Control
			var r := c.get_global_rect()

			print("%s: khung %s cỡ gốc %s thu %.2f" % [n, r, c.size, c.scale.x])
			if OS.get_environment("KIEMHIEP_SHOT_WHY") == "1":
				_why_wide(c, float(OS.get_environment("KIEMHIEP_WHY_LIM")) if OS.get_environment("KIEMHIEP_WHY_LIM") != "" else 690.0, 0)
			check("%s trong màn %s" % [n, r], r.position.x >= -2 and r.position.y >= -2 and r.end.x <= vp.x + 2 and r.end.y <= vp.y + 2)
			check("%s chữ đủ to (thu %.2f)" % [n, c.scale.x], c.scale.x >= MIN_SCALE)
		else:
			check("%s mở được" % n, false)
		var p := "user://pmodal_%s.png" % n
		get_viewport().get_texture().get_image().save_png(p)
		print("ANH: ", ProjectSettings.globalize_path(p))
		if w is SocialWindow and is_instance_valid(w):
			w.close_requested.emit()
		await get_tree().create_timer(0.3).timeout
	print("KET QUA: ", "DAT" if _fail == 0 else "LOI %d" % _fail)
	get_tree().quit(_fail)

## Dò ô nào ép khung rộng quá: in các ô có bề ngang tối thiểu > lim mà không con nào của nó cũng vượt (ô "gốc rễ").
func _why_wide(c: Control, lim: float, depth: int) -> void:
	var kids_over := false
	for k in c.get_children():
		if k is Control and (k as Control).visible and (k as Control).get_combined_minimum_size().x > lim:
			kids_over = true
			_why_wide(k as Control, lim, depth + 1)
	if not kids_over:
		print("  RONG: ", c.get_path(), " ", c.get_class(), " min ", c.get_combined_minimum_size(), " sep ", c.get("theme_override_constants/separation"))
		for k in c.get_children():
			if k is Control and (k as Control).visible:
				print("     - ", k.name, " ", k.get_class(), " ", (k as Control).get_combined_minimum_size(), " ", str(k.get("text")).left(30) if k.get("text") != null else "")
