extends SceneTree
## Tiến độ Thủ Thành phải RIÊNG từng nhân vật: đổi nhân vật không mang cấp/điểm sang.
## Chạy: KIEMHIEP_NO_SAVE=1 godot --headless -s tests/thu_thanh_per_character_tests.gd

const ThuThanhSkillData := preload("res://systems/challenge/thu_thanh_skill_data.gd")
const PlayerProfileScript := preload("res://systems/player_profile.gd")

var _fail := 0

func _initialize() -> void:
	await process_frame
	var gm := root.get_node("GameManager")
	var old_prof = gm.local_profile

	var a = PlayerProfileScript.new()
	var b = PlayerProfileScript.new()

	# Nhân vật A cày lên cấp, nhận điểm
	gm.local_profile = a
	_check(ThuThanhSkillData.get_thu_thanh_level() == 10, "A mới: cấp 10")
	_check(ThuThanhSkillData.get_skill_points() == 10, "A mới: 10 điểm")
	ThuThanhSkillData.set_thu_thanh_level(117)
	ThuThanhSkillData.set_skill_points(497)
	_check(a.thu_thanh_level == 117 and a.thu_thanh_skill_points == 497, "A lưu vào hồ sơ của A")

	# Đổi sang nhân vật B mới tạo: phải là bộ mặc định
	gm.local_profile = b
	_check(ThuThanhSkillData.get_thu_thanh_level() == 10, "B mới: cấp 10 (không lấy của A)")
	_check(ThuThanhSkillData.get_skill_points() == 10, "B mới: 10 điểm (không lấy của A)")
	ThuThanhSkillData.add_skill_points(5)
	_check(b.thu_thanh_skill_points == 15, "B lưu vào hồ sơ của B")
	_check(a.thu_thanh_skill_points == 497, "Hồ sơ A không bị B ghi đè")

	# Quay lại A: còn nguyên
	gm.local_profile = a
	_check(ThuThanhSkillData.get_thu_thanh_level() == 117, "Về A: cấp 117")
	_check(ThuThanhSkillData.get_skill_points() == 497, "Về A: 497 điểm")

	gm.local_profile = old_prof
	if _fail == 0:
		print("THU THANH PER CHARACTER: ALL PASS")
	quit(_fail)

func _check(ok: bool, msg: String) -> void:
	if ok:
		print("  OK  ", msg)
	else:
		_fail += 1
		push_error("FAIL " + msg)
		print("  FAIL ", msg)
