extends Control
class_name BattleStatsHud
## Bảng thống kê bên trái màn hình (ảnh 2) + Bảng Chiến báo Top 10 (ảnh 3) cho Chiến Trường Tống Kim.
##   - Góc trái có nút "Thống kê" để bật/tắt bảng thống kê chi tiết.
##   - Trong bảng thống kê có banner Liên sát, thông số trận, 3 dòng hạ gục gần nhất, nút "Chiến báo".
##   - Nút "Chiến báo" (hoặc phím ~) bật/tắt bảng Thành tích cá nhân & Top 10 người chơi.

signal leave_requested
signal report_toggled(opened: bool)

const SIDE_NAMES := {"song": "Tống", "jin": "Kim"}
const COLOR_SONG := Color(0.98, 0.68, 0.32)
const COLOR_JIN := Color(0.68, 0.56, 1.0)
const COLOR_GREEN := Color(0.35, 0.92, 0.45)
const COLOR_CREAM := Color(0.92, 0.88, 0.78)
const COLOR_MUTED := Color(0.76, 0.72, 0.64)
const COLOR_BORDER := Color(0.50, 0.42, 0.25, 0.88)
const COLOR_BG := Color(0.05, 0.04, 0.03, 0.58)
const LEFT_X := 12.0
const DEFAULT_LEFT_TOP := 112.0   ## khi không thấy hàng nút góc trái: avatar ~70px + hàng nút 72..104
const LEFT_GAP := 8.0
## Các khối HUD góc trên trái mà bảng Thống kê phải nằm dưới (tìm theo tên node).
const LEFT_BLOCKERS := ["TopLeftActionBar"]

var _layout_t := 0.0

var _stats_open := true
var _report_open := false
var _last_state: Dictionary = {}
var _side := ""
var _my_name := ""

var _left_wrap: VBoxContainer
var _toggle_btn: Button
var _stats_body: VBoxContainer

var _streak_panel: PanelContainer
var _streak_num_lbl: Label
var _streak_title_lbl: Label

var _song_score_lbl: Label
var _jin_score_lbl: Label
var _left_val_lbl: Label
var _marshal_val_lbl: Label
var _side_val_lbl: Label
var _me_val_lbl: Label
var _kd_val_lbl: Label
var _pop_val_lbl: Label
var _fps_val_lbl: Label
var _feed_box: VBoxContainer

var _report_btn: Button

var _report_panel: PanelContainer
var _report_header_lbl: Label
var _report_pk_lbl: Label
var _report_death_lbl: Label
var _report_pts_lbl: Label
var _report_streak_lbl: Label
var _report_max_streak_lbl: Label
var _report_rows_box: VBoxContainer

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_left_stats()
	_build_report_overlay()
	set_process(true)

func _process(delta: float) -> void:
	# Hàng nút góc trái có thể dựng sau / đổi cỡ -> dò lại vị trí 2 lần mỗi giây (rẻ).
	_layout_t -= delta
	if _layout_t <= 0.0:
		_layout_t = 0.5
		_layout_left()
	if _fps_val_lbl and _stats_open:
		_fps_val_lbl.text = "%d / giây" % Engine.get_frames_per_second()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_QUOTELEFT:
			toggle_report()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_ESCAPE and _report_open:
			set_report_open(false)
			get_viewport().set_input_as_handled()

func set_player_info(p_side: String, p_name: String) -> void:
	_side = p_side
	_my_name = p_name

func toggle_stats() -> void:
	set_stats_open(not _stats_open)

func set_stats_open(opened: bool) -> void:
	_stats_open = opened
	if _stats_body:
		_stats_body.visible = opened
	if _toggle_btn:
		_toggle_btn.text = "▼ Thống kê" if opened else "▶ Thống kê"

func toggle_report() -> void:
	set_report_open(not _report_open)

