extends SocialWindow
class_name GmControlWindow

const AuraDatabase = preload("res://systems/auras/aura_database.gd")

## TRUNG TÂM ĐIỀU HÀNH GAME MASTER (GM CONTROL CENTER)
## Giao diện trực quan tích hợp toàn diện các công cụ hỗ trợ GM quản lý thế giới, người chơi, boss, cấp phát vật phẩm.

enum Tab { SELF, PLAYER, DISPENSER, ITEM_CREATOR, BOSS, POSSESS, AUDIT, AURA, EVENTS, WORLD }
const TAB_NAMES := [
	"1. Bản Thân",
	"2. Người Chơi",
	"3. Cấp Tiền Tệ",
	"4. Tạo Đồ TEST",
	"5. Boss & Rớt Đồ",
	"6. Xem Tài Khoản",
	"7. Nhật Ký GM",
	"8. Hào Quang Aura",
	"9. Sự Kiện Năm",
	"10. Trời & Mùa"
]

var _current_tab: int = Tab.SELF
var _tab_bar: HBoxContainer
var _content_area: VBoxContainer
var _status_footer: HFlowContainer
var _selected_player: Dictionary = {}
## ID đã nhập ở tab Xem Tài Khoản (giữ lại khi vẽ lại tab)
var _possess_target_id: String = ""
var _dispenser_res_label: Label = null
var _aura_filter_category: String = "Tất Cả"
var _aura_search_keyword: String = ""
## Tab Người Chơi: ô tìm, danh sách, nhãn + lưới nút của mục tiêu; danh sách server trả gần nhất (online).
var _player_query: String = ""
var _player_filter := "all"   ## online: "all" | "online" | "offline"
var _player_list_box: VBoxContainer = null
var _target_label: Label = null
var _actions_grid: GridContainer = null
var _server_players: Array[Dictionary] = []
var _find_seq := 0        ## số lần hỏi server (gm_find)
var _find_answered := 0   ## lần hỏi gần nhất đã có trả lời

static func open(host: Node) -> SocialWindow:
	if not AccountApi.has_gm_permission():
		return null
	var script: GDScript = load("res://ui/gm/gm_control_window.gd")
	var win = script.new()
	return SocialWindow.present(host, win, &"gm_control")

func _init() -> void:
	super._init("★ TRUNG TÂM ĐIỀU HÀNH GAME MASTER ★", "", 960.0)
	custom_minimum_size = Vector2(960, 560)

	var solid_box := WuxiaStyle.create_panel_box()
	solid_box.bg_color = Color(0.015, 0.05, 0.06, 1.0)
	add_theme_stylebox_override("panel", solid_box)

	if header_panel:
		var h_box := header_panel.get_node_or_null("HBoxContainer") as HBoxContainer
		if h_box:
			var sub_bar := SocialUi.label("Bảng công cụ quản trị & can thiệp máy chủ", SocialUi.MUTED, 11)
			sub_bar.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			h_box.add_child(sub_bar)
			h_box.move_child(sub_bar, 1)

	## Khởi tạo danh mục tab
	_tab_bar = HBoxContainer.new()
	_tab_bar.add_theme_constant_override("separation", 4)
	_tab_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(_tab_bar)

	for i in TAB_NAMES.size():
		var btn := GameUi.button(TAB_NAMES[i], GameUi.TAB)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 34)
		btn.add_theme_font_size_override("font_size", 12)
		btn.pressed.connect(func() -> void:
			_current_tab = i
			_render_tab())
		_tab_bar.add_child(btn)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, 370)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)

	_content_area = VBoxContainer.new()
	_content_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_area.add_theme_constant_override("separation", 10)
	scroll.add_child(_content_area)

	## Footer thanh trạng thái nhanh
	_status_footer = HFlowContainer.new()
	_status_footer.add_theme_constant_override("h_separation", 14)
	_status_footer.add_theme_constant_override("v_separation", 4)
	_status_footer.alignment = FlowContainer.ALIGNMENT_CENTER
	_status_footer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(_status_footer)

	var bot_bar := HBoxContainer.new()
	bot_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	var close_btn := SocialUi.stone_button("Đóng Bảng GM", Vector2(160, 32))
	close_btn.pressed.connect(func() -> void: close_requested.emit())
	bot_bar.add_child(close_btn)
	body.add_child(bot_bar)

	NetClient.world_env_changed.connect(func() -> void:
		if _current_tab == Tab.WORLD and is_inside_tree():
			_render_tab())
	NetClient.event_times_changed.connect(func() -> void:
		if _current_tab == Tab.EVENTS and is_inside_tree():
			_render_tab())
	NetClient.gm_message.connect(_on_gm_message)
	if GmManager != null:
		if GmManager.has_signal("gm_state_changed"):
			GmManager.connect("gm_state_changed", _refresh_footer)
		if GmManager.has_signal("possession_changed"):
			GmManager.connect("possession_changed", func(_p: bool, _t: String) -> void: _refresh_footer())
		if GmManager.has_signal("profile_modified"):
			GmManager.connect("profile_modified", _on_gm_profile_modified)

func _on_gm_profile_modified(_p: PlayerProfile) -> void:
	_refresh_footer()
	if _current_tab == Tab.DISPENSER:
		_update_dispenser_summary()
	elif _current_tab == Tab.PLAYER or _current_tab == Tab.SELF:
		_render_tab()

func _ready() -> void:
	super._ready()
	_selected_player = _get_default_player()
	_refresh_footer()
	_render_tab()
	await get_tree().process_frame
	if not is_inside_tree() or is_docked:
		return
	size = Vector2(960, 560)
	var screen := get_viewport_rect().size
	position = ((screen - size) * 0.5).round()
	_clamp_to_screen()

func _get_default_player() -> Dictionary:
	var list := GmManager.get_player_list()
	return list[0] if not list.is_empty() else {}

## Tab Cấp Tiền Tệ / Tạo Đồ chỉ cấp được vào hồ sơ có trên máy (bản thân). Chọn người chơi khác (online / giả lập) thì
## quà vẫn vào BẢN THÂN — ghi rõ tên thật nhận quà thay vì tên người đang chọn.
func _gift_target_name() -> String:
	if _selected_player.get("profile") is PlayerProfile:
		return str(_selected_player.get("name", "Bản Thân"))
	var me := GameManager.local_profile
	return "Bản Thân (%s)" % (me.display_name if me else "GM")

func _add_gift_target_warning(box: Control) -> void:
	if _selected_player.is_empty() or _selected_player.get("profile") is PlayerProfile:
		return
	box.add_child(SocialUi.label("⚠ Đang chọn %s — tab này chỉ cấp được cho bản thân GM. Với người chơi khác hãy dùng các nút ở tab Người Chơi." % _selected_player.get("name", "người chơi khác"), SocialUi.LABEL_RED, 12))

func _selected_profile() -> PlayerProfile:
	if _selected_player.get("profile"):
		return _selected_player["profile"]
	return GameManager.local_profile

func _refresh_footer() -> void:
	for c in _status_footer.get_children():
		c.queue_free()

	var inv_lbl := SocialUi.label("Tàng hình: %s" % ("BẬT" if GmManager.is_invisible else "TẮT"),
		SocialUi.LABEL_GREEN if GmManager.is_invisible else SocialUi.MUTED, 12)
	var god_lbl := SocialUi.label("Bất tử: %s" % ("BẬT" if GmManager.is_god_mode else "TẮT"),
		SocialUi.LABEL_GREEN if GmManager.is_god_mode else SocialUi.MUTED, 12)
	var halo_lbl := SocialUi.label("Vòng sáng: %s" % ("BẬT" if GmManager.is_gm_halo else "TẮT"),
		SocialUi.LABEL_GREEN if GmManager.is_gm_halo else SocialUi.MUTED, 12)
	var spd_lbl := SocialUi.label("Tốc độ: %.1fx" % GmManager.speed_mult, SocialUi.LABEL_BLUE, 12)
	var boss_lbl := SocialUi.label("Máu Boss: %.1fx | Rớt đồ: %.1fx" % [GmManager.boss_hp_mult, GmManager.boss_drop_mult], SocialUi.TEXT, 12)

	_status_footer.add_child(inv_lbl)
	_status_footer.add_child(god_lbl)
	_status_footer.add_child(halo_lbl)
	_status_footer.add_child(spd_lbl)
	_status_footer.add_child(boss_lbl)

	if GmManager.is_possessing:
		var pos_lbl := SocialUi.label("★ ĐANG CHIẾM QUYỀN: %s" % GmManager.possessed_profile.display_name, SocialUi.LABEL_RED, 12)
		_status_footer.add_child(pos_lbl)

func _render_tab() -> void:
	for i in _tab_bar.get_child_count():
		var b := _tab_bar.get_child(i) as Button
		GameUi.set_active(b, i == _current_tab)

	for c in _content_area.get_children():
		c.queue_free()

	match _current_tab:
		Tab.SELF:
			_build_self_tab()
		Tab.PLAYER:
			_build_player_tab()
		Tab.DISPENSER:
			_build_dispenser_tab()
		Tab.ITEM_CREATOR:
			_build_item_creator_tab()
		Tab.BOSS:
			_build_boss_tab()
		Tab.POSSESS:
			_build_possess_tab()
		Tab.AUDIT:
			_build_audit_tab()
		Tab.AURA:
			_build_aura_tab()
		Tab.EVENTS:
			_build_events_tab()
		Tab.WORLD:
			_build_world_tab()

# ==============================================================================
# TAB 1: QUẢN TRỊ NGƯỜI CHƠI
# ==============================================================================

func _build_player_tab() -> void:
	var online := GmManager.is_online()
	var info_sec := SocialUi.info_box("🔍 Tìm Kiếm & Lựa Chọn Mục Tiêu" + ("  (toàn máy chủ, cả người offline)" if online else "  (offline: bản thân + người chơi giả lập)"))
	var search_row := HBoxContainer.new()
	search_row.add_theme_constant_override("separation", 8)

	var search_input := SocialUi.line_edit("Nhập ID nhân vật (9 số) hoặc đúng tên...")
	search_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_input.text = _player_query
	search_row.add_child(search_input)

	var search_btn := SocialUi.small_button("Tìm Kiếm")
	var refresh_all_btn := SocialUi.small_button("Hiện Tất Cả")
	search_row.add_child(search_btn)
	search_row.add_child(refresh_all_btn)
	info_sec[1].add_child(search_row)

	if online:
		var filter_row := HBoxContainer.new()
		filter_row.add_theme_constant_override("separation", 8)
		filter_row.add_child(SocialUi.label("Lọc:", SocialUi.GOLD, 13))
		for f in PLAYER_FILTERS:
			var key: String = f[0]
			var fb := GameUi.button(f[1], GameUi.TAB)
			fb.custom_minimum_size = Vector2(100, 30)
			GameUi.set_active(fb, key == _player_filter)
			fb.pressed.connect(func() -> void:
				_player_filter = key
				_player_query = search_input.text.strip_edges()
				_server_players.clear()
				_render_tab())
			filter_row.add_child(fb)
		info_sec[1].add_child(filter_row)

	_player_list_box = VBoxContainer.new()
	_player_list_box.add_theme_constant_override("separation", 4)
	info_sec[1].add_child(_player_list_box)
	_content_area.add_child(info_sec[0])

	var target_sec := SocialUi.info_box("🎯 Thao Tác Với Mục Tiêu Đang Chọn")
	_target_label = SocialUi.label("Chưa chọn mục tiêu", SocialUi.TEXT, 13)
	_target_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_target_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	target_sec[1].add_child(_target_label)

	_actions_grid = GridContainer.new()
	_actions_grid.columns = 4
	_actions_grid.add_theme_constant_override("h_separation", 8)
	_actions_grid.add_theme_constant_override("v_separation", 8)
	_actions_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	target_sec[1].add_child(_actions_grid)
	_content_area.add_child(target_sec[0])

	var mass_sec := SocialUi.info_box("🌍 Dịch Chuyển Hàng Loạt (Sự Kiện)")
	var mass_row := HFlowContainer.new()
	mass_row.add_theme_constant_override("h_separation", 8)
	mass_row.add_theme_constant_override("v_separation", 6)
	mass_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var x_input := GameUi.numeric_line_edit("X")
	var y_input := GameUi.numeric_line_edit("Y")
	var gm_node := GmManager.get_player_node()
	var here: Vector2 = gm_node.global_position if gm_node else Vector2(200, 200)
	x_input.text = str(roundi(here.x))
	y_input.text = str(roundi(here.y))
	x_input.custom_minimum_size.x = 90
	y_input.custom_minimum_size.x = 90
	mass_row.add_child(SocialUi.label("Tọa độ đích (mặc định: chỗ GM đứng):", SocialUi.TEXT, 13))
	mass_row.add_child(x_input)
	mass_row.add_child(y_input)

	var mass_map_btn := SocialUi.small_button("🚀 Dịch Chuyển Cùng Chỗ GM")
	var mass_all_btn := SocialUi.small_button("🌐 Dịch Chuyển TOÀN SERVER")
	mass_row.add_child(mass_map_btn)
	mass_row.add_child(mass_all_btn)
	mass_sec[1].add_child(mass_row)
	_content_area.add_child(mass_sec[0])

	mass_map_btn.pressed.connect(func() -> void:
		var pos := Vector2(float(x_input.text), float(y_input.text))
		GmManager.teleport_all_players(pos, true)
		if not online:
			_show_toast("Offline: chỉ dịch chuyển bản thân tới (%d, %d)" % [pos.x, pos.y])
	)
	mass_all_btn.pressed.connect(func() -> void:
		var pos := Vector2(float(x_input.text), float(y_input.text))
		GmManager.teleport_all_players(pos, false)
		if not online:
			_show_toast("Offline: chỉ dịch chuyển bản thân tới (%d, %d)" % [pos.x, pos.y])
	)

	var do_search := func(q: String) -> void:
		_player_query = q.strip_edges()
		if online:
			_set_player_list_message("Đang tìm trên máy chủ...")
			_server_find_with_timeout()
		else:
			_populate_player_list(GmManager.search_players(_player_query))
	search_btn.pressed.connect(func() -> void: do_search.call(search_input.text))
	search_input.text_submitted.connect(func(t: String) -> void: do_search.call(t))
	refresh_all_btn.pressed.connect(func() -> void:
		search_input.text = ""
		do_search.call("")
	)
	if online and not _server_players.is_empty():
		_populate_player_list(_server_players)   ## vẽ ngay bản vừa có, rồi hỏi lại server
	do_search.call(_player_query)
	_update_target_ui()

const PLAYER_FILTERS := [["all", "Tất cả"], ["online", "Online"], ["offline", "Offline"]]

## offline_checked = máy chủ đã tra cả nhân vật offline.
func _empty_list_text(offline_checked: bool) -> String:
	var what := "nhân vật" if _player_query == "" else "nhân vật \"%s\"" % _player_query
	if not GmManager.is_online():
		return "Không tìm thấy %s." % what
	if _player_filter == "offline":
		return "Không có %s offline trên máy chủ này." % what
	if offline_checked:
		return "Không tìm thấy %s (online lẫn offline) trên máy chủ này." % what
	return "Không tìm thấy %s đang online trên máy chủ này." % what

func _set_player_list_message(text: String) -> void:
	if _player_list_box == null or not is_instance_valid(_player_list_box):
		return
	for c in _player_list_box.get_children():
		c.queue_free()
	_player_list_box.add_child(SocialUi.label(text, SocialUi.MUTED, 12))

