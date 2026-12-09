extends RefCounted
class_name HudLayout
## Quản lý cấu hình vị trí & kích thước giao diện gameplay (HUD).
## Lưu vào user://settings.cfg (mục [hud_layout]) trên máy người dùng, KHÔNG phụ thuộc tài khoản.

const SETTINGS_PATH := "user://settings.cfg"
const SECTION := "hud_layout"

## offset_x / offset_y mặc định = bố cục chuẩn đã chốt (cụm skill, Auto, ô thuốc, hàng tiện ích).
const ELEMENTS := {
	# --- CÁC NÚT SKILL ĐÁNH (TỪNG NÚT ĐỘC LẬP) ---
	"skill_main": {
		"title": "Nút Đánh Chính (Võ Công)",
		"desc": "Nút xuất chiêu chính lớn nhất ở góc dưới phải",
		"category": "skill",
		"skill_key": "main",
		"offset_x": 0.0,
		"offset_y": 0.0,
		"scale": 1.0,
		"min_scale": 0.7,
		"max_scale": 1.5,
		"range_x": 400.0,
		"range_y": 300.0,
	},
	"skill_s0": {
		"title": "Chiêu 1 (Skill 1)",
		"desc": "Nút kỹ năng chiến đấu ô số 1",
		"category": "skill",
		"skill_key": "s0",
		"offset_x": 0.0,
		"offset_y": 0.0,
		"scale": 1.0,
		"min_scale": 0.7,
		"max_scale": 1.5,
		"range_x": 400.0,
		"range_y": 300.0,
	},
	"skill_s1": {
		"title": "Chiêu 2 (Skill 2)",
		"desc": "Nút kỹ năng chiến đấu ô số 2",
		"category": "skill",
		"skill_key": "s1",
		"offset_x": -8.0,
		"offset_y": -14.0,
		"scale": 1.0,
		"min_scale": 0.7,
		"max_scale": 1.5,
		"range_x": 400.0,
		"range_y": 300.0,
	},
	"skill_s2": {
		"title": "Chiêu 3 (Skill 3)",
		"desc": "Nút kỹ năng chiến đấu ô số 3",
		"category": "skill",
		"skill_key": "s2",
		"offset_x": -4.0,
		"offset_y": -11.0,
		"scale": 1.0,
		"min_scale": 0.7,
		"max_scale": 1.5,
		"range_x": 400.0,
		"range_y": 300.0,
	},
	"skill_s3": {
		"title": "Chiêu 4 (Skill 4)",
		"desc": "Nút kỹ năng chiến đấu ô số 4",
		"category": "skill",
		"skill_key": "s3",
		"offset_x": 7.0,
		"offset_y": -3.0,
		"scale": 1.0,
		"min_scale": 0.7,
		"max_scale": 1.5,
		"range_x": 400.0,
		"range_y": 300.0,
	},
	"skill_s4": {
		"title": "Chiêu 5 (Skill 5)",
		"desc": "Nút kỹ năng chiến đấu ô số 5",
		"category": "skill",
		"skill_key": "s4",
		"offset_x": -6.0,
		"offset_y": -13.0,
		"scale": 1.0,
		"min_scale": 0.7,
		"max_scale": 1.5,
		"range_x": 400.0,
		"range_y": 300.0,
	},
	"skill_s5": {
		"title": "Chiêu 6 (Skill 6)",
		"desc": "Nút kỹ năng chiến đấu ô số 6",
		"category": "skill",
		"skill_key": "s5",
		"offset_x": -1.0,
		"offset_y": -4.0,
		"scale": 1.0,
		"min_scale": 0.7,
		"max_scale": 1.5,
		"range_x": 400.0,
		"range_y": 300.0,
	},
	"skill_s6": {
		"title": "Chiêu 7 (Skill 7)",
		"desc": "Nút kỹ năng chiến đấu ô số 7",
		"category": "skill",
		"skill_key": "s6",
		"offset_x": 14.0,
		"offset_y": -12.0,
		"scale": 1.0,
		"min_scale": 0.7,
		"max_scale": 1.5,
		"range_x": 400.0,
		"range_y": 300.0,
	},
	"skill_s7": {
		"title": "Chiêu 8 (Skill 8)",
		"desc": "Nút kỹ năng chiến đấu ô số 8",
		"category": "skill",
		"skill_key": "s7",
		"offset_x": -3.0,
		"offset_y": -11.0,
		"scale": 1.0,
		"min_scale": 0.7,
		"max_scale": 1.5,
		"range_x": 400.0,
		"range_y": 300.0,
	},
	"skill_loop0": {
		"title": "Chiêu Liên Tục",
		"desc": "Ô kỹ năng thi triển tự động liên tục khi hồi chiêu",
		"category": "skill",
		"skill_key": "loop0",
		"offset_x": 0.0,
		"offset_y": 0.0,
		"scale": 1.0,
		"min_scale": 0.7,
		"max_scale": 1.5,
		"range_x": 400.0,
		"range_y": 300.0,
	},
	"skill_jump": {
		"title": "Nút Nhảy (Khinh Công)",
		"desc": "Nút khinh công / nhảy vượt địa hình (phím Space)",
		"category": "skill",
		"skill_key": "jump",
		"offset_x": -10.0,
		"offset_y": 1.0,
		"scale": 1.0,
		"min_scale": 0.7,
		"max_scale": 1.5,
		"range_x": 400.0,
		"range_y": 300.0,
	},
	"skill_horse": {
		"title": "Nút Lên / Xuống Ngựa",
		"desc": "Nút cưỡi ngựa hoặc xuống ngựa di chuyển nhanh (phím M)",
		"category": "skill",
		"skill_key": "horse",
		## Mép phải cách mép trái ô Chiêu 2 (Sub2) đúng 10px, không chồng lên nhau.
		"offset_x": 7.0,
		"offset_y": 98.0,
		"scale": 1.0,
		"min_scale": 0.7,
		"max_scale": 1.5,
		"range_x": 400.0,
		"range_y": 300.0,
	},
	"skill_sit": {
		"title": "Nút Ngồi Xuống (Thiền)",
		"desc": "Nút ngồi phục hồi thể lực / đứng dậy (phím C)",
		"category": "skill",
		"skill_key": "sit",
		"offset_x": 0.0,
		"offset_y": 0.0,
		"scale": 1.0,
		"min_scale": 0.7,
		"max_scale": 1.5,
		"range_x": 400.0,
		"range_y": 300.0,
	},

	# --- CÁC THÀNH PHẦN HUD KHÁC ---
	"top_bar": {
		"title": "Thanh Máu & Năng Lượng",
		"desc": "Thanh sinh lực, nội lực, thể lực, cấp độ và kinh nghiệm",
		"category": "general",
		"offset_x": 0.0,
		"offset_y": 0.0,
		"scale": 1.0,
		"min_scale": 0.75,
		"max_scale": 1.5,
		"range_x": 400.0,
		"range_y": 200.0,
	},
	"minimap": {
		"title": "Bản Đồ Nhỏ (MiniMap)",
		"desc": "Khung bản đồ thu nhỏ góc trên phải, tên map và toạ độ",
		"category": "general",
		"offset_x": 0.0,
		"offset_y": 0.0,
		"scale": 1.0,
		"min_scale": 0.7,
		"max_scale": 1.6,
		"range_x": 500.0,
		"range_y": 300.0,
	},
	"chat_box": {
		"title": "Khung Chat",
		"desc": "Khung trò chuyện hệ thống và thế giới sát đáy màn hình",
		"category": "general",
		"offset_x": 0.0,
		"offset_y": 0.0,
		"width": 400.0,
		"scale": 1.0,
		"min_scale": 0.8,
		"max_scale": 1.4,
		"min_width": 280.0,
		"max_width": 750.0,
		"range_x": 500.0,
		"range_y": 300.0,
	},
	"quick_items": {
		"title": "Slot Bơm Máu (Thuốc Nhanh)",
		"desc": "4 ô thuốc hồi phục nhanh bên cạnh cụm kỹ năng",
		"category": "general",
		"offset_x": 8.0,
		"offset_y": -55.0,
		"scale": 1.0,
		"min_scale": 0.75,
		"max_scale": 1.4,
		"range_x": 500.0,
		"range_y": 300.0,
	},
	"side_menu": {
		"title": "Các Ô Túi & Tiện Ích",
		"desc": "Hàng nút Nhân vật, Hành trang/Túi, Kỹ năng, Kỳ Trân Các",
		"category": "general",
		"offset_x": 13.0,
		"offset_y": 1.0,
		"scale": 1.0,
		"min_scale": 0.75,
		"max_scale": 1.4,
		"range_x": 500.0,
		"range_y": 300.0,
	},
	"auto_button": {
		"title": "Nút Tự Động (Auto)",
		"desc": "Khối Auto dưới bản đồ nhỏ: chữ Auto (mở cấu hình) + công tắc bật / tắt",
		"category": "general",
		"offset_x": -48.0,
		"offset_y": -4.0,
		"scale": 1.0,
		"min_scale": 0.75,
		"max_scale": 1.4,
		"range_x": 400.0,
		"range_y": 300.0,
	},
	"pk_mode": {
		"title": "Trạng Thái Chiến Đấu / Luyện Công (PK)",
		"desc": "Nút trạng thái PK (Luyện Công, Chiến Đấu, Đồ Sát) góc trên trái (phím F9)",
		"category": "general",
		"offset_x": 0.0,
		"offset_y": 0.0,
		"scale": 1.0,
		"min_scale": 0.75,
		"max_scale": 1.5,
		"range_x": 500.0,
		"range_y": 300.0,
	},
	"bottom_bar": {
		"title": "Cụm Thao Tác (Giao Dịch / Ngồi / Đội / PK)",
		"desc": "Cụm Giao dịch / Ngồi / Tổ đội / PK — kéo / đổi cỡ thì nút Ngồi đi theo",
		"category": "general",
		"offset_x": 0.0,
		"offset_y": -2.0,
		"scale": 1.0,
		"min_scale": 0.75,
		"max_scale": 1.4,
		"range_x": 500.0,
		"range_y": 200.0,
	},
	"joystick": {
		"title": "Cần Di Chuyển (Joystick)",
		"desc": "Vùng cần ảo di chuyển nhân vật góc dưới trái",
		"category": "general",
		"offset_x": 0.0,
		"offset_y": 0.0,
		"scale": 1.0,
		"min_scale": 0.75,
		"max_scale": 1.4,
		"range_x": 300.0,
		"range_y": 300.0,
	},
	"exit_button": {
		"title": "Nút Cài Đặt (⚙)",
		"desc": "Nút bánh răng mở bảng Cài Đặt",
		"category": "general",
		"offset_x": 0.0,
		"offset_y": 0.0,
		"scale": 1.0,
		"min_scale": 0.75,
		"max_scale": 1.4,
		"range_x": 400.0,
		"range_y": 200.0,
	},
}

