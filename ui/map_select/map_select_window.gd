extends SocialWindow
class_name MapSelectWindow

## Màn "Vượt Ải" (mở từ nút Vượt Ải ở Character Hub): 3 tab lớn Thường / Ải / Địa Ngục.
##   - Thường: cột trái là nhóm cấp 1x..12x, bên phải là các map luyện công thuộc nhóm đó (MapCatalog) — mỗi map có ảnh mini map,
##     tên map, cấp quái + tên quái, nút [Vào] đưa thẳng người chơi vào map (đi lại tự do, quái của map, như map chính).
##   - Ải: Thách Thức Thời Gian (NPC Nhiếp Thí Trần, script gốc VLTK 15 phái — TimeChallenge): 28 ải trong 30 phút.
##         Chiến Trường Tống Kim (BattleServer): số người / điểm mỗi phe + giai đoạn (server tài khoản /v1/battle, làm mới mỗi
##         BATTLE_POLL giây), chọn phe Tống / Kim — lệch quân thì không cho vào; bấm xong phải chờ BATTLE_COOLDOWN giây mới bấm lại.
##   - Địa Ngục: map 10x / 11x / 12x (quái cấp 100 / 110 / 120 — MapCatalog.hell_maps), mỗi map chọn 1-5 sao: máu, sát thương,
##     tỉ lệ rơi đồ của quái nhân số sao; mỗi quái 20% rơi đồ đủ 6 dòng (DropTable.roll_hell). Giao diện tông đỏ máu.
## Vào map: gọi on_play(entry) — Character Hub lo đổi cảnh (đóng cửa sổ trước khi gọi).
## PHÒNG TRAIN CHUNG (tab Thường / Địa Ngục, lúc đã đăng nhập): vào map = tạo phòng trên field server (FieldServer cấp ID 6 số, hiện
## ở khung trên màn chơi — FieldClient); hàng "ID phòng" dưới cùng: nhập ID của người khác -> tra phòng (GET /v1/field) -> vào đúng map
## đó cùng họ. Chưa đăng nhập: chơi một mình như cũ (offline).
## Tab Luyện / Tinh anh lúc online hiển thị thẳng "Danh sách phòng" (mọi phòng đang chơi của tab đó: bản đồ, cấp, số người,
## 🔒 nếu có mật khẩu, nút Vào) cùng nút [Tạo phòng] mở popup chọn mốc cấp & bản đồ để tạo phòng mới.

const TABS := ["Luyện", "Thủ Thành", "Tinh anh", "Ải", "Boss"]
const TABS_OFFLINE := ["Luyện", "Thủ Thành", "Tinh anh", "Ải"]

static func get_tabs() -> Array:
	if GameModeManager.is_offline():
		return ["Luyện", "Thủ Thành", "Tinh anh", "Ải"]
	return ["Luyện", "Thủ Thành", "Tinh anh", "Ải", "Boss"]
## Ngang: 1200 rộng, danh sách 1040x500. Dọc (SocialWindow.portrait_on lúc mở): khung 700, danh sách hẹp + cao hơn.
var WIN_W: float = 1200.0
const THUMB_SIZE := Vector2(168, 104)
var LIST_SIZE := Vector2(1040, 500)
const LinhLungThapScript = preload("res://systems/challenge/linh_lung_thap_challenge.gd")
const ThienTamThapScript = preload("res://systems/challenge/thien_tam_thap_challenge.gd")
const TuQuaNhaiScript = preload("res://systems/challenge/tu_qua_nhai_challenge.gd")

var _profile: PlayerProfile
var _on_play: Callable
var _host: Node
var _tab := 0
var _tier := 1
var _thu_thanh_tier := 1
var _tabs_container: HBoxContainer
var _tab_buttons: Array[Button] = []
var _tier_buttons: Array[Button] = []
var _thu_thanh_tier_buttons: Array[Button] = []
var _content: HBoxContainer
var _map_list_scroll: ScrollContainer
var _thu_thanh_list_scroll: ScrollContainer
var _hell_list_scroll: ScrollContainer
var _ai_scroll: ScrollContainer
var _ai_cards: Dictionary = {}
var _ai_info_popup: SocialWindow = null
var _join_row: Control
var _join_edit: LineEdit
var _join_button: Button
var _join_msg: Label
## Popup chọn bản đồ tạo phòng (mở từ nút Tạo phòng trong Danh sách phòng của tab Luyện / Tinh anh).
var _create_popup: SocialWindow = null
var _rooms_box: VBoxContainer
var _rooms_msg: Label
var _rooms_hell := false
var _rooms_timer: Timer
var _rooms_loading := false
var _room_notice: PanelContainer
var _room_notice_seq := 0
const ROOMS_POLL := 4.0
const ROOM_COLS := [320.0, 160.0, 120.0, 60.0]   ## Bản đồ · Cấp · Người · 🔒 (cột cuối = nút Vào)

const BATTLE_POLL := 3.0
const BATTLE_COOLDOWN := 10.0
const BATTLE_NAME := "Chiến Trường Tống Kim"
const BATTLE_PHASES := {"signup": "Đang báo danh", "fight": "Đang khai chiến", "ended": "Vừa kết thúc — chờ trận mới"}
## Lần bấm chọn phe gần nhất (ms) — tĩnh để đóng/mở lại cửa sổ vẫn phải chờ đủ.
static var _battle_clicked_at := -100000
var _battle: Dictionary = {}
var _battle_status: Label
var _battle_sides: Label
var _battle_msg: Label
var _battle_buttons := {}           ## side -> Button
var _battle_timer: Timer
var _battle_poll_acc := 0.0
var _boss_card_views: Array[Dictionary] = []
var _boss_timer: Timer

func _get_profile() -> PlayerProfile:
	if GameManager != null and GameManager.local_profile != null:
		return GameManager.local_profile
	return _profile

static func open(host: Node, profile: PlayerProfile, on_play: Callable) -> MapSelectWindow:
	var win := MapSelectWindow.new(profile, on_play, host)
	var presented := SocialWindow.present(host, win, &"map_select") as MapSelectWindow
	if presented != null and is_instance_valid(presented):
		presented._profile = profile if profile != null else (GameManager.local_profile if GameManager != null else null)
		presented._on_play = on_play
		presented._host = host
		if presented.has_method("on_presented"):
			presented.on_presented()
	return presented

func _init(profile: PlayerProfile = null, on_play: Callable = Callable(), host: Node = null) -> void:
	if SocialWindow.portrait_on():
		WIN_W = SocialWindow.PORTRAIT_W
		LIST_SIZE = Vector2(WIN_W - 44.0 - _tier_w() - 10.0, 820.0)
	super._init("Vượt Ải", "", WIN_W)
	custom_minimum_size = Vector2(WIN_W, 660.0)
	_profile = profile
	_on_play = on_play
	_host = host
	var is_admin: bool = AccountApi.is_gm()
	var prof := _get_profile()
	var char_level: int = prof.level if prof else 1
	var normal_tier: int = MapCatalog.normal_tier_for_level(char_level)
	if not is_admin:
		var max_tier := mini(MapCatalog.unlocked_tier(char_level), MapCatalog.TIER_COUNT)
		_tier = mini(normal_tier, max_tier)
	else:
		_tier = normal_tier

	_tabs_container = HBoxContainer.new()
	_tabs_container.add_theme_constant_override("separation", 8)
	_tabs_container.alignment = BoxContainer.ALIGNMENT_CENTER
	_setup_tabs()
	body.add_child(_tabs_container)
	_setup_rooms_timer()

	_content = HBoxContainer.new()
	_content.add_theme_constant_override("separation", 10)
	_content.custom_minimum_size.y = LIST_SIZE.y
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_content)
	_build_join_row()
	_select_tab(0)

## Bề ngang cột mốc 1x..12x: màn dọc hẹp lại nhường chỗ cho danh sách map.
func _tier_w() -> float:
	return 74.0 if SocialWindow.portrait_on() else 110.0

func _setup_tabs() -> void:
	if _tabs_container == null:
		return
	for c in _tabs_container.get_children():
		_tabs_container.remove_child(c)
		c.queue_free()
	_tab_buttons.clear()

	var tab_names := get_tabs()
	for i in tab_names.size():
		var t_name: String = tab_names[i]
		var b := GameUi.button(t_name, GameUi.TAB)
		b.custom_minimum_size = Vector2(120, 38)
		b.pressed.connect(_select_tab.bind(i))
		if t_name == "Tinh anh":
			var purple_normal := Color(0.85, 0.45, 1.0)
			var purple_hover := Color(0.92, 0.60, 1.0)
			var purple_pressed := Color(1.0, 0.80, 1.0)
			b.add_theme_color_override("font_color", purple_normal)
			b.add_theme_color_override("font_hover_color", purple_hover)
			b.add_theme_color_override("font_pressed_color", purple_pressed)
			b.add_theme_color_override("font_focus_color", purple_pressed)
		elif t_name == "Thủ Thành":
			var green_normal := Color(0.45, 0.95, 0.45)
			var green_hover := Color(0.65, 1.0, 0.65)
			var green_pressed := Color(0.85, 1.0, 0.85)
			b.add_theme_color_override("font_color", green_normal)
			b.add_theme_color_override("font_hover_color", green_hover)
			b.add_theme_color_override("font_pressed_color", green_pressed)
			b.add_theme_color_override("font_focus_color", green_pressed)
			b.tooltip_text = tr("Chế độ Thủ Thành môn phái (1x - 12x)")
		_tabs_container.add_child(b)
		_tab_buttons.append(b)

func _ready() -> void:
	# Lắng nghe sự kiện bật/tắt quyền GM để làm mới giao diện khóa/mở ngay lập tức
	var api := get_node_or_null("/root/AccountApi")
	if api != null and api.has_signal("gm_mode_toggled"):
		if not api.gm_mode_toggled.is_connected(_on_gm_mode_toggled):
			api.gm_mode_toggled.connect(_on_gm_mode_toggled)

	# Lắng nghe thay đổi hồ sơ nhân vật (thay đổi cấp độ / exp)
	var gm := get_node_or_null("/root/GmManager")
	if gm != null and gm.has_signal("profile_modified"):
		if not gm.profile_modified.is_connected(_on_profile_modified):
			gm.profile_modified.connect(_on_profile_modified)
	var sm := get_node_or_null("/root/SaveManager")
	if sm != null and sm.has_signal("profile_changed"):
		if not sm.profile_changed.is_connected(_on_profile_modified):
			sm.profile_changed.connect(_on_profile_modified)

func _on_gm_mode_toggled(_active: bool) -> void:
	if is_inside_tree() and visible:
		on_presented()

func _on_profile_modified(_p: PlayerProfile = null) -> void:
	if is_inside_tree() and visible:
		on_presented()

func on_presented() -> void:
	# Khi cửa sổ được mở lại, kiểm tra lại quyền GM hiện tại để cập nhật khóa mốc & map
	var is_admin: bool = AccountApi.is_gm()
	var prof := _get_profile()
	var char_level: int = prof.level if prof else 1
	var normal_tier: int = MapCatalog.normal_tier_for_level(char_level)
	if not is_admin:
		var max_tier := mini(MapCatalog.unlocked_tier(char_level), MapCatalog.TIER_COUNT)
		_tier = mini(normal_tier, max_tier)
		_thu_thanh_tier = mini(normal_tier, max_tier)
	else:
		_tier = normal_tier
		_thu_thanh_tier = normal_tier
	_setup_tabs()
	var max_idx := maxi(0, _tab_buttons.size() - 1)
	if _tab > max_idx:
		_tab = 0
	_select_tab(_tab)

func get_current_tab_name() -> String:
	var tabs := get_tabs()
	if _tab >= 0 and _tab < tabs.size():
		return str(tabs[_tab])
	return ""

func select_tab_name(tab_name: String, target_id: String = "") -> void:
	var tabs := get_tabs()
	var idx := tabs.find(tab_name)
	if idx != -1:
		_select_tab(idx)
		if target_id != "":
			call_deferred("_scroll_to_ai_target", target_id)

func _scroll_to_ai_target(target_id: String) -> void:
	if _ai_scroll == null or not is_instance_valid(_ai_scroll):
		return
	var card: Control = _ai_cards.get(target_id)
	if card != null and is_instance_valid(card):
		await get_tree().process_frame
		if is_instance_valid(_ai_scroll) and is_instance_valid(card):
			_ai_scroll.ensure_control_visible(card)

func _select_tab(i: int) -> void:
	var tabs := get_tabs()
	if i < 0 or i >= tabs.size():
		i = 0
	_tab = i
	_close_create_popup()
	_close_ai_info_popup()
	_boss_card_views.clear()
	for k in _tab_buttons.size():
		GameUi.set_active(_tab_buttons[k], k == i)
	for c in _content.get_children():
		_content.remove_child(c)
		c.queue_free()
	_tier_buttons.clear()
	_thu_thanh_tier_buttons.clear()
	_hell_tier_buttons.clear()
	_map_list_scroll = null
	_thu_thanh_list_scroll = null
	_hell_list_scroll = null
	_ai_scroll = null
	_ai_cards.clear()
	_rooms_box = null
	_rooms_msg = null
	var selected_tab: String = tabs[i]
	var shared_tab: bool = (selected_tab in ["Luyện", "Tinh anh"]) and _online()   ## phòng train chung: tab Luyện + Tinh anh khi có mạng
	_join_row.visible = shared_tab
	if shared_tab:
		var is_hell_tab := selected_tab == "Tinh anh"
		_build_rooms(is_hell_tab)
		if not is_hell_tab:
			var tm: Node = get_node_or_null("/root/TutorialManager")
			if tm and tm.has_method("is_in_intro_flow") and tm.is_in_intro_flow():
				call_deferred("_open_create_room_popup", false)
		return
	match selected_tab:
		"Luyện":
			_build_normal()
		"Thủ Thành":
			_build_thu_thanh()
		"Tinh anh":
			_build_hell()
		"Ải":
			_build_ai()
		"Boss":
			if not GameModeManager.is_offline():
				_build_boss()

# ---------------------------------------------------------------- tab Ải (dạng Grid + popup "?" xem mô tả)

const AI_CARD_IMG_H := 118.0

func _close_ai_info_popup() -> void:
	if _ai_info_popup != null and is_instance_valid(_ai_info_popup):
		var popup := _ai_info_popup
		_ai_info_popup = null
		popup.remove_from_group("social_windows")
		popup.kind = &""
		popup.close_requested.emit()

## Popup hiển thị toàn bộ thông tin mô tả & luật chơi của 1 màn trong tab Ải (mở khi bấm nút "?").
func _open_ai_info_popup(title: String, desc_text: String, lines: Array, map_entry: Dictionary = {}) -> void:
	_close_ai_info_popup()
	var popup_w: float = SocialWindow.pw(680.0)
	var dlg := SocialWindow.new(title, "", popup_w)
	dlg.name = "AiInfoPopup"

	if desc_text != "":
		var desc := SocialUi.label(desc_text, SocialUi.MUTED, 13, HORIZONTAL_ALIGNMENT_CENTER)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.custom_minimum_size.x = popup_w - 40.0
		dlg.body.add_child(desc)
		dlg.body.add_child(SocialUi.divider())

	var middle := HBoxContainer.new()
	middle.add_theme_constant_override("separation", 14)
	dlg.body.add_child(middle)

	if not map_entry.is_empty():
		var map_frame := _minimap_frame(map_entry)
		map_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		middle.add_child(map_frame)

	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 6)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	middle.add_child(info)

	for item in lines:
		var line_text: String = str(item[0]) if item is Array else str(item)
		var line_color: Color = item[1] if (item is Array and item.size() > 1 and item[1] is Color) else SocialUi.TEXT
		var l := SocialUi.label(line_text, line_color, 13)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(l)

	dlg.body.add_child(SocialUi.divider())
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	dlg.body.add_child(btn_row)
	var close_btn := SocialUi.stone_button(tr("Đóng"), Vector2(140, 38))
	close_btn.pressed.connect(func() -> void: dlg.close_requested.emit())
	btn_row.add_child(close_btn)

	_ai_info_popup = dlg
	dlg.close_requested.connect(func() -> void:
		if _ai_info_popup == dlg:
			_ai_info_popup = null
	)
	SocialWindow.present(self, dlg, &"ai_info_popup", true)

## Khung thẻ dạng Grid gọn gàng cho tab Ải: ảnh bản đồ, tiêu đề + nút "?", khu thông tin chữ xanh dương, và khu nút chơi.
func _ai_card_shell(parent: Control, title: String, map_entry: Dictionary, info_desc: String, info_lines: Array) -> Dictionary:
	var card := GameUi.panel(GameUi.PANEL)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.add_child(box)

	# 1. Ảnh bản đồ
	var img_frame := GameUi.panel(GameUi.PANEL)
	img_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var img := TextureRect.new()
	img.custom_minimum_size = Vector2(0, AI_CARD_IMG_H)
	img.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	img.clip_contents = true
	var tex := _crop_dark(MapCatalog.minimap_texture(map_entry)) if not map_entry.is_empty() else null
	img.texture = tex
	img_frame.add_child(img)
	box.add_child(img_frame)

	# 2. Tiêu đề + nút "?" mở popup mô tả
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	box.add_child(head)

	var title_lbl := SocialUi.label(title, SocialUi.TITLE, 15, HORIZONTAL_ALIGNMENT_LEFT)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.clip_text = true
	title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_lbl.tooltip_text = title
	title_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
	head.add_child(title_lbl)

	var help_btn := SocialUi.small_button("?")
	help_btn.name = "HelpButton"
	help_btn.custom_minimum_size = Vector2(28, 28)
	help_btn.tooltip_text = tr("Xem thông tin mô tả")
	help_btn.pressed.connect(_open_ai_info_popup.bind(title, info_desc, info_lines, map_entry))
	head.add_child(help_btn)

	# 3. Thông tin trạng thái (chữ xanh dương / cảnh báo)
	var info_box := VBoxContainer.new()
	info_box.add_theme_constant_override("separation", 3)
	info_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(info_box)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(spacer)

	# 4. Khu nút chơi (căn đều đáy thẻ)
	var actions := VBoxContainer.new()
	actions.add_theme_constant_override("separation", 6)
	actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(actions)

	return {"card": card, "box": box, "info": info_box, "actions": actions, "help_btn": help_btn}

