extends Node
## Xoá nhân vật OFFLINE: bấm XÓA hiện hộp xác nhận; Hủy thì còn nguyên, đồng ý thì mất hẳn (không "sống lại" từ .bak / file cũ).
## Bài này GHI VÀ XOÁ file lưu offline: chỉ chạy với thư mục user:// TRỐNG, máy có nhân vật offline thì tự bỏ qua.
##   APPDATA=<thư mục tạm> KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/offline_delete_tests.tscn

var _pass := 0
var _fail := 0

func check(name: String, cond: bool, detail: Variant = "") -> void:
	if cond:
		_pass += 1
		print("PASS ", name)
	else:
		_fail += 1
		print("FAIL ", name, "  ", detail)

func _ready() -> void:
	var existing := Array(DirAccess.get_files_at("user://")).filter(func(f: String) -> bool: return f.begins_with("profile"))
	if not existing.is_empty():
		print("SKIP user:// đã có file nhân vật, không chạy để khỏi xoá mất")
		print("RESULT 0/0")
		get_tree().quit()
		return
	GameModeManager.set_mode(GameModeManager.Mode.OFFLINE)
	var p := PlayerProfile.new()
	p.set_sect(SectRegistry.get_by_element(ElementTypes.ElementType.MOC)[0])
	var data := p.to_dict()
	## Ô 1: đủ mọi dạng file cũ; ô 2: nhân vật khác phải còn nguyên.
	for path in [SaveManager.get_offline_profile_path(0), SaveManager.OFFLINE_PROFILE_PATH, SaveManager.PROFILE_PATH,
			"user://profile_offline_77_slot_0.json", SaveManager.get_offline_profile_path(1)]:
		SaveManager._write_secure(path, data)
		SaveManager._write_secure(path, data)   ## lần 2 sinh bản .bak

	var roster: CharacterRosterScreen = load("res://ui/character_roster/CharacterRoster.tscn").instantiate()
	add_child(roster)
	await get_tree().process_frame
	check("có nhân vật ở ô 1 và ô 2", roster._slots[0].has("profile") and roster._slots[1].has("profile"))
	roster._select(0)
	roster._delete_btn.pressed.emit()
	check("bấm XÓA chỉ hiện hộp xác nhận, chưa xóa", _confirm() != null and roster._slots[0].has("profile"))
	_press(_confirm(), "Hủy")
	await get_tree().process_frame
	check("Hủy thì nhân vật còn nguyên", _confirm() == null and roster._slots[0].has("profile") and SaveManager.has_offline_profile(0))
	roster._delete_btn.pressed.emit()
	roster._select(1)   ## đổi ô khi hộp đang mở: vẫn phải xóa nhân vật ghi trong hộp
	_press(_confirm(), "Xóa bỏ")
	check("đồng ý thì ô 1 trống ngay", not roster._slots[0].has("profile"))
	check("ô 2 còn nguyên", roster._slots[1].has("profile") and SaveManager.has_offline_profile(1))
	check("ô 1 không sống lại", not SaveManager.has_offline_profile(0) and SaveManager.load_offline_profile(0) == null,
		DirAccess.get_files_at("user://"))
	print("RESULT %d/%d" % [_pass, _pass + _fail])
	get_tree().quit(1 if _fail > 0 else 0)

func _confirm() -> SocialWindow:
	for w in get_tree().get_nodes_in_group("social_windows"):
		if not w.is_queued_for_deletion() and not w.get_parent().is_queued_for_deletion():
			return w
	return null

func _press(win: SocialWindow, text: String) -> void:
	for b in win.find_children("*", "Button", true, false):
		if (b as Button).text == tr(text):
			(b as Button).pressed.emit()
			return