## Màn DỌC lưu riêng mục [hud_layout_portrait] (kéo / đổi cỡ ở dọc không làm lệch bố cục ngang và ngược lại).
const SECTION_PORTRAIT := "hud_layout_portrait"
## Mặc định riêng cho màn dọc (đè lên ELEMENTS). Vị trí gốc ở dọc do main.gd / SkillBarUI tự xếp theo khung 720 rộng;
## offset ở đây = 0 để mọi thứ nằm đúng chỗ gốc dọc.
const PORTRAIT_DEFAULTS := {
	"skill_s1": {"offset_x": 0.0, "offset_y": 0.0},
	"skill_s2": {"offset_x": 0.0, "offset_y": 0.0},
	"skill_s3": {"offset_x": 0.0, "offset_y": 0.0},
	"skill_s4": {"offset_x": 0.0, "offset_y": 0.0},
	"skill_s5": {"offset_x": 0.0, "offset_y": 0.0},
	"skill_s6": {"offset_x": 0.0, "offset_y": 0.0},
	"skill_s7": {"offset_x": 0.0, "offset_y": 0.0},
	"skill_jump": {"offset_x": 0.0, "offset_y": 0.0},
	"skill_horse": {"offset_x": 0.0, "offset_y": 0.0},
	"quick_items": {"offset_x": 0.0, "offset_y": 0.0},
	"side_menu": {"offset_x": 0.0, "offset_y": 0.0},
	"auto_button": {"offset_x": 0.0, "offset_y": 0.0},
	"bottom_bar": {"offset_x": 0.0, "offset_y": 0.0},
	"chat_box": {"width": 520.0},
}