func set_report_open(opened: bool) -> void:
	_report_open = opened
	if _report_panel:
		_report_panel.visible = opened
		if opened:
			_layout_report.call_deferred()
	if _report_btn:
		_report_btn.text = "▲ Chiến báo" if opened else "▼ Chiến báo"
	report_toggled.emit(opened)

func update_state(s: Dictionary) -> void:
	_last_state = s
	var phase := str(s.get("phase", ""))
	var left := int(s.get("left", 0))
	var song_pts := int(s.get("song_points", 0))
	var jin_pts := int(s.get("jin_points", 0))
	var song_cnt := int(s.get("song", 0))
	var jin_cnt := int(s.get("jin", 0))
	var me: Dictionary = s.get("me", {})
	if _side == "" and me.has("side"):
		_side = str(me.get("side", ""))
	var my_pts := int(me.get("points", 0))
	var kills := int(me.get("kills", 0))
	var deaths := int(me.get("deaths", 0))
	var streak := int(me.get("streak", 0))
	var max_streak := int(me.get("max_streak", 0))

	# 1. Banner Liên sát
	if _streak_panel:
		_streak_panel.visible = streak > 0
		if streak > 0:
			_streak_num_lbl.text = str(streak)
			_streak_title_lbl.text = _streak_rank_title(streak)

	# 2. Bảng thống kê bên trái
	_song_score_lbl.text = "Tống %d" % song_pts
	_jin_score_lbl.text = "%d Kim" % jin_pts
	if phase == "ended":
		_left_val_lbl.text = "Kết thúc"
	else:
		_left_val_lbl.text = "%d:%02d" % [left / 60, left % 60]

	var marshals: Dictionary = s.get("marshals", {})
	_marshal_val_lbl.text = _format_marshal(phase, marshals)

	_side_val_lbl.text = SIDE_NAMES.get(_side, "?")
	_side_val_lbl.add_theme_color_override("font_color", COLOR_SONG if _side == "song" else COLOR_JIN)
	_me_val_lbl.text = "%d điểm · %s" % [my_pts, _military_rank(my_pts)]
	_kd_val_lbl.text = "%d / %d" % [kills, deaths]
	_pop_val_lbl.text = "%d / %d" % [song_cnt, jin_cnt]

	# Kill feed (tối đa 3 dòng)
	var feed: Array = s.get("kill_feed", [])
	_rebuild_kill_feed(feed)

	# 3. Bảng Chiến báo (ảnh 3)
	var mins := ceili(float(left) / 60.0)
	var phase_tag := "Báo danh" if phase == "signup" else ("Kết thúc" if phase == "ended" else "#Bảo vệ nguyên soái")
	_report_header_lbl.text = "%s    Sơ cấp    Tống %d : Kim %d    còn %d phút" % [phase_tag, song_pts, jin_pts, mins]
	_report_pk_lbl.text = str(kills)
	_report_death_lbl.text = str(deaths)
	_report_pts_lbl.text = str(my_pts)
	_report_streak_lbl.text = str(streak)
	_report_max_streak_lbl.text = str(max_streak)

	var top: Array = s.get("top", [])
	_rebuild_leaderboard(top)

func update_result(msg: Dictionary) -> void:
	var merged := _last_state.duplicate()
	merged["phase"] = "ended"
	merged["left"] = 0
	merged["song_points"] = int(msg.get("song_points", merged.get("song_points", 0)))
	merged["jin_points"] = int(msg.get("jin_points", merged.get("jin_points", 0)))
	if msg.has("me"):
		merged["me"] = msg["me"]
	if msg.has("top"):
		merged["top"] = msg["top"]
	update_state(merged)

# ------------------------------------------------------------------ dựng UI