func _ai_info_label(parent: Control, text: String, color: Color = SocialUi.LABEL_BLUE) -> Label:
	var l := SocialUi.label(text, color, 12)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(l)
	return l

func _ai_add_buttons(actions: VBoxContainer, buttons: Array) -> void:
	if buttons.is_empty():
		return
	for item in buttons:
		var b := item as Button
		if b == null:
			continue
		b.custom_minimum_size = Vector2(0, 36)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		if b.tooltip_text == "":
			b.tooltip_text = b.text
	var idx := 0
	while idx < buttons.size():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		actions.add_child(row)
		row.add_child(buttons[idx])
		idx += 1
		if idx < buttons.size():
			row.add_child(buttons[idx])
			idx += 1

## Tab Ải: danh sách dạng Grid các chế độ (ảnh, tiêu đề, nút "?" xem mô tả, thông tin chữ xanh dương, các nút chơi).
func _build_ai() -> void:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = LIST_SIZE
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_child(scroll)
	_ai_scroll = scroll
	_ai_cards.clear()
	var grid := GridContainer.new()
	grid.name = "AiGrid"
	grid.columns = 2 if SocialWindow.portrait_on() else 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)
	TouchScrollHelperScript.attach(scroll, scroll)
	_ai_cards["thien_tam_thap"] = _build_thien_tam_thap(grid)
	_ai_cards["tu_qua_nhai"] = _build_tu_qua_nhai(grid)
	_ai_cards["linh_lung_thap"] = _build_linh_lung_thap(grid)
	_ai_cards["honor_defense"] = _build_honor_defense(grid)
	_ai_cards["stages_challenge"] = _build_stages_challenge(grid)
	if GameModeManager.is_offline():   ## 2 màn đấu BOT chỉ có ở Offline (Online: PUBG / Lộn Xộn ở Hub, đấu người thật)
		_ai_cards["pubg_offline"] = _build_pubg_offline(grid)
		_ai_cards["hon_chien_offline"] = _build_hon_chien_offline(grid)
	if not GameModeManager.is_offline():
		_ai_cards["time_challenge"] = _build_time_challenge(grid)
		_ai_cards["ferry"] = _build_phong_lang_do(grid)
		_ai_cards["battle"] = _build_battle(grid)

func _get_hub() -> Node:
	if _host != null and is_instance_valid(_host):
		return _host
	if is_inside_tree():
		var tree := get_tree()
		if tree != null and tree.current_scene != null:
			return tree.current_scene
	var ml := Engine.get_main_loop() as SceneTree
	if ml != null and ml.current_scene != null:
		return ml.current_scene
	return null

# ---------------------------------------------------------------- tab Ải (Hiệp Phong Luận Kiếm)

## Thẻ Ải "Hiệp Phong Luận Kiếm"
func _build_thien_tam_thap(parent: Control) -> Control:
	var map_entry: Dictionary = ThienTamThapScript.map_entry()
	var runs_cnt := ThienTamThapScript.runs_today(_profile)
	var best_s := ThienTamThapScript.best_stage(_profile)
	var reason := ThienTamThapScript.check_entry(_profile)
	var desc_text := tr("Đấu trường Hiệp Phong Luận Kiếm đỉnh cao giang hồ so tài: Mỗi vòng 1 đợt quái từ heo, nai, nhím, heo rừng... đến tận cùng danh sách! Quái tăng x2 máu, rớt đồ x3, EXP x2. Cứ mỗi 10 ải xuất hiện Đại Boss (Máu x10, Rớt đồ x5).")
	var progress_text := tr("Hôm nay đã đi: %d/%d lượt   ·   Kỷ lục đã vượt: %d ải") % [
		runs_cnt,
		ThienTamThapScript.RUNS_PER_DAY,
		best_s
	]
	var progress_col := SocialUi.WARN if runs_cnt >= ThienTamThapScript.RUNS_PER_DAY else SocialUi.LABEL_BLUE
	var info_lines := [
		[tr("Điều kiện tham gia: Đẳng cấp 30 trở lên · Tối đa 3 lượt đi mỗi ngày."), SocialUi.GOLD],
		[tr("Quy mô: Hơn 740 đợt quái liên hoàn theo thứ tự từ sơ khai đến cao cấp."), SocialUi.TEXT],
		[tr("Cơ chế Quái thường: Máu nâng lên x2, Sát thương giữ nguyên, Rớt đồ gấp 3 lần, EXP x2."), SocialUi.TEXT],
		[tr("Cơ chế Đại Boss: Mỗi 10 ải xuất hiện 1 Boss, Máu gấp 10 lần quái tiếp theo, Dame bằng quái tiếp theo, Rớt đồ x5."), SocialUi.TEXT],
		[tr("Thành tích: Mỗi lần qua ải được tính 1 lần (ví dụ: vượt 200 ải, vượt 201 ải), lưu kỷ lục cao nhất."), SocialUi.LABEL_BLUE],
		[progress_text, progress_col],
	]
	if reason != "":
		info_lines.append([tr(reason), SocialUi.WARN])

	var shell := _ai_card_shell(parent, "⚔️ " + tr("Hiệp Phong Luận Kiếm"), map_entry, desc_text, info_lines)
	var info_box: VBoxContainer = shell["info"]
	_ai_info_label(info_box, progress_text, progress_col)
	if reason != "":
		_ai_info_label(info_box, tr(reason), SocialUi.WARN)
	else:
		_ai_info_label(info_box, tr("Đủ điều kiện tham gia."), SocialUi.LABEL_BLUE)

	var play_btn := SocialUi.stone_button(tr("Vào Khiêu Chiến"), Vector2(0, 36))
	if reason != "":
		play_btn.disabled = true
		play_btn.tooltip_text = tr(reason)
	else:
		play_btn.tooltip_text = tr("Vào Khiêu Chiến Hiệp Phong Luận Kiếm")
		play_btn.pressed.connect(func() -> void:
			_play(map_entry)
		)

	var rank_btn := SocialUi.stone_button(tr("🏆 Bảng Xếp Hạng"), Vector2(0, 36))
	rank_btn.tooltip_text = tr("Xem bảng xếp hạng cao thủ vượt ải Hiệp Phong Luận Kiếm cao nhất")
	rank_btn.pressed.connect(func() -> void:
		var lb_script: GDScript = load("res://ui/ranking/thien_tam_thap_leaderboard_window.gd")
		if lb_script != null:
			lb_script.open(self, _profile)
	)
	_ai_add_buttons(shell["actions"], [play_btn, rank_btn])
	return shell["card"]

# ---------------------------------------------------------------- tab Ải (Linh Lung Tháp)

## Thẻ Ải "Linh Lung Tháp" (Chuẩn VNG 2.0 Hoàng Kim Phong Mã)
func _build_linh_lung_thap(parent: Control) -> Control:
	var map_entry: Dictionary = LinhLungThapScript.map_entry()
	var item_cnt := LinhLungThapScript.entry_item_count(_profile)
	var fee_str := tr("1 Lệnh bài") if item_cnt > 0 else tr("%s lượng") % LinhLungThapScript._money(LinhLungThapScript.ENTRY_FEE)
	var best_f := LinhLungThapScript.best_floor(_profile)
	var best_s := LinhLungThapScript.best_score(_profile)
	var progress_text := tr("Lệnh bài hiện có: %d   ·   Hôm nay đã đi: %d/%d   ·   Kỷ lục: Tầng %d (%d điểm)") % [
		item_cnt,
		LinhLungThapScript.runs_today(_profile),
		LinhLungThapScript.RUNS_PER_DAY,
		best_f if best_f > 0 else 1,
		best_s
	]
	var reason := LinhLungThapScript.check_entry(_profile)
	var status_text := tr(reason) if reason != "" else tr("Đủ điều kiện tham gia (thủ tục: nộp %s).") % fee_str
	var status_col := SocialUi.WARN if reason != "" else SocialUi.LABEL_BLUE
	var quote_text := tr("Nhạc Xung: \"Đại hiệp hãy ẩn danh tiến vào 7 tầng tháp huyền bí, chiếm giữ Cầm Long Trụ tích lũy linh khí, đoạt Rương Đoạt Khôi.\"")
	var info_lines := [
		[tr("Vượt 7 tầng tháp trong 25 phút: Cơ chế Ẩn Danh (Người Bí Ẩn), PK tự do tranh đoạt Cầm Long Trụ."), SocialUi.TEXT],
		[tr("Quy tắc: Tích lũy đủ tiến độ cá nhân (diệt quái, chiếm Cầm Long Trụ, PK đối thủ) để thăng tầng; Bị đánh bại rơi tụt xuống tầng dưới."), SocialUi.TEXT],
		[tr("Điều kiện: Cấp từ %d (8x) · Tối thiểu 5 người · Phí: 1 %s (hoặc %s lượng) · Mỗi ngày %d lượt.") % [
			LinhLungThapScript.MIN_LEVEL,
			tr(LinhLungThapScript.ENTRY_ITEM_NAME),
			LinhLungThapScript._money(LinhLungThapScript.ENTRY_FEE),
			LinhLungThapScript.RUNS_PER_DAY
		], SocialUi.TEXT],
		[tr("Phần thưởng: Rương Linh Lung Tháp Đoạt Khôi, Đúc Thiết, Huyền Tinh và Kinh nghiệm khủng."), SocialUi.TEXT],
		[progress_text, SocialUi.LABEL_BLUE],
		[status_text, status_col],
	]

	var shell := _ai_card_shell(parent, "🏯 " + tr("Linh Lung Tháp — 7 Tầng & Cầm Long Trụ"), map_entry, quote_text, info_lines)
	var info_box: VBoxContainer = shell["info"]
	_ai_info_label(info_box, progress_text, SocialUi.LABEL_BLUE)
	_ai_info_label(info_box, status_text, status_col)

	var enter_btn := SocialUi.stone_button(tr("Báo Danh Tiến Vào"), Vector2(0, 36))
	enter_btn.tooltip_text = tr("Báo Danh Tiến Vào Linh Lung Tháp")
	enter_btn.disabled = reason != ""
	enter_btn.pressed.connect(_start_linh_lung_thap)

	var claim_btn := SocialUi.stone_button(tr("⚡ Nhận Lệnh Bài"), Vector2(0, 36))
	claim_btn.tooltip_text = tr("Nhận ngay 1 Lệnh Bài Linh Lung Tháp vào hành trang để thử nghiệm tính năng lập tức")
	claim_btn.pressed.connect(_claim_linh_lung_thap_token)
	_ai_add_buttons(shell["actions"], [enter_btn, claim_btn])
	return shell["card"]

## Thẻ Ải "Tư Quá Nhai Thạch Quật" (Map 985)
func _build_tu_qua_nhai(parent: Control) -> Control:
	var map_entry: Dictionary = TuQuaNhaiScript.map_entry()
	var rem := TuQuaNhaiScript.benefit_remaining(_profile)
	var submitted := TuQuaNhaiScript.total_fragments_submitted(_profile)
	var progress_text := tr("Thời gian nhận lợi ích còn lại hôm nay: %s   ·   Tổng mảnh đã giao nộp: %d") % [
		TuQuaNhaiScript.format_hms(rem),
		submitted
	]
	var progress_col := SocialUi.WARN if rem <= 0 else SocialUi.LABEL_BLUE
	var quote_text := tr("Tô Phóng: \"Tư Quá Nhai thạch quật chướng khí âm u, mỗi ngày đại hiệp chỉ được lưu lại nhận lợi ích 2 giờ; vật phẩm thu thập phải xử lý trong vòng 10 phút, nếu không sẽ tan biến mất.\"")
	var info_lines := [
		[tr("Vào thẳng bản đồ: Không cần mảnh bản đồ Tư Quá Nhai hay lệ phí."), SocialUi.TEXT],
		[tr("Vùng An Toàn (218/212 · Tô Phóng): Rời vùng bắt đầu đếm ngược xử lý 10:00; quay lại 218/212 đồng hồ quay lại 10:00."), SocialUi.TEXT],
		[tr("Thu thập Phòng Phong Thảo trong Thạch Quật giúp giảm 30 giây thời gian xử lý để mảnh sớm thành Đã Kiểm Định."), SocialUi.TEXT],
		[tr("Quái bản gốc (Linh Điệp, Kiêu Điệp, Mê Điệp, Tinh Anh & Đăng Điệp) tung kỹ năng môn phái của người chơi."), SocialUi.TEXT],
		[progress_text, progress_col],
	]

	var shell := _ai_card_shell(parent, "🪨 " + tr("Tư Quá Nhai Thạch Quật"), map_entry, quote_text, info_lines)
	_ai_info_label(shell["info"], progress_text, progress_col)

	var npc_btn := SocialUi.stone_button(tr("💬 Phong Thái Linh"), Vector2(0, 36))
	npc_btn.tooltip_text = tr("Đối thoại với NPC Phong Thái Linh: vào thạch quật, kiểm tra thời gian, số lượng mảnh, kiểm định & giao nộp mảnh")
	npc_btn.pressed.connect(func() -> void:
		_open_phong_thai_linh_dialog(map_entry)
	)
	_ai_add_buttons(shell["actions"], [npc_btn])
	return shell["card"]

## Popup đối thoại NPC Phong Thái Linh (Tư Quá Nhai Thạch Quật)
func _open_phong_thai_linh_dialog(map_entry: Dictionary) -> void:
	var overlay := CanvasLayer.new()
	overlay.layer = 120
	add_child(overlay)

	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.0, 0.0, 0.0, 0.65)
	overlay.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)

	var panel := GameUi.panel(GameUi.PANEL)
	panel.custom_minimum_size = Vector2(600, 0)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	vbox.add_child(SocialUi.label("👤 " + tr("Phong Thái Linh"), SocialUi.TITLE, 20, HORIZONTAL_ALIGNMENT_CENTER))
	vbox.add_child(SocialUi.divider())

	var speech := SocialUi.label(
		tr("Gần đây võ lâm rộ lên tin đồn mảnh Sơn Hà Xã Tắc xuất hiện tại Hoa Sơn, các phái đổ xô nhau đến đây để tìm. Tư Quá Nhai thạch quật vốn là mật cảnh của bổn phái, trong thạch quật chướng khí âm u, mỗi ngày đại hiệp chỉ được lưu lại đó 2 giờ, vật phẩm thu thập được phải xử lý tại thạch quật trong vòng 10 phút mới được mang đi, nếu không sẽ tan biến mất."),
		SocialUi.TEXT, 14)
	speech.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	speech.custom_minimum_size = Vector2(560, 0)
	vbox.add_child(speech)

	vbox.add_child(SocialUi.divider())

	var opts := VBoxContainer.new()
	opts.add_theme_constant_override("separation", 6)
	vbox.add_child(opts)

	var make_opt := func(text: String, cb: Callable) -> Button:
		var b := SocialUi.stone_button(tr(text), Vector2(540, 36))
		b.pressed.connect(cb)
		opts.add_child(b)
		return b

	make_opt.call("Vào thạch quật", func() -> void:
		overlay.queue_free()
		_play(map_entry)
	)
	make_opt.call("Kiểm tra thời gian còn lại", func() -> void:
		var rem := TuQuaNhaiScript.benefit_remaining(_profile)
		speech.text = tr("Thời gian nhận lợi ích còn lại hôm nay: [%s]\n(Mỗi ngày tối đa 02:00:00 trong Tư Quá Nhai Thạch Quật; ngoài Vùng An Toàn 218/212 thời gian xử lý là 10:00).") % TuQuaNhaiScript.format_hms(rem)
	)
	make_opt.call("Kiểm tra số lượng mảnh", func() -> void:
		var f := TuQuaNhaiScript.get_fragments(_profile)
		speech.text = tr("Số mảnh thần bí đang xử lý: %d\nSố mảnh Sơn Hà Xã Tắc đã kiểm định: %d\nSố mảnh Tư Quá Nhai đang xử lý: %d\nSố mảnh Tư Quá Nhai đã kiểm định: %d") % [
			int(f["pending_than_bi"]),
			int(f["verified_shxt"]),
			int(f["pending_tu_qua"]),
			int(f["verified_tu_qua"]),
		]
	)
	make_opt.call("Kiểm định mảnh", func() -> void:
		var f := TuQuaNhaiScript.get_fragments(_profile)
		var ver_cnt := int(f["verified_than_bi"]) + int(f["verified_tu_qua"]) + int(f["verified_shxt"])
		var pen_cnt := int(f["pending_than_bi"]) + int(f["pending_tu_qua"]) + int(f["pending_shxt"])
		if ver_cnt > 0:
			speech.text = tr("Đích thị là mảnh Tư Quá Nhai mà chúng tôi đang tìm kiếm, sẽ ra giá cao để thu mua! (Hiện có %d mảnh đã kiểm định sẵn sàng giao nộp).") % ver_cnt
		elif pen_cnt > 0:
			speech.text = tr("Hiện còn %d mảnh đang xử lý chưa qua 10 phút trong Thạch Quật. Đại hiệp hãy vào Thạch Quật chờ xử lý xong (hoặc thu thập Phòng Phong Thảo) rồi quay lại!" ) % pen_cnt
		else:
			speech.text = tr("Đại hiệp hiện chưa có mảnh nào. Hãy vào Tư Quá Nhai Thạch Quật tiêu diệt quái Điệp để thu thập mảnh!")
	)
	make_opt.call("Giao nộp mảnh", func() -> void:
		var res := TuQuaNhaiScript.submit_verified_fragments(_profile)
		if res.get("ok", false):
			speech.text = tr("Đúng là thứ chúng tôi đang tìm, sẽ trả giá cao để mua!\nĐã giao nộp %d mảnh đã kiểm định: +%d EXP · +%d lượng · +%d Phúc duyên.") % [
				int(res.get("count", 0)),
				int(res.get("exp", 0)),
				int(res.get("gold", 0)),
				int(res.get("fuyuan", 0)),
			]
			select_tab_name("Ải")
		else:
			speech.text = tr("Đại hiệp chưa có mảnh đã kiểm định nào để giao nộp.")
	)
	make_opt.call("Kết thúc đối thoại", func() -> void:
		overlay.queue_free()
	)