static var _loaded := false
static var _loaded_portrait := false
static var _data: Dictionary = {}

static func is_portrait() -> bool:
	return GameSettings.portrait()

static func _section() -> String:
	return SECTION_PORTRAIT if is_portrait() else SECTION

## Mặc định của 1 phần tử theo hướng màn hiện tại.
static func default_of(id: String) -> Dictionary:
	if not ELEMENTS.has(id):
		return {"offset_x": 0.0, "offset_y": 0.0, "scale": 1.0}
	var d: Dictionary = ELEMENTS[id].duplicate()
	if is_portrait() and PORTRAIT_DEFAULTS.has(id):
		var o: Dictionary = PORTRAIT_DEFAULTS[id]
		for k in o:
			d[k] = o[k]
	return d

## Vừa đổi ngang / dọc: nạp lại bố cục của hướng mới rồi báo HUD xếp lại.
static func reload_for_orientation() -> void:
	_loaded = false
	_ensure_loaded()
	notify_changed()
static var _listeners: Array[Callable] = []

static func add_listener(c: Callable) -> void:
	if not _listeners.has(c):
		_listeners.append(c)

static func remove_listener(c: Callable) -> void:
	_listeners.erase(c)

static func notify_changed() -> void:
	for c in _listeners:
		if c.is_valid():
			c.call()