func _populate_player_list(items: Array, offline_checked := false) -> void:
	if _player_list_box == null or not is_instance_valid(_player_list_box):
		return
	if items.is_empty():
		_set_player_list_message(_empty_list_text(offline_checked))
		return
	for c in _player_list_box.get_children():
		c.queue_free()
	for p: Dictionary in items:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var is_sel: bool = not _selected_player.is_empty() and str(p.get("id")) == str(_selected_player.get("id"))
		var label_str := "%s  ·  %s (Cấp %d)  ·  ID: %s  ·  %s  ·  %s" % [
			"[Bản Thân]" if p.get("is_self") else ("[Offline]" if p.get("offline", false) else "[Người Chơi]"),
			p.get("name"), int(p.get("level")), p.get("id"), p.get("sect", ""), p.get("map")
		]
		if p.get("muted", false):
			label_str += "  ·  🔇"
		var plabel := SocialUi.label(label_str, SocialUi.LABEL_GREEN if p.get("is_self") else (
			SocialUi.MUTED if p.get("offline", false) else SocialUi.TEXT), 13)
		plabel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		plabel.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var pick_btn := SocialUi.small_button("Chọn" if not is_sel else "✔ Đang Chọn")
		pick_btn.pressed.connect(func() -> void:
			_selected_player = p
			_populate_player_list(items)
			_update_target_ui()
		)
		row.add_child(plabel)
		row.add_child(pick_btn)
		_player_list_box.add_child(row)

## Thao tác lên mục tiêu: online + người khác -> lệnh server (kết quả về _on_gm_message); bản thân / offline -> sửa hồ sơ trên máy.
func _is_remote_target() -> bool:
	return GmManager.is_server_target(_selected_player)

## Người chơi khác offline (giả lập) không có hồ sơ: nút sửa hồ sơ không làm gì được — báo thay vì sửa nhầm hồ sơ GM.
func _local_target_profile() -> PlayerProfile:
	if _selected_player.get("profile") is PlayerProfile:
		return _selected_player["profile"]
	if _selected_player.get("is_self", false):
		return GameManager.local_profile
	_show_toast("%s là người chơi giả lập offline — không có hồ sơ để sửa." % _selected_player.get("name", "Mục tiêu"))
	return null

func _update_target_ui() -> void:
	if _target_label == null or not is_instance_valid(_target_label):
		return
	for c in _actions_grid.get_children():
		c.queue_free()
	if _selected_player.is_empty():
		_target_label.text = "Vui lòng chọn 1 người chơi từ danh sách bên trên."
		return
	## Nhân vật offline: chỉ xem — mọi lệnh khác cần người chơi đang kết nối.
	if _selected_player.get("offline", false):
		_target_label.text = "ĐANG CHỌN: [%s] (ID: %s)  ·  Cấp: %d  ·  Phái: %s  ·  %s\nChỉ xem được; muốn sửa thì dùng web Admin." % [
			_selected_player.get("name", "?"), _selected_player.get("id", "?"), int(_selected_player.get("level", 1)),
			_selected_player.get("sect", "?"), _selected_player.get("map", "Offline")]
		var view := SocialUi.small_button("🔎 Xem Tài Khoản")
		view.custom_minimum_size = Vector2(0, 32)
		view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		view.pressed.connect(func() -> void: _inspect_player(_selected_player))
		_actions_grid.add_child(view)
		return

	var target_prof: PlayerProfile = _selected_player.get("profile")
	var target_lead: int = target_prof.lead_level if target_prof else int(_selected_player.get("lead_level", 0))
	var target_level: int = target_prof.level if target_prof else int(_selected_player.get("level", 1))
	var pos: Vector2 = _selected_player.get("pos", Vector2.ZERO)
	_target_label.text = "ĐANG CHỌN: [%s] (ID: %s)  ·  Cấp: %d  ·  Lãnh đạo: Cấp %d  ·  Phái: %s  ·  Ở: %s  ·  Tọa độ: (%d, %d)%s" % [
		_selected_player.get("name", "?"), _selected_player.get("id", "?"), target_level, target_lead,
		_selected_player.get("sect", "?"), _selected_player.get("map", "?"), roundi(pos.x), roundi(pos.y),
		"  ·  (lệnh gửi lên máy chủ)" if _is_remote_target() else ""
	]

	var remote := _is_remote_target()
	var nm: String = str(_selected_player.get("name", "người chơi"))
	var buttons: Array = []
	var add := func(text: String, fn: Callable) -> void:
		var b := SocialUi.small_button(text)
		b.custom_minimum_size = Vector2(0, 32)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(fn)
		buttons.append(b)

	add.call("📍 Bay Đến", func() -> void:
		GmManager.goto_player(_selected_player)
		if not remote:
			_show_toast("Đã bay đến %s" % nm))
	add.call("🧲 Kéo Lại Đây", func() -> void:
		GmManager.summon_player(_selected_player)
		if not remote:
			_show_toast("Người chơi giả lập offline — không kéo được" if not _selected_player.get("is_self", false) else "Mục tiêu là chính bạn"))
	add.call("🚨 Kích Kẹt Về Làng", func() -> void:
		GmManager.kick_stuck(_selected_player)
		if not (GmManager.is_online() and _selected_player.get("server", false)):
			_show_toast("Đã giải kẹt cho %s" % nm))
	add.call("✏ Đổi Tên Nhân Vật", func() -> void:
		if remote:
			_show_toast("Online: đổi tên người chơi khác làm ở web Admin (tên là duy nhất trong cơ sở dữ liệu).")
			return
		SocialWindow.prompt(get_tree().current_scene, "Đổi Tên Nhân Vật", "Nhập tên mới cho nhân vật:", func(n: String) -> void:
			GmManager.rename_player(_selected_player, n)
			_selected_player["name"] = n
			_render_tab()))
	add.call("🔇 Cấm Chat 30 Phút", func() -> void:
		GmManager.mute_player(_selected_player, 30, "GM cấm ngôn 30 phút")
		if not remote:
			_show_toast("Offline: chỉ ghi sổ cấm chat cục bộ cho %s" % nm))
	add.call("🔎 Xem Tài Khoản", func() -> void: _inspect_player(_selected_player))
	add.call("🔊 Mở Chat", func() -> void:
		GmManager.unmute_player(_selected_player)
		if not remote:
			_show_toast("Đã mở chat (sổ cục bộ) cho %s" % nm))
	add.call("⛔ Khóa Nick 3 Ngày", func() -> void:
		if remote:
			_confirm("Khoá tài khoản của %s trong 3 ngày? Người chơi bị đá ra ngay và không đăng nhập được." % nm, func() -> void:
				GmManager.ban_player(_selected_player, 72, "GM khóa tài khoản 3 ngày"))
			return
		GmManager.ban_player(_selected_player, 72, "GM khóa tài khoản 3 ngày")
		_show_toast("Offline: chỉ ghi sổ khoá cục bộ cho %s" % nm))
	add.call("⚡ Kích Đăng Xuất", func() -> void:
		GmManager.kick_player(_selected_player)
		if not remote:
			_show_toast("Chỉ ngắt được người chơi khác đang online."))
	add.call("🔓 Mở Khóa Rương", func() -> void:
		if remote:
			GmManager.server_act(_selected_player, "unlock")
			return
		var p := _local_target_profile()
		if p:
			GmManager.unlock_security_storage(p)
			_show_toast("Đã xóa pass rương bảo vệ cho %s" % nm))
	add.call("🚩 Đổi Phe / Màu PK", func() -> void:
		var cur_c: int = int(_selected_player.get("camp", 0)) if _selected_player.has("camp") else (
			_selected_player.get("profile").get_current_camp() if _selected_player.get("profile") else 0)
		var next_c: int = (cur_c + 1) % 5
		GmManager.change_player_camp(_selected_player, next_c)
		if not remote:
			_show_toast("Đã đổi màu PK thành: %s" % Camp.get_camp_name(next_c))
			_render_tab())
	add.call("🔄 Tẩy Tủy Toàn Bộ", func() -> void:
		if remote:
			GmManager.server_act(_selected_player, "reset")
			return
		var p := _local_target_profile()
		if p:
			GmManager.reset_skills_and_stats(p)
			_show_toast("Đã tẩy toàn bộ tiềm năng & kỹ năng cho %s" % nm))
	add.call("📜 Học Full Skill Phái", func() -> void:
		if remote:
			GmManager.server_act(_selected_player, "skills")
			return
		var p := _local_target_profile()
		if p:
			_show_toast("Đã lĩnh hội full %d kỹ năng môn phái cho %s" % [GmManager.learn_all_sect_skills(p), nm]))
	add.call("🏆 Cấp Full Bộ HKMP", func() -> void:
		if remote:
			GmManager.server_act(_selected_player, "hkmp")
			return
		var p := _local_target_profile()
		if p:
			_show_toast("Đã cấp %d món Trang Bị Hoàng Kim Môn Phái cho %s!" % [GmManager.give_hkmp_set(p), nm]))
	add.call("⭐ +500 Tiềm Năng & Skill", func() -> void:
		if remote:
			GmManager.server_act(_selected_player, "points", {"potential": 500, "skill": 50})
			return
		var p := _local_target_profile()
		if p:
			GmManager.add_free_points(p, 500, 50)
			_show_toast("Đã cộng +500 tiềm năng và +50 kỹ năng cho %s!" % nm))
	add.call("✏ Nhập Số Tiềm Năng Tự Tăng", func() -> void:
		SocialWindow.prompt(get_tree().current_scene, "Tự Tăng Điểm Tiềm Năng", "Nhập số điểm tiềm năng muốn tăng cho %s:" % nm, func(val_str: String) -> void:
			var n := int(val_str.strip_edges())
			if n <= 0:
				_show_toast("Số điểm nhập vào không hợp lệ!")
				return
			if remote:
				GmManager.server_act(_selected_player, "points", {"potential": n, "skill": 0})
				return
			var p := _local_target_profile()
			if p:
				GmManager.add_potential_points(p, n)
				_show_toast("Đã tăng +%d điểm tiềm năng cho %s (Hiện có: %d)!" % [n, nm, p.potential_points])))
	for ld in [["👑 +1 Lãnh Đạo", 1, false], ["👑 +5 Lãnh Đạo", 5, false], ["👑 +10 Lãnh Đạo", 10, false],
			["👑 Cấp 20 (Lập Bang)", 20, true], ["👑 Max Cấp 100", 100, true]]:
		var v: int = ld[1]
		var absolute: bool = ld[2]
		add.call(ld[0], func() -> void:
			if remote:
				GmManager.server_act(_selected_player, "lead", {"value": v, "abs": absolute})
				return
			var p := _local_target_profile()
			if p == null:
				return
			if absolute:
				GmManager.set_player_lead_level(p, v)
			else:
				GmManager.add_player_lead_level(p, v)
			_show_toast("Cấp lãnh đạo của %s: Cấp %d" % [nm, p.lead_level])
			_render_tab())
	for lv_d in [["🎖 -1 Cấp", -1], ["🎖 +1 Cấp", 1], ["🎖 +10 Cấp", 10]]:
		var d_val: int = lv_d[1]
		add.call(lv_d[0], func() -> void:
			_show_toast(GmManager.change_level_of(_selected_player, d_val, false))
			if not remote:
				_render_tab())
	add.call("🎖 Nhập Cấp", func() -> void:
		SocialWindow.prompt(get_tree().current_scene, "Đặt Cấp Nhân Vật", "Nhập cấp (1-%d) cho %s:" % [PlayerProfile.MAX_LEVEL, nm], func(val_str: String) -> void:
			var n := int(val_str.strip_edges())
			if n <= 0:
				_show_toast("Cấp nhập vào không hợp lệ!")
				return
			_show_toast(GmManager.change_level_of(_selected_player, n, true))
			if not remote:
				_render_tab()))

	for b in buttons:
		_actions_grid.add_child(b)

## Dòng ghi chú cuối danh sách: lỗi tra offline / còn nhân vật chưa hiện.
func _append_list_notes(d: Dictionary) -> void:
	if _player_list_box == null or not is_instance_valid(_player_list_box):
		return
	var notes: Array = []
	if d.has("note"):
		notes.append(str(d["note"]))
	if int(d.get("more", 0)) > 0:
		notes.append("Còn %d nhân vật chưa hiện — nhập đúng tên hoặc ID để tìm." % int(d["more"]))
	for t: String in notes:
		var l := SocialUi.label(t, SocialUi.LABEL_RED if d.has("note") else SocialUi.MUTED, 12)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_player_list_box.add_child(l)

## Hộp xác nhận cho thao tác nặng (khoá nick).
func _confirm(text: String, on_yes: Callable) -> void:
	SocialWindow.prompt(get_tree().current_scene, "Xác Nhận", text + "\nGõ CO để đồng ý:", func(v: String) -> void:
		if v.strip_edges().to_upper() in ["CO", "CÓ", "YES", "Y"]:
			on_yes.call()
		else:
			_show_toast("Đã huỷ."))

## Hỏi server danh sách người chơi; FIND_TIMEOUT giây không có S_GM -> game server đang chạy bản CŨ (chưa có GmServer, lệnh
## bị bỏ qua im lặng) -> báo rõ + hiện tạm danh sách trên máy (bản thân + người đứng gần).
const FIND_TIMEOUT := 5.0

func _server_find_with_timeout() -> void:
	_find_seq += 1
	var seq := _find_seq
	GmManager.server_find(_player_query, _player_filter)
	await get_tree().create_timer(FIND_TIMEOUT).timeout
	if not is_inside_tree() or _find_answered >= seq or seq != _find_seq or _current_tab != Tab.PLAYER:
		return
	_populate_player_list(GmManager.search_players(_player_query))
	if _player_list_box and is_instance_valid(_player_list_box):
		var warn := SocialUi.label("⚠ Máy chủ không trả lời lệnh tìm GM — game server đang chạy bản cũ (cần build lại). Đang hiện tạm người đứng gần.", SocialUi.LABEL_RED, 12)
		warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_player_list_box.add_child(warn)
		_player_list_box.move_child(warn, 0)

## Trả lời của server cho bảng GM (S_GM): danh sách tìm được / kết quả 1 thao tác.
func _on_gm_message(d: Dictionary) -> void:
	match str(d.get("op", "")):
		"players":
			## Trả lời của lần tìm / bộ lọc cũ (tra offline chậm hơn) -> bỏ.
			if str(d.get("q", _player_query)).strip_edges() != _player_query or str(d.get("filter", _player_filter)) != _player_filter:
				return
			_find_answered = _find_seq
			_server_players.clear()
			for row in d.get("list", []):
				if row is Dictionary:
					_server_players.append(GmManager.info_from_row(row))
			if _current_tab == Tab.PLAYER:
				## Mục tiêu đang chọn có trong danh sách mới -> lấy bản mới (cấp, toạ độ...)
				for p in _server_players:
					if not _selected_player.is_empty() and str(p["id"]) == str(_selected_player.get("id")):
						_selected_player = p
				_populate_player_list(_server_players, bool(d.get("offline_checked", false)))
				_append_list_notes(d)
				_update_target_ui()
		"inspect":
			GmInspectWindow.open_data(get_tree().current_scene, d.get("data", {}), d)
		"done":
			_show_toast(str(d.get("msg", "")))
			var row: Variant = d.get("player")
			if row is Dictionary and str(row.get("id", "")) == str(_selected_player.get("id", "")):
				_selected_player = GmManager.info_from_row(row)
			elif str(d.get("act", "")) in ["kick", "ban"] and bool(d.get("ok", false)):
				_selected_player = _get_default_player()
			if _current_tab == Tab.PLAYER:
				_server_find_with_timeout()   ## làm mới danh sách (cấp / chỗ đứng / ai vừa bị đá)
				_update_target_ui()

# ==============================================================================
# TAB 2: QUYỀN NĂNG BẢN THÂN
# ==============================================================================