func _start_linh_lung_thap() -> void:
	var reason := LinhLungThapScript.check_entry(_profile)
	if reason != "":
		select_tab_name("Ải")
		return
	var item_cnt := LinhLungThapScript.entry_item_count(_profile)
	var cost_desc := "1 %s" % LinhLungThapScript.ENTRY_ITEM_NAME if item_cnt > 0 else "%s lượng phí khiêu chiến" % LinhLungThapScript._money(LinhLungThapScript.ENTRY_FEE)
	SocialWindow.confirm(self, "Linh Lung Tháp",
			"Báo danh tiến vào Linh Lung Tháp? Bạn sẽ vào Phòng Chờ (Khu Chuẩn Bị) 5 phút trước khi khai chiến. Thủ tục thu %s và tính 1 lượt hôm nay." % cost_desc,
			func() -> void:
				if not LinhLungThapScript.pay_entry(_profile):
					select_tab_name("Ải")
					return
				_play(LinhLungThapScript.prep_map_entry()))

func _claim_linh_lung_thap_token() -> void:
	if LinhLungThapScript.claim_test_item(_profile):
		var hub := _get_hub()
		if hub and hub.has_method("_show_toast"):
			hub._show_toast("🎁 Đã nhận 1 Lệnh Bài Linh Lung Tháp vào hành trang!")
		select_tab_name("Ải")

## Thẻ Ải "Bảo Vệ Trụ Danh Dự"
func _build_honor_defense(parent: Control) -> Control:
	var map_entry: Dictionary = HonorDefenseChallenge.map_entry()
	var desc_text := tr("Đài chiến trung tâm Lâm An đang bị 200 đợt quái giang hồ công phá từ 4 cổng! Cùng đồng đội tử thủ Long Trụ, chiêu mộ Danh Tướng viện binh.")
	var blue_line := tr("Viện binh: Dùng Điểm Thủ Trụ mua Boss Đồng Minh (Thiên Vương, Nga Mi, Võ Đang...).")
	var info_lines := [
		[tr("Quy mô: 200 đợt quái (cấp 1 - 200) · 20s/đợt · 20 quái/đợt · 4 cổng xuất kích."), SocialUi.GOLD],
		[tr("Cơ chế Boss: Mỗi 10 đợt xuất hiện 1 Đại Boss (máu tăng gấp 15 lần)."), SocialUi.TEXT],
		[tr("Kỹ năng quái: Luân chuyển Ngũ Hành & kích hoạt trọn bộ kỹ năng Buff 15 môn phái."), SocialUi.TEXT],
		[blue_line, SocialUi.LABEL_BLUE],
		[tr("Phần thưởng: EXP & Vàng nhân theo số ải vượt qua, Sát Thủ Giản, Lệnh Bài Phong Lăng Độ."), SocialUi.GOLD],
	]

	var shell := _ai_card_shell(parent, "🛡️ " + tr("Bảo Vệ Trụ Danh Dự"), map_entry, desc_text, info_lines)
	_ai_info_label(shell["info"], blue_line, SocialUi.LABEL_BLUE)

	var play_btn := SocialUi.stone_button(tr("Vào Khiêu Chiến (200 Đợt)"), Vector2(0, 36))
	play_btn.pressed.connect(func() -> void:
		_play(map_entry)
	)
	_ai_add_buttons(shell["actions"], [play_btn])
	return shell["card"]

# ---------------------------------------------------------------- tab Ải: 2 màn đấu BOT của Offline

const PUBG_OFFLINE_BOT_CHOICES := [10, 15, 20]
const HON_CHIEN_KILL_CHOICES := [20, 30, 50]
const HON_CHIEN_MAP_ID := 319
const BOT_DIFFICULTY_NAMES := ["Dễ", "Thường", "Khó"]   ## = OfflineBot.Difficulty

## Hàng nút chọn 1 trong `choices` (nút đang chọn sáng lên); trả về Callable đọc giá trị đang chọn.
func _choice_row(parent: Control, caption: String, choices: Array, fmt: String, default_idx: int) -> Callable:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_BEGIN
	row.add_theme_constant_override("separation", 4)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(row)
	var cap_lbl := SocialUi.label(caption, SocialUi.TEXT, 12)
	cap_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(cap_lbl)
	var state := {"v": choices[default_idx]}
	var btns: Array[Button] = []
	for c in choices:
		var b := GameUi.button(fmt % c)
		b.custom_minimum_size = Vector2(56, 28)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 12)
		btns.append(b)
		row.add_child(b)
	for i in btns.size():
		var val: Variant = choices[i]
		btns[i].pressed.connect(func() -> void:
			state["v"] = val
			for k in btns.size():
				GameUi.set_active(btns[k], k == choices.find(val)))
		GameUi.set_active(btns[i], i == default_idx)
	return func() -> Variant: return state["v"]

func _offline_card(parent: Control, title: String, desc_text: String, map_entry: Dictionary, lines: Array) -> Dictionary:
	var shell := _ai_card_shell(parent, title, map_entry, desc_text, lines)
	for l in lines:
		if l is Array and l.size() > 1 and l[1] == SocialUi.LABEL_BLUE:
			_ai_info_label(shell["info"], str(l[0]), SocialUi.LABEL_BLUE)
	return shell

## PUBG Offline: Chiến Trường Sinh Tồn 1 mình đấu số bot cố định (OfflinePubgMatch) — bot chết không sinh lại.
func _build_pubg_offline(parent: Control) -> Control:
	var first_map: int = int(SurvivalMaps.ids()[0]) if not SurvivalMaps.ids().is_empty() else 0
	var shell := _offline_card(parent, "🪂 " + tr("PUBG Offline — Chiến Trường Sinh Tồn (đấu Bot)"),
		tr("Nhảy dù xuống bản đồ 8x cùng các đối thủ Bot. Nhặt đồ, chạy vào vòng bo, hạ hết đối thủ để là người cuối cùng sống sót."),
		{"name": SurvivalMaps.name_of(first_map), "dir": SurvivalMaps.dir_of(first_map)},
		[
			[tr("Nhân vật cấp 200, max kỹ năng, tay trắng + 50 bình thuốc; đồ trong trận mất hết khi ra."), SocialUi.GOLD],
			[tr("Bot sinh 1 lần đầu trận — chết là hết, không sinh lại. Đồ trên người bot rơi xuống đất."), SocialUi.TEXT],
			[tr("Vòng bo co 5 lần, đứng ngoài bo mất máu — Bot cũng biết chạy vào bo, nhặt đồ, đánh quái lấy đồ."), SocialUi.TEXT],
			[tr("Bot không hết nội lực nhưng máu phải bơm thuốc như bạn; mỗi Bot 1 tính cách (hiếu chiến / cẩn thận / thả diều / cơ hội): biết né đạn, bay, khống chế rồi dồn đòn, rút lui bơm máu, tránh trận bất lợi."), SocialUi.LABEL_BLUE],
		])
	var actions: VBoxContainer = shell["actions"]
	var get_bots := _choice_row(actions, tr("Số đối thủ:"), PUBG_OFFLINE_BOT_CHOICES, "%d Bot", 1)
	var get_diff := _choice_row(actions, tr("Độ khó Bot:"), BOT_DIFFICULTY_NAMES, "%s", 1)
	var play_btn := SocialUi.stone_button(tr("Vào Chiến Trường"), Vector2(0, 36))
	play_btn.pressed.connect(func() -> void:
		if _profile == null:
			return
		SaveManager.save_profile(_profile)   ## lưu nhân vật thật TRƯỚC khi đổi sang hồ sơ tạm cấp 200 (lúc trận chạy không lưu)
		_play(PubgManager.start_offline_match(_profile, int(get_bots.call()), BOT_DIFFICULTY_NAMES.find(get_diff.call()))))
	_ai_add_buttons(actions, [play_btn])
	return shell["card"]

## Hỗn Chiến Offline: loạn đả tự do với 15 Bot, bot chết có bot mới thay vào liên tục (PkBrawlMatch, cờ hon_chien).
func _build_hon_chien_offline(parent: Control) -> Control:
	var map_info := PkRules.get_brawl_map_info(HON_CHIEN_MAP_ID)
	var shell := _offline_card(parent, "🌀 " + tr("Hỗn Chiến Offline (đấu Bot)"),
		tr("Loạn đả tự do: 15 Bot cùng cấp với bạn, ai cũng là địch. Bot ngã xuống thì Bot mới lập tức nhảy vào — trận không bao giờ vắng."),
		{"name": str(map_info.get("name", "Lâm Du Quan")), "dir": str(map_info.get("dir", "res://world/maps/map_319"))},
		[
			[tr("Dùng nhân vật thật của bạn. Hạ gục +300 điểm, bị hạ -100; hết trận điểm x30 = EXP."), SocialUi.GOLD],
			[tr("Bot sinh liên tục: chết sau 3 giây có Bot mới (phái ngẫu nhiên) vào thay. Bạn chết hồi sinh sau 3 giây."), SocialUi.TEXT],
			[tr("Bot không hết nội lực nhưng máu phải bơm thuốc (20 bình); mỗi Bot 1 tính cách: biết né đạn, bay, khống chế rồi dồn đòn, rút lui bơm máu, tránh bị vây."), SocialUi.LABEL_BLUE],
		])
	var actions: VBoxContainer = shell["actions"]
	var get_kills := _choice_row(actions, tr("Thắng khi đạt:"), HON_CHIEN_KILL_CHOICES, "%d mạng", 0)
	var get_diff := _choice_row(actions, tr("Độ khó Bot:"), BOT_DIFFICULTY_NAMES, "%s", 1)
	var play_btn := SocialUi.stone_button(tr("Vào Hỗn Chiến"), Vector2(0, 36))
	play_btn.pressed.connect(func() -> void:
		_play(hon_chien_entry(int(get_kills.call()), BOT_DIFFICULTY_NAMES.find(get_diff.call()))))
	_ai_add_buttons(actions, [play_btn])
	return shell["card"]

## Mục map của Hỗn Chiến Offline (dùng chung cho test).
static func hon_chien_entry(target_kills: int, difficulty: int = 1) -> Dictionary:
	return PkRules.arena_entry({
		"mode": PkRules.Mode.LON_XON,
		"brawl_type": "solo",
		"map_id": HON_CHIEN_MAP_ID,
		"target_kills": target_kills,
		"hon_chien": true,
		"bot_difficulty": difficulty,
		"room_id": str(randi_range(100000, 999999)),
	})

## Thẻ Vượt Ải Giang Hồ (10 Bàn chơi kinh điển có ảnh thumbnail xem trước đầy đủ)
func _build_stages_challenge(parent: Control) -> Control:
	var hub := _get_hub()
	var stages_arr: Array[StageData] = []
	if GameManager != null and GameManager.has_method("get_all_stages"):
		stages_arr = GameManager.get_all_stages()
	if stages_arr.is_empty() and hub and "stages" in hub:
		stages_arr = hub.stages
	var total_stages: int = stages_arr.size() if not stages_arr.is_empty() else 12
	var current_stage_idx: int = clampi(_profile.stages_cleared if _profile else 0, 0, total_stages - 1)
	var map_dir_current := "res://world/maps/map_20"
	var preview_stage_name := tr("Màn %d (Đang mở khóa)") % (current_stage_idx + 1)
	if current_stage_idx < stages_arr.size():
		var st: StageData = stages_arr[current_stage_idx]
		preview_stage_name = tr(st.stage_name)
		if st.vltk_map_id > 0:
			map_dir_current = "res://world/maps/map_%d" % st.vltk_map_id

	var map_entry := {"name": preview_stage_name, "dir": map_dir_current}
	var cleared_cnt: int = _profile.stages_cleared if _profile else 0
	var desc_text := tr("Hành trình vượt qua 12 ải giang hồ liên hoàn (từ 1x đến 12x). Mỗi ải tương ứng với một bản đồ ngoài trời và hệ thống quái đặc trưng của bản đồ đó.")
	var progress_text := tr("Tiến độ: Đã vượt %d/%d bàn") % [cleared_cnt, total_stages]
	var info_lines := [
		[tr("Bàn hiện tại: %s") % preview_stage_name, SocialUi.GOLD],
		[progress_text, SocialUi.LABEL_BLUE],
	]
	if AccountApi.is_gm():
		info_lines.append([tr("✦ Quyền Admin: Mở khóa toàn bộ %d bàn chơi (chọn trong danh sách)") % total_stages, SocialUi.GOLD])
	info_lines.append([tr("Phần thưởng: Điểm kinh nghiệm, Trang bị, Huyền Tinh và mở khóa các bàn chơi mới."), SocialUi.TEXT])

	var shell := _ai_card_shell(parent, tr("Thập Nhị Đại Vượt Ải — Khiêu Chiến Sơn Môn (1x - 12x)"), map_entry, desc_text, info_lines)
	_ai_info_label(shell["info"], "%s · %s" % [progress_text, preview_stage_name], SocialUi.LABEL_BLUE)

	var select_btn := SocialUi.stone_button(tr("Chọn Bàn"), Vector2(0, 36))
	select_btn.tooltip_text = tr("Chọn Bàn (Danh Sách Có Ảnh)")
	select_btn.pressed.connect(func() -> void:
		var parent_node := _get_hub()
		var hub_stages: Array[StageData] = []
		if GameManager != null and GameManager.has_method("get_all_stages"):
			hub_stages = GameManager.get_all_stages()
		if hub_stages.is_empty() and parent_node and "stages" in parent_node:
			hub_stages = parent_node.stages
		var play_cb: Callable = _on_play
		close_requested.emit()
		if parent_node != null and is_instance_valid(parent_node):
			StageSelectScreen.open(parent_node, _profile, hub_stages, func(selected_stage: StageData) -> void:
				var entry := {"stage": selected_stage, "name": selected_stage.stage_name}
				if play_cb.is_valid():
					play_cb.call(entry)
				elif parent_node != null and parent_node.has_method("_enter_field_map"):
					parent_node._enter_field_map(entry)
			, func() -> void: pass)
	)

	var next_btn := SocialUi.stone_button(tr("Vào Bàn %d") % (current_stage_idx + 1), Vector2(0, 36))
	var is_admin_stage := AccountApi.is_gm()
	var next_stage_req_lvl := (int(current_stage_idx / 3) + 1) * 10
	if current_stage_idx < stages_arr.size() and "required_level" in stages_arr[current_stage_idx]:
		next_stage_req_lvl = int(stages_arr[current_stage_idx].required_level)
	var has_level_for_next := is_admin_stage or (_profile != null and _profile.level >= next_stage_req_lvl)
	if not has_level_for_next:
		next_btn.disabled = true
		next_btn.text = "🔒 Cần Cấp %d" % next_stage_req_lvl
		next_btn.tooltip_text = tr("Cần đạt cấp %d trở lên để vào bàn này!") % next_stage_req_lvl
	next_btn.pressed.connect(func() -> void:
		var parent_node := _get_hub()
		var hub_stages: Array[StageData] = []
		if GameManager != null and GameManager.has_method("get_all_stages"):
			hub_stages = GameManager.get_all_stages()
		if hub_stages.is_empty() and parent_node and "stages" in parent_node:
			hub_stages = parent_node.stages
		if current_stage_idx < hub_stages.size():
			var selected_stage: StageData = hub_stages[current_stage_idx]
			_play({"stage": selected_stage, "name": selected_stage.stage_name})
	)

	var btns: Array[Button] = [select_btn, next_btn]
	if GameModeManager.is_offline():
		var td_btn := SocialUi.stone_button(tr("🛡️ Thủ Thành (1x-12x)"), Vector2(0, 36))
		td_btn.tooltip_text = tr("Chuyển sang tab Thủ Thành (1x - 12x)")
		td_btn.pressed.connect(func() -> void:
			var tab_names := get_tabs()
			for idx in tab_names.size():
				if tab_names[idx] == "Thủ Thành":
					_select_tab(idx)
					break
		)
		btns.append(td_btn)
	_ai_add_buttons(shell["actions"], btns)
	return shell["card"]