func _build_left_stats() -> void:
	_left_wrap = VBoxContainer.new()
	# Neo góc trên trái, NẰM DƯỚI avatar + hàng nút góc trái (TopLeftActionBar) — xem _layout_left().
	_left_wrap.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_left_wrap.position = Vector2(LEFT_X, DEFAULT_LEFT_TOP)
	_left_wrap.add_theme_constant_override("separation", 4)
	_left_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_left_wrap)

	var top_bar := HBoxContainer.new()
	top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left_wrap.add_child(top_bar)

	_toggle_btn = _make_btn("▼ Thống kê", Vector2(118, 28))
	_toggle_btn.pressed.connect(toggle_stats)
	top_bar.add_child(_toggle_btn)

	_stats_body = VBoxContainer.new()
	_stats_body.add_theme_constant_override("separation", 4)
	_stats_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left_wrap.add_child(_stats_body)

	# Banner Liên sát
	_streak_panel = PanelContainer.new()
	_streak_panel.visible = false
	_streak_panel.add_theme_stylebox_override("panel", _box_style(Color(0.08, 0.05, 0.04, 0.60), Color(0.65, 0.35, 0.20, 0.85), 3, 6))
	_stats_body.add_child(_streak_panel)

	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 3)
	_streak_panel.add_child(sv)

	var sh := HBoxContainer.new()
	sh.add_theme_constant_override("separation", 8)
	sv.add_child(sh)

	_streak_num_lbl = _lbl("0", Color(0.98, 0.38, 0.25), 24, HORIZONTAL_ALIGNMENT_LEFT, true)
	sh.add_child(_streak_num_lbl)

	var st_col := VBoxContainer.new()
	st_col.add_theme_constant_override("separation", 0)
	sh.add_child(st_col)
	st_col.add_child(_lbl("LIÊN SÁT", COLOR_MUTED, 10))
	_streak_title_lbl = _lbl("Độc Cô Cầu Bại", COLOR_CREAM, 13, HORIZONTAL_ALIGNMENT_LEFT, true)
	st_col.add_child(_streak_title_lbl)

	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(0, 3)
	bar.color = Color(0.95, 0.45, 0.18, 0.95)
	sv.add_child(bar)

	# Khung chính: Chiến trường Tống Kim
	var main_panel := PanelContainer.new()
	main_panel.custom_minimum_size = Vector2(246, 0)
	main_panel.add_theme_stylebox_override("panel", _box_style(COLOR_BG, COLOR_BORDER, 3, 8))
	_stats_body.add_child(main_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 3)
	main_panel.add_child(vbox)

	vbox.add_child(_lbl("Chiến trường Tống Kim", COLOR_CREAM, 13, HORIZONTAL_ALIGNMENT_CENTER, true))
	vbox.add_child(_hline(Color(0.45, 0.38, 0.24, 0.65)))

	var score_row := HBoxContainer.new()
	vbox.add_child(score_row)
	_song_score_lbl = _lbl("Tống 0", COLOR_SONG, 13, HORIZONTAL_ALIGNMENT_LEFT, true)
	_song_score_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_jin_score_lbl = _lbl("0 Kim", COLOR_JIN, 13, HORIZONTAL_ALIGNMENT_RIGHT, true)
	_jin_score_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	score_row.add_child(_song_score_lbl)
	score_row.add_child(_jin_score_lbl)

	_left_val_lbl = _add_kv(vbox, "Còn lại", "00:00", COLOR_GREEN)
	_marshal_val_lbl = _add_kv(vbox, "Nguyên soái", "Chờ khai chiến", COLOR_SONG)
	_side_val_lbl = _add_kv(vbox, "Phe bạn", "?", COLOR_SONG)
	_me_val_lbl = _add_kv(vbox, "Bạn", "0 điểm · Binh sĩ", COLOR_GREEN)
	_kd_val_lbl = _add_kv(vbox, "Hạ / chết", "0 / 0", COLOR_GREEN)
	_pop_val_lbl = _add_kv(vbox, "Quân số", "0 / 0", COLOR_GREEN)
	_fps_val_lbl = _add_kv(vbox, "Khung hình", "60 / giây", COLOR_GREEN)

	_feed_box = VBoxContainer.new()
	_feed_box.add_theme_constant_override("separation", 1)
	vbox.add_child(_feed_box)

	# Nút Chiến báo nằm TRONG khung, dưới cùng giữa (chỗ nút Rời trận cũ)
	var report_wrap := CenterContainer.new()
	report_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(report_wrap)
	_report_btn = _make_btn("▼ Chiến báo", Vector2(116, 26))
	_report_btn.pressed.connect(toggle_report)
	report_wrap.add_child(_report_btn)