func _build_self_tab() -> void:
	var toggle_sec := SocialUi.info_box("⚡ Quyền Năng Đặc Biệt")
	var toggle_grid := GridContainer.new()
	toggle_grid.columns = 3
	toggle_grid.add_theme_constant_override("h_separation", 12)
	toggle_grid.add_theme_constant_override("v_separation", 10)
	toggle_sec[1].add_child(toggle_grid)
	_content_area.add_child(toggle_sec[0])

	var btn_inv := SocialUi.stone_button("👁 Tàng Hình: %s" % ("BẬT" if GmManager.is_invisible else "TẮT"), Vector2(220, 36))
	var btn_god := SocialUi.stone_button("🛡 Bất Tử: %s" % ("BẬT" if GmManager.is_god_mode else "TẮT"), Vector2(220, 36))
	var btn_noclip := SocialUi.stone_button("👻 Xuyên Tường: %s" % ("BẬT" if GmManager.is_noclip else "TẮT"), Vector2(220, 36))
	var btn_halo := SocialUi.stone_button("✦ Vòng Sáng GM: %s" % ("BẬT" if GmManager.is_gm_halo else "TẮT"), Vector2(220, 36))
	var btn_mask := SocialUi.stone_button("🥋 Ngoại Hình GM: %s" % ("BẬT" if GmManager.is_gm_mask else "TẮT"), Vector2(220, 36))
	var is_active_gm: bool = AccountApi.is_gm()
	var btn_gm_toggle := SocialUi.stone_button(
		"👑 Quyền Hạn GM: %s" % ("BẬT" if is_active_gm else "TẮT (Dân thường)"),
		Vector2(220, 36)
	)
	btn_gm_toggle.modulate = Color(1.2, 1.1, 0.4) if is_active_gm else Color(0.8, 0.8, 0.8)

	btn_gm_toggle.pressed.connect(func() -> void:
		AccountApi.toggle_gm_mode()
		var now_active := AccountApi.is_gm()
		btn_gm_toggle.text = "👑 Quyền Hạn GM: %s" % ("BẬT" if now_active else "TẮT (Dân thường)")
		btn_gm_toggle.modulate = Color(1.2, 1.1, 0.4) if now_active else Color(0.8, 0.8, 0.8)
		_show_toast("Đã chuyển quyền GM sang: %s" % ("BẬT (Game Master)" if now_active else "TẮT (Như người chơi bình thường)"))
		_refresh_footer()
	)

	btn_inv.pressed.connect(func() -> void:
		GmManager.is_invisible = not GmManager.is_invisible
		btn_inv.text = "👁 Tàng Hình: %s" % ("BẬT" if GmManager.is_invisible else "TẮT")
	)
	btn_god.pressed.connect(func() -> void:
		GmManager.is_god_mode = not GmManager.is_god_mode
		btn_god.text = "🛡 Bất Tử: %s" % ("BẬT" if GmManager.is_god_mode else "TẮT")
	)
	btn_noclip.pressed.connect(func() -> void:
		GmManager.is_noclip = not GmManager.is_noclip
		btn_noclip.text = "👻 Xuyên Tường: %s" % ("BẬT" if GmManager.is_noclip else "TẮT")
	)
	btn_halo.pressed.connect(func() -> void:
		GmManager.is_gm_halo = not GmManager.is_gm_halo
		btn_halo.text = "✦ Vòng Sáng GM: %s" % ("BẬT" if GmManager.is_gm_halo else "TẮT")
		_refresh_footer()
	)
	btn_mask.pressed.connect(func() -> void:
		GmManager.is_gm_mask = not GmManager.is_gm_mask
		btn_mask.text = "🥋 Ngoại Hình GM: %s" % ("BẬT" if GmManager.is_gm_mask else "TẮT")
		_refresh_footer()
	)
	toggle_grid.add_child(btn_inv)
	toggle_grid.add_child(btn_god)
	toggle_grid.add_child(btn_noclip)
	toggle_grid.add_child(btn_halo)
	toggle_grid.add_child(btn_mask)
	toggle_grid.add_child(btn_gm_toggle)

	var camp_sec := SocialUi.info_box("🚩 Thay Đổi Trạng Thái Phe PK (Màu Chữ GM)")
	var camp_row := HFlowContainer.new()
	camp_row.add_theme_constant_override("h_separation", 8)
	camp_row.add_theme_constant_override("v_separation", 6)
	camp_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var camp_options := [
		{"name": "Luyện Công (Trắng)", "id": Camp.Type.BEGIN},
		{"name": "Chính Phái (Cam)", "id": Camp.Type.JUSTICE},
		{"name": "Tà Phái (Tím)", "id": Camp.Type.EVIL},
		{"name": "Trung Lập (Xanh)", "id": Camp.Type.BALANCE},
		{"name": "Sát Thủ (Đỏ)", "id": Camp.Type.FREE},
		{"name": "Game Master (Hồng)", "id": Camp.Type.EVENT},
	]
	for c_opt in camp_options:
		var cb := SocialUi.small_button(str(c_opt["name"]))
		cb.pressed.connect(func() -> void:
			GmManager.change_player_camp(GameManager.local_profile, int(c_opt["id"]))
			_show_toast("Đã chuyển màu PK thành: %s" % str(c_opt["name"]))
		)
		camp_row.add_child(cb)
	camp_sec[1].add_child(camp_row)
	_content_area.add_child(camp_sec[0])

	var cur_p := GameManager.local_profile
	var cur_sect_name := cur_p.sect_name if (cur_p and cur_p.has_sect()) else "Vô Môn Phái"
	var sect_sec := SocialUi.info_box("🥋 Chuyển Đổi Môn Phái (Hiện tại: %s)" % cur_sect_name)

	var elements_row := HBoxContainer.new()
	elements_row.add_theme_constant_override("separation", 8)
	elements_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var element_keys := [
		ElementTypes.ElementType.KIM,
		ElementTypes.ElementType.MOC,
		ElementTypes.ElementType.THUY,
		ElementTypes.ElementType.HOA,
		ElementTypes.ElementType.THO
	]
	var element_icons := ["⚡", "🍃", "💧", "🔥", "⛰"]

	for idx in element_keys.size():
		var elem: ElementTypes.ElementType = element_keys[idx]
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 6)

		var elem_color: Color = ElementTypes.ELEMENT_COLOR.get(elem, SocialUi.TEXT)
		var elem_header := SocialUi.label("%s HỆ %s" % [element_icons[idx], ElementTypes.ELEMENT_NAME.get(elem, "").to_upper()], elem_color.lightened(0.2), 13, HORIZONTAL_ALIGNMENT_CENTER)
		col.add_child(elem_header)

		var sects_in_elem: Array[SectDefinition] = SectRegistry.get_by_element(elem)
		for sect in sects_in_elem:
			var is_current: bool = cur_p != null and cur_p.sect_id == sect.id
			var btn_text: String = ("✔ " if is_current else "") + sect.sect_name
			var btn := SocialUi.small_button(btn_text)
			btn.custom_minimum_size = Vector2(0, 32)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			if is_current:
				btn.modulate = Color(1.2, 1.2, 0.8)
			btn.pressed.connect(func() -> void:
				GmManager.change_player_sect(GameManager.local_profile, sect.id)
				_show_toast("Đã chuyển sang môn phái %s (%s) và học full kỹ năng!" % [sect.sect_name, ElementTypes.ELEMENT_NAME.get(elem, "")])
				_render_tab()
			)
			col.add_child(btn)

		elements_row.add_child(col)

	sect_sec[1].add_child(elements_row)

	var bot_row := HBoxContainer.new()
	bot_row.add_theme_constant_override("separation", 10)
	var reset_sect_btn := SocialUi.small_button("⭕ Chuyển Về Vô Môn Phái")
	reset_sect_btn.pressed.connect(func() -> void:
		GmManager.change_player_sect(GameManager.local_profile, "vo_mon_phai")
		_show_toast("Đã chuyển nhân vật về trạng thái Vô Môn Phái!")
		_render_tab()
	)
	var tip_lbl := SocialUi.label("💡 Khi chuyển phái: tự động hoàn trả điểm cũ, đổi hệ & giới tính tương thích, học trọn bộ kỹ năng phái mới.", SocialUi.MUTED, 11)
	bot_row.add_child(reset_sect_btn)
	bot_row.add_child(tip_lbl)
	sect_sec[1].add_child(bot_row)

	_content_area.add_child(sect_sec[0])

	var skill_sec := SocialUi.info_box("📜 Kỹ Năng & Tẩy Tủy Môn Phái")
	var skill_row := HFlowContainer.new()
	skill_row.add_theme_constant_override("h_separation", 10)
	skill_row.add_theme_constant_override("v_separation", 6)
	skill_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var learn_all_btn := SocialUi.small_button("📖 Học Full Kỹ Năng Phái")
	var reset_pts_btn := SocialUi.small_button("🔄 Tẩy Tủy Toàn Bộ")
	var add_1k_pts_btn := SocialUi.small_button("⭐ +1000 Tiềm Năng & Kỹ Năng")

	learn_all_btn.pressed.connect(func() -> void:
		var c := GmManager.learn_all_sect_skills(GameManager.local_profile)
		_show_toast("Đã học full %d kỹ năng môn phái!" % c)
	)
	reset_pts_btn.pressed.connect(func() -> void:
		GmManager.reset_skills_and_stats(GameManager.local_profile)
		_show_toast("Đã tẩy toàn bộ điểm tiềm năng và kỹ năng về điểm tự do!")
	)
	add_1k_pts_btn.pressed.connect(func() -> void:
		GmManager.add_free_points(GameManager.local_profile, 1000, 100)
		_show_toast("Đã cộng +1000 điểm tiềm năng và +100 điểm kỹ năng!")
	)
	skill_row.add_child(learn_all_btn)
	skill_row.add_child(reset_pts_btn)
	skill_row.add_child(add_1k_pts_btn)
	skill_sec[1].add_child(skill_row)
	_content_area.add_child(skill_sec[0])

	var spd_sec := SocialUi.info_box("🏃 Tốc Độ Di Chuyển")
	var spd_row := HFlowContainer.new()
	spd_row.add_theme_constant_override("h_separation", 8)
	spd_row.add_theme_constant_override("v_separation", 6)
	spd_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for m in [1.0, 1.5, 2.0, 3.0, 5.0]:
		var b := SocialUi.small_button("%.1fx%s" % [m, " (Chuẩn)" if m == 1.0 else ""])
		b.pressed.connect(func() -> void:
			GmManager.speed_mult = m
			_show_toast("Tốc độ chạy đặt: %.1fx" % m)
		)
		spd_row.add_child(b)
	spd_sec[1].add_child(spd_row)
	_content_area.add_child(spd_sec[0])

	var stats_sec := SocialUi.info_box("💪 Hồi Máu & Cộng Chỉ Số")
	var stats_row := HFlowContainer.new()
	stats_row.add_theme_constant_override("h_separation", 10)
	stats_row.add_theme_constant_override("v_separation", 6)
	stats_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var full_heal_btn := SocialUi.small_button("💚 Hồi Đầy 100% HP/MP/SP")
	var add_100_all := SocialUi.small_button("⭐ +100 Toàn Bộ Chỉ Số")

	full_heal_btn.pressed.connect(func() -> void:
		GmManager.restore_self_full()
		_show_toast("Đã hồi phục toàn bộ Sinh lực & Nội lực!")
	)
	add_100_all.pressed.connect(func() -> void:
		GmManager.adjust_stats(GameManager.local_profile, 100, 100, 100, 100)
		_show_toast("Đã cộng +100 Sức mạnh, Thân pháp, Sinh khí, Nội công!")
	)
	stats_row.add_child(full_heal_btn)
	stats_row.add_child(add_100_all)
	stats_sec[1].add_child(stats_row)
	_content_area.add_child(stats_sec[0])

	# KHỐI CẤP NHÂN VẬT: cộng/trừ từng cấp hoặc đặt thẳng cấp — lên cấp cộng đủ điểm tiềm năng/kỹ năng
	var lv_sec := SocialUi.info_box("🎖 Cấp Nhân Vật (Hiện tại: Cấp %d)" % (GameManager.local_profile.level if GameManager.local_profile else 1))
	var lv_vb := VBoxContainer.new()
	lv_vb.add_theme_constant_override("separation", 8)
	var lv_row := HFlowContainer.new()
	lv_row.add_theme_constant_override("h_separation", 6)
	lv_row.add_theme_constant_override("v_separation", 6)
	lv_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lv_row.add_child(SocialUi.label("Cộng/trừ cấp:", SocialUi.TEXT, 12))
	for d in [-10, -1, 1, 5, 10, 50]:
		var b_lv := SocialUi.small_button("%+d Cấp" % d)
		b_lv.pressed.connect(func() -> void:
			GmManager.add_player_level(GameManager.local_profile, d)
			_show_toast("Cấp nhân vật hiện tại: Cấp %d" % GameManager.local_profile.level)
			_render_tab()
		)
		lv_row.add_child(b_lv)
	for target in [100, 150, 200]:
		var b_set := SocialUi.small_button("Đặt Cấp %d" % target)
		b_set.pressed.connect(func() -> void:
			GmManager.set_player_level(GameManager.local_profile, target)
			_show_toast("Đã đặt nhân vật lên Cấp %d!" % GameManager.local_profile.level)
			_render_tab()
		)
		lv_row.add_child(b_set)
	lv_vb.add_child(lv_row)
	var lv_set_row := HBoxContainer.new()
	lv_set_row.add_theme_constant_override("separation", 8)
	lv_set_row.add_child(SocialUi.label("Hoặc nhập cấp:", SocialUi.TEXT, 12))
	var lv_spin := SpinBox.new()
	lv_spin.min_value = 1
	lv_spin.max_value = PlayerProfile.MAX_LEVEL
	lv_spin.step = 1
	lv_spin.value = GameManager.local_profile.level if GameManager.local_profile else 1
	lv_spin.custom_minimum_size = Vector2(110, 32)
	lv_set_row.add_child(lv_spin)
	var lv_apply := SocialUi.small_button("Đặt cấp")
	lv_apply.pressed.connect(func() -> void:
		GmManager.set_player_level(GameManager.local_profile, int(lv_spin.value))
		_show_toast("Đã đặt nhân vật lên Cấp %d!" % GameManager.local_profile.level)
		_render_tab()
	)
	lv_set_row.add_child(lv_apply)
	lv_vb.add_child(lv_set_row)
	lv_sec[1].add_child(lv_vb)
	_content_area.add_child(lv_sec[0])

	# KHỐI QUẢN LÝ TÀI LÃNH ĐẠO (CHỌN TRỰC TIẾP TRÊN UI)
	var lead_sec := SocialUi.info_box("👑 Quản Lý & Tăng Cấp Tài Lãnh Đạo (Chọn Trực Tiếp Trên UI)")
	var lead_vb := VBoxContainer.new()
	lead_vb.add_theme_constant_override("separation", 10)

	var p_self := GameManager.local_profile
	var cur_lead_lv := p_self.lead_level if p_self else 0
	var cur_lead_exp := p_self.lead_exp if p_self else 0
	var max_lead_exp := SocialRules.lead_exp_to_next(cur_lead_lv)
	var exp_txt := "%s / %s" % [CharacterHubScreen.format_number(cur_lead_exp), CharacterHubScreen.format_number(max_lead_exp)] if max_lead_exp > 0 else "Đạt Tối Đa"
	var team_cap := SocialRules.team_size(cur_lead_lv)

	var lead_status_lbl := SocialUi.label("⭐ Cấp Lãnh Đạo Hiện Tại: Cấp %d   ·   EXP: %s   ·   Tổ Đội Tối Đa: %d Người" % [
		cur_lead_lv, exp_txt, team_cap
	], SocialUi.GOLD, 13)
	lead_vb.add_child(lead_status_lbl)

	# 1. Hàng nút bấm chọn cấp nhanh (1 click)
	var lead_presets_row := HFlowContainer.new()
	lead_presets_row.add_theme_constant_override("h_separation", 6)
	lead_presets_row.add_theme_constant_override("v_separation", 6)
	lead_presets_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lead_presets_row.add_child(SocialUi.label("Chọn nhanh cấp:", SocialUi.TEXT, 12))

	var quick_lead_levels := [
		["+1 Cấp", 1, true],
		["+5 Cấp", 5, true],
		["+10 Cấp", 10, true],
		["Cấp 20 (Lập Bang)", 20, false],
		["Cấp 40", 40, false],
		["Cấp 60", 60, false],
		["Cấp 80", 80, false],
		["Max Cấp 100", 100, false],
		["Về Cấp 0", 0, false]
	]
	for item in quick_lead_levels:
		var btn_q := SocialUi.small_button(item[0])
		btn_q.pressed.connect(func() -> void:
			if item[2]:
				GmManager.add_player_lead_level(GameManager.local_profile, item[1])
				_show_toast("Đã tăng +%d cấp lãnh đạo (Hiện tại: Cấp %d)!" % [item[1], GameManager.local_profile.lead_level])
			else:
				GmManager.set_player_lead_level(GameManager.local_profile, item[1])
				_show_toast("Đã đặt cấp lãnh đạo thành Cấp %d!" % GameManager.local_profile.lead_level)
			_render_tab()
		)
		lead_presets_row.add_child(btn_q)
	lead_vb.add_child(lead_presets_row)

	# 2. Thanh Menu thả xuống chọn chính xác mọi cấp từ 0 đến 100
	var lead_dropdown_row := HBoxContainer.new()
	lead_dropdown_row.add_theme_constant_override("separation", 10)
	lead_dropdown_row.add_child(SocialUi.label("Hoặc chọn trực tiếp cấp từ danh sách:", SocialUi.TEXT, 12))

	var opt_lead := OptionButton.new()
	opt_lead.custom_minimum_size = Vector2(250, 32)
	for lv in range(0, 101):
		var desc := "Cấp %d" % lv
		if lv == 0:
			desc = "Cấp 0 (Mặc định)"
		elif lv == 20:
			desc = "Cấp 20 (Đủ chuẩn Lập Bang)"
		elif lv == 100:
			desc = "Cấp 100 (Tối Đa)"
		opt_lead.add_item(desc, lv)
	opt_lead.selected = cur_lead_lv
	opt_lead.item_selected.connect(func(idx: int) -> void:
		GmManager.set_player_lead_level(GameManager.local_profile, idx)
		_show_toast("Đã chọn cấp lãnh đạo: Cấp %d (Đội tối đa: %d người)!" % [
			GameManager.local_profile.lead_level, SocialRules.team_size(GameManager.local_profile.lead_level)
		])
		_render_tab()
	)
	lead_dropdown_row.add_child(opt_lead)
	lead_vb.add_child(lead_dropdown_row)

	# 3. Hàng cộng nhanh EXP lãnh đạo (1 click)
	var lead_exp_row := HFlowContainer.new()
	lead_exp_row.add_theme_constant_override("h_separation", 8)
	lead_exp_row.add_theme_constant_override("v_separation", 6)
	lead_exp_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lead_exp_row.add_child(SocialUi.label("Cộng nhanh EXP lãnh đạo:", SocialUi.TEXT, 12))

	var quick_exps := [
		["+1.000 EXP", 1000],
		["+10.000 EXP", 10000],
		["+50.000 EXP", 50000],
		["+200.000 EXP", 200000],
		["+1.000.000 EXP", 1000000]
	]
	for exp_item in quick_exps:
		var btn_e := SocialUi.small_button(exp_item[0])
		btn_e.pressed.connect(func() -> void:
			var gained := GmManager.add_player_lead_exp(GameManager.local_profile, exp_item[1])
			_show_toast("Đã cộng +%s exp lãnh đạo (Tăng %d cấp, hiện tại: Cấp %d)!" % [
				CharacterHubScreen.format_number(exp_item[1]), gained, GameManager.local_profile.lead_level
			])
			_render_tab()
		)
		lead_exp_row.add_child(btn_e)
	lead_vb.add_child(lead_exp_row)

	lead_sec[1].add_child(lead_vb)
	_content_area.add_child(lead_sec[0])

	var custom_pts_sec := SocialUi.info_box("⭐ Tăng Điểm Tiềm Năng & Thuộc Tính (Tự Nhập Số)")
	var pts_input_row := HBoxContainer.new()
	pts_input_row.add_theme_constant_override("separation", 10)

	var pts_input := GameUi.numeric_line_edit("Số điểm...")
	pts_input.text = "500"
	pts_input.custom_minimum_size.x = 140
	pts_input_row.add_child(SocialUi.label("Nhập số điểm:", SocialUi.TEXT, 13))
	pts_input_row.add_child(pts_input)

	var btn_add_pot := SocialUi.stone_button("➕ CỘNG ĐIỂM TIỀM NĂNG TỰ DO", Vector2(230, 34))
	pts_input_row.add_child(btn_add_pot)
	custom_pts_sec[1].add_child(pts_input_row)

	btn_add_pot.pressed.connect(func() -> void:
		var n := int(pts_input.text.strip_edges())
		if n <= 0:
			_show_toast("Vui lòng nhập số điểm lớn hơn 0!")
			return
		GmManager.add_potential_points(GameManager.local_profile, n)
		_show_toast("Đã tăng +%d điểm tiềm năng tự do (Hiện có: %d)!" % [n, GameManager.local_profile.potential_points])
	)

	var stat_btns_grid := GridContainer.new()
	stat_btns_grid.columns = 4
	stat_btns_grid.add_theme_constant_override("h_separation", 8)
	stat_btns_grid.add_theme_constant_override("v_separation", 6)

	var btn_add_str := SocialUi.small_button("💪 Tăng Sức Mạnh")
	var btn_add_dex := SocialUi.small_button("🏃 Tăng Thân Pháp")
	var btn_add_vit := SocialUi.small_button("💚 Tăng Sinh Khí")
	var btn_add_eng := SocialUi.small_button("🌀 Tăng Nội Công")
	var btn_add_all := SocialUi.small_button("⭐ Tăng Cả 4 Thuộc Tính")
	var btn_add_lead := SocialUi.small_button("👑 Tăng Cấp Lãnh Đạo")
	var btn_add_lead_exp := SocialUi.small_button("📜 +EXP Lãnh Đạo")

	btn_add_str.pressed.connect(func() -> void:
		var n := int(pts_input.text.strip_edges())
		if n <= 0: return
		GmManager.add_single_stat(GameManager.local_profile, "str", n)
		_show_toast("Đã tăng +%d Sức mạnh (Hiện có: %d)!" % [n, GameManager.local_profile.strength])
	)
	btn_add_dex.pressed.connect(func() -> void:
		var n := int(pts_input.text.strip_edges())
		if n <= 0: return
		GmManager.add_single_stat(GameManager.local_profile, "dex", n)
		_show_toast("Đã tăng +%d Thân pháp (Hiện có: %d)!" % [n, GameManager.local_profile.dexterity])
	)
	btn_add_vit.pressed.connect(func() -> void:
		var n := int(pts_input.text.strip_edges())
		if n <= 0: return
		GmManager.add_single_stat(GameManager.local_profile, "vit", n)
		_show_toast("Đã tăng +%d Sinh khí (Hiện có: %d)!" % [n, GameManager.local_profile.vitality])
	)
	btn_add_eng.pressed.connect(func() -> void:
		var n := int(pts_input.text.strip_edges())
		if n <= 0: return
		GmManager.add_single_stat(GameManager.local_profile, "eng", n)
		_show_toast("Đã tăng +%d Nội công (Hiện có: %d)!" % [n, GameManager.local_profile.energy])
	)
	btn_add_all.pressed.connect(func() -> void:
		var n := int(pts_input.text.strip_edges())
		if n <= 0: return
		GmManager.adjust_stats(GameManager.local_profile, n, n, n, n)
		_show_toast("Đã tăng đều +%d cho cả 4 thuộc tính cơ bản!" % n)
	)
	btn_add_lead.pressed.connect(func() -> void:
		var n := int(pts_input.text.strip_edges())
		if n <= 0: return
		GmManager.add_player_lead_level(GameManager.local_profile, n)
		_show_toast("Đã tăng +%d cấp lãnh đạo (Hiện có: Cấp %d)!" % [n, GameManager.local_profile.lead_level])
	)
	btn_add_lead_exp.pressed.connect(func() -> void:
		var n := int(pts_input.text.strip_edges())
		if n <= 0: return
		var gained := GmManager.add_player_lead_exp(GameManager.local_profile, n)
		_show_toast("Đã cộng +%d exp lãnh đạo (Lên %d cấp, hiện tại: Cấp %d)!" % [n, gained, GameManager.local_profile.lead_level])
	)

	for b in [btn_add_str, btn_add_dex, btn_add_vit, btn_add_eng, btn_add_all, btn_add_lead, btn_add_lead_exp]:
		b.custom_minimum_size = Vector2(150, 32)
		stat_btns_grid.add_child(b)
	custom_pts_sec[1].add_child(stat_btns_grid)
	_content_area.add_child(custom_pts_sec[0])