static func get_element(id: String) -> Dictionary:
	_ensure_loaded()
	if _data.has(id):
		return _data[id]
	return default_of(id)

static func get_skill_element(skill_key: String) -> Dictionary:
	return get_element("skill_" + skill_key)

static func set_element_offset(id: String, offset: Vector2) -> void:
	_ensure_loaded()
	var d: Dictionary = get_element(id).duplicate()
	d["offset_x"] = snappedf(offset.x, 1.0)
	d["offset_y"] = snappedf(offset.y, 1.0)
	_data[id] = d
	_save_element(id, d)
	notify_changed()

static func set_element_scale(id: String, s: float) -> void:
	_ensure_loaded()
	var d: Dictionary = get_element(id).duplicate()
	d["scale"] = snappedf(s, 0.05)
	_data[id] = d
	_save_element(id, d)
	notify_changed()

static func set_element_property(id: String, prop: String, val: Variant) -> void:
	_ensure_loaded()
	var d: Dictionary = get_element(id).duplicate()
	d[prop] = val
	_data[id] = d
	_save_element(id, d)
	notify_changed()

static func reset_element(id: String) -> void:
	_ensure_loaded()
	if ELEMENTS.has(id):
		_data[id] = default_of(id)
		_save_element(id, _data[id])
		notify_changed()

static func reset_all() -> void:
	_ensure_loaded()
	_data.clear()
	for id in ELEMENTS:
		_data[id] = default_of(id)
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK and cfg.has_section(_section()):
		cfg.erase_section(_section())
		cfg.save(SETTINGS_PATH)
	notify_changed()

static func _ensure_loaded() -> void:
	if _loaded and _loaded_portrait == is_portrait():
		return
	_loaded = true
	_loaded_portrait = is_portrait()
	_load_from_file()

static func _load_from_file() -> void:
	_data.clear()
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	var sec := _section()
	for id in ELEMENTS:
		if cfg.has_section_key(sec, id):
			var val: Variant = cfg.get_value(sec, id)
			if val is Dictionary:
				var def: Dictionary = default_of(id)
				for k in val:
					def[k] = val[k]
				_data[id] = def

static func _save_element(id: String, val: Dictionary) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value(_section(), id, val)
	cfg.save(SETTINGS_PATH)