func _build_report_overlay() -> void:
	_report_panel = PanelContainer.new()
	_report_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_report_panel.visible = false
	_report_panel.clip_contents = true
	_report_panel.add_theme_stylebox_override("panel", _box_style(Color(0.03, 0.04, 0.04, 0.62), Color(0.25, 0.78, 0.78, 0.75), 4, 12))
	add_child(_report_panel)
	get_viewport().size_changed.connect(_layout_report)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 6)
	_report_panel.add_child(root)

	# Header + nút đóng
	var hdr_row := HBoxContainer.new()
	root.add_child(hdr_row)
	_report_header_lbl = _lbl("#Bảo vệ nguyên soái    Sơ cấp    Tống 0 : Kim 0    còn 0 phút", COLOR_CREAM, 13, HORIZONTAL_ALIGNMENT_LEFT, true)
	_report_header_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_row.add_child(_report_header_lbl)
	var close_btn := _make_btn("✕", Vector2(28, 24))
	close_btn.pressed.connect(func() -> void: set_report_open(false))
	hdr_row.add_child(close_btn)

	# Thành tích cá nhân
	var personal_grid := GridContainer.new()
	personal_grid.columns = 2
	personal_grid.add_theme_constant_override("h_separation", 40)
	personal_grid.add_theme_constant_override("v_separation", 2)
	root.add_child(personal_grid)

	personal_grid.add_child(_lbl("Thành tích cá nhân", COLOR_CREAM, 13, HORIZONTAL_ALIGNMENT_LEFT, true))
	personal_grid.add_child(_lbl("Số lượng", COLOR_CREAM, 13, HORIZONTAL_ALIGNMENT_RIGHT, true))

	_report_pk_lbl = _add_personal_row(personal_grid, "PK")
	_report_death_lbl = _add_personal_row(personal_grid, "Tử vong")
	_report_pts_lbl = _add_personal_row(personal_grid, "Tích lũy")
	_report_streak_lbl = _add_personal_row(personal_grid, "Liên trảm hiện tại")
	_report_max_streak_lbl = _add_personal_row(personal_grid, "Liên trảm cao nhất")

	root.add_child(_lbl("(ấn phím ~ để bật/tắt)", COLOR_MUTED, 11))
	root.add_child(_hline(Color(0.25, 0.85, 0.85, 0.85)))

	# Bảng Top 10
	var th := _make_table_row("Người chơi", "Tích lũy", "PK", "Tử vong", "Liên trảm cao nhất", COLOR_CREAM, true)
	root.add_child(th)

	_report_rows_box = VBoxContainer.new()
	_report_rows_box.add_theme_constant_override("separation", 2)
	root.add_child(_report_rows_box)

## Đặt bảng Thống kê ngay dưới khối HUD thấp nhất ở góc trên trái (avatar + hàng nút GM/Quái/...).
func _layout_left() -> void:
	if _left_wrap == null:
		return
	var top := DEFAULT_LEFT_TOP
	var scene := get_tree().current_scene
	if scene:
		for n in LEFT_BLOCKERS:
			var c := scene.find_child(n, true, false) as Control
			if c and c.is_visible_in_tree() and c.get_child_count() > 0:
				top = maxf(top, c.get_global_rect().end.y + LEFT_GAP)
	if not is_equal_approx(_left_wrap.position.y, top):
		_left_wrap.position = Vector2(LEFT_X, top)
		_layout_report()