# ==============================================================================
# TAB 3: CẤP ĐỒ, TIỀN & VẬT PHẨM
# ==============================================================================

func _update_dispenser_summary() -> void:
	if _dispenser_res_label == null or not is_instance_valid(_dispenser_res_label):
		return
	var p: PlayerProfile = _selected_profile()
	if p == null:
		_dispenser_res_label.text = "Chưa có thông tin tài nguyên."
		return
	var next_exp := SocialRules.lead_exp_to_next(p.lead_level)
	var exp_str := "%s/%s" % [CharacterHubScreen.format_number(p.lead_exp), CharacterHubScreen.format_number(next_exp)] if next_exp > 0 else "Tối đa"
	_dispenser_res_label.text = "💰 Ngân lượng: %s  ·  🪙 Tiền Xu: %s  ·  💎 KNB: %s  ·  Danh vọng: %s  ·  Phúc duyên: %s  ·  👑 Lãnh đạo: Cấp %d (%s)" % [
		CharacterHubScreen.format_number(p.gold),
		CharacterHubScreen.format_number(p.xu),
		CharacterHubScreen.format_number(p.jade),
		CharacterHubScreen.format_number(p.prestige),
		CharacterHubScreen.format_number(p.fuyuan),
		p.lead_level,
		exp_str
	]