func _build_time_challenge(parent: Control) -> Control:
	var r := TimeChallenge.rules()
	var map_entry: Dictionary = TimeChallenge.map_entry()
	var best := TimeChallenge.best_time(_profile)
	var record_text := tr("Kỷ lục của bạn: %s   ·   Hôm nay đã tham gia: %d/%d") % [
		TimeChallenge.format_time(best) if best > 0 else tr("chưa có"), TimeChallenge.runs_today(_profile), int(r.get("runs_per_day", 2))]
	var reason := TimeChallenge.check_entry(_profile)
	var status_text := tr(reason) if reason != "" else tr("Đủ điều kiện tham gia.")
	var status_col := SocialUi.WARN if reason != "" else SocialUi.LABEL_BLUE
	var quote_text := tr("Nhiếp Thí Trần: \"Hãy tiếp nhận nhiệm vụ thách thức thời gian để thể nghiệm sức mạnh đồng đội và khả năng sát thủ của mình.\"")
	var info_lines := [
		[tr("Vượt qua 28 ải trong %d phút: hết quái ải này mới ra ải sau; 12 ải có boss, ải 28 là đại boss Độc Cô Quỷ Kiếm.") % int(int(r.get("time_limit_sec", 1800)) / 60.0), SocialUi.TEXT],
		[tr("Điều kiện: cấp từ %d · phí %s lượng + 1 %s · mỗi ngày %d lượt.") % [int(r.get("min_level", 80)), TimeChallenge._money(int(r.get("cost", 150000))), tr(TimeChallenge.ENTRY_ITEM_NAME), int(r.get("runs_per_day", 2))], SocialUi.TEXT],
		[tr("Hoàn thành: thưởng kinh nghiệm, ghi thời gian vượt ải."), SocialUi.TEXT],
		[record_text, SocialUi.LABEL_BLUE],
		[status_text, status_col],
	]

	var shell := _ai_card_shell(parent, tr("Thách Thức Thời Gian"), map_entry, quote_text, info_lines)
	var info_box: VBoxContainer = shell["info"]
	_ai_info_label(info_box, record_text, SocialUi.LABEL_BLUE)
	_ai_info_label(info_box, status_text, status_col)

	var solo := SocialUi.stone_button(tr("Khiêu chiến một mình"), Vector2(0, 36))
	solo.disabled = reason != ""
	solo.pressed.connect(_start_time_challenge)

	var btns: Array[Button] = [solo]
	if best > 0:
		var sweep_btn := SocialUi.stone_button(tr("⚡ Càn Quét Nhanh"), Vector2(0, 36))
		sweep_btn.disabled = reason != ""
		sweep_btn.tooltip_text = tr("Nhận ngay phần thưởng vượt ải mà không cần đánh tay (đã hoàn thành trước đó)")
		sweep_btn.pressed.connect(_sweep_time_challenge)
		btns.append(sweep_btn)

	var team := SocialUi.stone_button(tr("Chờ tổ đội"), Vector2(0, 36))
	team.disabled = false
	team.tooltip_text = tr("Khiêu chiến cùng tổ đội tối đa 8 người (phòng chờ và danh sách phòng)")
	team.pressed.connect(_open_time_challenge_party)
	btns.append(team)
	_ai_add_buttons(shell["actions"], btns)
	return shell["card"]

func _open_time_challenge_party() -> void:
	var win_script: GDScript = load("res://ui/events/time_challenge_window.gd")
	win_script.open(self, _profile, _play)

func _start_time_challenge() -> void:
	var reason := TimeChallenge.check_entry(_profile)
	if reason != "":
		select_tab_name("Ải")
		return
	SocialWindow.confirm(self, "Thách Thức Thời Gian",
			"Tham gia khiêu chiến? Tốn %s lượng, 1 %s và 1 lượt hôm nay." % [
				TimeChallenge._money(int(TimeChallenge.rules().get("cost", 150000))), TimeChallenge.ENTRY_ITEM_NAME],
			func() -> void:
				if not TimeChallenge.pay_entry(_profile):
					select_tab_name("Ải")
					return
				_play(TimeChallenge.map_entry()))

func _sweep_time_challenge() -> void:
	var reason := TimeChallenge.check_entry(_profile)
	if reason != "":
		select_tab_name("Ải")
		return
	SocialWindow.confirm(self, "Càn Quét Vượt Ải",
			"Càn quét 28 ải nhận ngay phần thưởng? Tốn %s lượng, 1 %s và 1 lượt hôm nay." % [
				TimeChallenge._money(int(TimeChallenge.rules().get("cost", 150000))), TimeChallenge.ENTRY_ITEM_NAME],
			func() -> void:
				var res := TimeChallenge.sweep(_profile)
				if res.get("ok", false):
					var hub := _get_hub()
					if hub and hub.has_method("_show_toast"):
						hub._show_toast("⚡ Càn quét thành công! Nhận +%d EXP." % int(res.get("exp", 0)))
				select_tab_name("Ải")
	)

# ---------------------------------------------------------------- tab Ải (Ải Thuyền Phong Lăng Độ)

func _build_phong_lang_do(parent: Control) -> Control:
	var map_entry: Dictionary = PhongLangDoChallenge.map_entry()
	var item_cnt := PhongLangDoChallenge.entry_item_count(_profile)
	var fee_str := tr("1 Lệnh bài") if item_cnt > 0 else tr("%s lượng") % PhongLangDoChallenge._money(PhongLangDoChallenge.ENTRY_FEE)
	var best := PhongLangDoChallenge.best_time(_profile)
	var progress_text := tr("Lệnh bài hiện có: %d   ·   Hôm nay đã đi: %d/%d   ·   Kỷ lục: %s") % [
		item_cnt,
		PhongLangDoChallenge.runs_today(_profile),
		PhongLangDoChallenge.RUNS_PER_DAY,
		PhongLangDoChallenge.format_time(best) if best > 0 else tr("chưa có")
	]
	var reason := PhongLangDoChallenge.check_entry(_profile)
	var status_text := tr(reason) if reason != "" else tr("Đủ điều kiện lên thuyền (thủ tục: nộp %s).") % fee_str
	var status_col := SocialUi.WARN if reason != "" else SocialUi.LABEL_BLUE
	var quote_text := tr("Thuyền Phu: \"Sóng to gió lớn, Thủy Tặc Hoàng Hà cực kỳ hung hãn. Đại hiệp đã chuẩn bị kỹ càng để vượt sông chưa?\"")
	var info_lines := [
		[tr("Vượt sông Hoàng Hà trong 10 phút: tiêu diệt 3 đợt Thủy Tặc & Đại Boss Hoàng Kim Yên Hiểu Trái."), SocialUi.TEXT],
		[tr("Điều kiện: Cấp từ %d · Phí: 1 %s (hoặc %s lượng) · Mỗi ngày %d lượt.") % [
			PhongLangDoChallenge.MIN_LEVEL,
			tr(PhongLangDoChallenge.ENTRY_ITEM_NAME),
			PhongLangDoChallenge._money(PhongLangDoChallenge.ENTRY_FEE),
			PhongLangDoChallenge.RUNS_PER_DAY
		], SocialUi.TEXT],
		[tr("Phần thưởng: Kinh nghiệm dồi dào, Phúc duyên, Danh vọng, Thủy Tinh, Huyền Tinh và Trang bị Hoàng Kim."), SocialUi.TEXT],
		[progress_text, SocialUi.LABEL_BLUE],
		[status_text, status_col],
	]

	var shell := _ai_card_shell(parent, tr("Phong Lăng Độ — Bến Thuyền Vượt Sông"), map_entry, quote_text, info_lines)
	var info_box: VBoxContainer = shell["info"]
	_ai_info_label(info_box, progress_text, SocialUi.LABEL_BLUE)
	_ai_info_label(info_box, status_text, status_col)

	var board_btn := SocialUi.stone_button(tr("Lên thuyền xuất bến"), Vector2(0, 36))
	board_btn.disabled = reason != ""
	board_btn.pressed.connect(_start_phong_lang_do)

	var btns: Array[Button] = [board_btn]
	if best > 0:
		var sweep_btn := SocialUi.stone_button(tr("⚡ Ủy Thác Vượt Sông"), Vector2(0, 36))
		sweep_btn.disabled = reason != ""
		sweep_btn.tooltip_text = tr("Ủy thác thuyền vượt sông Hoàng Hà, nhận ngay phần thưởng mà không cần đánh tay")
		sweep_btn.pressed.connect(_sweep_phong_lang_do)
		btns.append(sweep_btn)
	_ai_add_buttons(shell["actions"], btns)
	return shell["card"]

func _start_phong_lang_do() -> void:
	var reason := PhongLangDoChallenge.check_entry(_profile)
	if reason != "":
		select_tab_name("Ải")
		return
	var item_cnt := PhongLangDoChallenge.entry_item_count(_profile)
	var cost_desc := "1 %s" % PhongLangDoChallenge.ENTRY_ITEM_NAME if item_cnt > 0 else "%s lượng vé thuyền" % PhongLangDoChallenge._money(PhongLangDoChallenge.ENTRY_FEE)
	SocialWindow.confirm(self, "Phong Lăng Độ",
			"Lên thuyền vượt sông Hoàng Hà? Thủ tục sẽ thu %s và tính 1 lượt hôm nay." % cost_desc,
			func() -> void:
				if not PhongLangDoChallenge.pay_entry(_profile):
					select_tab_name("Ải")
					return
				_play(PhongLangDoChallenge.map_entry()))

func _sweep_phong_lang_do() -> void:
	var reason := PhongLangDoChallenge.check_entry(_profile)
	if reason != "":
		select_tab_name("Ải")
		return
	var item_cnt := PhongLangDoChallenge.entry_item_count(_profile)
	var cost_desc := "1 %s" % PhongLangDoChallenge.ENTRY_ITEM_NAME if item_cnt > 0 else "%s lượng vé thuyền" % PhongLangDoChallenge._money(PhongLangDoChallenge.ENTRY_FEE)
	SocialWindow.confirm(self, "Ủy Thác Phong Lăng Độ",
			"Ủy thác thuyền vượt sông Hoàng Hà? Thủ tục sẽ thu %s và tính 1 lượt hôm nay để nhận ngay phần thưởng." % cost_desc,
			func() -> void:
				var res := PhongLangDoChallenge.sweep(_profile)
				if res.get("ok", false):
					var hub := _get_hub()
					if hub and hub.has_method("_show_toast"):
						hub._show_toast("⚡ Ủy thác thành công! +%d EXP, +100 Danh vọng, +100 Phúc duyên!" % int(res.get("exp", 0)))
				select_tab_name("Ải")
	)

# ---------------------------------------------------------------- tab Ải (Chiến Trường Tống Kim)

func _build_battle(parent: Control) -> Control:
	_battle_buttons.clear()
	var map_entry := {"name": tr(BATTLE_NAME), "dir": _battle_dir(int(_battle.get("map_id", 378)))}
	var rules_text := tr("Chọn phe Tống hoặc Kim. Báo danh xong chờ trong doanh trại (chuẩn bị) tới giờ khai chiến mới được ra trận. Hạ người phe kia được điểm; chết về hậu doanh phe mình. Hết giờ phe nhiều điểm hơn thắng.")
	var info_lines := [
		[rules_text, SocialUi.TEXT],
		[tr("Quân Nhu Quan: đổi điểm tích lũy Tống Kim lấy kinh nghiệm, đạo cụ, An Bang Định Quốc, Nhạc Vương Kiếm; bảng vô song mãnh tướng."), SocialUi.LABEL_BLUE],
	]

	var shell := _ai_card_shell(parent, tr(BATTLE_NAME), map_entry, "", info_lines)
	var info_box: VBoxContainer = shell["info"]
	_battle_status = _ai_info_label(info_box, tr("Đang tải…"), SocialUi.LABEL_BLUE)
	_battle_sides = _ai_info_label(info_box, "", SocialUi.LABEL_BLUE)
	_battle_sides.visible = false
	_battle_msg = _ai_info_label(info_box, "", SocialUi.WARN)
	_battle_msg.visible = false

	var btns: Array[Button] = []
	for side in BattleServer.SIDES:
		var b := SocialUi.stone_button(tr("Vào phe %s") % tr(BattleServer.SIDE_NAMES[side]), Vector2(0, 36))
		b.pressed.connect(_join_battle.bind(side))
		btns.append(b)
		_battle_buttons[side] = b
	## Quân Nhu Quan ở điểm báo danh: đổi điểm tích lũy Tống Kim (SongjinExchangeWindow) — không cần vào trận.
	var exchange := SocialUi.stone_button(tr("Đổi thưởng"), Vector2(0, 36))
	exchange.tooltip_text = tr("Quân Nhu Quan: đổi điểm tích lũy Tống Kim lấy kinh nghiệm, đạo cụ, An Bang Định Quốc, Nhạc Vương Kiếm; bảng vô song mãnh tướng")
	exchange.pressed.connect(func() -> void: SongjinExchangeWindow.open(self))
	btns.append(exchange)
	_ai_add_buttons(shell["actions"], btns)

	## Tống Kim truyền thống: CHỈ 1 trận chung toàn máy chủ (battle server) — không có nút vào phòng bot / Tống Kim LOL
	## (phòng đó chạy riêng trên từng máy nên 2 người vào không gặp nhau).
	if _battle_timer == null:
		_battle_timer = Timer.new()
		_battle_timer.wait_time = 1.0
		_battle_timer.timeout.connect(_battle_tick)
		add_child(_battle_timer)
		_battle_timer.start()
	_battle_poll_acc = BATTLE_POLL
	_battle_tick()
	return shell["card"]

## Khung ảnh mini map của 1 map (entry có "dir") — dùng chung cho thẻ map luyện công, Thách Thức Thời Gian, Tống Kim.
static func _minimap_frame(entry: Dictionary) -> Control:
	var thumb := TextureRect.new()
	thumb.custom_minimum_size = THUMB_SIZE * (0.68 if SocialWindow.portrait_on() else 1.0)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var tex := _crop_dark(MapCatalog.minimap_texture(entry))
	thumb.texture = tex
	var frame := GameUi.panel(GameUi.PANEL)
	frame.add_child(thumb)
	if tex == null:
		var empty_lbl := Label.new()
		empty_lbl.text = "🗺 %s" % str(entry.get("name", "Bản Đồ"))
		empty_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		empty_lbl.add_theme_color_override("font_color", SocialUi.MUTED)
		empty_lbl.add_theme_font_size_override("font_size", 13)
		frame.add_child(empty_lbl)
	return frame

## Ảnh mini map xuất từ tool có phần nền đen ngoài vùng map (map nhỏ chỉ chiếm 1 góc ảnh) — cắt theo khung bao vùng có
## hình (dò thưa mỗi 4 điểm ảnh) để thẻ không bị 1 mảng đen lớn. Lưu đệm theo ảnh gốc.
static var _cropped: Dictionary = {}

static func _crop_dark(tex: Texture2D) -> Texture2D:
	if tex == null:
		return null
	if _cropped.has(tex):
		return _cropped[tex]
	var image := tex.get_image()
	if image == null:
		return tex
	if image.is_compressed():
		image.decompress()
	var lo := Vector2i(image.get_width(), image.get_height())
	var hi := Vector2i(-1, -1)
	for y in range(0, image.get_height(), 4):
		for x in range(0, image.get_width(), 4):
			if image.get_pixel(x, y).get_luminance() > 0.06:
				lo = Vector2i(mini(lo.x, x), mini(lo.y, y))
				hi = Vector2i(maxi(hi.x, x), maxi(hi.y, y))
	var out: Texture2D = tex
	if hi.x >= 0:
		var rect := Rect2i(lo, hi - lo + Vector2i(4, 4)).intersection(Rect2i(Vector2i.ZERO, image.get_size()))
		if rect.size != image.get_size():
			var atlas := AtlasTexture.new()
			atlas.atlas = tex
			atlas.region = Rect2(rect)
			out = atlas
	_cropped[tex] = out
	return out

static func _battle_dir(map_id: int) -> String:
	return "res://world/maps/map_%d" % map_id

func _cooldown_left() -> float:
	return maxf(0.0, BATTLE_COOLDOWN - (Time.get_ticks_msec() - _battle_clicked_at) / 1000.0)

## Mỗi giây: cập nhật đếm ngược nút; mỗi BATTLE_POLL giây hỏi lại trạng thái trận.
func _battle_tick() -> void:
	if get_current_tab_name() != "Ải" or _battle_status == null or not is_instance_valid(_battle_status):
		return
	_battle_poll_acc += 1.0
	if _battle_poll_acc >= BATTLE_POLL:
		_battle_poll_acc = 0.0
		_fetch_battle()
	_render_battle()

func _fetch_battle() -> void:
	if not AccountApi.is_logged_in():
		_battle = {}
		return
	var r: Dictionary = await AccountApi.battle(ServerSelectScreen.selected_server_id, SaveManager.online_character_id)
	if not is_inside_tree():
		return
	_battle = r.data if r.ok and r.data is Dictionary else {}
	_render_battle()