## Đặt bảng Chiến báo: nằm giữa màn hình nhưng né bảng Thống kê bên trái,
## co cho vừa màn nhỏ (web/điện thoại) thay vì tràn ra ngoài mép.
func _layout_report() -> void:
	if _report_panel == null or not _report_panel.visible:
		return
	var vs := get_viewport_rect().size
	var margin := 8.0
	var min_sz := _report_panel.get_combined_minimum_size()
	var w := clampf(680.0, min_sz.x, maxf(min_sz.x, vs.x - margin * 2.0))
	var h := maxf(min_sz.y, minf(440.0, vs.y - margin * 2.0))
	var x := (vs.x - w) * 0.5
	if _left_wrap and _left_wrap.visible:
		var stats_right := _left_wrap.get_global_rect().end.x + margin
		if x < stats_right:
			x = minf(stats_right, vs.x - margin - w)
	x = maxf(margin, x)
	var y := maxf(margin, (vs.y - h) * 0.5)
	_report_panel.position = Vector2(x, y)
	_report_panel.size = Vector2(w, h)

# ------------------------------------------------------------------ helpers

func _add_kv(parent: VBoxContainer, key_text: String, val_text: String, val_color: Color) -> Label:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var k := _lbl(key_text, COLOR_MUTED, 12)
	k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := _lbl(val_text, val_color, 12, HORIZONTAL_ALIGNMENT_RIGHT)
	row.add_child(k)
	row.add_child(v)
	return v

func _add_personal_row(grid: GridContainer, title: String) -> Label:
	var k := _lbl("    " + title, COLOR_CREAM, 12)
	k.custom_minimum_size = Vector2(200, 0)
	var v := _lbl("0", COLOR_CREAM, 12, HORIZONTAL_ALIGNMENT_RIGHT)
	v.custom_minimum_size = Vector2(80, 0)
	grid.add_child(k)
	grid.add_child(v)
	return v

func _make_table_row(c1: String, c2: String, c3: String, c4: String, c5: String, color: Color, bold := false) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var l1 := _lbl(c1, color, 12, HORIZONTAL_ALIGNMENT_LEFT, bold)
	l1.custom_minimum_size = Vector2(250, 0)
	l1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var l2 := _lbl(c2, color, 12, HORIZONTAL_ALIGNMENT_RIGHT, bold)
	l2.custom_minimum_size = Vector2(80, 0)
	var l3 := _lbl(c3, color, 12, HORIZONTAL_ALIGNMENT_RIGHT, bold)
	l3.custom_minimum_size = Vector2(60, 0)
	var l4 := _lbl(c4, color, 12, HORIZONTAL_ALIGNMENT_RIGHT, bold)
	l4.custom_minimum_size = Vector2(70, 0)
	var l5 := _lbl(c5, color, 12, HORIZONTAL_ALIGNMENT_RIGHT, bold)
	l5.custom_minimum_size = Vector2(120, 0)
	for l in [l1, l2, l3, l4, l5]:
		row.add_child(l)
	return row

func _rebuild_kill_feed(feed: Array) -> void:
	for c in _feed_box.get_children():
		c.queue_free()
	for entry in feed:
		if not entry is Dictionary:
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		var kc := COLOR_SONG if str(entry.get("k_side", "")) == "song" else COLOR_JIN
		var vc := COLOR_SONG if str(entry.get("v_side", "")) == "song" else COLOR_JIN
		row.add_child(_lbl(str(entry.get("killer", "")), kc, 11))
		row.add_child(_lbl("hạ", COLOR_MUTED, 11))
		row.add_child(_lbl(str(entry.get("victim", "")), vc, 11))
		row.add_child(_lbl("+%d" % int(entry.get("points", 0)), COLOR_CREAM, 11))
		_feed_box.add_child(row)