func _build_dispenser_tab() -> void:
	var target_name: String = _gift_target_name()
	var target_p: PlayerProfile = _selected_player.get("profile") if _selected_player.get("profile") else GameManager.local_profile

	var info_sec := SocialUi.info_box("🎁 Mục Tiêu Nhận Quà: %s" % target_name)
	info_sec[1].add_child(SocialUi.label("Bạn có thể đổi mục tiêu nhận quà tại Tab [2. Người Chơi].", SocialUi.MUTED, 12))
	_add_gift_target_warning(info_sec[1])

	var res_box := PanelContainer.new()
	var res_sb := StyleBoxFlat.new()
	res_sb.bg_color = Color(0.08, 0.12, 0.18, 0.85)
	res_sb.border_color = Color(0.85, 0.72, 0.25, 0.8)
	res_sb.set_border_width_all(1)
	res_sb.set_corner_radius_all(4)
	res_sb.content_margin_left = 12
	res_sb.content_margin_right = 12
	res_sb.content_margin_top = 6
	res_sb.content_margin_bottom = 6
	res_box.add_theme_stylebox_override("panel", res_sb)

	_dispenser_res_label = SocialUi.label("", SocialUi.GOLD, 13)
	_dispenser_res_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dispenser_res_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	res_box.add_child(_dispenser_res_label)
	info_sec[1].add_child(res_box)
	_update_dispenser_summary()

	_content_area.add_child(info_sec[0])

	var money_sec := SocialUi.info_box("💰 Cấp Ngân Lượng, Tiền Xu & Kim Nguyên Bảo")
	var money_row := HFlowContainer.new()
	money_row.add_theme_constant_override("h_separation", 10)
	money_row.add_theme_constant_override("v_separation", 6)
	money_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var add_10tr := SocialUi.small_button("+1.000 Vạn Lượng")
	var add_50tr := SocialUi.small_button("+5.000 Vạn Lượng")
	var add_1k_xu := SocialUi.small_button("+1.000 Xu")
	var add_5k_xu := SocialUi.small_button("+5.000 Xu")
	var add_1k_knb := SocialUi.small_button("+1.000 KNB")
	var add_10k_knb := SocialUi.small_button("+10.000 KNB")

	add_10tr.pressed.connect(func() -> void:
		GmManager.give_resources(target_p, 10_000_000, 0, 0, 0, 0)
		_update_dispenser_summary()
		_show_toast("Đã cấp +1.000 vạn lượng cho %s" % target_name)
	)
	add_50tr.pressed.connect(func() -> void:
		GmManager.give_resources(target_p, 50_000_000, 0, 0, 0, 0)
		_update_dispenser_summary()
		_show_toast("Đã cấp +5.000 vạn lượng cho %s" % target_name)
	)
	add_1k_xu.pressed.connect(func() -> void:
		GmManager.give_resources(target_p, 0, 0, 0, 0, 1000)
		_update_dispenser_summary()
		_show_toast("Đã cấp +1.000 Tiền Xu cho %s" % target_name)
	)
	add_5k_xu.pressed.connect(func() -> void:
		GmManager.give_resources(target_p, 0, 0, 0, 0, 5000)
		_update_dispenser_summary()
		_show_toast("Đã cấp +5.000 Tiền Xu cho %s" % target_name)
	)
	add_1k_knb.pressed.connect(func() -> void:
		GmManager.give_resources(target_p, 0, 1000, 0, 0, 0)
		_update_dispenser_summary()
		_show_toast("Đã cấp +1.000 KNB cho %s" % target_name)
	)
	add_10k_knb.pressed.connect(func() -> void:
		GmManager.give_resources(target_p, 0, 10000, 0, 0, 0)
		_update_dispenser_summary()
		_show_toast("Đã cấp +10.000 KNB cho %s" % target_name)
	)

	money_row.add_child(add_10tr)
	money_row.add_child(add_50tr)
	money_row.add_child(add_1k_xu)
	money_row.add_child(add_5k_xu)
	money_row.add_child(add_1k_knb)
	money_row.add_child(add_10k_knb)
	money_sec[1].add_child(money_row)
	_content_area.add_child(money_sec[0])

	# Cụm cấp thủ công Danh Vọng, Phúc Duyên & Tài Lãnh Đạo
	var rep_sec := SocialUi.info_box("⭐ Cấp Danh Vọng, Phúc Duyên & Tài Lãnh Đạo (Điều Kiện Lập Bang)")
	var rep_vb := VBoxContainer.new()
	rep_vb.add_theme_constant_override("separation", 8)

	var rep_quick_row := HFlowContainer.new()
	rep_quick_row.add_theme_constant_override("h_separation", 6)
	rep_quick_row.add_theme_constant_override("v_separation", 6)
	rep_quick_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var add_100_rep := SocialUi.small_button("+100 Danh Vọng")
	var add_500_rep := SocialUi.small_button("+500 Danh Vọng")
	var add_100_fy := SocialUi.small_button("+100 Phúc Duyên")
	var add_500_fy := SocialUi.small_button("+500 Phúc Duyên")
	var add_both_rep_fy := SocialUi.small_button("+500 Cả Hai")
	var add_1_lead := SocialUi.small_button("👑 +1 Lãnh Đạo")
	var add_5_lead := SocialUi.small_button("👑 +5 Lãnh Đạo")
	var add_10_lead := SocialUi.small_button("👑 +10 Lãnh Đạo")
	var set_lead_20_btn := SocialUi.small_button("👑 Cấp 20 Lập Bang")
	var set_lead_max_btn := SocialUi.small_button("👑 Max Cấp 100")
	var add_10k_lead_exp := SocialUi.small_button("📜 +10k EXP Lãnh Đạo")
	var add_100k_lead_exp := SocialUi.small_button("📜 +100k EXP Lãnh Đạo")

	add_100_rep.pressed.connect(func() -> void:
		GmManager.give_resources(target_p, 0, 0, 100, 0, 0)
		_update_dispenser_summary()
		_show_toast("Đã cấp +100 Danh vọng cho %s" % target_name)
	)
	add_500_rep.pressed.connect(func() -> void:
		GmManager.give_resources(target_p, 0, 0, 500, 0, 0)
		_update_dispenser_summary()
		_show_toast("Đã cấp +500 Danh vọng cho %s" % target_name)
	)
	add_100_fy.pressed.connect(func() -> void:
		GmManager.give_resources(target_p, 0, 0, 0, 100, 0)
		_update_dispenser_summary()
		_show_toast("Đã cấp +100 Phúc duyên cho %s" % target_name)
	)
	add_500_fy.pressed.connect(func() -> void:
		GmManager.give_resources(target_p, 0, 0, 0, 500, 0)
		_update_dispenser_summary()
		_show_toast("Đã cấp +500 Phúc duyên cho %s" % target_name)
	)
	add_both_rep_fy.pressed.connect(func() -> void:
		GmManager.give_resources(target_p, 0, 0, 500, 500, 0)
		_update_dispenser_summary()
		_show_toast("Đã cấp +500 Danh vọng và Phúc duyên cho %s" % target_name)
	)
	add_1_lead.pressed.connect(func() -> void:
		GmManager.add_player_lead_level(target_p, 1)
		_update_dispenser_summary()
		_show_toast("Đã tăng +1 cấp lãnh đạo cho %s (Hiện cấp: %d)" % [target_name, target_p.lead_level])
	)
	add_5_lead.pressed.connect(func() -> void:
		GmManager.add_player_lead_level(target_p, 5)
		_update_dispenser_summary()
		_show_toast("Đã tăng +5 cấp lãnh đạo cho %s (Hiện cấp: %d)" % [target_name, target_p.lead_level])
	)
	add_10_lead.pressed.connect(func() -> void:
		GmManager.add_player_lead_level(target_p, 10)
		_update_dispenser_summary()
		_show_toast("Đã tăng +10 cấp lãnh đạo cho %s (Hiện cấp: %d)" % [target_name, target_p.lead_level])
	)
	set_lead_20_btn.pressed.connect(func() -> void:
		GmManager.set_player_lead_level(target_p, 20)
		_update_dispenser_summary()
		_show_toast("Đã đặt cấp lãnh đạo của %s thành Cấp 20 (Đủ chuẩn lập bang)!" % target_name)
	)
	set_lead_max_btn.pressed.connect(func() -> void:
		GmManager.set_player_lead_level(target_p, 100)
		_update_dispenser_summary()
		_show_toast("Đã đặt cấp lãnh đạo của %s thành Cấp 100 (Tối đa)!" % target_name)
	)
	add_10k_lead_exp.pressed.connect(func() -> void:
		var gained := GmManager.add_player_lead_exp(target_p, 10000)
		_update_dispenser_summary()
		_show_toast("Đã cộng +10.000 exp lãnh đạo cho %s (Tăng %d cấp, hiện cấp: %d)" % [target_name, gained, target_p.lead_level])
	)
	add_100k_lead_exp.pressed.connect(func() -> void:
		var gained := GmManager.add_player_lead_exp(target_p, 100000)
		_update_dispenser_summary()
		_show_toast("Đã cộng +100.000 exp lãnh đạo cho %s (Tăng %d cấp, hiện cấp: %d)" % [target_name, gained, target_p.lead_level])
	)

	rep_quick_row.add_child(add_100_rep)
	rep_quick_row.add_child(add_500_rep)
	rep_quick_row.add_child(add_100_fy)
	rep_quick_row.add_child(add_500_fy)
	rep_quick_row.add_child(add_both_rep_fy)
	rep_quick_row.add_child(add_1_lead)
	rep_quick_row.add_child(add_5_lead)
	rep_quick_row.add_child(add_10_lead)
	rep_quick_row.add_child(set_lead_20_btn)
	rep_quick_row.add_child(set_lead_max_btn)
	rep_quick_row.add_child(add_10k_lead_exp)
	rep_quick_row.add_child(add_100k_lead_exp)
	rep_vb.add_child(rep_quick_row)

	var rep_custom_row := HFlowContainer.new()
	rep_custom_row.add_theme_constant_override("h_separation", 8)
	rep_custom_row.add_theme_constant_override("v_separation", 6)
	rep_custom_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rep_custom_row.add_child(SocialUi.label("Nhập số điểm:", SocialUi.MUTED, 13))

	var custom_input := GameUi.make_numeric(LineEdit.new())
	custom_input.placeholder_text = "VD: 300 hoặc 500"
	custom_input.text = "300"
	custom_input.custom_minimum_size = Vector2(140, 30)
	rep_custom_row.add_child(custom_input)

	var add_custom_rep := SocialUi.small_button("➕ Thêm Danh Vọng")
	var add_custom_fy := SocialUi.small_button("➕ Thêm Phúc Duyên")
	var add_custom_lead := SocialUi.small_button("👑 Thêm Cấp Lãnh Đạo")
	var add_custom_lead_exp := SocialUi.small_button("📜 Thêm EXP Lãnh Đạo")
	var reset_both := SocialUi.small_button("🔄 Đặt Lại = 0")

	add_custom_rep.pressed.connect(func() -> void:
		var val := int(custom_input.text.strip_edges())
		if val != 0:
			GmManager.give_resources(target_p, 0, 0, val, 0, 0)
			_update_dispenser_summary()
			_show_toast("Đã cấp %+d Danh vọng cho %s" % [val, target_name])
	)
	add_custom_fy.pressed.connect(func() -> void:
		var val := int(custom_input.text.strip_edges())
		if val != 0:
			GmManager.give_resources(target_p, 0, 0, 0, val, 0)
			_update_dispenser_summary()
			_show_toast("Đã cấp %+d Phúc duyên cho %s" % [val, target_name])
	)
	add_custom_lead.pressed.connect(func() -> void:
		var val := int(custom_input.text.strip_edges())
		if val != 0:
			GmManager.add_player_lead_level(target_p, val)
			_update_dispenser_summary()
			_show_toast("Đã cộng %+d cấp lãnh đạo cho %s (Hiện cấp: %d)" % [val, target_name, target_p.lead_level])
	)
	add_custom_lead_exp.pressed.connect(func() -> void:
		var val := int(custom_input.text.strip_edges())
		if val > 0:
			var gained := GmManager.add_player_lead_exp(target_p, val)
			_update_dispenser_summary()
			_show_toast("Đã cộng +%d exp lãnh đạo cho %s (Lên %d cấp, hiện cấp: %d)" % [val, target_name, gained, target_p.lead_level])
	)
	reset_both.pressed.connect(func() -> void:
		target_p.prestige = 0
		target_p.fuyuan = 0
		SaveManager.save_profile(target_p)
		SaveManager.flush_online()
		GmManager.profile_modified.emit(target_p)
		_update_dispenser_summary()
		_show_toast("Đã reset Danh vọng & Phúc duyên của %s về 0" % target_name)
	)

	rep_custom_row.add_child(add_custom_rep)
	rep_custom_row.add_child(add_custom_fy)
	rep_custom_row.add_child(add_custom_lead)
	rep_custom_row.add_child(add_custom_lead_exp)
	rep_custom_row.add_child(reset_both)
	rep_vb.add_child(rep_custom_row)

	rep_sec[1].add_child(rep_vb)
	_content_area.add_child(rep_sec[0])

# ==============================================================================
# TAB 4: TẠO ĐỒ & THỬ NGHIỆM VẬT PHẨM (TEST)
# ==============================================================================

func _build_item_creator_tab() -> void:
	var target_name: String = _gift_target_name()
	var target_p: PlayerProfile = _selected_profile()
	if target_p == null:
		target_p = GameManager.local_profile

	var elem_name: String = str(ElementTypes.ELEMENT_NAME.get(target_p.get_element(), "Vô Hệ")) if target_p else "Vô Hệ"
	var sect_str: String = target_p.sect_id if target_p else "Vô Môn Phái"
	var info_sec := SocialUi.info_box("🛠 Mục Tiêu Tạo Đồ: %s (Hệ %s · Phái: %s)" % [target_name, elem_name, sect_str])
	info_sec[1].add_child(SocialUi.label("Toàn bộ vật phẩm thử nghiệm được cấp trực tiếp vào Hành trang của mục tiêu đang chọn.", SocialUi.MUTED, 12))
	_add_gift_target_warning(info_sec[1])
	_content_area.add_child(info_sec[0])

	# 1. Trình tạo đồ toàn năng
	var creator_sec := SocialUi.info_box("🛠 Trình Tạo Đồ Tự Chọn Toàn Năng (Full Item Creator)")
	var creator_row := HBoxContainer.new()
	creator_row.add_theme_constant_override("separation", 10)
	var open_creator_btn := SocialUi.stone_button("🛠 Mở Bảng Tạo Đồ Chi Tiết (Tùy Chọn Phẩm Chất, Cấp, Hệ, Dòng Thuộc Tính)", Vector2(560, 36))
	open_creator_btn.pressed.connect(func() -> void:
		ItemCreatorPopup.open(get_tree().current_scene, target_p, func() -> void:
			SaveManager.save_profile(target_p)
			SaveManager.flush_online.call_deferred()
			GmManager.profile_modified.emit(target_p)
			_show_toast("Đã thêm trang bị tùy chọn vào hành trang của %s!" % target_name)
		)
	)
	creator_row.add_child(open_creator_btn)
	creator_sec[1].add_child(creator_row)
	_content_area.add_child(creator_sec[0])

	# 2. Trang bị Hoàng Kim Môn Phái
	var hkmp_sec := SocialUi.info_box("🏆 Trang Bị Hoàng Kim Môn Phái (HKMP Hoàn Mỹ)")
	var hkmp_vb := VBoxContainer.new()
	hkmp_vb.add_theme_constant_override("separation", 8)

	var hkmp_cur_row := HBoxContainer.new()
	hkmp_cur_row.add_theme_constant_override("separation", 10)
	var btn_hkmp_curr := SocialUi.small_button("👑 Cấp Full Set HKMP Theo Môn Phái Hiện Tại")
	btn_hkmp_curr.pressed.connect(func() -> void:
		var c := GmManager.give_hkmp_set(target_p)
		_show_toast("Đã cấp trọn bộ HKMP (%d món) cho %s!" % [c, target_name])
	)
	hkmp_cur_row.add_child(btn_hkmp_curr)
	hkmp_vb.add_child(hkmp_cur_row)

	var hkmp_sects_grid := GridContainer.new()
	hkmp_sects_grid.columns = 5
	hkmp_sects_grid.add_theme_constant_override("h_separation", 6)
	hkmp_sects_grid.add_theme_constant_override("v_separation", 6)

	var sects_data := [
		{"name": "Thiếu Lâm", "id": "shaolin", "gid": 1},
		{"name": "Thiên Vương", "id": "tianwang", "gid": 4},
		{"name": "Đường Môn", "id": "tangmen", "gid": 12},
		{"name": "Ngũ Độc", "id": "wudu", "gid": 25},
		{"name": "Nga My", "id": "emei", "gid": 7},
		{"name": "Thúy Yên", "id": "cuiyan", "gid": 10},
		{"name": "Cái Bang", "id": "gaibang", "gid": 18},
		{"name": "Thiên Nhẫn", "id": "tianren", "gid": 22},
		{"name": "Võ Đang", "id": "wudang", "gid": 29},
		{"name": "Côn Lôn", "id": "kunlun", "gid": 32},
		## Vũ Hồn (bộ tự dựng theo ảnh game — tools/new_sects_gold_sets.py)
		{"name": "Vũ Hồn Anh Hào", "id": "vu_hon", "gid": 677},
		{"name": "Vũ Hồn Trấn Nhạc 1", "id": "vu_hon", "gid": 682},
		{"name": "Vũ Hồn Trấn Nhạc 2", "id": "vu_hon", "gid": 683},
		{"name": "Vũ Hồn Khai Sơn 1", "id": "vu_hon", "gid": 684},
		{"name": "Vũ Hồn Khai Sơn 2", "id": "vu_hon", "gid": 685},
		{"name": "Tiêu Dao Huyền Âm 1", "id": "tieu_dao", "gid": 686},
		{"name": "Tiêu Dao Huyền Âm 2", "id": "tieu_dao", "gid": 687},
		{"name": "Hoa Sơn Lăng Vân 1", "id": "hoa_son", "gid": 688},
		{"name": "Hoa Sơn Lăng Vân 2", "id": "hoa_son", "gid": 689},
		{"name": "Hoa Sơn Tử Tiêu 1", "id": "hoa_son", "gid": 690},
		{"name": "Hoa Sơn Tử Tiêu 2", "id": "hoa_son", "gid": 691},
		{"name": "Dương Môn Truy Phong 1", "id": "duong_gia", "gid": 692},
		{"name": "Dương Môn Truy Phong 2", "id": "duong_gia", "gid": 693},
		{"name": "Dương Môn Hạo Thiên 1", "id": "duong_gia", "gid": 694},
		{"name": "Dương Môn Hạo Thiên 2", "id": "duong_gia", "gid": 695},
	]
	for s_info in sects_data:
		var sb := SocialUi.small_button("Set " + str(s_info["name"]))
		var gid: int = s_info["gid"]
		var sname: String = s_info["name"]
		sb.pressed.connect(func() -> void:
			var c := GmManager.give_hkmp_set(target_p, gid)
			_show_toast("Đã cấp Full Set HKMP %s (%d món) cho %s!" % [sname, c, target_name])
		)
		hkmp_sects_grid.add_child(sb)
	hkmp_vb.add_child(hkmp_sects_grid)
	hkmp_sec[1].add_child(hkmp_vb)
	_content_area.add_child(hkmp_sec[0])

	# 3. Các Bộ Hoàng Kim Nổi Tiếng & Đồ Xanh Max Opt
	var sets_sec := SocialUi.info_box("⭐ Bộ Hoàng Kim Danh Tiếng & Đồ Xanh Cực Phẩm")
	var sets_grid := GridContainer.new()
	sets_grid.columns = 3
	sets_grid.add_theme_constant_override("h_separation", 10)
	sets_grid.add_theme_constant_override("v_separation", 8)

	var btn_ab := SocialUi.small_button("🌟 Cấp Trọn Bộ An Bang (4 món)")
	var btn_dq := SocialUi.small_button("🛡 Cấp Trọn Bộ Định Quốc (6 món)")
	var btn_kp := SocialUi.small_button("🎖 Cấp Trọn Bộ Kim Phong (10 món)")
	var btn_blue := SocialUi.small_button("🔵 Bộ 10 Đồ Xanh Cấp 10 (Full 6 Dòng)")
	var btn_rnd := SocialUi.small_button("🎲 10 Trang Bị Ngẫu Nhiên Cấp Độ")

	btn_ab.pressed.connect(func() -> void:
		var c := GmManager.give_an_bang_set(target_p)
		_show_toast("Đã cấp bộ An Bang (%d món) cho %s!" % [c, target_name])
	)
	btn_dq.pressed.connect(func() -> void:
		var c := GmManager.give_dinh_quoc_set(target_p)
		_show_toast("Đã cấp bộ Định Quốc (%d món) cho %s!" % [c, target_name])
	)
	btn_kp.pressed.connect(func() -> void:
		var c := GmManager.give_kim_phong_set(target_p)
		_show_toast("Đã cấp bộ Kim Phong (%d món) cho %s!" % [c, target_name])
	)
	btn_blue.pressed.connect(func() -> void:
		var c := GmManager.give_blue_set(target_p)
		_show_toast("Đã cấp 10 món Đồ Xanh Cấp 10 Full 6 dòng cho %s!" % target_name)
	)
	btn_rnd.pressed.connect(func() -> void:
		for i in 10:
			target_p.add_item(ItemGenerator.random_equipment(target_p.level))
		SaveManager.save_profile(target_p)
		SaveManager.flush_online.call_deferred()
		GmManager.profile_modified.emit(target_p)
		_show_toast("Đã cấp 10 trang bị ngẫu nhiên cho %s" % target_name)
	)

	for b in [btn_ab, btn_dq, btn_kp, btn_blue, btn_rnd]:
		b.custom_minimum_size = Vector2(230, 32)
		sets_grid.add_child(b)
	sets_sec[1].add_child(sets_grid)
	_content_area.add_child(sets_sec[0])

	# 4. Thần mã VIP, Mặt Nạ, Phi Phong, Ấn & Trang sức
	var vip_sec := SocialUi.info_box("🐎 Thần Mã VIP, Mặt Nạ, Phi Phong, Ấn & Trang Sức")
	var vip_grid := GridContainer.new()
	vip_grid.columns = 3
	vip_grid.add_theme_constant_override("h_separation", 10)
	vip_grid.add_theme_constant_override("v_separation", 8)

	var btn_pv := SocialUi.small_button("🐎 Thần Mã Phiên Vũ (Cấp 10)")
	var btn_bt := SocialUi.small_button("🐎 Chiến Mã Bôn Tiêu (Cấp 10)")
	var btn_cd := SocialUi.small_button("🐎 Chiếu Dạ Ngọc Sư Tử (Cấp 10)")
	var btn_mask := SocialUi.small_button("🎭 Bộ 5 Mặt Nạ Biến Hình (Test)")
	var btn_mantle := SocialUi.small_button("🧣 Bộ 5 Phi Phong (Test)")
	var btn_signet := SocialUi.small_button("🔱 Bộ Ấn + Trang Sức (Test)")

	btn_pv.pressed.connect(func() -> void:
		GmManager.give_horse_vip(target_p, "Phiên Vũ")
		_show_toast("Đã cấp Thần Mã Phiên Vũ cho %s!" % target_name)
	)
	btn_bt.pressed.connect(func() -> void:
		GmManager.give_horse_vip(target_p, "Bôn Tiêu")
		_show_toast("Đã cấp Chiến Mã Bôn Tiêu cho %s!" % target_name)
	)
	btn_cd.pressed.connect(func() -> void:
		GmManager.give_horse_vip(target_p, "Chiếu Dạ")
		_show_toast("Đã cấp Chiến Mã Chiếu Dạ cho %s!" % target_name)
	)
	btn_mask.pressed.connect(func() -> void:
		var c := GmManager.give_mask_set(target_p)
		_show_toast("Đã cấp %d Mặt Nạ cho %s!" % [c, target_name])
	)
	btn_mantle.pressed.connect(func() -> void:
		var c := GmManager.give_mantle_set(target_p)
		_show_toast("Đã cấp %d Phi Phong cho %s!" % [c, target_name])
	)
	btn_signet.pressed.connect(func() -> void:
		var c := GmManager.give_signet_shipin_set(target_p)
		_show_toast("Đã cấp %d món Ấn + Trang sức cho %s!" % [c, target_name])
	)

	for b in [btn_pv, btn_bt, btn_cd, btn_mask, btn_mantle, btn_signet]:
		b.custom_minimum_size = Vector2(230, 32)
		vip_grid.add_child(b)
	vip_sec[1].add_child(vip_grid)
	_content_area.add_child(vip_sec[0])

	# 5. Dược phẩm, Phúc Duyên Lộ, Huyền Tinh & Lệnh Bài
	var mat_sec := SocialUi.info_box("🧪 Dược Phẩm, Phúc Duyên Lộ, Huyền Tinh & Lệnh Bài")
	var mat_grid := GridContainer.new()
	mat_grid.columns = 3
	mat_grid.add_theme_constant_override("h_separation", 10)
	mat_grid.add_theme_constant_override("v_separation", 8)

	var btn_consumables := SocialUi.small_button("🧪 Gói Thuốc & Phúc Duyên Lộ Đại")
	var btn_gems := SocialUi.small_button("🔮 Gói Thủy Tinh & Huyền Tinh 10")
	var btn_xj10 := SocialUi.small_button("💎 3 Viên Huyền Tinh Cấp 10")

	btn_consumables.pressed.connect(func() -> void:
		var c := GmManager.give_consumables_pack(target_p)
		_show_toast("Đã cấp gói Dược Phẩm, Phúc Duyên & Lệnh Bài (%d món) cho %s!" % [c, target_name])
	)
	btn_gems.pressed.connect(func() -> void:
		var c := GmManager.give_gem_pack(target_p)
		_show_toast("Đã cấp gói Thủy Tinh & Huyền Tinh (%d món) cho %s!" % [c, target_name])
	)
	btn_xj10.pressed.connect(func() -> void:
		for i in 3:
			var xj := ItemGenerator.generate_misc(Compound.XUANJING, 10, 0, 1)
			target_p.add_item(xj)
		SaveManager.save_profile(target_p)
		SaveManager.flush_online.call_deferred()
		GmManager.profile_modified.emit(target_p)
		_show_toast("Đã cấp 3 viên Huyền Tinh Cấp 10 cho %s!" % target_name)
	)

	for b in [btn_consumables, btn_gems, btn_xj10]:
		b.custom_minimum_size = Vector2(230, 32)
		mat_grid.add_child(b)
	mat_sec[1].add_child(mat_grid)
	_content_area.add_child(mat_sec[0])

	# 6. Tiện ích dọn dẹp túi đồ
	var util_sec := SocialUi.info_box("🧹 Tiện Ích Dọn Dẹp & Quản Lý Hành Trang")
	var util_row := HBoxContainer.new()
	util_row.add_theme_constant_override("separation", 10)

	var btn_clear := SocialUi.small_button("🗑 Dọn Sạch Toàn Bộ Túi Đồ (Clear Inv)")
	var btn_sort := SocialUi.small_button("🔄 Sắp Xếp Túi Đồ (Auto-Sort)")

	btn_clear.pressed.connect(func() -> void:
		var c := GmManager.clear_inventory(target_p)
		_show_toast("Đã xóa sạch %d vật phẩm trong túi đồ của %s!" % [c, target_name])
	)
	btn_sort.pressed.connect(func() -> void:
		target_p.inventory.sort_custom(func(a: ItemInstance, b: ItemInstance) -> bool:
			if a.get_detail() != b.get_detail():
				return a.get_detail() < b.get_detail()
			return a.get_level() > b.get_level()
		)
		SaveManager.save_profile(target_p)
		SaveManager.flush_online.call_deferred()
		GmManager.profile_modified.emit(target_p)
		_show_toast("Đã sắp xếp lại toàn bộ túi đồ của %s!" % target_name)
	)

	util_row.add_child(btn_clear)
	util_row.add_child(btn_sort)
	util_sec[1].add_child(util_row)
	_content_area.add_child(util_sec[0])

