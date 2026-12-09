extends RefCounted
class_name GameSettings
## Cài đặt của MÁY (không theo nhân vật) — chung file user://settings.cfg với MusicManager & SfxManager (mục [audio]).
## Ở đây: mục [camera] — mức zoom đã chọn và có cho lăn chuột zoom hay không; mục [general] — ngôn ngữ hiển thị. Đọc 1 lần rồi giữ trong bộ nhớ.

const SETTINGS_PATH := "user://settings.cfg"   ## cùng file với MusicManager.SETTINGS_PATH / SfxManager.SETTINGS_PATH
const DEFAULT_ZOOM := 1.1
const DEFAULT_LOCALE := "vi"
## Xa nhất (không cho thu nhỏ thêm): giới hạn vùng nhìn bản đồ để đảm bảo hiệu năng và cân bằng PK.
const ZOOM_MIN := 0.8
## Chế độ 3D cho thu xa hơn chút (nhìn phối cảnh nghiêng, user xin 2026-12-02); 2D giữ ZOOM_MIN.
const ZOOM_MIN_3D := 0.6
const ZOOM_MAX := 1.5

static var _loaded := false
static var _zoom := DEFAULT_ZOOM
static var _wheel_zoom := true
static var _locale := DEFAULT_LOCALE
static var _render_3d := false
static var _render_choice_pending := false
static var _hide_players := false
static var _hide_monsters := false
static var _hide_skill_fx := false
static var _portrait := false

## ---------- Hướng màn hình (ngang / dọc) ----------
## Khung thiết kế: ngang 1280x720 (mặc định), dọc 720x1280. Đổi khung bằng content_scale_size của cửa sổ gốc; stretch "expand"
## nới thêm phần dư theo tỉ lệ máy. Điện thoại: xoay màn bằng DisplayServer. Máy tính: đổi chiều cửa sổ. Web: không ép được,
## chỉ đổi khung (trình duyệt dọc thì đẹp hơn). Lưu mục [display] portrait. HUD / popup nghe HudLayout.notify_changed().
const LANDSCAPE_SIZE := Vector2i(1280, 720)
const PORTRAIT_SIZE := Vector2i(720, 1280)

## Lựa chọn đã lưu (người chơi bật màn dọc).
static func portrait_pref() -> bool:
	_load()
	return _portrait

## Màn dọc ĐANG áp: đã bật và đã có cảnh đang chạy (lúc mở game chưa có cảnh thì chưa áp). Áp cho mọi màn: map, Hub,
## đăng nhập, chọn server, chọn chế độ. HUD / Hub / StageFit / popup đọc hàm này.
static func portrait() -> bool:
	_load()
	return _portrait and _scene_allows_portrait()

static func _scene_allows_portrait() -> bool:
	var loop := Engine.get_main_loop()
	if not (loop is SceneTree):
		return false
	var scene := (loop as SceneTree).current_scene
	if scene == null:
		return false
	return true   ## mọi màn (đăng nhập, chọn server/chế độ, Hub, map) — màn nào chưa có bố cục dọc thì co cả khung

static func set_portrait(on: bool) -> void:
	_load()
	if _portrait == on:
		apply_orientation()
		return
	_portrait = on
	_write_section("display", "portrait", on)
	apply_orientation(true)

## Áp hướng đã lưu (lúc mở game, sau khi đổi). resize_window: máy tính đổi chiều cửa sổ (chỉ khi người dùng bấm đổi).
static func apply_orientation(resize_window: bool = false) -> void:
	_load()
	var loop := Engine.get_main_loop()
	if not (loop is SceneTree) or (loop as SceneTree).root == null:
		return
	var root: Window = (loop as SceneTree).root
	var on := portrait()
	var want_size := PORTRAIT_SIZE if on else LANDSCAPE_SIZE
	var changed := root.content_scale_size != want_size
	root.content_scale_size = want_size
	if OS.has_feature("mobile"):
		DisplayServer.screen_set_orientation(DisplayServer.SCREEN_SENSOR_PORTRAIT if on else DisplayServer.SCREEN_SENSOR_LANDSCAPE)
	elif (resize_window or changed) and not OS.has_feature("web") and DisplayServer.get_name() != "headless" and DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_WINDOWED:
		var cur := DisplayServer.window_get_size()
		var want := Vector2i(mini(cur.x, cur.y), maxi(cur.x, cur.y)) if on else Vector2i(maxi(cur.x, cur.y), mini(cur.x, cur.y))
		var usable := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
		var k := minf(1.0, minf(float(usable.size.x) * 0.95 / want.x, float(usable.size.y) * 0.92 / want.y))
		want = Vector2i(int(want.x * k), int(want.y * k))
		DisplayServer.window_set_size(want)
		DisplayServer.window_set_position(usable.position + (usable.size - want) / 2)
	HudLayout.reload_for_orientation()