func _render_battle() -> void:
	if _battle_status == null or not is_instance_valid(_battle_status):
		return
	var cd := _cooldown_left()
	var open: bool = _battle.get("open", false) == true
	if not AccountApi.is_logged_in():
		_battle_status.text = "Chiến trường chỉ có khi chơi trên máy chủ (đăng nhập tài khoản)."
		_battle_sides.text = ""
	elif not open:
		_battle_status.text = "Chiến trường máy chủ chưa mở trận, xin chờ trong giây lát."
		_battle_sides.text = ""
	else:
		var left := int(_battle.get("phase_left", 0))
		@warning_ignore("integer_division")
		var minutes := left / 60
		var min_lvl := int(_battle.get("min_level", BattleServer.MIN_LEVEL_DEFAULT))
		if min_lvl <= 0:
			min_lvl = 40
		_battle_status.text = "%s · còn %02d:%02d · cấp từ %d" % [BATTLE_PHASES.get(str(_battle.get("phase", "")), "?"), minutes, left % 60, min_lvl]
		_battle_sides.text = "Phe Tống: %d người · %d điểm\nPhe Kim: %d người · %d điểm" % [int(_battle.get("song", 0)),
			int(_battle.get("song_points", 0)), int(_battle.get("jin", 0)), int(_battle.get("jin_points", 0))]
		if _my_side() != "":
			_battle_sides.text += "\nBạn đang có phiên trong trận này (phe %s) — vào lại để đánh tiếp, điểm và số mạng hạ vẫn giữ nguyên." % BattleServer.SIDE_NAMES[_my_side()]
	_battle_sides.visible = _battle_sides.text != ""
	if _battle_msg != null and is_instance_valid(_battle_msg):
		_battle_msg.visible = _battle_msg.text != ""
	var mine := _my_side()
	for side in _battle_buttons:
		var b: Button = _battle_buttons[side]
		if mine != "":   ## đã có phiên: chỉ vào lại được phe cũ, không chờ lượt
			b.disabled = not open or side != mine
			b.text = "Vào lại phe %s" % BattleServer.SIDE_NAMES[side] if side == mine else "Vào phe %s" % BattleServer.SIDE_NAMES[side]
			continue
		b.disabled = cd > 0.0 or not open
		b.text = "Chờ %ds" % ceili(cd) if cd > 0.0 else "Vào phe %s" % BattleServer.SIDE_NAMES[side]

## Phe của nhân vật này nếu đã báo danh trận đang diễn ra (thoát ra / rớt mạng) — "" = chưa có phiên.
func _my_side() -> String:
	var s := str(_battle.get("my_side", ""))
	return s if BattleServer.SIDES.has(s) and str(_battle.get("phase", "")) != "ended" else ""

## Bấm chọn phe: luôn tính lượt chờ BATTLE_COOLDOWN giây. Kiểm tra trước ở đây (lệch quân, cấp, trận kết thúc) — server kiểm tra lại khi vào.
func _join_battle(side: String) -> void:
	if _my_side() != "":   ## vào lại phiên cũ: đúng phe cũ, bỏ chờ lượt / kiểm lệch quân / cấp (server cũng vậy)
		_enter_battle(_my_side())
		return
	if _cooldown_left() > 0.0:
		return
	_battle_clicked_at = Time.get_ticks_msec()
	_battle_msg.text = ""
	var min_lvl := int(_battle.get("min_level", BattleServer.MIN_LEVEL_DEFAULT))
	if min_lvl <= 0:
		min_lvl = 40
	if not (_battle.get("open", false) == true):
		_battle_msg.text = "Chiến trường chưa mở."
	elif str(_battle.get("phase", "")) == "ended":
		_battle_msg.text = "Trận này đã kết thúc, xin chờ trận sau."
	elif not AccountApi.is_gm() and _profile and _profile.level < min_lvl:
		_battle_msg.text = "Cấp %d trở lên mới được vào chiến trường." % min_lvl
	else:
		var other := "jin" if side == "song" else "song"
		var mine := int(_battle.get(side, 0))
		var theirs := int(_battle.get(other, 0))
		var balance := int(_battle.get("balance", BattleServer.BALANCE))
		if mine - theirs >= balance:
			_battle_msg.text = "Phe %s đang đông hơn phe %s %d người — không thể vào lúc này, hãy chọn phe %s hoặc chờ thêm." % [
				BattleServer.SIDE_NAMES[side], BattleServer.SIDE_NAMES[other], mine - theirs, BattleServer.SIDE_NAMES[other]]
		else:
			_enter_battle(side)
			return
	_render_battle()

func _enter_battle(side: String) -> void:
	var map_id := int(_battle.get("map_id", 378))
	_play({"id": map_id, "name": BATTLE_NAME, "dir": _battle_dir(map_id), "battle": {"side": side, "server": {
		"host": str(_battle.get("host", "127.0.0.1")), "port": int(_battle.get("port", 7787)),
		"ws_url": str(_battle.get("ws_url", "")), "name": BATTLE_NAME}}})

# ---------------------------------------------------------------- tab Thường

func _build_normal(target: Control = null) -> void:
	_tier_buttons.clear()
	var host: Control = target if target != null else _content
	var list_size: Vector2 = _popup_list_size() if target != null else LIST_SIZE
	var tier_scroll := ScrollContainer.new()
	tier_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tier_scroll.custom_minimum_size = Vector2(_tier_w(), list_size.y)
	var tiers := VBoxContainer.new()
	tiers.add_theme_constant_override("separation", 6)
	tiers.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tier_scroll.add_child(tiers)
	var is_admin: bool = AccountApi.is_gm()
	var prof := _get_profile()
	var char_level: int = prof.level if prof else 1
	var max_unlocked_tier: int = 12 if is_admin else mini(MapCatalog.unlocked_tier(char_level), MapCatalog.TIER_COUNT)

	for t in range(1, MapCatalog.TIER_COUNT + 1):
		var count: int = MapCatalog.in_tier(t).size()
		var is_tier_unlocked: bool = is_admin or (t <= max_unlocked_tier)
		var b_text := "%dx" % t if count > 0 else "%dx  —" % t
		if not is_tier_unlocked:
			b_text = "🔒 %dx" % t
		var b := GameUi.button(b_text, GameUi.TAB)
		b.custom_minimum_size.y = 34
		if not is_tier_unlocked:
			b.disabled = true
			b.tooltip_text = tr("Cần đạt cấp %d trở lên để mở mốc này!") % MapCatalog.min_level_for_tier(t)
		else:
			b.pressed.connect(_select_tier.bind(t))
		tiers.add_child(b)
		_tier_buttons.append(b)
	host.add_child(tier_scroll)
	TouchScrollHelperScript.attach(tier_scroll, tier_scroll)

	var list_scroll := ScrollContainer.new()
	list_scroll.name = "MapList"
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_scroll.custom_minimum_size = list_size
	list_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map_list_scroll = list_scroll
	host.add_child(list_scroll)

	# Đảm bảo mốc được chọn không vượt quá mốc đã mở khóa
	if not is_admin and _tier > max_unlocked_tier:
		_tier = max_unlocked_tier

	_select_tier(_tier)
	## Danh sách mốc dài hơn khung -> cuộn tới mốc đang chọn (sau khi khung đã xếp chỗ).
	if _tier - 1 >= 0 and _tier - 1 < _tier_buttons.size():
		var active: Button = _tier_buttons[_tier - 1]
		(func() -> void:
			if is_instance_valid(tier_scroll) and is_instance_valid(active):
				tier_scroll.ensure_control_visible(active)).call_deferred()

func _select_tier(t: int) -> void:
	_tier = t
	for k in _tier_buttons.size():
		GameUi.set_active(_tier_buttons[k], k + 1 == t)
	var scroll: ScrollContainer = _map_list_scroll
	if scroll == null or not is_instance_valid(scroll):
		scroll = _content.get_node_or_null("MapList") as ScrollContainer
	if scroll == null:
		return
	for c in scroll.get_children():
		scroll.remove_child(c)
		c.queue_free()
	var maps := MapCatalog.in_tier(t)
	if maps.is_empty():
		scroll.add_child(SocialUi.label("Chưa có bản đồ %dx." % t, SocialUi.MUTED, 14))
		return
	var grid := _card_grid()
	scroll.add_child(grid)
	TouchScrollHelperScript.attach(scroll, scroll)
	for m in maps:
		grid.add_child(_map_card(m))

const CARD_IMG_H := 112.0

## Lưới thẻ map dùng chung cho mọi tab: màn ngang 4 thẻ mỗi hàng, màn dọc 3.
func _card_grid() -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 3 if SocialWindow.portrait_on() else 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return grid

## Thẻ map (bấm cả thẻ để vào): ảnh bản đồ ở trên, chữ thêm vào cột `get_meta("box")` bằng _card_label.
## Button không tự cao theo con nên đặt sẵn chiều cao.
func _card_shell(entry: Dictionary, height: float) -> Button:
	var card := Button.new()
	card.focus_mode = Control.FOCUS_NONE
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, height)
	var idle := GameUi.box(GameUi.BG_INNER, GameUi.BORDER, GameUi.RADIUS_PANEL, 1, 6)
	var hot := GameUi.box(GameUi.ACTIVE_BG, GameUi.BORDER_ACTIVE, GameUi.RADIUS_PANEL, 2, 6)
	for st in ["normal", "disabled"]:
		card.add_theme_stylebox_override(st, idle)
	for st in ["hover", "pressed"]:
		card.add_theme_stylebox_override(st, hot)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 6)
	card.add_child(v)
	card.set_meta("box", v)

	var img := TextureRect.new()
	img.texture = _crop_dark(MapCatalog.minimap_texture(entry)) if not entry.is_empty() else null
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	img.custom_minimum_size = Vector2(0, CARD_IMG_H)
	img.clip_contents = true
	img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(img)
	card.set_meta("img", img)
	card.add_to_group("map_card")
	return card

func _card_label(card: Button, text: String, color: Color, font_size: int) -> Label:
	var l := GameUi.label(text, color, font_size)
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	(card.get_meta("box") as VBoxContainer).add_child(l)
	return l

## Khoá thẻ (chưa đủ cấp / chưa mở): không bấm được, mờ đi.
func _card_lock(card: Button, locked: bool) -> void:
	card.disabled = locked
	(card.get_meta("box") as VBoxContainer).modulate = Color(0.55, 0.55, 0.55) if locked else Color.WHITE

func _monster_tooltip(m: Dictionary) -> String:
	var names: Array[String] = []
	for mon in m.get("monsters", []):
		names.append("%s (Lv%d)" % [mon["name"], int(mon["level"])])
	return tr("Quái:") + " " + (", ".join(names) if not names.is_empty() else tr("Quái sơn tặc"))

## "★★☆": số sao đạt (0..3) trên 3.
static func _stars_text(stars: int) -> String:
	return "★".repeat(clampi(stars, 0, 3)) + "☆".repeat(3 - clampi(stars, 0, 3))

## Thẻ 1 map luyện công: ảnh + tên + cấp quái.
func _map_card(m: Dictionary) -> Control:
	var playable := MapCatalog.is_playable(m)
	var prof := _get_profile()
	var req_lvl := MapCatalog.min_level_for_tier(MapCatalog.tier_of_level(int(m.get("level", 10))))
	var has_level := AccountApi.is_gm() or (prof != null and prof.level >= req_lvl)

	## Luyện offline: vượt lần lượt map 1 -> 2 -> 3 trong nhóm cấp (hạ boss cuối mới qua), máu quái x1, x2, x3...
	var progression := GameModeManager.is_offline()
	var unlocked := AccountApi.is_gm() or SurvivorManager.luyen_unlocked(prof, m)
	var card := _card_shell(m, CARD_IMG_H + (112.0 if progression else 58.0))
	var sub_text := tr("Quái cấp %d") % int(m["level"])
	if progression:
		sub_text += " · " + tr("Máu x%d") % SurvivorManager.luyen_hp_mult(m)
	if not playable:
		sub_text = tr("Chưa có")
		card.tooltip_text = tr("Bản đồ này chưa được xuất (tools/export_training_maps.py)")
	elif not has_level:
		sub_text = "🔒 Cấp %d" % req_lvl
		card.tooltip_text = tr("Cần đạt cấp %d trở lên để vào bản đồ này!") % req_lvl
	elif not unlocked:
		var prev := SurvivorManager.luyen_prev_map(m)
		sub_text = "🔒 " + tr("Qua %s trước") % str(prev.get("name", ""))
		card.tooltip_text = tr("Hạ boss cuối ở %s để mở bản đồ này!") % str(prev.get("name", ""))
	else:
		card.tooltip_text = _monster_tooltip(m)
	_card_label(card, str(m["name"]), GameUi.TEXT, 14)
	_card_label(card, sub_text, GameUi.MUTED, 12)
	if progression and playable:
		var stars := prof.get_luyen_stars(int(m.get("id", -1))) if prof != null else 0
		_card_label(card, _stars_text(stars) + ("  " + tr("Đã qua") if stars > 0 else ""),
				Color(1.0, 0.85, 0.25) if stars > 0 else GameUi.MUTED, 13)
		## Thưởng qua map (hạ boss cuối) — đúng số trận cộng vào nhân vật.
		var rw := SurvivorManager.luyen_rewards(MapCatalog.tier_of_level(int(m.get("level", 10))), true,
				SurvivorManager.luyen_map_index(m))
		var rw_lbl := _card_label(card, "🎁 %s EXP · %s lượng" % [StageRewards.format_money_short(int(rw["exp"])),
				StageRewards.format_money_short(int(rw["gold"]))], Color(0.45, 0.9, 0.55), 12)
		rw_lbl.tooltip_text = tr("Thưởng khi hạ boss cuối: %s EXP, %s bạc") % [StageRewards.format_number(int(rw["exp"])),
				StageRewards.format_money(int(rw["gold"]))]
	_card_lock(card, not playable or not has_level or not unlocked)
	card.add_to_group("tutorial_enter_btn")
	card.pressed.connect(_enter_field.bind(m))
	return card

# ---------------------------------------------------------------- tab Thủ Thành (Zombies vs Plants 1x - 12x)

func _build_thu_thanh() -> void:
	_thu_thanh_tier_buttons.clear()
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 8)
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_child(page)

	# Banner tiêu đề chế độ Thủ Thành (Zombies vs Plants)
	var banner := GameUi.panel(GameUi.PANEL)
	var b_box := VBoxContainer.new()
	b_box.add_theme_constant_override("separation", 3)
	banner.add_child(b_box)
	var title_lbl := SocialUi.label(tr("🛡️ THỦ THÀNH MÔN PHÁI (1X - 12X)"), SocialUi.TITLE, 17, HORIZONTAL_ALIGNMENT_CENTER)
	title_lbl.add_theme_color_override("font_color", Color(0.45, 0.95, 0.45))
	b_box.add_child(title_lbl)
	var desc_lbl := SocialUi.label(tr("Đấu trường phòng thủ 11x5 ô · 14 kỹ năng môn phái · Bảo vệ Xe Lương Thảo · 18 đợt quái dồn dập & Đại Boss Hoàng Kim!"),
			SocialUi.MUTED, 12, HORIZONTAL_ALIGNMENT_CENTER)
	b_box.add_child(desc_lbl)
	page.add_child(banner)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(row)

	# Cột mốc cấp độ 1x..12x
	var tier_scroll := ScrollContainer.new()
	tier_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tier_scroll.custom_minimum_size = Vector2(_tier_w(), LIST_SIZE.y - 70)
	var tiers := VBoxContainer.new()
	tiers.add_theme_constant_override("separation", 6)
	tiers.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tier_scroll.add_child(tiers)

	var is_admin: bool = AccountApi.is_gm()
	var prof := _get_profile()
	var char_level: int = prof.level if prof else 1
	var max_unlocked_tier: int = 12 if is_admin else mini(MapCatalog.unlocked_tier(char_level), MapCatalog.TIER_COUNT)

	for t in range(1, MapCatalog.TIER_COUNT + 1):
		var count: int = MapCatalog.in_tier(t).size()
		var is_tier_unlocked: bool = is_admin or (t <= max_unlocked_tier)
		var b_text := "%dx" % t if count > 0 else "%dx  —" % t
		if not is_tier_unlocked:
			b_text = "🔒 %dx" % t
		var b := GameUi.button(b_text, GameUi.TAB)
		b.custom_minimum_size.y = 34
		if not is_tier_unlocked:
			b.disabled = true
			b.tooltip_text = tr("Cần đạt cấp %d trở lên để mở mốc này!") % MapCatalog.min_level_for_tier(t)
		else:
			b.pressed.connect(_select_thu_thanh_tier.bind(t))
		tiers.add_child(b)
		_thu_thanh_tier_buttons.append(b)
	row.add_child(tier_scroll)
	TouchScrollHelperScript.attach(tier_scroll, tier_scroll)

	# Cột danh sách map thủ thành
	var list_scroll := ScrollContainer.new()
	list_scroll.name = "ThuThanhList"
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_scroll.custom_minimum_size = Vector2(LIST_SIZE.x - 120, LIST_SIZE.y - 70)
	list_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_thu_thanh_list_scroll = list_scroll
	row.add_child(list_scroll)

	if not is_admin and _thu_thanh_tier > max_unlocked_tier:
		_thu_thanh_tier = max_unlocked_tier

	_select_thu_thanh_tier(_thu_thanh_tier)
	if _thu_thanh_tier - 1 >= 0 and _thu_thanh_tier - 1 < _thu_thanh_tier_buttons.size():
		var active: Button = _thu_thanh_tier_buttons[_thu_thanh_tier - 1]
		(func() -> void:
			if is_instance_valid(tier_scroll) and is_instance_valid(active):
				tier_scroll.ensure_control_visible(active)).call_deferred()