# ==============================================================================
# TAB 5: QUẢN LÝ BOSS & RỚT ĐỒ
# ==============================================================================

func _build_boss_tab() -> void:
	var tuning_sec := SocialUi.info_box("⚙ Điều Chỉnh Thông Số Toàn Bộ Boss")
	var tuning_grid := GridContainer.new()
	tuning_grid.columns = 3
	tuning_grid.add_theme_constant_override("h_separation", 12)
	tuning_grid.add_theme_constant_override("v_separation", 10)

	## Máu Boss
	var hp_row := VBoxContainer.new()
	hp_row.add_child(SocialUi.label("Hệ số Máu Boss (Max HP): %.1fx" % GmManager.boss_hp_mult, SocialUi.TEXT, 13))
	var hp_btn_row := HFlowContainer.new()
	hp_btn_row.add_theme_constant_override("h_separation", 4)
	hp_btn_row.add_theme_constant_override("v_separation", 4)
	for h in [0.5, 1.0, 2.0, 5.0, 10.0]:
		var b := SocialUi.small_button("%.1fx" % h)
		b.pressed.connect(func() -> void:
			GmManager.boss_hp_mult = h
			_render_tab()
		)
		hp_btn_row.add_child(b)
	hp_row.add_child(hp_btn_row)
	tuning_grid.add_child(hp_row)

	## Dame Boss
	var dmg_row := VBoxContainer.new()
	dmg_row.add_child(SocialUi.label("Hệ số Sát thương Boss: %.1fx" % GmManager.boss_damage_mult, SocialUi.TEXT, 13))
	var dmg_btn_row := HFlowContainer.new()
	dmg_btn_row.add_theme_constant_override("h_separation", 4)
	dmg_btn_row.add_theme_constant_override("v_separation", 4)
	for d in [0.5, 1.0, 2.0, 5.0]:
		var b := SocialUi.small_button("%.1fx" % d)
		b.pressed.connect(func() -> void:
			GmManager.boss_damage_mult = d
			_render_tab()
		)
		dmg_btn_row.add_child(b)
	dmg_row.add_child(dmg_btn_row)
	tuning_grid.add_child(dmg_row)

	## Rớt đồ Boss
	var drop_row := VBoxContainer.new()
	drop_row.add_child(SocialUi.label("Hệ số Tỉ Lệ Rớt Đồ: %.1fx" % GmManager.boss_drop_mult, SocialUi.TEXT, 13))
	var drop_btn_row := HFlowContainer.new()
	drop_btn_row.add_theme_constant_override("h_separation", 4)
	drop_btn_row.add_theme_constant_override("v_separation", 4)
	for r in [1.0, 2.0, 5.0, 10.0, 20.0]:
		var b := SocialUi.small_button("%.1fx" % r)
		b.pressed.connect(func() -> void:
			GmManager.boss_drop_mult = r
			_render_tab()
		)
		drop_btn_row.add_child(b)
	drop_row.add_child(drop_btn_row)
	tuning_grid.add_child(drop_row)

	tuning_sec[1].add_child(tuning_grid)
	_content_area.add_child(tuning_sec[0])

	var radar_sec := SocialUi.info_box("🧭 Quét & Định Vị Boss Hoàng Kim (findgoldboss)")
	var radar_row := HBoxContainer.new()
	radar_row.add_theme_constant_override("separation", 10)
	var scan_btn := SocialUi.small_button("🔍 Quét Toàn Bộ Boss Đang Hoạt Động")
	radar_row.add_child(scan_btn)
	radar_sec[1].add_child(radar_row)

	var radar_results := VBoxContainer.new()
	radar_results.add_theme_constant_override("separation", 6)
	radar_sec[1].add_child(radar_results)
	_content_area.add_child(radar_sec[0])

	scan_btn.pressed.connect(func() -> void:
		for c in radar_results.get_children():
			c.queue_free()
		var found := GmManager.find_bosses()
		if found.is_empty():
			radar_results.add_child(SocialUi.label("Không phát hiện Boss Hoàng Kim nào đang sống trên map.", SocialUi.MUTED, 12))
			return
		for b in found:
			var b_row := HBoxContainer.new()
			b_row.add_theme_constant_override("separation", 10)
			var b_lbl := SocialUi.label("👹 [%s] Cấp %d · Máu: %d/%d · Cách GM: %d mét · Tọa độ: (%d, %d)" % [
				b["name"], b["level"], int(b["hp"]), int(b["max_hp"]), roundi(b["dist"]), roundi(b["pos"].x), roundi(b["pos"].y)
			], SocialUi.GOLD, 12)
			b_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			b_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var fly_btn := SocialUi.small_button("📍 Bay Đến")
			fly_btn.pressed.connect(func() -> void:
				var p_node := GmManager.get_player_node()
				if p_node:
					p_node.global_position = b["pos"]
					_show_toast("Đã bay đến vị trí của %s!" % b["name"])
			)
			b_row.add_child(b_lbl)
			b_row.add_child(fly_btn)
			radar_results.add_child(b_row)
	)

	var spawn_sec := SocialUi.info_box("👹 Triệu Hồi Đại Boss Hoàng Kim (Chuẩn 15 Phái)")
	var boss_grid := GridContainer.new()
	boss_grid.columns = 3
	boss_grid.add_theme_constant_override("h_separation", 8)
	boss_grid.add_theme_constant_override("v_separation", 8)
	spawn_sec[1].add_child(boss_grid)

	var player_node := GmManager.get_player_node()
	var spawn_pos := player_node.global_position if player_node else Vector2(200, 200)

	var sample_bosses := [
		{"name": "Huyền Giác Đại Sư", "res": "boss003", "series": 0, "level": 95, "type": "gold"},
		{"name": "Cổ Bách", "res": "boss018", "series": 0, "level": 95, "type": "gold"},
		{"name": "Gia Luật Tị Ly", "res": "boss007", "series": 0, "level": 95, "type": "gold"},
		{"name": "Đường Bất Nhiễm", "res": "boss019", "series": 1, "level": 95, "type": "gold"},
		{"name": "Bạch Doanh Doanh", "res": "boss002", "series": 1, "level": 95, "type": "gold"},
		{"name": "Lam Y Y", "res": "boss008", "series": 1, "level": 95, "type": "gold"},
		{"name": "Thanh Tuyệt Sư Thái", "res": "boss004", "series": 2, "level": 95, "type": "gold"},
		{"name": "Yên Hiểu Trái", "res": "boss006", "series": 2, "level": 95, "type": "gold"},
		{"name": "Hà Linh Phiêu", "res": "boss005", "series": 2, "level": 95, "type": "gold"},
		{"name": "Mạnh Thương Lương", "res": "boss012", "series": 3, "level": 95, "type": "gold"},
		{"name": "Hà Nhân Ngã", "res": "boss009", "series": 3, "level": 95, "type": "gold"},
		{"name": "Đoạn Mộc Duệ", "res": "boss010", "series": 3, "level": 95, "type": "gold"},
		{"name": "Tuyền Cơ Tử", "res": "boss011", "series": 4, "level": 95, "type": "gold"},
		{"name": "Từ Đại Nhạc", "res": "boss013", "series": 4, "level": 95, "type": "gold"},
		{"name": "Độc Cô Cầu Kiếm", "res": "boss015", "series": 0, "level": 100, "type": "challenge"}
	]

	for b_info in sample_bosses:
		var btn := SocialUi.small_button("Thả: %s (Cấp %d)" % [b_info["name"], b_info["level"]])
		btn.pressed.connect(func() -> void:
			var m := GmManager.spawn_boss(b_info["name"], b_info["res"], b_info["series"], b_info["level"], b_info["type"], spawn_pos)
			if m:
				_show_toast("Đã triệu hồi %s tại vị trí hiện tại!" % b_info["name"])
		)
		boss_grid.add_child(btn)

	var clear_btn := SocialUi.stone_button("🧹 Dọn Sạch Toàn Bộ Boss Đã Thả", Vector2(260, 36))
	clear_btn.pressed.connect(func() -> void:
		GmManager.clear_spawned_bosses()
		_show_toast("Đã dọn sạch các Boss do GM triệu hồi!")
	)
	spawn_sec[1].add_child(clear_btn)
	_content_area.add_child(spawn_sec[0])

# ==============================================================================
# TAB 6: XEM TÀI KHOẢN NGƯỜI CHƠI — rương, hành trang, trang bị, kỹ năng, tiền (chỉ xem)
# ==============================================================================