## ---------- Giảm tải (máy yếu / đông người) ----------
## Tắt ẢNH người / quái: chỉ ẩn phần hình (CharacterAvatar / MonsterSprite + hào quang), TÊN + THANH MÁU vẫn hiện, vẫn
## chọn / đánh được như thường. Tắt HIỆU ỨNG SKILL: không vẽ đạn, nổ, trúng đòn, hình buff trên người — sát thương y
## nguyên. Chỉ đổi phần VẼ trên máy này. Lưu mục [graphics]. Nút hình đăng ký nhóm bằng mark_player_body / mark_monster_body.
const GROUP_PLAYER_BODY := "gs_player_body"
const GROUP_MONSTER_BODY := "gs_monster_body"

static func hide_players() -> bool:
	_load()
	return _hide_players

static func hide_monsters() -> bool:
	_load()
	return _hide_monsters

static func hide_skill_fx() -> bool:
	_load()
	return _hide_skill_fx

## Số người khác tối đa được vẽ đầy đủ khi đông (CrowdLod); 0 = vẽ tất cả.
const CROWD_LIMITS: Array[int] = [20, 50, 0]
const DEFAULT_CROWD_LIMIT := 50
static var _crowd_limit := DEFAULT_CROWD_LIMIT

static func crowd_limit() -> int:
	_load()
	return _crowd_limit

static func set_crowd_limit(n: int) -> void:
	_load()
	_crowd_limit = n if n in CROWD_LIMITS else DEFAULT_CROWD_LIMIT
	_write_section("graphics", "crowd_limit", _crowd_limit)

static func set_hide_players(on: bool) -> void:
	_load()
	_hide_players = on
	_write_section("graphics", "hide_players", on)
	_apply_group(GROUP_PLAYER_BODY, on)

static func set_hide_monsters(on: bool) -> void:
	_load()
	_hide_monsters = on
	_write_section("graphics", "hide_monsters", on)
	_apply_group(GROUP_MONSTER_BODY, on)

static func set_hide_skill_fx(on: bool) -> void:
	_load()
	_hide_skill_fx = on
	_write_section("graphics", "hide_skill_fx", on)

## Hình người (avatar, hào quang) của player / người chơi khác / bot: vào nhóm + ẩn ngay nếu đang tắt ảnh người.
static func mark_player_body(n: CanvasItem) -> void:
	if n == null:
		return
	n.add_to_group(GROUP_PLAYER_BODY)
	n.visible = not hide_players()

## Hình quái (MonsterSprite của quái sống / xác quái).
static func mark_monster_body(n: CanvasItem) -> void:
	if n == null:
		return
	n.add_to_group(GROUP_MONSTER_BODY)
	n.visible = not hide_monsters()

## Node hình này đang bị tắt bởi cài đặt giảm tải (chế độ 3D đọc để không dựng hình / model).
static func body_hidden(n: Node) -> bool:
	if n == null:
		return false
	if n.is_in_group(GROUP_PLAYER_BODY):
		return hide_players() or n.has_meta(&"crowd_hidden")
	if n.is_in_group(GROUP_MONSTER_BODY):
		return hide_monsters()
	return false

static func _apply_group(group: String, hidden: bool) -> void:
	var loop := Engine.get_main_loop()
	if not (loop is SceneTree):
		return
	for n in (loop as SceneTree).get_nodes_in_group(group):
		if n is CanvasItem:
			(n as CanvasItem).visible = not hidden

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

## Mức xa nhất hiện tại: 3D cho xa hơn 2D.
static func zoom_min() -> float:
	return ZOOM_MIN_3D if render_3d() else ZOOM_MIN

static func camera_zoom() -> float:
	_load()
	return _zoom

static func set_camera_zoom(z: float) -> void:
	_load()
	_zoom = clampf(z, ZOOM_MIN_3D, ZOOM_MAX)   ## lưu được mức 3D; lúc dùng kẹp lại theo zoom_min()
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
	_zoom = clampf(float(cfg.get_value("camera", "zoom", DEFAULT_ZOOM)), ZOOM_MIN_3D, ZOOM_MAX)
	_wheel_zoom = bool(cfg.get_value("camera", "wheel_zoom", true))
	_locale = str(cfg.get_value("general", "locale", DEFAULT_LOCALE))
	_render_3d = bool(cfg.get_value("graphics", "render_3d", false))
	_render_choice_pending = bool(cfg.get_value("graphics", "ask_render_mode", false))
	_hide_players = bool(cfg.get_value("graphics", "hide_players", false))
	_hide_monsters = bool(cfg.get_value("graphics", "hide_monsters", false))
	_hide_skill_fx = bool(cfg.get_value("graphics", "hide_skill_fx", false))
	_crowd_limit = int(cfg.get_value("graphics", "crowd_limit", DEFAULT_CROWD_LIMIT))
	_portrait = bool(cfg.get_value("display", "portrait", false))

## Đọc lại file trước khi ghi để không đè mục [audio] của MusicManager.
static func _write(key: String, value: Variant) -> void:
	_write_section("camera", key, value)

static func _write_section(section: String, key: String, value: Variant) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value(section, key, value)
	cfg.save(SETTINGS_PATH)