func _rebuild_leaderboard(top: Array) -> void:
	for c in _report_rows_box.get_children():
		c.queue_free()
	if top.is_empty():
		_report_rows_box.add_child(_lbl("Chưa có dữ liệu chiến trường.", COLOR_MUTED, 12, HORIZONTAL_ALIGNMENT_CENTER))
		return
	for i in mini(10, top.size()):
		var r: Dictionary = top[i]
		var s := str(r.get("side", ""))
		var pname := str(r.get("name", ""))
		var label_name := "%d: phe %s  %s" % [i + 1, SIDE_NAMES.get(s, "?"), pname]
		var is_me := _my_name != "" and pname == _my_name and s == _side
		var col := Color(0.45, 1.0, 0.55) if is_me else (COLOR_SONG if s == "song" else COLOR_JIN)
		_report_rows_box.add_child(_make_table_row(
			label_name,
			str(int(r.get("points", 0))),
			str(int(r.get("kills", 0))),
			str(int(r.get("deaths", 0))),
			str(int(r.get("max_streak", 0))),
			col,
			is_me
		))

func _format_marshal(phase: String, m: Dictionary) -> String:
	if phase == "signup":
		return "Chờ khai chiến"
	var song_hp := int(m.get("song", -1))
	var jin_hp := int(m.get("jin", -1))
	var next_in := int(m.get("next_in", 0))
	if song_hp < 0 and jin_hp < 0:
		return "sau %d:%02d" % [next_in / 60, next_in % 60] if next_in > 0 else "Sắp xuất hiện"
	var s_txt := "Chưa ra" if song_hp < 0 else ("Đã hạ" if song_hp == 0 else "%d%%" % song_hp)
	var j_txt := "Chưa ra" if jin_hp < 0 else ("Đã hạ" if jin_hp == 0 else "%d%%" % jin_hp)
	return "T %s · K %s" % [s_txt, j_txt]

static func _military_rank(pts: int) -> String:
	if pts >= 20000:
		return "Nguyên soái"
	if pts >= 10000:
		return "Đại tướng"
	if pts >= 5000:
		return "Phó tướng"
	if pts >= 2000:
		return "Thống lĩnh"
	if pts >= 500:
		return "Hiệu úy"
	return "Binh sĩ"

static func _streak_rank_title(streak: int) -> String:
	if streak >= 20:
		return "Độc Cô Cầu Bại"
	if streak >= 10:
		return "Bách Nhân Trảm"
	if streak >= 5:
		return "Vạn Phu Mạc Địch"
	if streak >= 3:
		return "Tiểu Thí Ngưu Đao"
	return "Sơ Xuất Mao Lư"

static func _lbl(text: String, color: Color, size := 12, align := HORIZONTAL_ALIGNMENT_LEFT, bold := false) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 2)
	if bold:
		l.add_theme_font_override("font", GameUi.game_font_bold())
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

static func _hline(color: Color) -> ColorRect:
	var r := ColorRect.new()
	r.custom_minimum_size = Vector2(0, 1)
	r.color = color
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r

static func _box_style(bg: Color, border: Color, radius := 3, margin := 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = margin
	sb.content_margin_right = margin
	sb.content_margin_top = margin
	sb.content_margin_bottom = margin
	return sb

static func _make_btn(text: String, min_size: Vector2) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_color_override("font_color", Color(0.95, 0.85, 0.55))
	b.add_theme_color_override("font_hover_color", Color(1.0, 0.96, 0.78))
	b.add_theme_stylebox_override("normal", _box_style(Color(0.14, 0.11, 0.06, 0.70), Color(0.58, 0.46, 0.22, 0.90), 3, 4))
	b.add_theme_stylebox_override("hover", _box_style(Color(0.22, 0.17, 0.09, 0.95), Color(0.85, 0.68, 0.32, 1.0), 3, 4))
	b.add_theme_stylebox_override("pressed", _box_style(Color(0.10, 0.08, 0.04, 0.95), Color(0.85, 0.68, 0.32, 1.0), 3, 4))
	return b