func _build_possess_tab() -> void:
	var online := GmManager.is_online()
	var sec := SocialUi.info_box("🔎 Xem Tài Khoản Người Chơi")
	var desc := SocialUi.label("Nhập ID nhân vật (9 số) để xem Thông tin, Trang bị đang mặc, Hành trang, Rương, Kỹ năng của người đó — chỉ xem, không sửa." + (
		"
Online: người đang online -> hồ sơ thật; người offline -> bản đã lưu (chỉ xem)." if online else "
Offline: chỉ xem được nhân vật của chính bạn."), SocialUi.TEXT, 13)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sec[1].add_child(desc)

	var id_row := HBoxContainer.new()
	id_row.add_theme_constant_override("separation", 8)
	id_row.add_child(SocialUi.label("ID nhân vật:", SocialUi.GOLD, 14))
	var id_input := SocialUi.line_edit("Nhập ID nhân vật cần xem...")
	id_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	id_input.text = _possess_target_id
	id_row.add_child(id_input)
	var view_btn := SocialUi.stone_button("🔎 XEM", Vector2(120, 34))
	id_row.add_child(view_btn)
	sec[1].add_child(id_row)
	_content_area.add_child(sec[0])

	var do_view := func() -> void:
		var id := id_input.text.strip_edges()
		_possess_target_id = id
		if id == "":
			_show_toast("Hãy nhập ID nhân vật cần xem!")
			return
		_inspect_player({"id": id, "name": id, "server": true})
	view_btn.pressed.connect(do_view)
	id_input.text_submitted.connect(func(_t: String) -> void: do_view.call())

## Mở cửa sổ xem tài khoản: online -> xin server hồ sơ thật (trả về S_GM "inspect"); có hồ sơ trên máy (bản thân) -> mở luôn.
func _inspect_player(info: Dictionary) -> void:
	var me := GameManager.local_profile
	var is_me: bool = info.get("is_self", false) or (me != null and str(me.id) == str(info.get("id", "")))
	if GmManager.is_online():   ## kể cả bản thân: online thì hồ sơ thật ở server (trừ tiền / xoá đồ cũng qua server)
		_show_toast("Đang lấy hồ sơ ID %s từ máy chủ..." % info.get("id", "?"))
		GmManager.server_act(info, "inspect")
		return
	var p: PlayerProfile = info.get("profile") if info.get("profile") is PlayerProfile else (me if is_me else null)
	if p == null:
		_show_toast("Không có hồ sơ của %s — offline chỉ xem được nhân vật của chính bạn." % info.get("name", "người chơi"))
		return
	GmInspectWindow.open_profile(get_tree().current_scene, p, {"id": str(p.id), "name": p.display_name})

# ==============================================================================
# TAB 6: NHẬT KÝ GM & THÔNG BÁO SERVER
# ==============================================================================

func _build_audit_tab() -> void:
	var bc_sec := SocialUi.info_box("📢 Phát Thông Báo Toàn Server")
	var bc_row := HBoxContainer.new()
	bc_row.add_theme_constant_override("separation", 8)
	var bc_input := SocialUi.line_edit("Nhập nội dung thông báo toàn server...")
	bc_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bc_btn := SocialUi.small_button("Phát Loa")
	bc_row.add_child(bc_input)
	bc_row.add_child(bc_btn)
	bc_sec[1].add_child(bc_row)
	_content_area.add_child(bc_sec[0])

	bc_btn.pressed.connect(func() -> void:
		var text := bc_input.text.strip_edges()
		if text != "":
			GmManager.broadcast_announcement(text)
			bc_input.text = ""
			_show_toast("Đã phát thông báo: %s" % text)
	)

	var server_sec := SocialUi.info_box("⚙ Vận Hành Máy Chủ & Chống Rollback")
	var server_row := HBoxContainer.new()
	server_row.add_theme_constant_override("separation", 10)
	var kick_all_btn := SocialUi.stone_button("💾 LƯU TOÀN BỘ TIẾN TRÌNH & KICK ALL (CHỐNG ROLLBACK)", Vector2(400, 36))
	kick_all_btn.pressed.connect(func() -> void:
		GmManager.kick_all_save_data()
		_show_toast("Đã lưu an toàn toàn bộ dữ liệu máy chủ!")
	)
	server_row.add_child(kick_all_btn)
	server_sec[1].add_child(server_row)
	_content_area.add_child(server_sec[0])

	var log_sec := SocialUi.info_box("📜 Lịch Sử Thao Tác Của Game Master (Audit Logs)")
	var log_list := VBoxContainer.new()
	log_list.add_theme_constant_override("separation", 6)
	log_sec[1].add_child(log_list)

	if GmManager.audit_logs.is_empty():
		log_list.add_child(SocialUi.label("Chưa có thao tác GM nào được ghi nhận trong phiên này.", SocialUi.MUTED, 12))
	else:
		for entry in GmManager.audit_logs:
			var item_text := "[%s] GM: %s  ·  Hành động: %s  ·  Mục tiêu: %s  ·  Chi tiết: %s" % [
				entry.get("time", ""), entry.get("gm", ""), entry.get("action", ""),
				entry.get("target", ""), entry.get("detail", "")
			]
			var l := SocialUi.label(item_text, SocialUi.TEXT, 12)
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			log_list.add_child(l)

	_content_area.add_child(log_sec[0])

func _show_toast(msg: String) -> void:
	var toast := SocialUi.banner(msg, true)
	body.add_child(toast)
	get_tree().create_timer(2.5).timeout.connect(func() -> void:
		if is_instance_valid(toast):
			toast.queue_free()
	)

# ==============================================================================
# TAB 7: QUẢN LÝ HÀO QUANG (AURA GRID & CẤP PHÁT)
# ==============================================================================

func _build_aura_tab() -> void:
	# 1. Khung chọn mục tiêu & điều khiển nhanh
	var target_sec := SocialUi.info_box("✨ Mục Tiêu Áp Dụng Hào Quang (Aura)")
	var target_row := HBoxContainer.new()
	target_row.add_theme_constant_override("separation", 10)

	var player_list := GmManager.get_player_list()
	var opt_target := OptionButton.new()
	opt_target.custom_minimum_size = Vector2(280, 34)
	var current_idx := 0
	for i in player_list.size():
		var p: Dictionary = player_list[i]
		var label_str: String = ("★ [Bản Thân] %s" % str(p.get("name", "?"))) if p.get("is_self", false) else ("👤 [Khác] %s (Cấp %d)" % [str(p.get("name", "?")), int(p.get("level", 1))])
		opt_target.add_item(label_str, i)
		if not _selected_player.is_empty() and _selected_player.get("id") == p.get("id"):
			current_idx = i

	if not player_list.is_empty():
		opt_target.selected = current_idx
		_selected_player = player_list[current_idx]

	opt_target.item_selected.connect(func(idx: int) -> void:
		if idx >= 0 and idx < player_list.size():
			_selected_player = player_list[idx]
			_render_tab()
	)
	target_row.add_child(SocialUi.label("Mục tiêu áp dụng:", SocialUi.LABEL_BLUE, 13))
	target_row.add_child(opt_target)

	var clear_btn := SocialUi.small_button("❌ Tháo Hào Quang Hiện Tại")
	clear_btn.pressed.connect(func() -> void:
		GmManager.clear_player_aura(_selected_player)
		_show_toast("Đã tháo hào quang của %s" % _selected_player.get("name", "Mục tiêu"))
		_render_tab()
	)
	target_row.add_child(clear_btn)
	target_sec[1].add_child(target_row)

	var cur_aura_id := 0
	if _selected_player.get("is_self", false) or _selected_player.get("profile") == GameManager.local_profile:
		cur_aura_id = GameManager.local_profile.gm_aura_state if GameManager.local_profile else 0
	elif _selected_player.get("profile") != null:
		cur_aura_id = _selected_player["profile"].gm_aura_state
	elif _selected_player.get("remote_node") != null:
		var r = _selected_player["remote_node"]
		cur_aura_id = int(r._aura_sprite_state) if "_aura_sprite_state" in r else 0

	var cur_aura_info := AuraDatabase.get_by_state(cur_aura_id)
	var cur_name: String = str(cur_aura_info.get("name", "Chưa trang bị" if cur_aura_id == 0 else "State #%d" % cur_aura_id))
	var status_lbl := SocialUi.label("Hào quang đang mang: %s" % cur_name, SocialUi.LABEL_GREEN if cur_aura_id > 0 else SocialUi.MUTED, 12)
	target_sec[1].add_child(status_lbl)
	_content_area.add_child(target_sec[0])

	# 2. Bộ lọc danh mục & Tìm kiếm
	var filter_sec := SocialUi.info_box("🏷 Bộ Lọc & Tìm Kiếm Hào Quang")
	var cat_row := HFlowContainer.new()
	cat_row.add_theme_constant_override("h_separation", 6)
	cat_row.add_theme_constant_override("v_separation", 4)
	cat_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var categories := AuraDatabase.get_categories()
	for cat in categories:
		var btn := SocialUi.small_button(cat)
		if cat == _aura_filter_category:
			GameUi.set_active(btn, true)
		btn.pressed.connect(func() -> void:
			_aura_filter_category = cat
			_render_tab()
		)
		cat_row.add_child(btn)
	filter_sec[1].add_child(cat_row)

	var search_row := HBoxContainer.new()
	search_row.add_theme_constant_override("separation", 8)
	var search_input := SocialUi.line_edit("Tìm theo tên hoặc từ khóa hào quang...")
	search_input.text = _aura_search_keyword
	search_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_input.text_changed.connect(func(new_text: String) -> void:
		_aura_search_keyword = new_text.strip_edges()
	)
	var apply_search_btn := SocialUi.small_button("🔍 Lọc Danh Sách")
	apply_search_btn.pressed.connect(func() -> void:
		_render_tab()
	)
	search_row.add_child(search_input)
	search_row.add_child(apply_search_btn)
	filter_sec[1].add_child(search_row)
	_content_area.add_child(filter_sec[0])

	# 3. Lưới hiển thị danh sách Hào Quang (Grid)
	var grid_sec := SocialUi.info_box("🌟 Danh Sách Hào Quang Võ Lâm (Grid View - %s)" % _aura_filter_category)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var all_auras := AuraDatabase.get_all()
	var kw := _aura_search_keyword.to_lower()
	var shown_count := 0

	for item in all_auras:
		var cat: String = str(item.get("category", "Khác"))
		var a_name: String = str(item.get("name", ""))
		var state_id: int = int(item.get("state_id", 0))

		if _aura_filter_category != "Tất Cả" and cat != _aura_filter_category:
			continue
		if kw != "" and not a_name.to_lower().contains(kw) and not str(state_id).contains(kw):
			continue

		shown_count += 1
		var card := _build_aura_card(item, cur_aura_id == state_id)
		grid.add_child(card)

	if shown_count == 0:
		var empty_lbl := SocialUi.label("Không tìm thấy hào quang nào phù hợp với bộ lọc.", SocialUi.MUTED, 13)
		grid_sec[1].add_child(empty_lbl)
	else:
		grid_sec[1].add_child(grid)
	_content_area.add_child(grid_sec[0])

func _build_aura_card(item: Dictionary, is_active: bool) -> Control:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(185, 175)
	var border_color := GameUi.GOLD if is_active else Color(0.25, 0.3, 0.4, 0.6)
	var bg_color := Color(0.18, 0.22, 0.15, 0.95) if is_active else Color(0.12, 0.16, 0.22, 0.85)
	card.add_theme_stylebox_override("panel", GameUi.box(bg_color, border_color, 6, 2 if is_active else 1, 6))

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER

	# Thumbnail image (72x72)
	var thumb_rect := TextureRect.new()
	thumb_rect.custom_minimum_size = Vector2(72, 72)
	thumb_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var tex := AuraDatabase.get_thumb(str(item.get("thumb", "")))
	if tex != null:
		thumb_rect.texture = tex
	vb.add_child(thumb_rect)

	# Name label
	var name_lbl := Label.new()
	name_lbl.text = str(item.get("name", "Aura"))
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.add_theme_font_size_override("font_size", 11)
	name_lbl.add_theme_color_override("font_color", GameUi.GOLD if is_active else GameUi.TEXT)
	name_lbl.custom_minimum_size = Vector2(170, 28)
	vb.add_child(name_lbl)

	# Category badge
	var cat_lbl := Label.new()
	cat_lbl.text = "[%s]" % str(item.get("category", "Khác"))
	cat_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cat_lbl.add_theme_font_size_override("font_size", 9)
	cat_lbl.add_theme_color_override("font_color", GameUi.MUTED)
	vb.add_child(cat_lbl)

	# Action button
	var btn_text := "✔ Đang Mang" if is_active else "Gắn Hào Quang"
	var btn := SocialUi.small_button(btn_text)
	btn.custom_minimum_size = Vector2(150, 26)
	if is_active:
		GameUi.set_active(btn, true)
	var sid: int = int(item.get("state_id", 0))
	btn.pressed.connect(func() -> void:
		GmManager.set_player_aura(_selected_player, sid)
		_show_toast("Đã gắn %s cho %s!" % [item.get("name"), _selected_player.get("name", "mục tiêu")])
		_render_tab()
	)
	vb.add_child(btn)

	card.add_child(vb)
	return card

# ==============================================================================
# TAB 9: LỊCH SỰ KIỆN NĂM — GM đặt ngày bắt đầu / kết thúc để thử theo giờ thật; "Mặc định" về lịch gốc.
# Online: gửi server (C_EVENT gm_time / gm_reset) -> lưu ở server tài khoản, mọi tiến trình + mọi người chơi nhận (S_EVENT_TIMES).
# Offline: lưu trên máy (user://seasonal_event_override.json). Hộp sự kiện chỉ rơi khi chơi online.
# ==============================================================================

func _build_events_tab() -> void:
	var online := NetClient.is_in_world()
	var head := SocialUi.info_box("📅 Lịch Sự Kiện Năm")
	var note := SocialUi.label(("ONLINE — lưu trên máy chủ, áp cho mọi người chơi và mọi máy chủ (≈5 giây)." if online
		else "OFFLINE — chỉ áp trên máy này.") + "  Ngày nhập dạng dd/mm/yyyy (giờ Việt Nam); kết thúc tính hết ngày đó.",
		SocialUi.MUTED, 12)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head[1].add_child(note)
	_content_area.add_child(head[0])
	var now := SeasonalEvents.now_unix()
	for row in SeasonalEvents.sorted_events(now):
		_content_area.add_child(_event_gm_row(row["event"], row["period"], now, online))

func _event_gm_row(ev: Dictionary, per: Dictionary, now: int, online: bool) -> Control:
	var box := SocialUi.info_box()
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	box[1].add_child(line)
	var cover := SeasonalEventUi.cover_item(ev)
	if cover != "":
		line.add_child(SeasonalEventUi.icon_cell(cover, 0, 36))
	var info := VBoxContainer.new()
	info.custom_minimum_size.x = 260
	var gm: bool = per.get("gm", false)
	var st := SeasonalEventUi.status_of(per, now)
	info.add_child(SocialUi.label(str(ev.get("name", "")) + ("   [GM đặt lịch]" if gm else ""), Color(1.0, 0.8, 0.35) if gm else SocialUi.TEXT, 13))
	info.add_child(SocialUi.label("%s – %s   %s" % [SeasonalEvents.format_date(per["start"]), SeasonalEvents.format_date(per["end"]),
		str(st.get("text", ""))], st.get("color", SocialUi.MUTED), 11))
	line.add_child(info)
	var start_in := SocialUi.line_edit("bắt đầu dd/mm/yyyy")
	start_in.custom_minimum_size.x = 120
	start_in.text = SeasonalEvents.format_date(per["start"])
	var end_in := SocialUi.line_edit("kết thúc dd/mm/yyyy")
	end_in.custom_minimum_size.x = 120
	end_in.text = SeasonalEvents.format_date(per["end"])
	line.add_child(start_in)
	line.add_child(SocialUi.label("→", SocialUi.MUTED, 13))
	line.add_child(end_in)
	var ev_id := str(ev["id"])
	var b_save := SocialUi.small_button("Lưu")
	b_save.pressed.connect(func() -> void:
		var a := _parse_vn_date(start_in.text)
		var b := _parse_vn_date(end_in.text)
		if a < 0 or b < 0:
			_show_toast("Ngày không hợp lệ (dd/mm/yyyy).")
			return
		_gm_set_event(ev_id, a, b + SeasonalEvents.DAY - 1, online))
	line.add_child(b_save)
	var b_now := SocialUi.small_button("Kích hoạt ngay (7 ngày)")
	b_now.tooltip_text = "Bắt đầu từ 0:00 hôm nay, kết thúc hết ngày thứ 7 — để thử theo giờ thật."
	b_now.pressed.connect(func() -> void:
		var d := SeasonalEvents.vn_date(SeasonalEvents.now_unix())
		var today := SeasonalEvents.vn_midnight(int(d["year"]), int(d["month"]), int(d["day"]))
		_gm_set_event(ev_id, today, today + 7 * SeasonalEvents.DAY - 1, online))
	line.add_child(b_now)
	var b_def := SocialUi.small_button("Mặc định")
	b_def.disabled = not gm and SeasonalEvents.get_override(ev_id).is_empty()
	b_def.tooltip_text = "Xoá lịch GM, về lịch gốc của sự kiện."
	b_def.pressed.connect(func() -> void:
		if online:
			NetClient.send_event("gm_reset", {"ev": ev_id})
			_await_event_server()
		else:
			SeasonalEvents.clear_override(ev_id)
			_show_toast("%s: về lịch mặc định." % ev.get("name", ""))
			_render_tab())
	line.add_child(b_def)
	var b_lim := SocialUi.small_button("▸ Giới hạn dùng")
	b_lim.tooltip_text = "Số lần mỗi tài khoản được dùng / mở từng vật phẩm của sự kiện trong 1 đợt."
	line.add_child(b_lim)
	var lim_box := _event_limit_box(ev, online)
	lim_box.visible = false
	box[1].add_child(lim_box)
	b_lim.pressed.connect(func() -> void:
		lim_box.visible = not lim_box.visible
		b_lim.text = ("▾" if lim_box.visible else "▸") + " Giới hạn dùng")
	return box[0]

## Giới hạn dùng từng vật phẩm của 1 sự kiện: mỗi món 1 dòng [icon, tên, ô số lần, Lưu, Mặc định].
## Online: gửi server (gm_limit / gm_limit_reset), server giữ + chặn thật; máy GM cũng áp để hiển thị đúng.
func _event_limit_box(ev: Dictionary, online: bool) -> VBoxContainer:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	var tip := SocialUi.label("Số lần tối đa mỗi tài khoản được dùng / mở vật phẩm trong 1 đợt (0 = khoá). Người đã dùng quá số mới chỉ bị chặn dùng tiếp.", SocialUi.MUTED, 11)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(tip)
	var usables: Variant = ev.get("usables", {})
	var ids: Array = (usables as Dictionary).keys() if usables is Dictionary else []
	for mid in ids:
		var m := str(mid)
		if not SeasonalEvents.is_usable(m):
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.add_child(SeasonalEventUi.icon_cell(m, 0, 28))
		var nm := SocialUi.label(SeasonalEvents.item_name(m), SocialUi.TEXT, 12)
		nm.custom_minimum_size.x = 220
		row.add_child(nm)
		var edit := SocialUi.line_edit("số lần")
		edit.custom_minimum_size.x = 80
		edit.text = str(SeasonalEvents.use_limit_of(m))
		row.add_child(edit)
		var gm_set := SeasonalEvents.use_limit_override(m) >= 0
		row.add_child(SocialUi.label("[GM đặt]" if gm_set else "(mặc định)", Color(1.0, 0.8, 0.35) if gm_set else SocialUi.MUTED, 11))
		var b_save := SocialUi.small_button("Lưu")
		b_save.pressed.connect(func() -> void:
			if not edit.text.strip_edges().is_valid_int():
				_show_toast("Nhập số lần là số nguyên.")
				return
			_gm_set_use_limit(m, int(edit.text.strip_edges()), online))
		row.add_child(b_save)
		var b_def := SocialUi.small_button("Mặc định")
		b_def.disabled = not gm_set
		b_def.pressed.connect(func() -> void:
			_gm_set_use_limit(m, -1, online))
		row.add_child(b_def)
		vb.add_child(row)
	return vb

## n < 0 = về mặc định.
func _gm_set_use_limit(mid: String, n: int, online: bool) -> void:
	if online:
		if n < 0:
			NetClient.send_event("gm_limit_reset", {"item": mid})
		else:
			NetClient.send_event("gm_limit", {"item": mid, "limit": n})
		_await_event_server()
	var err := ""
	if n < 0:
		SeasonalEvents.clear_use_limit(mid, not online)
	else:
		err = SeasonalEvents.set_use_limit(mid, n, not online)
	if not online:
		_show_toast(err if err != "" else ("%s: về mặc định." % SeasonalEvents.item_name(mid) if n < 0
			else "%s: tối đa %d lần / tài khoản / đợt." % [SeasonalEvents.item_name(mid), n]))
	_render_tab()

func _gm_set_event(ev_id: String, start: int, end: int, online: bool) -> void:
	if online:
		NetClient.send_event("gm_time", {"ev": ev_id, "start": start, "end": end})   ## server trả S_NOTICE + S_EVENT_TIMES
		_await_event_server()
		return
	var err := SeasonalEvents.set_override(ev_id, start, end)
	_show_toast(err if err != "" else "Đã đặt lịch %s – %s." % [SeasonalEvents.format_date(start), SeasonalEvents.format_date(end)])
	_render_tab()

# ==============================================================================
# TAB 10: TRỜI & MÙA — bật / tắt ngày-đêm + hiệu ứng, chọn buổi (đồng hồ nhảy tới đầu buổi rồi chạy tiếp), chọn hiệu ứng.
# Online: gửi server (C_EVENT gm_world_env) -> lưu ở server tài khoản, server gửi NGAY S_WORLD_ENV cho mọi người đang chơi
# (tiến trình khác — Vượt Ải, Tống Kim... — nhận qua heartbeat ~5 giây). Offline: lưu trên máy (WorldClock.LOCAL_FILE).
# ==============================================================================

func _build_world_tab() -> void:
	var online := NetClient.is_in_world()
	var cfg := WorldClock.config()
	var on: bool = cfg["enabled"]
	var head := SocialUi.info_box("🌗 Trời & Mùa")
	var note := SocialUi.label(("ONLINE — áp ngay cho MỌI người chơi đang online, lưu trên máy chủ." if online
		else "OFFLINE — chỉ áp trên máy này.") + "  1 ngày trong game = 4 tiếng thật, lặp lại liên tục.",
		SocialUi.MUTED, 12)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head[1].add_child(note)
	var left := WorldClock.seconds_to_next_cycle()
	var s_auto := int(cfg.get("season", -1)) < 0
	var wm_cfg := int(cfg.get("weather_mask", -1))
	var w_auto := wm_cfg < 0
	head[1].add_child(SocialUi.label("Hiện tại: %s · %s%s" % [WorldClock.phase_name(), WorldClock.combo_name(),
		("   (đổi sau %d giờ %02d phút)" % [floori(left / 3600.0), floori((left % 3600) / 60.0)]) if (s_auto or w_auto) else "   (GM cố định)"]
		if on else "Hiện tại: ĐANG TẮT — không tối, không hiệu ứng, không sương mù.",
		SocialUi.LABEL_GREEN if on else SocialUi.WARN, 14))
	_content_area.add_child(head[0])

	var box := SocialUi.info_box()
	_content_area.add_child(box[0])
	box[1].add_child(_world_row("Chức năng", [["Bật", on, {"enabled": true}], ["Tắt", not on, {"enabled": false}]], online))
	var ph := WorldClock.phase()
	var phases := []
	for p in [WorldClock.Phase.DAY, WorldClock.Phase.AFTERNOON, WorldClock.Phase.NIGHT]:
		phases.append([WorldClock.phase_name(p), on and ph == p, {"enabled": true, "phase": p}])
	box[1].add_child(_world_row("Buổi", phases, online))
	var hint := SocialUi.label("Chọn buổi: đồng hồ nhảy tới đầu buổi đó rồi chạy tiếp như thường — VD chọn Ban đêm thì hết đêm (40 phút) "
		+ "sẽ sang ban ngày (3 tiếng), buổi chiều (20 phút) rồi lại đêm. Nhóm Mùa & Thời tiết mix độc lập; 3 hiệu ứng Sương mù / Mưa nhỏ / Mưa sấm chớp "
		+ "có thể bật SONG SONG cùng lúc (chiếm tổng 20%, Trời quang 80% khi ngẫu nhiên).", SocialUi.MUTED, 11)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box[1].add_child(hint)
	var seasons := [["Ngẫu nhiên", s_auto, {"enabled": true, "season": -1}]]
	for s in WorldClock.SEASON_WEATHERS:
		seasons.append([WorldClock.season_name(s), int(cfg.get("season", -1)) == s, {"enabled": true, "season": s}])
	box[1].add_child(_world_row("Mùa", seasons, online))
	var weathers := [
		["Ngẫu nhiên", w_auto, {"enabled": true, "weather_mask": -1}],
		[WorldClock.weather_name(WorldClock.Weather.SUONG_MU), not w_auto and (wm_cfg & WorldClock.FLAG_SUONG_MU) != 0,
			{"enabled": true, "toggle_weather_flag": WorldClock.FLAG_SUONG_MU}],
		[WorldClock.weather_name(WorldClock.Weather.MUA_NHO), not w_auto and (wm_cfg & WorldClock.FLAG_MUA_NHO) != 0,
			{"enabled": true, "toggle_weather_flag": WorldClock.FLAG_MUA_NHO}],
		[WorldClock.weather_name(WorldClock.Weather.MUA_SAM), not w_auto and (wm_cfg & WorldClock.FLAG_MUA_SAM) != 0,
			{"enabled": true, "toggle_weather_flag": WorldClock.FLAG_MUA_SAM}],
		[WorldClock.weather_name(WorldClock.Weather.TROI_QUANG), not w_auto and wm_cfg == 0,
			{"enabled": true, "weather_mask": 0}],
	]
	box[1].add_child(_world_row("Thời tiết", weathers, online))

	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_END
	var b_def := SocialUi.small_button("Về mặc định")
	b_def.tooltip_text = "Bật, Mùa & Thời tiết ngẫu nhiên mỗi 4 tiếng (80% Trời quang, 20% 3 hiệu ứng đơn/song song), đồng hồ theo giờ thật."
	b_def.disabled = on and s_auto and w_auto and int(cfg["shift"]) == 0
	b_def.pressed.connect(func() -> void: _gm_world({"enabled": true, "season": -1, "weather": -1, "weather_mask": -1, "reset": true}, online))
	foot.add_child(b_def)
	box[1].add_child(foot)

## 1 hàng nút chọn: [nhãn, đang chọn, lệnh gửi].
func _world_row(title: String, items: Array, online: bool) -> Control:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 6)
	var t := SocialUi.label(title + ":", SocialUi.LABEL_BLUE, 13)
	t.custom_minimum_size.x = 90
	line.add_child(t)
	for it in items:
		var b := GameUi.button(str(it[0]), GameUi.TAB)
		b.custom_minimum_size = Vector2(104, 32)
		b.add_theme_font_size_override("font_size", 12)
		GameUi.set_active(b, bool(it[1]))
		var cmd: Dictionary = it[2]
		b.pressed.connect(func() -> void: _gm_world(cmd, online))
		line.add_child(b)
	return line

## Gửi lệnh trời: {enabled?, season?, weather_mask?, toggle_weather_flag?, phase?, reset?}. Online -> server; offline -> máy này.
func _gm_world(cmd: Dictionary, online: bool) -> void:
	var cfg := WorldClock.config()
	var ph: int = int(cmd.get("phase", -1))
	var next_mask: int = int(cfg.get("weather_mask", -1))
	if cmd.get("reset", false):
		next_mask = -1
	elif cmd.has("toggle_weather_flag"):
		var cur_m := maxi(0, next_mask)
		next_mask = cur_m ^ int(cmd["toggle_weather_flag"])
	elif cmd.has("weather_mask"):
		next_mask = clampi(int(cmd["weather_mask"]), -1, WorldClock.MASK_ALL)
	var next_weather: int = -1 if next_mask < 0 else int(WorldClock.primary_weather_of_mask(next_mask))
	var d := {"enabled": cmd.get("enabled", cfg["enabled"]),
		"season": cmd.get("season", cfg.get("season", -1)),
		"weather": next_weather,
		"weather_mask": next_mask,
		"phase": -1}
	if cmd.get("reset", false):
		d["shift"] = 0
	elif ph >= 0:
		## Tự tính shift theo lịch mới 180/20/40 (đã cộng server_offset) và gửi phase = -1 để
		## kể cả game server online chưa build lại vẫn đặt đúng mốc Buổi chiều (180.1p) / Ban đêm (200.1p).
		d["shift"] = WorldClock.shift_for_phase(ph)
	if online:
		## Áp trước gm_season / gm_weather_mask cục bộ phòng trường hợp server cũ chưa truyền 2 khóa này về trong S_WORLD_ENV
		var local_changed := false
		if cmd.has("season") or cmd.get("reset", false):
			WorldClock.gm_season = clampi(int(d["season"]), -1, WorldClock.Weather.DONG)
			local_changed = true
		if cmd.has("weather_mask") or cmd.has("toggle_weather_flag") or cmd.get("reset", false):
			WorldClock.gm_weather_mask = next_mask
			WorldClock.gm_weather = next_weather
			local_changed = true
		NetClient.send_event("gm_world_env", d)   ## server trả S_WORLD_ENV + S_NOTICE cho mọi người
		if local_changed:
			_render_tab()
		_await_event_server()
		return
	var shift: int = int(d.get("shift", cfg["shift"]))
	WorldClock.set_local_config({"enabled": d["enabled"], "season": d["season"], "weather": next_weather, "weather_mask": next_mask, "shift": shift})
	_show_toast("Đã đổi trời: %s · %s." % [WorldClock.phase_name(), WorldClock.combo_name()] if WorldClock.is_enabled()
		else "Đã tắt hiệu ứng trời.")
	_render_tab()

## Online: chờ server trả lời lệnh lịch GM. Có câu báo (S_NOTICE) -> hiện lên; 5 giây không có gì -> server đang chạy bản cũ
## (chưa có lệnh gm_time / gm_reset — bỏ qua im lặng) hoặc mất kết nối.
var _event_wait := 0

func _await_event_server() -> void:
	_event_wait += 1
	var ticket := _event_wait
	_show_toast("Đã gửi lên máy chủ, chờ xác nhận…")
	var answered := [false]
	var on_notice := func(text: String) -> void:
		if ticket == _event_wait and not answered[0]:
			answered[0] = true
			_show_toast(text)
	NetClient.server_notice.connect(on_notice)
	await get_tree().create_timer(5.0).timeout
	if NetClient.server_notice.is_connected(on_notice):
		NetClient.server_notice.disconnect(on_notice)
	if ticket == _event_wait and not answered[0] and is_inside_tree():
		_show_toast("Máy chủ không phản hồi — máy chủ đang chạy bản cũ chưa có lịch sự kiện GM (build lại: bash server/dev.sh up) hoặc mất kết nối.")

## "dd/mm/yyyy" -> 0:00 giờ VN (unix), -1 nếu sai.
static func _parse_vn_date(text: String) -> int:
	var p := text.strip_edges().replace("-", "/").replace(".", "/").split("/")
	if p.size() != 3 or not (p[0].is_valid_int() and p[1].is_valid_int() and p[2].is_valid_int()):
		return -1
	var d := int(p[0])
	var m := int(p[1])
	var y := int(p[2])
	if y < 2000 or y > 2100 or m < 1 or m > 12 or d < 1:
		return -1
	var leap := (y % 4 == 0 and y % 100 != 0) or y % 400 == 0
	var dim: int = [31, 29 if leap else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][m - 1]
	if d > dim:
		return -1
	return SeasonalEvents.vn_midnight(y, m, d)