func _select_thu_thanh_tier(t: int) -> void:
	_thu_thanh_tier = t
	for k in _thu_thanh_tier_buttons.size():
		GameUi.set_active(_thu_thanh_tier_buttons[k], k + 1 == t)
	var scroll: ScrollContainer = _thu_thanh_list_scroll
	if scroll == null or not is_instance_valid(scroll):
		scroll = _content.find_child("ThuThanhList", true, false) as ScrollContainer
	if scroll == null:
		return
	for c in scroll.get_children():
		scroll.remove_child(c)
		c.queue_free()
	var maps := MapCatalog.in_tier(t)
	if maps.is_empty():
		scroll.add_child(SocialUi.label(tr("Chưa có bản đồ thủ thành %dx.") % t, SocialUi.MUTED, 14))
		return
	var grid := _card_grid()
	scroll.add_child(grid)
	TouchScrollHelperScript.attach(scroll, scroll)
	for m in maps:
		grid.add_child(_thu_thanh_card(m))

func _thu_thanh_card(m: Dictionary) -> Control:
	var prof := _get_profile()
	var char_level: int = prof.level if prof else 1
	var map_tier: int = MapCatalog.tier_of_level(int(m.get("level", 10)))
	var req_lvl := MapCatalog.min_level_for_tier(map_tier)
	var level_allowed := AccountApi.is_gm() or map_tier <= MapCatalog.unlocked_tier(char_level)

	var card := _card_shell(m, CARD_IMG_H + 58.0)
	_card_label(card, str(m["name"]), Color(0.45, 0.95, 0.45), 14)
	_card_label(card, tr("Quái cấp %d") % int(m["level"]) if level_allowed else "🔒 Cấp %d" % req_lvl, GameUi.MUTED, 12)
	card.tooltip_text = _monster_tooltip(m) if level_allowed else tr("Cần đạt cấp %d trở lên để vào Thủ Thành bản đồ này!") % req_lvl
	_card_lock(card, not level_allowed)
	card.pressed.connect(_enter_thu_thanh.bind(m))
	return card

func _enter_thu_thanh(m: Dictionary) -> void:
	var is_admin := AccountApi.is_gm()
	var prof := _get_profile()
	var char_level: int = prof.level if prof else 1
	var char_tier: int = MapCatalog.unlocked_tier(char_level)
	var map_tier: int = MapCatalog.tier_of_level(int(m.get("level", 10)))
	var req_lvl := MapCatalog.min_level_for_tier(map_tier)

	var level_allowed := true
	if not is_admin:
		level_allowed = map_tier <= char_tier

	if not level_allowed:
		var hub := _get_hub()
		if hub and hub.has_method("_show_toast"):
			hub._show_toast(tr("⚠️ Cấp độ của bạn chưa đủ (%d/%d) để vào bản đồ này!") % [char_level, req_lvl])
		return

	var e := m.duplicate(true)
	e["thu_thanh_mode"] = true
	_play(e)

# ---------------------------------------------------------------- tab Địa Ngục

const HELL_CARD := Color(0.120, 0.030, 0.028)
const HELL_BORDER := Color(0.55, 0.10, 0.08)
const HELL_HOT := Color(0.95, 0.22, 0.12)       ## viền / chữ cảnh báo
const HELL_TITLE := Color(1.0, 0.42, 0.22)
const HELL_TEXT := Color(0.90, 0.78, 0.72)
const HELL_DIM := Color(0.55, 0.40, 0.38)
const STAR_ON := Color(1.0, 0.80, 0.25)
const STAR_OFF := Color(0.30, 0.20, 0.19)
const HELL_RANKS := ["", "Khó", "Rất khó", "Ác mộng", "Luyện ngục", "Tuyệt vọng"]
const HELL_RANK_COLORS := [Color.WHITE, Color(1.0, 0.62, 0.25), Color(1.0, 0.45, 0.20), Color(0.98, 0.28, 0.18),
	Color(0.90, 0.12, 0.12), Color(0.80, 0.05, 0.30)]

var _hell_tier: int = MapCatalog.HELL_TIERS[0]
var _hell_tier_buttons: Array[Button] = []
## Số sao đã chọn cho từng map (giữ khi đóng / mở lại cửa sổ).
static var _hell_stars: Dictionary = {}

func _build_hell(target: Control = null) -> void:
	_hell_tier_buttons.clear()
	var host: Control = target if target != null else _content
	var list_size: Vector2 = _popup_list_size() if target != null else LIST_SIZE
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 10)
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	host.add_child(page)
	page.add_child(_hell_banner())
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(row)
	var tiers := VBoxContainer.new()
	tiers.add_theme_constant_override("separation", 8)
	tiers.custom_minimum_size.x = _tier_w()
	row.add_child(tiers)
	var is_admin: bool = AccountApi.is_gm()
	var prof := _get_profile()
	var char_level: int = prof.level if prof else 1
	var max_unlocked_tier: int = 12 if is_admin else MapCatalog.unlocked_tier(char_level)

	for t in MapCatalog.HELL_TIERS:
		var is_tier_unlocked: bool = is_admin or (t <= max_unlocked_tier)
		var b_text := "%dx" % t
		if not is_tier_unlocked:
			b_text = "🔒 %dx" % t
		var b := _hell_button(b_text, Vector2(_tier_w(), 52), 20)
		b.toggle_mode = true
		if not is_tier_unlocked:
			b.disabled = true
			b.tooltip_text = tr("Cần đạt cấp %d trở lên để mở mốc tinh anh này!") % MapCatalog.min_level_for_tier(t)
		else:
			b.pressed.connect(_select_hell_tier.bind(t))
		tiers.add_child(b)
		_hell_tier_buttons.append(b)
	tiers.add_child(SocialUi.label("Quái cấp\n%d - %d" % [MapCatalog.hell_level(MapCatalog.HELL_TIERS[0]),
		MapCatalog.hell_level(MapCatalog.HELL_TIERS[-1])], HELL_DIM, 12, HORIZONTAL_ALIGNMENT_CENTER))
	var scroll := ScrollContainer.new()
	scroll.name = "HellList"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(list_size.x, list_size.y - 96)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hell_list_scroll = scroll
	row.add_child(scroll)
	_select_hell_tier(_hell_tier)

