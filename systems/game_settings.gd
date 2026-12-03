extends RefCounted
class_name GameSettings
## Cài đặt của MÁY (không theo nhân vật) — chung file user://settings.cfg với MusicManager & SfxManager (mục [audio]).
## Ở đây: mục [camera] — mức zoom đã chọn và có cho lăn chuột zoom hay không; mục [general] — ngôn ngữ hiển thị. Đọc 1 lần rồi giữ trong bộ nhớ.

const SETTINGS_PATH := "user://settings.cfg"   ## cùng file với MusicManager.SETTINGS_PATH / SfxManager.SETTINGS_PATH
const DEFAULT_ZOOM := 1.1
const DEFAULT_LOCALE := "vi"
## Xa nhất (không cho thu nhỏ thêm): giới hạn vùng nhìn bản đồ để đảm bảo hiệu năng và cân bằng PK.
const ZOOM_MIN := 0.8
const ZOOM_MAX := 1.5

static var _loaded := false
static var _zoom := DEFAULT_ZOOM
static var _wheel_zoom := true
static var _locale := DEFAULT_LOCALE
static var _render_3d := false
static var _render_choice_pending := false

## Vừa tạo nhân vật -> lần vào map đầu tiên hiện 2 thẻ "2D" / "3D" cho chọn (RenderModeChooser). Lưu trong file cài đặt
## để thoát game trước khi vào map thì lần sau vẫn hỏi. Chọn xong thì tắt cờ; đổi lại ở Cài đặt.
static func render_choice_pending() -> bool:
	_load()
	return _render_choice_pending

static func request_render_choice() -> void:
	_load()
	_render_choice_pending = true
	_write_section("graphics", "ask_render_mode", true)

static func finish_render_choice(on_3d: bool) -> void:
	_load()
	_render_choice_pending = false
	_write_section("graphics", "ask_render_mode", false)
	set_render_3d(on_3d)

## Chế độ hiển thị map đánh quái: false = 2D (mặc định), true = 3D (thử nghiệm). Chỉ đổi phần VẼ — chỉ số, combat,
## server y nguyên. Map chưa có bản 3D thì vẫn vẽ 2D. Lưu mục [graphics] render_3d.
static func render_3d() -> bool:
	_load()
	return _render_3d

static func set_render_3d(on: bool) -> void:
	_load()
	_render_3d = on
	_write_section("graphics", "render_3d", on)
	World3DView.sync()   ## đang ở map thì bật / tắt lớp 3D ngay

static func locale() -> String:
	_load()
	return _locale

static func set_locale(code: String) -> void:
	_load()
	_locale = code
	var main_loop := Engine.get_main_loop()
	if main_loop is SceneTree and main_loop.root != null:
		var mgr: Node = main_loop.root.get_node_or_null("LocalizationManager")
		if mgr != null and mgr.has_method("set_locale"):
			mgr.set_locale(code, true)
			return
	TranslationServer.set_locale(code)
	_write_section("general", "locale", code)

static func camera_zoom() -> float:
	_load()
	return _zoom

static func set_camera_zoom(z: float) -> void:
	_load()
	_zoom = clampf(z, ZOOM_MIN, ZOOM_MAX)
	_write("zoom", _zoom)

static func wheel_zoom() -> bool:
	_load()
	return _wheel_zoom

static func set_wheel_zoom(on: bool) -> void:
	_load()
	_wheel_zoom = on
	_write("wheel_zoom", on)

static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	_zoom = clampf(float(cfg.get_value("camera", "zoom", DEFAULT_ZOOM)), ZOOM_MIN, ZOOM_MAX)
	_wheel_zoom = bool(cfg.get_value("camera", "wheel_zoom", true))
	_locale = str(cfg.get_value("general", "locale", DEFAULT_LOCALE))
	_render_3d = bool(cfg.get_value("graphics", "render_3d", false))
	_render_choice_pending = bool(cfg.get_value("graphics", "ask_render_mode", false))

## Đọc lại file trước khi ghi để không đè mục [audio] của MusicManager.
static func _write(key: String, value: Variant) -> void:
	_write_section("camera", key, value)

static func _write_section(section: String, key: String, value: Variant) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value(section, key, value)
	cfg.save(SETTINGS_PATH)