## Băng rôn tab Tinh anh: nền tím thẫm viền tím sáng, tiêu đề lớn + luật sao.
func _hell_banner() -> Control:
	var panel := PanelContainer.new()
	var style := GameUi.box(Color(0.12, 0.03, 0.16), Color(0.70, 0.30, 0.95), 8, 2, 10)
	style.shadow_color = Color(0.6, 0.15, 0.85, 0.35)
	style.shadow_size = 8
	panel.add_theme_stylebox_override("panel", style)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	panel.add_child(v)
	var title := SocialUi.label(tr("⚔  TINH ANH  ⚔"), Color(0.88, 0.50, 1.0), 26, HORIZONTAL_ALIGNMENT_CENTER)
	title.add_theme_color_override("font_outline_color", Color(0.30, 0.05, 0.45))
	title.add_theme_constant_override("outline_size", 6)
	v.add_child(title)
	v.add_child(SocialUi.label(tr("Màn chơi TINH ANH — độ khó cao dành cho cao thủ."), Color(0.85, 0.60, 1.0), 13, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(SocialUi.label(tr("Mỗi ★: máu, sát thương, tỉ lệ rơi đồ magic của quái × số sao  ·  Mỗi quái 20% rơi đồ đủ 6 dòng (thuộc tính ngẫu nhiên)"),
		HELL_TEXT, 12, HORIZONTAL_ALIGNMENT_CENTER))
	return panel

func _select_hell_tier(t: int) -> void:
	_hell_tier = t
	for k in _hell_tier_buttons.size():
		_hell_tier_buttons[k].set_pressed_no_signal(MapCatalog.HELL_TIERS[k] == t)
	var scroll: ScrollContainer = _hell_list_scroll
	if scroll == null or not is_instance_valid(scroll):
		scroll = _content.find_child("HellList", true, false) as ScrollContainer
	if scroll == null:
		return
	for c in scroll.get_children():
		scroll.remove_child(c)
		c.queue_free()
	var maps := MapCatalog.hell_maps(t)
	if maps.is_empty():
		scroll.add_child(SocialUi.label(tr("Chưa có bản đồ Tinh anh %dx.") % t, HELL_DIM, 14))
		return
	var grid := _card_grid()
	scroll.add_child(grid)
	TouchScrollHelperScript.attach(scroll, scroll)
	for m in maps:
		grid.add_child(_hell_card(m))

## Thẻ 1 map Tinh anh: ảnh map phủ tím, tên, cấp quái + bậc khó, hàng 5 sao bấm chọn, hệ số theo sao; bấm thẻ để khiêu chiến.
## Chọn sao càng cao thẻ càng đỏ, viền càng dày.
func _hell_card(m: Dictionary) -> Control:
	var id := int(m["id"])
	var playable := MapCatalog.is_playable(m)
	var prof := _get_profile()
	var req_lvl := MapCatalog.min_level_for_tier(MapCatalog.tier_of_level(int(m.get("level", 100))))
	var has_level := AccountApi.is_gm() or (prof != null and prof.level >= req_lvl)

	var card := _card_shell(m, CARD_IMG_H + 128.0)
	var style := GameUi.box(Color(0.10, 0.03, 0.14), Color(0.55, 0.20, 0.70), 8, 1, 6)
	for st in ["normal", "disabled", "hover", "pressed"]:
		card.add_theme_stylebox_override(st, style)
	var tint := ColorRect.new()
	tint.color = Color(0.40, 0.05, 0.50, 0.30)
	tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tint.set_anchors_preset(Control.PRESET_FULL_RECT)
	(card.get_meta("img") as Control).add_child(tint)

	_card_label(card, tr(str(m["name"])), HELL_TITLE, 14)
	var rank := _card_label(card, "", HELL_HOT, 12)
	var star_row := HBoxContainer.new()
	star_row.add_theme_constant_override("separation", 0)
	star_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	(card.get_meta("box") as VBoxContainer).add_child(star_row)
	var star_buttons: Array[Button] = []
	for k in MapCatalog.HELL_MAX_STARS:
		var b := Button.new()
		b.text = "★"
		b.flat = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(30, 30)
		b.add_theme_font_size_override("font_size", 22)
		b.tooltip_text = tr("%d sao — %s") % [k + 1, tr(HELL_RANKS[k + 1])]
		star_row.add_child(b)
		star_buttons.append(b)
	var effect := _card_label(card, "", HELL_TEXT, 12)
	var note := _card_label(card, "", HELL_HOT, 11)
	if not playable:
		note.text = tr("Chưa có")
		card.tooltip_text = tr("Bản đồ này chưa được xuất (tools/export_training_maps.py)")
	elif not has_level:
		note.text = "🔒 Cấp %d" % req_lvl
		card.tooltip_text = tr("Cần đạt cấp %d trở lên để vào bản đồ tinh anh này!") % req_lvl
	else:
		if prof and prof.level < int(m["level"]) - 10:
			note.text = tr("⚠ Nên đạt cấp %d") % (int(m["level"]) - 10)
		card.tooltip_text = _monster_tooltip(m)
	_card_lock(card, not playable or not has_level)

	var paint := func(n: int) -> void:
		for k in star_buttons.size():
			var c := STAR_ON if k < n else STAR_OFF
			for st in ["font_color", "font_pressed_color", "font_focus_color"]:
				star_buttons[k].add_theme_color_override(st, c)
			star_buttons[k].add_theme_color_override("font_hover_color", c.lightened(0.25))
		rank.text = tr("Quái cấp %d") % int(m["level"]) + " · " + tr(HELL_RANKS[n])
		rank.add_theme_color_override("font_color", HELL_RANK_COLORS[n])
		effect.text = tr("×%d · Đủ dòng %d%%") % [n, n * 20]
		style.bg_color = Color(0.10 + n * 0.035, 0.025, 0.025)
		style.border_color = (HELL_RANK_COLORS[n] as Color).darkened(0.25)
		@warning_ignore("integer_division")
		style.set_border_width_all(1 + n / 2)
		card.queue_redraw()
	for k in star_buttons.size():
		star_buttons[k].pressed.connect(func() -> void:
			_hell_stars[id] = k + 1
			paint.call(k + 1))
	card.pressed.connect(func() -> void: _enter_field(MapCatalog.hell_entry(m, int(_hell_stars.get(id, 1)))))
	paint.call(int(_hell_stars.get(id, 1)))
	return card

## Nút tông tím (cột 10x / 11x / 12x, nút Khiêu chiến).
func _hell_button(text: String, min_size: Vector2, font_size: int) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = min_size
	b.add_theme_font_size_override("font_size", font_size)
	var pressed := GameUi.box(Color(0.35, 0.08, 0.45), STAR_ON, 6, 2, 8)
	b.add_theme_stylebox_override("normal", GameUi.box(Color(0.20, 0.04, 0.28), Color(0.55, 0.20, 0.70), 6, 1, 8))
	b.add_theme_stylebox_override("hover", GameUi.box(Color(0.28, 0.06, 0.38), Color(0.75, 0.30, 0.95), 6, 1, 8))
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("hover_pressed", pressed)
	b.add_theme_stylebox_override("disabled", GameUi.box(Color(0.12, 0.05, 0.15), Color(0.25, 0.1, 0.25), 6, 1, 8))
	b.add_theme_color_override("font_color", Color(0.95, 0.85, 1.0))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", STAR_ON)
	b.add_theme_color_override("font_hover_pressed_color", STAR_ON)
	b.add_theme_color_override("font_disabled_color", Color(0.4, 0.3, 0.4))
	return b

# ---------------------------------------------------------------- phòng train chung

## Đã đăng nhập vào nhân vật thì map luyện công / Địa Ngục chạy trên field server (train chung được).
static func _online() -> bool:
	return AccountApi.is_logged_in() and SaveManager.online_character_id != 0

func _build_join_row() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_join_row = row
	body.add_child(row)
	row.add_child(SocialUi.label(tr("ID phòng:"), SocialUi.LABEL_BLUE, 14))
	_join_edit = GameUi.make_numeric(SocialUi.line_edit(tr("6 số ID phòng của bạn bè")), 6)
	_join_edit.custom_minimum_size.x = 300
	_join_edit.text_submitted.connect(func(_t: String) -> void: _join_by_id())
	row.add_child(_join_edit)
	_join_button = SocialUi.stone_button(tr("Vào chơi chung"), Vector2(160, 38))
	_join_button.pressed.connect(_join_by_id)
	row.add_child(_join_button)
	_join_msg = SocialUi.label("", SocialUi.MUTED, 12)
	_join_msg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_join_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(_join_msg)
	if not _online():
		_join_edit.editable = false
		_join_button.disabled = true
		_join_msg.text = tr("Đăng nhập tài khoản để train chung (chơi một mình không có ID phòng).")

## Địa chỉ field server + danh sách phòng; {} nếu field server không chạy.
func _fetch_field() -> Dictionary:
	var r: Dictionary = await AccountApi.field(ServerSelectScreen.selected_server_id)
	if not r.ok or not r.data is Dictionary or not (r.data.get("open", false) == true):
		return {}
	return r.data

## Địa chỉ field server: gốc danh sách = tiến trình vắng nhất (tạo phòng mới); 1 phòng = tiến trình đang giữ phòng đó ("addr").
static func _field_server(st: Dictionary, room := {}) -> Dictionary:
	if not room.is_empty() and str(room.get("addr", "")) != "":
		return {"host": str(room["addr"]), "port": int(room.get("port", 7807)), "ws_url": str(room.get("ws_url", "")), "name": "Phòng train chung"}
	return {"host": str(st.get("host", "127.0.0.1")), "port": int(st.get("port", 7807)), "ws_url": str(st.get("ws_url", "")),
		"name": "Phòng train chung"}

## Bấm Vào / Khiêu chiến: đã đăng nhập -> tạo phòng train chung; offline -> vào Thủ Thành (Plants vs Zombies).
func _enter_field(m: Dictionary) -> void:
	var is_admin := AccountApi.is_gm()
	var prof := _get_profile()
	var char_level: int = prof.level if prof else 1
	var char_tier: int = MapCatalog.unlocked_tier(char_level)
	var map_tier: int = MapCatalog.tier_of_level(int(m.get("level", 10)))
	var req_lvl := MapCatalog.min_level_for_tier(map_tier)

	# Điều kiện cấp: cấp 1-10 vào 1x, 11-20 vào tới 2x, 21-30 vào tới 3x ... (MapCatalog.unlocked_tier).
	var level_allowed := true
	if not is_admin:
		level_allowed = map_tier <= char_tier

	if not level_allowed:
		var hub := _get_hub()
		if hub and hub.has_method("_show_toast"):
			hub._show_toast(tr("⚠️ Cấp độ của bạn chưa đủ (%d/%d) để vào bản đồ này!") % [char_level, req_lvl])
		return

	if GameModeManager.is_offline():
		## Luyện offline: chiêu chọn theo vũ khí đang cầm -> chưa cầm vũ khí thì báo ngay, giữ cửa sổ để đi trang bị.
		if not is_admin and int((m.get("hell", {}) as Dictionary).get("tier", 0)) == 0 and not SurvivorManager.luyen_unlocked(prof, m):
			var hub_l := _get_hub()
			if hub_l and hub_l.has_method("_show_toast"):
				hub_l._show_toast(tr("🔒 Hạ boss cuối ở %s để mở bản đồ này!") % str(SurvivorManager.luyen_prev_map(m).get("name", "")), true)
			return
		var weapon_msg := "" if is_admin else SurvivorManager.weapon_required_reason(prof)
		if weapon_msg != "":
			var hub_w := _get_hub()
			if hub_w and hub_w.has_method("_show_toast"):
				hub_w._show_toast(tr(weapon_msg), true)
			return
		var e := m.duplicate(true)
		e["survivor_mode"] = true
		e["no_monsters"] = true
		_play(e)
		return

	if not _online():
		_play(m)
		return

	var st := await _fetch_field()
	if not is_inside_tree():
		return
	if st.is_empty():
		SocialWindow.confirm(self, "Phòng train chung", "Máy chủ phòng train chung chưa mở — vào chơi một mình (không có ID phòng)?",
				func() -> void:
					_play(m))
		return
	var hell: Dictionary = m.get("hell", {})
	var is_hell: bool = int(hell.get("tier", 0)) != 0
	var create := func(password: String) -> void:
		var e := m.duplicate(true)
		e["field"] = {"server": _field_server(st), "action": {"op": "create", "map_id": int(m["id"]), "tier": int(hell.get("tier", 0)),
			"stars": int(hell.get("stars", 0)), "password": FieldServer.clean_password(password), "is_host": true}}
		_play(e)
	var tm: Node = get_node_or_null("/root/TutorialManager")
	if tm and tm.has_method("is_in_intro_flow") and tm.is_in_intro_flow():
		create.call("")   ## đang hướng dẫn tân thủ: vào thẳng, không hỏi mật khẩu
		return
	if not is_hell:
		# Màn online vượt ải -> luyện không nhập pass nữa, cứ nhấp vào là tạo thôi
		create.call("")
		return
	SocialWindow.prompt(self, tr("Mật khẩu phòng"), tr("Để trống = ai có ID cũng vào được (tối đa %d ký tự)") % FieldServer.PASSWORD_MAX,
		create)

## "Vào chơi chung": tra phòng theo ID -> nạp đúng map (Thường / Địa Ngục + số sao của phòng) -> vào phòng.
## Nhập ID để vào phòng thì là bình thường, lúc nào cũng vào được (không bị chặn cooldown 30p hay cấp độ).
func _join_by_id() -> void:
	var id := _join_edit.text.strip_edges()
	if id.length() != 6 or not id.is_valid_int():
		_join_msg.text = "ID phòng gồm 6 chữ số."
		return
	_join_button.disabled = true
	_join_msg.text = "Đang tìm phòng #%s…" % id
	var st := await _fetch_field()
	if not is_inside_tree():
		return
	_join_button.disabled = false
	if st.is_empty():
		_join_msg.text = "Máy chủ phòng train chung chưa mở."
		return
	var room: Dictionary = {}
	for r in st.get("rooms", []):
		if r is Dictionary and str(r.get("id", "")) == id and str(r.get("kind", "")) == "":
			room = r
	var reason := join_problem(room, id)
	if reason != "":
		_join_msg.text = reason
		return
	_join_room(st, room, true)

## Kiểm tra điều kiện khi vào phòng từ Danh Sách Phòng:
## 1. Cooldown 10 phút (GameManager.TRAINING_COOLDOWN_SECONDS) sau khi rời phòng luyện công
## 2. Cấp độ phù hợp: đạt đủ cấp tối thiểu của phòng, và phòng 8x chỉ người từ 8x trở xuống mới được vào
func check_list_join_requirements(room: Dictionary) -> String:
	if AccountApi.is_gm():
		return ""

	# Cooldown 10 phút sau khi rời phòng (giới hạn số người trong phòng vẫn kiểm ở join_problem + FieldServer)
	if GameManager != null and GameManager.has_method("get_training_cooldown_remaining"):
		var remaining: int = GameManager.get_training_cooldown_remaining()
		if remaining > 0:
			var m := remaining / 60
			var s := remaining % 60
			return tr("Bạn vừa rời phòng. Vui lòng chờ %d phút %02d giây nữa mới được vào phòng qua danh sách (hoặc nhập ID để vào ngay).") % [m, s]

	# Cấp độ phù hợp
	var prof := _get_profile()
	var char_level: int = prof.level if prof else 1
	var entry := join_entry(room)
	var map_level: int = int(entry.get("level", 10))
	var room_tier: int = int(room.get("tier", 0))
	if room_tier == 0:
		room_tier = MapCatalog.tier_of_level(map_level)

	var min_lvl := MapCatalog.min_level_for_tier(room_tier)
	var max_lvl := room_tier * 10 + 9

	if char_level < min_lvl:
		return tr("Chưa đủ cấp độ để vào phòng này (Yêu cầu cấp %d - %d).") % [min_lvl, max_lvl]
	if char_level > max_lvl:
		return tr("Phòng %dx chỉ dành cho người chơi dưới %dx (Cấp của bạn: %d).") % [room_tier, room_tier, char_level]

	return ""

## Lý do không vào được phòng ("" = vào được): đã đóng / đủ người / máy chưa có map.
static func join_problem(room: Dictionary, id: String) -> String:
	if room.is_empty():
		return "Không có phòng #%s (phòng đã đóng hoặc sai ID)." % id
	if int(room.get("members", 0)) >= int(room.get("max", FieldServer.MAX_MEMBERS)):
		return "Phòng #%s đã đủ người." % id
	var entry := join_entry(room)
	if entry.is_empty() or not MapCatalog.is_playable(entry):
		return "Máy bạn chưa có bản đồ của phòng #%s." % id
	return ""

## Vào 1 phòng của danh sách /v1/field (nhập ID hoặc bấm Vào ở "Danh sách phòng"): phòng có 🔒 thì hỏi mật khẩu trước và kiểm
## ngay qua /v1/field/check — sai thì báo trong hộp nhập, không nạp map. Field server vẫn kiểm lại khi vào thật (FieldClient).
## via_id = true nếu vào bằng ID (thấy ID ở góc trái); false nếu vào bằng danh sách phòng (ẩn ID ở góc trái).
func _join_room(st: Dictionary, room: Dictionary, via_id: bool = false) -> void:
	var id := str(room.get("id", ""))
	var go := func(password: String) -> void:
		var entry := join_entry(room)
		entry["field"] = {"server": _field_server(st, room), "action": {"op": "join", "room": id, "map_id": int(room["map_id"]),
			"tier": int(room.get("tier", 0)), "password": FieldServer.clean_password(password), "via_id": via_id, "from_room_list": not via_id}}
		_play(entry)
	if bool(room.get("locked", false)):
		SocialWindow.prompt_checked(self, tr("Phòng #%s 🔒") % id, tr("Nhập mật khẩu phòng"),
			func(password: String) -> String: return await _check_room_password(id, password), go, true)
	else:
		go.call("")

## "" = đúng mật khẩu (hoặc server tài khoản cũ chưa có /v1/field/check, mạng lỗi -> để field server tự kiểm); khác = lý do báo ngay.
func _check_room_password(id: String, password: String) -> String:
	var r: Dictionary = await AccountApi.field_check(ServerSelectScreen.selected_server_id, id, FieldServer.clean_password(password))
	if r.ok and r.data is Dictionary:
		return "" if bool(r.data.get("ok", false)) else str(r.data.get("msg", "Sai mật khẩu phòng."))
	if str(r.get("code", "")) == "rate_limited":
		return str(r.get("message", "Thao tác quá nhanh, vui lòng thử lại sau ít phút"))
	return ""

# ---------------------------------------------------------------- Danh sách phòng & popup tạo phòng (Luyện / Tinh anh)

func _setup_rooms_timer() -> void:
	_rooms_timer = Timer.new()
	_rooms_timer.wait_time = ROOMS_POLL
	_rooms_timer.timeout.connect(func() -> void:
		if _rooms_box != null and is_instance_valid(_rooms_box) and is_visible_in_tree():
			_refresh_rooms())
	add_child(_rooms_timer)
	_rooms_timer.autostart = true

func _popup_list_size() -> Vector2:
	if SocialWindow.portrait_on():
		return Vector2(SocialWindow.PORTRAIT_W - 44.0 - _tier_w() - 10.0, 760.0)
	return Vector2(960.0, 500.0)

func _close_create_popup() -> void:
	if _create_popup != null and is_instance_valid(_create_popup):
		var popup := _create_popup
		_create_popup = null
		popup.remove_from_group("social_windows")
		popup.kind = &""
		popup.close_requested.emit()

## Mở popup bản đồ + danh sách mốc cấp (giống tab Bản đồ cũ) để chọn bản đồ tạo phòng mới.
func _open_create_room_popup(hell: bool) -> void:
	_close_create_popup()
	var popup_w: float = SocialWindow.PORTRAIT_W if SocialWindow.portrait_on() else 1120.0
	var popup_title: String = "%s — %s" % [tr("Tạo phòng"), tr("Tinh anh") if hell else tr("Luyện")]
	var popup_sub: String = tr("Chọn mốc cấp, số sao và bản đồ bên dưới để tạo phòng Tinh anh") if hell else tr("Chọn mốc cấp và bản đồ bên dưới để tạo phòng luyện công")
	var dlg := SocialWindow.new(popup_title, popup_sub, popup_w)
	dlg.name = "CreateRoomPopup"
	dlg.custom_minimum_size = Vector2(popup_w, 860.0 if SocialWindow.portrait_on() else 610.0)

	var container := HBoxContainer.new()
	container.name = "PopupMapContent"
	container.add_theme_constant_override("separation", 10)
	container.custom_minimum_size.y = _popup_list_size().y
	container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dlg.body.add_child(container)

	_tier_buttons.clear()
	_hell_tier_buttons.clear()
	_map_list_scroll = null
	_hell_list_scroll = null

	if hell:
		_build_hell(container)
	else:
		_build_normal(container)

	_create_popup = dlg
	dlg.close_requested.connect(func() -> void:
		if _create_popup == dlg:
			_create_popup = null
			_tier_buttons.clear()
			_hell_tier_buttons.clear()
			_map_list_scroll = null
			_hell_list_scroll = null
	)
	SocialWindow.present(self, dlg, &"map_create_room", true)

## Danh sách phòng đang chơi của tab Luyện (hell = false) hoặc Tinh anh (hell = true).
func _build_rooms(hell: bool) -> void:
	_rooms_hell = hell
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 6)
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_child(page)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	page.add_child(top)
	_rooms_msg = SocialUi.label(tr("Đang tải danh sách phòng…"), SocialUi.MUTED, 13)
	_rooms_msg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rooms_msg.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	top.add_child(_rooms_msg)
	var create_btn := SocialUi.stone_button("➕ " + tr("Tạo phòng"), Vector2(150, 36))
	create_btn.name = "CreateRoomButton"
	create_btn.tooltip_text = tr("Mở danh sách bản đồ để tạo phòng mới")
	create_btn.pressed.connect(_open_create_room_popup.bind(hell))
	top.add_child(create_btn)
	var refresh := SocialUi.small_button(tr("Làm mới"))
	refresh.custom_minimum_size.y = 36
	refresh.pressed.connect(_refresh_rooms)
	top.add_child(refresh)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	var head_pad := MarginContainer.new()   ## lề ngang = lề trong thẻ của từng dòng để cột tiêu đề thẳng hàng
	head_pad.add_theme_constant_override("margin_left", 10)
	head_pad.add_child(head)
	page.add_child(head_pad)
	var titles := [tr("Bản đồ"), tr("Cấp map"), tr("Số người"), tr("Khoá")]
	for k in titles.size():
		var l := SocialUi.label(titles[k], SocialUi.LABEL_BLUE, 14, HORIZONTAL_ALIGNMENT_LEFT if k == 0 else HORIZONTAL_ALIGNMENT_CENTER)
		l.custom_minimum_size.x = ROOM_COLS[k]
		head.add_child(l)
	page.add_child(SocialUi.divider())

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(LIST_SIZE.x, LIST_SIZE.y - 110)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)
	_rooms_box = VBoxContainer.new()
	_rooms_box.add_theme_constant_override("separation", 6)
	_rooms_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_rooms_box)
	TouchScrollHelperScript.attach(scroll, scroll)
	_refresh_rooms()

## Phòng hiện ở danh sách của tab: chỉ phòng train Vượt Ải (không Tổng Đà / Săn Boss), đúng loại Thường / Tinh anh; xếp theo cấp map.
static func rooms_for_tab(rooms: Array, hell: bool) -> Array:
	var out := []
	for r in rooms:
		if r is Dictionary and str(r.get("kind", "")) == "" and (int(r.get("tier", 0)) != 0) == hell:
			out.append(r)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var la := int(join_entry(a).get("level", 0))
		var lb := int(join_entry(b).get("level", 0))
		return la < lb if la != lb else str(a.get("id", "")) < str(b.get("id", "")))
	return out

## Chữ cột "Cấp map": Luyện = nhóm 1x..12x + cấp quái; Tinh anh = nhóm + số sao.
static func room_level_text(room: Dictionary) -> String:
	var tier := int(room.get("tier", 0))
	if tier != 0:
		return "%dx  %s" % [tier, "★".repeat(clampi(int(room.get("stars", 1)), 1, MapCatalog.HELL_MAX_STARS))]
	var level := int(join_entry(room).get("level", 0))
	return "%dx  ·  Lv%d" % [MapCatalog.tier_of_level(level), level]

func _refresh_rooms() -> void:
	if _rooms_loading or _rooms_box == null or not is_instance_valid(_rooms_box):
		return
	var box := _rooms_box
	var hell := _rooms_hell
	_rooms_loading = true
	var st := await _fetch_field()
	_rooms_loading = false
	if not is_instance_valid(box) or box != _rooms_box or not box.is_inside_tree():
		return
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()
	if st.is_empty():
		_rooms_msg.text = tr("Máy chủ phòng train chung chưa mở.")
		return
	var rooms := rooms_for_tab(st.get("rooms", []), hell)
	if rooms.is_empty():
		_rooms_msg.text = tr("Chưa có phòng nào — bấm Tạo phòng để mở phòng mới.")
	else:
		_rooms_msg.text = tr("%d phòng đang chơi") % rooms.size()
	for r in rooms:
		box.add_child(_room_row(st, r))

## 1 dòng danh sách phòng: tên map (di chuột xem chủ phòng) · cấp map · số người · 🔒 · nút Vào (ẩn ID phòng).
func _room_row(st: Dictionary, room: Dictionary) -> Control:
	var card := GameUi.panel(GameUi.PANEL)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	card.add_child(row)
	var id := str(room.get("id", ""))
	var entry := join_entry(room)
	var members := int(room.get("members", 0))
	var cap := int(room.get("max", FieldServer.MAX_MEMBERS))
	var locked := bool(room.get("locked", false))
	var cells := [
		[str(entry.get("name", "#%d" % int(room.get("map_id", 0)))), SocialUi.TEXT, HORIZONTAL_ALIGNMENT_LEFT],
		[room_level_text(room), HELL_TEXT if int(room.get("tier", 0)) != 0 else SocialUi.LABEL_BLUE, HORIZONTAL_ALIGNMENT_CENTER],
		["%d/%d" % [members, cap], SocialUi.MUTED if members >= cap else SocialUi.TEXT, HORIZONTAL_ALIGNMENT_CENTER],
		["🔒" if locked else "", SocialUi.TITLE, HORIZONTAL_ALIGNMENT_CENTER],
	]
	for k in cells.size():
		var l := SocialUi.label(cells[k][0], cells[k][1], 15, cells[k][2])
		l.custom_minimum_size.x = ROOM_COLS[k]
		l.clip_text = true
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(l)
	var name_label := row.get_child(0) as Label
	name_label.tooltip_text = tr("Chủ phòng: %s") % str(room.get("host", "?"))
	name_label.mouse_filter = Control.MOUSE_FILTER_STOP
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	var go := SocialUi.stone_button(tr("Vào"), Vector2(120, 36))
	var problem := join_problem(room, id)
	if problem == "":
		problem = check_list_join_requirements(room)
	if problem != "":
		go.tooltip_text = problem
	go.pressed.connect(func() -> void:
		var err := join_problem(room, id)
		if err == "":
			err = check_list_join_requirements(room)
		if err != "":
			_show_room_block_notice(go, err)
			return
		_join_room(st, room, false)
	)
	row.add_child(go)
	return card

func _show_room_block_notice(anchor: Control, msg: String) -> void:
	if _room_notice != null and is_instance_valid(_room_notice):
		_room_notice.queue_free()
		_room_notice = null
	var panel := PanelContainer.new()
	panel.top_level = true
	panel.z_index = 100
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.theme_type_variation = &"TooltipPanel"
	var lbl := Label.new()
	lbl.theme_type_variation = &"TooltipLabel"
	lbl.text = msg
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(lbl)
	add_child(panel)
	_room_notice = panel
	_room_notice_seq += 1
	var seq := _room_notice_seq
	var sz := panel.get_combined_minimum_size()
	var vp := get_viewport_rect().size
	if sz.x > vp.x - 24.0:
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.custom_minimum_size.x = vp.x - 48.0
		sz = panel.get_combined_minimum_size()
	var r := anchor.get_global_rect()
	var x := clampf(r.end.x - sz.x, 12.0, maxf(12.0, vp.x - sz.x - 12.0))
	var y := r.end.y + 6.0
	if y + sz.y > vp.y - 12.0:
		y = maxf(12.0, r.position.y - sz.y - 6.0)
	panel.global_position = Vector2(x, y)
	get_tree().create_timer(4.0).timeout.connect(func() -> void:
		if _room_notice_seq == seq and is_instance_valid(panel):
			panel.queue_free()
			if _room_notice == panel:
				_room_notice = null
	)

## Mục map (GameManager.field_map) của 1 phòng trong danh sách /v1/field: map Thường, hoặc map Địa Ngục đúng nhóm + số sao. {} = không có.
static func join_entry(room: Dictionary) -> Dictionary:
	var tier := int(room.get("tier", 0))
	var m := FieldServer.map_entry(int(room.get("map_id", 0)), tier)
	if m.is_empty():
		return {}
	return MapCatalog.hell_entry(m, int(room.get("stars", 1))) if tier != 0 else m.duplicate(true)

func _play(m: Dictionary) -> void:
	_close_create_popup()
	_close_ai_info_popup()
	close_requested.emit()
	var tm_intro: Node = get_node_or_null("/root/TutorialManager")
	if tm_intro and tm_intro.has_method("is_in_intro_flow") and tm_intro.is_in_intro_flow():
		tm_intro.advance_to_field_step()
	if _on_play.is_valid():
		_on_play.call(m)

# ---------------------------------------------------------------- tab Boss (Đại Hoàng Kim & Tiểu Hoàng Kim)

const BOSS_LIST := [
	# --- Thập Đại Boss Hoàng Kim Môn Phái ---
	{"name": "Huyền Giác Đại Sư", "id": 740, "res": "boss003", "series": "Kim", "series_idx": 0, "sect": "Thiếu Lâm", "level": 95, "map_id": 320, "map_name": "Chân Núi Trường Bạch", "type": "gold"},
	{"name": "Cổ Bách", "id": 566, "res": "boss018", "series": "Kim", "series_idx": 0, "sect": "Thiên Vương", "level": 95, "map_id": 123, "map_name": "Lão Hổ Động", "type": "gold", "spawn_coord": [209, 203]},
	{"name": "Đường Bất Nhiễm", "id": 741, "res": "boss019", "series": "Mộc", "series_idx": 1, "sect": "Đường Môn", "level": 95, "map_id": 319, "map_name": "Lâm Du Quan", "type": "gold"},
	{"name": "Bạch Doanh Doanh", "id": 742, "res": "boss007", "series": "Mộc", "series_idx": 1, "sect": "Đường Môn", "level": 95, "map_id": 224, "map_name": "Sa Mạc Địa Biểu", "type": "gold"},
	{"name": "Lam Y Y", "id": 582, "res": "boss008", "series": "Mộc", "series_idx": 1, "sect": "Ngũ Độc", "level": 95, "map_id": 75, "map_name": "Xi Vưu Động", "type": "gold"},
	{"name": "Thanh Tiếu Sư Thái", "id": 743, "res": "boss004", "series": "Thủy", "series_idx": 2, "sect": "Nga Mi", "level": 95, "map_id": 321, "map_name": "Trường Bạch Sơn Nam", "type": "gold"},
	{"name": "Hà Linh Phiêu", "id": 568, "res": "boss002", "series": "Thủy", "series_idx": 2, "sect": "Nga Mi", "level": 95, "map_id": 322, "map_name": "Trường Bạch Sơn Bắc", "type": "gold"},
	{"name": "Chung Linh Tú", "id": 567, "res": "boss005", "series": "Thủy", "series_idx": 2, "sect": "Thúy Yên", "level": 95, "map_id": 93, "map_name": "Tiến Cúc Động", "type": "gold"},
	{"name": "Yên Hiểu Trái", "id": 744, "res": "boss023", "series": "Thủy", "series_idx": 2, "sect": "Thúy Yên", "level": 95, "map_id": 337, "map_name": "Thuyền Phong Lăng Độ", "type": "gold"},
	{"name": "Mạnh Thương Lương", "id": 583, "res": "boss012", "series": "Hỏa", "series_idx": 3, "sect": "Cái Bang", "level": 95, "map_id": 225, "map_name": "Sa Mạc Sơn Động 1", "type": "gold"},
	{"name": "Hà Nhân Ngã", "id": 745, "res": "boss013", "series": "Hỏa", "series_idx": 3, "sect": "Cái Bang", "level": 95, "map_id": 226, "map_name": "Sa Mạc Sơn Động 2", "type": "gold"},
	{"name": "Gia Luật Tị Ly", "id": 563, "res": "boss011", "series": "Hỏa", "series_idx": 3, "sect": "Thiên Nhẫn", "level": 95, "map_id": 227, "map_name": "Sa Mạc Sơn Động 3", "type": "gold"},
	{"name": "Hoàn Nhan Tuyết Y", "id": 564, "res": "boss014", "series": "Hỏa", "series_idx": 3, "sect": "Thiên Nhẫn", "level": 95, "map_id": 340, "map_name": "Mạc Cao Quật", "type": "gold"},
	{"name": "Đoan Mộc Duệ", "id": 565, "res": "boss015", "series": "Hỏa", "series_idx": 3, "sect": "Thiên Nhẫn", "level": 95, "map_id": 124, "map_name": "Hiên Viên Động", "type": "gold"},
	{"name": "Đạo Thanh Chân Nhân", "id": 562, "res": "boss001", "series": "Thổ", "series_idx": 4, "sect": "Võ Đang", "level": 95, "map_id": 321, "map_name": "Trường Bạch Sơn Nam", "type": "gold"},
	{"name": "Sơn Tư Nam", "id": 746, "res": "boss022", "series": "Thổ", "series_idx": 4, "sect": "Côn Lôn", "level": 95, "map_id": 322, "map_name": "Trường Bạch Sơn Bắc", "type": "gold"},
	{"name": "Tuyền Cơ Tử", "id": 747, "res": "boss017", "series": "Thổ", "series_idx": 4, "sect": "Côn Lôn", "level": 95, "map_id": 340, "map_name": "Mạc Cao Quật", "type": "gold"},
	# --- Tiểu Hoàng Kim Boss (bosstieuhk.lua) ---
	{"name": "Diệu Như", "id": 513, "res": "enemy056", "series": "Thủy", "series_idx": 2, "sect": "Nga Mi", "level": 100, "map_id": 162, "map_name": "Đại Lý Phủ", "type": "small_gold"},
	{"name": "Liễu Thanh Thanh", "id": 523, "res": "enemy173", "series": "Mộc", "series_idx": 1, "sect": "Thúy Yên", "level": 100, "map_id": 11, "map_name": "Thành Đô", "type": "small_gold"},
	{"name": "Trương Tông Chính", "id": 511, "res": "enemy003", "series": "Thổ", "series_idx": 4, "sect": "Côn Lôn", "level": 100, "map_id": 9, "map_name": "Trường Giang Đầu Nguồn", "type": "small_gold"},
	# --- Tuyệt Đỉnh Trấn Ải Boss ---
	{"name": "Độc Cô Cầu Kiếm", "id": 1038, "res": "boss015", "series": "Kim", "series_idx": 0, "sect": "Vượt Ải", "level": 100, "map_id": 480, "map_name": "Thách Thức Ải 28", "type": "challenge"}
]

const SERIES_COLORS := {
	"Kim": Color(1.0, 0.85, 0.25),
	"Mộc": Color(0.35, 0.85, 0.35),
	"Thủy": Color(0.35, 0.70, 1.0),
	"Hỏa": Color(1.0, 0.35, 0.25),
	"Thổ": Color(0.85, 0.65, 0.40)
}

func _build_boss() -> void:
	_boss_card_views.clear()

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = LIST_SIZE
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_child(scroll)

	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 10)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	TouchScrollHelperScript.attach(scroll, scroll)

	# Banner giới thiệu Boss Hoàng Kim & PK tự do
	var banner := PanelContainer.new()
	var b_style := GameUi.box(Color(0.12, 0.08, 0.02), Color(0.95, 0.75, 0.2), 8, 2, 8)
	b_style.shadow_color = Color(0.9, 0.7, 0.1, 0.3)
	b_style.shadow_size = 6
	banner.add_theme_stylebox_override("panel", b_style)
	var b_vbox := VBoxContainer.new()
	b_vbox.add_theme_constant_override("separation", 4)
	banner.add_child(b_vbox)
	b_vbox.add_child(SocialUi.label(tr("Thập Đại Boss Hoàng Kim & Tiểu Boss Võ Lâm"), SocialUi.TITLE, 18, HORIZONTAL_ALIGNMENT_CENTER))
	var b_sub := SocialUi.label(tr("Lịch chuẩn VLTK: Đại Boss (12:00, 19:30, 23:00) · Tiểu Boss (09:10, 17:10, 21:10, 23:10) · Đến giờ tự do bật PK tranh đoạt!"), Color(1.0, 0.85, 0.35), 12, HORIZONTAL_ALIGNMENT_CENTER)
	b_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b_vbox.add_child(b_sub)
	list.add_child(banner)

	var grid := _card_grid()
	list.add_child(grid)
	for boss in BOSS_LIST:
		grid.add_child(_boss_card(boss))

	if _boss_timer == null or not is_instance_valid(_boss_timer):
		_boss_timer = Timer.new()
		_boss_timer.wait_time = 1.0
		_boss_timer.autostart = true
		_boss_timer.timeout.connect(_tick_boss_timers)
		add_child(_boss_timer)
	_tick_boss_timers()

func _boss_card(boss: Dictionary) -> Control:
	var map_id: int = int(boss["map_id"])
	var map_entry_dict := {}
	for m in MapCatalog.all():
		if int(m["id"]) == map_id:
			map_entry_dict = m
			break

	var playable := not map_entry_dict.is_empty() and MapCatalog.is_playable(map_entry_dict)

	var card := _card_shell(map_entry_dict, CARD_IMG_H + 112.0)
	var s_col: Color = SERIES_COLORS.get(str(boss.get("series", "Kim")), Color.GOLD)

	# Hình boss đè góc dưới phải ảnh bản đồ
	var thumb_box := PanelContainer.new()
	thumb_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	thumb_box.add_theme_stylebox_override("panel", GameUi.box(Color(0.06, 0.08, 0.09), s_col, 6, 2, 2))
	var tex_rect := TextureRect.new()
	tex_rect.custom_minimum_size = Vector2(60, 60)
	tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex_rect.texture = MonsterData.thumb(str(boss.get("res", "boss001")))
	thumb_box.add_child(tex_rect)
	(card.get_meta("img") as Control).add_child(thumb_box)
	thumb_box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 2)
	thumb_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	thumb_box.grow_vertical = Control.GROW_DIRECTION_BEGIN

	_card_label(card, tr(str(boss["name"])), Color(1.0, 0.9, 0.6), 14)
	_card_label(card, tr("Hệ %s · %s") % [tr(str(boss["series"])), tr(str(boss["sect"]))], s_col, 12)
	_card_label(card, "%s · %s" % [tr("Cấp %d") % int(boss["level"]), tr(str(boss["map_name"]))], SocialUi.LABEL_BLUE, 12)
	# Nhãn đếm ngược thời gian xuất hiện
	var timing_lbl := _card_label(card, "", Color(1.0, 0.75, 0.3), 11)
	timing_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	timing_lbl.clip_text = false
	timing_lbl.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	timing_lbl.custom_minimum_size.y = 32

	var drop_text := ""
	match str(boss.get("type", "gold")):
		"gold":
			drop_text = tr("Vật phẩm rơi: Trang bị Hoàng Kim Môn Phái, Định Quốc, An Bang, Thủy Tinh, Tinh Hồng Bảo Thạch")
		"small_gold":
			drop_text = tr("Vật phẩm rơi: Thủy Tinh (Lam/Tử/Lục), Tinh Hồng Bảo Thạch, Tiên Thảo Lộ, Bí Kíp Môn Phái")
		"challenge":
			drop_text = tr("Vật phẩm rơi: Sát Thủ Bí Bảo, Huyết Lệ Chi Thư, Rương Vượt Ải Cực Phẩm, Exp")
		_:
			drop_text = tr("Vật phẩm rơi: Huyền Tinh, Thủy Tinh, Mật Tịch, Tẩy Tủy Kinh, Bí Kíp 90, Trang bị cực phẩm")
	card.tooltip_text = drop_text

	if playable:
		card.pressed.connect(func() -> void:
			var entry := map_entry_dict.duplicate()
			entry["boss"] = {
				"id": int(boss.get("id", 740)),
				"name": str(boss["name"]),
				"res": str(boss["res"]),
				"sect": str(boss["sect"]),
				"series": int(boss.get("series_idx", 0)),
				"level": int(boss["level"]),
				"type": str(boss.get("type", "gold")),
				"is_gold": true,
			}
			if boss.has("spawn_coord"):
				entry["boss"]["spawn_coord"] = boss["spawn_coord"]
			_enter_boss_field(entry, boss)
		)
	else:
		timing_lbl.text = tr("Chưa mở")
		card.tooltip_text = tr("Bản đồ %s chưa sẵn sàng") % tr(str(boss["map_name"]))
		_card_lock(card, true)

	_boss_card_views.append({
		"card": card,
		"badge": timing_lbl,
		"play": card,
		"boss": boss,
		"playable": playable
	})

	return card

func _tick_boss_timers() -> void:
	if not is_inside_tree() or get_current_tab_name() != "Boss" or GameModeManager.is_offline():
		return
	for item in _boss_card_views:
		if not item["playable"]:
			continue
		var boss: Dictionary = item["boss"]
		var timing := compute_boss_timing(boss)
		var badge: Label = item["badge"]
		var card: Button = item["play"]
		var open: bool = timing.is_open or not _online() or AccountApi.is_gm()

		if timing.is_open:
			badge.text = timing.status_text
			badge.add_theme_color_override("font_color", Color(0.25, 0.95, 0.45))
		elif open:
			badge.text = tr("⏱ Lịch: %s (Có thể test)") % timing.next_time
			badge.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
		else:
			badge.text = timing.status_text
			badge.add_theme_color_override("font_color", Color(1.0, 0.75, 0.3))
		_card_lock(card, not open)

func _enter_boss_field(m: Dictionary, boss: Dictionary) -> void:
	if not _online():
		_play(m)
		return
	var st := await _fetch_field()
	if not is_inside_tree():
		return
	if st.is_empty():
		_play(m)
		return
	var e := m.duplicate(true)
	e["field"] = {
		"server": _field_server(st),
		"action": {
			"op": "boss",
			"boss_id": int(boss.get("id", 740)),
			"map_id": int(boss.get("map_id", 0)),
			"boss_name": str(boss.get("name", "Boss Hoàng Kim"))
		}
	}
	if boss.has("spawn_coord"):
		e["field"]["action"]["spawn_coord"] = boss["spawn_coord"]
	_play(e)

static func boss_spawn_schedule(boss: Dictionary) -> Dictionary:
	if boss.has("times") and boss["times"] is Array:
		return {
			"times": boss["times"],
			"duration_mins": int(boss.get("duration_mins", 45))
		}
	var btype: String = str(boss.get("type", "gold"))
	if btype == "challenge":
		return {
			"times": ["00:00", "01:00", "02:00", "03:00", "04:00", "05:00", "06:00", "07:00", "08:00", "09:00", "10:00", "11:00", "12:00", "13:00", "14:00", "15:00", "16:00", "17:00", "18:00", "19:00", "20:00", "21:00", "22:00", "23:00"],
			"duration_mins": 35
		}
	if btype == "small_gold":
		# Chuẩn bosstieuhk.lua & callboss_incity.lua: 09h10, 17h10, 21h10, 23h10
		return {
			"times": ["09:10", "17:10", "21:10", "23:10"],
			"duration_mins": 35
		}
	# Thập Đại Boss Hoàng Kim (chuẩn VLTK & bossdown.lua: 12h00 trưa, 19h30 tối, 23h00 đêm)
	return {
		"times": ["12:00", "19:30", "23:00"],
		"duration_mins": 45
	}

static func compute_boss_timing(boss: Dictionary) -> Dictionary:
	var sched := boss_spawn_schedule(boss)
	var dt := Time.get_time_dict_from_system()
	var now_sec: int = int(dt.hour) * 3600 + int(dt.minute) * 60 + int(dt.second)
	var duration_sec: int = int(sched.get("duration_mins", 30)) * 60
	var times: Array = sched.get("times", [])

	for t_str in times:
		var parts := str(t_str).split(":")
		if parts.size() < 2:
			continue
		var start_sec := int(parts[0]) * 3600 + int(parts[1]) * 60
		var end_sec := start_sec + duration_sec
		if now_sec >= start_sec and now_sec < end_sec:
			var remaining := end_sec - now_sec
			return {
				"is_open": true,
				"remaining_sec": remaining,
				"status_text": TranslationServer.translate("🟢 ĐANG XUẤT HIỆN (Còn %02d:%02d)") % [remaining / 60, remaining % 60],
				"next_time": t_str
			}

	var min_diff := 999999
	var next_t_str := ""
	for t_str in times:
		var parts := str(t_str).split(":")
		if parts.size() < 2:
			continue
		var start_sec := int(parts[0]) * 3600 + int(parts[1]) * 60
		var diff := start_sec - now_sec
		if diff < 0:
			diff += 86400
		if diff < min_diff:
			min_diff = diff
			next_t_str = t_str

	return {
		"is_open": false,
		"diff_sec": min_diff,
		"status_text": TranslationServer.translate("⏳ Sắp xuất hiện: %s (Còn %02d:%02d)") % [next_t_str, min_diff / 60, min_diff % 60],
		"next_time": next_t_str
	}

static func _load_thumb(path: String) -> Texture2D:
	if FileAccess.file_exists(path):
		var img := Image.new()
		if img.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) == OK:
			return ImageTexture.create_from_image(img)
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is Texture2D:
			return res
	return null
