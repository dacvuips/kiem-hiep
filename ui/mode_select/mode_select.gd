extends Control
class_name ModeSelectScreen
## Màn hình Lựa Chọn Chế Độ Chơi: Chơi Offline (với Bot) hoặc Chơi Online (với người thật).
## Xuất hiện ngay sau khi launcher tải và kiểm tra xong tiến trình của game.

const LOGIN_SCENE := "res://ui/login/Login.tscn"
const CHARACTER_SELECT_SCENE := "res://ui/character_select/CharacterSelect.tscn"
const CHARACTER_HUB_SCENE := "res://ui/character_hub/CharacterHub.tscn"
const CHARACTER_ROSTER_SCENE := "res://ui/character_roster/CharacterRoster.tscn"

const COLOR_GOLD := Color(0.98, 0.86, 0.52, 1.0)
const COLOR_GOLD_BORDER := Color(0.92, 0.78, 0.45, 1.0)
const COLOR_OFFLINE_ACCENT := Color(0.22, 0.85, 0.65, 1.0)
const COLOR_ONLINE_ACCENT := Color(1.0, 0.65, 0.15, 1.0)

@onready var _card_offline: PanelContainer = %CardOffline
@onready var _card_online: PanelContainer = %CardOnline
@onready var _btn_offline: Button = %BtnOffline
@onready var _btn_online: Button = %BtnOnline
@onready var _btn_quit: Button = %BtnQuit
@onready var _network_indicator: ColorRect = %NetworkIndicator
@onready var _network_status_label: Label = %NetworkStatusLabel
@onready var _dialog_overlay: ColorRect = %DialogOverlay
@onready var _dialog_box: PanelContainer = %DialogBox
@onready var _btn_dialog_offline: Button = %BtnDialogOffline
@onready var _btn_dialog_retry: Button = %BtnDialogRetry
@onready var _btn_dialog_close: Button = %BtnDialogClose

var _is_online_available: bool = false
var _checking_network: bool = false
var _hovered_card: PanelContainer = null
var _lang_btn: OptionButton = null
var _current_network_text := "Đang kiểm tra kết nối mạng..."

func _ready() -> void:
	if MusicManager.has_method("play_title_music"):
		MusicManager.play_title_music()
	elif MusicManager.has_method("play"):
		MusicManager.play("music001.mp3")
	if _card_online:
		_card_online.visible = false   ## ẩn sẵn, _check_internet_connection chắc có mạng mới hiện
	modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(self, "modulate:a", 1.0, 0.35)

	_setup_card_events(_card_offline, _btn_offline, Callable(self, "_on_select_offline"))
	_setup_card_events(_card_online, _btn_online, Callable(self, "_on_select_online"))

	if _btn_quit:
		_btn_quit.pressed.connect(func() -> void: get_tree().quit())

	_setup_dialog()
	_setup_language_selector()
	_update_locale_texts()
	_check_internet_connection()

	var loc_mgr: Node = get_node_or_null("/root/LocalizationManager")
	if loc_mgr and loc_mgr.has_signal("locale_changed"):
		loc_mgr.locale_changed.connect(func(_new_loc: String) -> void:
			_update_locale_texts()
			_populate_language_options()
		)

	HudLayout.add_listener(_sync_portrait_layout)   ## đổi ngang <-> dọc (GameSettings.apply_orientation báo qua đây)
	tree_exiting.connect(func() -> void: HudLayout.remove_listener(_sync_portrait_layout))
	_sync_portrait_layout.call_deferred()

	for arg in OS.get_cmdline_args():
		if arg == "--capture-mode-select":
			_test_capture.call_deferred()
			break

# ================================================================ Màn DỌC
## 2 thẻ Offline / Online xếp CHỒNG dọc (cột giữa), logo + tiêu đề + trạng thái mạng ở trên, Thoát / phiên bản / ngôn ngữ
## ở dưới. Vẫn toạ độ thiết kế 1280x720 của Stage; StageFit.portrait_focus phóng đúng cột giữa cho vừa bề ngang màn.
## Nhớ giá trị ngang (_p_snap) để quay lại ngang trả đúng chỗ.
const P_FOCUS := Rect2(340, -90, 600, 1300)
const P_CARDS := Rect2(395, 146, 490, 1122)
var _p_snap := {}
var _p_on := false

func _p_save(c: Control) -> void:
	if c != null and not _p_snap.has(c):
		_p_snap[c] = [c.anchor_left, c.anchor_top, c.anchor_right, c.anchor_bottom,
			c.offset_left, c.offset_top, c.offset_right, c.offset_bottom]

func _p_set(c: Control, anchors: Array, offsets: Array) -> void:
	if c == null:
		return
	_p_save(c)
	c.anchor_left = anchors[0]
	c.anchor_top = anchors[1]
	c.anchor_right = anchors[2]
	c.anchor_bottom = anchors[3]
	c.offset_left = offsets[0]
	c.offset_top = offsets[1]
	c.offset_right = offsets[2]
	c.offset_bottom = offsets[3]

## Thẻ có chữ tự xuống dòng nên chiều cao thật chỉ biết sau khi xếp: cột đổi cỡ thì đặt lại chân trang + vùng phóng.
func _p_place_footer() -> void:
	if not _p_on:
		return
	var stage := get_node_or_null("Stage") as Control
	var col := stage.get_node_or_null("CardsColumn") as Control if stage else null
	if col == null:
		return
	## Container chỉ tự nở chứ không tự co: lúc đầu chữ chưa biết bề rộng nên đo ra rất cao -> co lại theo cỡ tối thiểu thật
	var want_h: float = col.get_combined_minimum_size().y
	if absf(col.size.y - want_h) > 1.0:
		col.set_deferred("size", Vector2(P_CARDS.size.x, want_h))
	var foot_y: float = col.position.y + want_h + 14.0
	var focus := Rect2(P_FOCUS.position, Vector2(P_FOCUS.size.x, foot_y + 80.0 - P_FOCUS.position.y))
	var foot := stage.get_node_or_null("FooterBar") as Control
	_p_set(foot, [0, 0, 0, 0], [340, foot_y, 940, foot_y + 60.0])
	if foot:
		_p_set(_btn_quit, [0, 0.5, 0, 0.5], [0, -19, 130, 19])
		_p_set(foot.get_node_or_null("LanguageSelector") as Control, [1, 0.5, 1, 0.5], [-200, -19, 0, 19])
		_p_set(foot.get_node_or_null("VersionLabel") as Control, [0.5, 0.5, 0.5, 0.5], [-250, 24, 250, 48])
	## Lớp tối của hộp thoại phủ đúng vùng đang thấy
	_p_set(stage.get_node_or_null("DialogOverlay") as Control, [0, 0, 1, 1],
		[focus.position.x, focus.position.y, focus.end.x - 1280.0, focus.end.y - 720.0])
	if stage.get("portrait_focus") != focus:
		stage.set("portrait_focus", focus)
		if stage.has_method("_fit"):
			stage.call_deferred("_fit")


func _sync_portrait_layout() -> void:
	if not is_inside_tree():
		return
	var on := GameSettings.portrait()
	if on == _p_on:
		return
	_p_on = on
	var stage := get_node_or_null("Stage") as Control
	if stage == null:
		return
	var row := stage.get_node_or_null("CardsContainer") as Control
	var col := stage.get_node_or_null("CardsColumn") as VBoxContainer
	if on:
		if col == null:
			col = VBoxContainer.new()
			col.name = "CardsColumn"
			col.add_theme_constant_override("separation", 16)
			col.position = P_CARDS.position
			col.size = P_CARDS.size
			stage.add_child(col)
			stage.move_child(col, row.get_index() + 1)
		for c in [_card_offline, _card_online]:
			if c and c.get_parent() == row:
				c.reparent(col, false)
				c.owner = self
		row.visible = false
		col.visible = true
		var head := stage.get_node_or_null("HeaderBar") as Control
		_p_set(head.get_node_or_null("Logo") as Control, [0, 0, 0, 0], [550, -84, 730, -8])
		var net := head.get_node_or_null("NetStatusBox") as BoxContainer
		_p_set(net, [0, 0, 0, 0], [490, 104, 790, 136])
		if net:
			net.alignment = BoxContainer.ALIGNMENT_CENTER
		col.size = P_CARDS.size
		if not col.resized.is_connected(_p_place_footer):
			col.resized.connect(_p_place_footer)
			col.minimum_size_changed.connect(_p_place_footer)
		_p_place_footer()
	else:
		if col:
			for c in [_card_offline, _card_online]:
				if c and c.get_parent() == col:
					c.reparent(row, false)
					c.owner = self
			col.queue_free()
		row.visible = true
		for c in _p_snap:
			if is_instance_valid(c):
				var o: Array = _p_snap[c]
				c.anchor_left = o[0]
				c.anchor_top = o[1]
				c.anchor_right = o[2]
				c.anchor_bottom = o[3]
				c.offset_left = o[4]
				c.offset_top = o[5]
				c.offset_right = o[6]
				c.offset_bottom = o[7]
		_p_snap.clear()
		var net := stage.get_node_or_null("HeaderBar/NetStatusBox") as BoxContainer
		if net:
			net.alignment = BoxContainer.ALIGNMENT_END
		stage.set("portrait_focus", Rect2())
	if stage.has_method("_fit"):
		stage.call("_fit")

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		if is_inside_tree() and is_node_ready():
			_update_locale_texts()
			_populate_language_options()

func _setup_language_selector() -> void:
	var footer: Control = get_node_or_null("Stage/FooterBar")
	if footer == null:
		return
	_lang_btn = OptionButton.new()
	_lang_btn.name = "LanguageSelector"
	_lang_btn.custom_minimum_size = Vector2(200, 38)
	_lang_btn.anchors_preset = Control.PRESET_CENTER_RIGHT
	_lang_btn.anchor_left = 1.0
	_lang_btn.anchor_top = 0.5
	_lang_btn.anchor_right = 1.0
	_lang_btn.anchor_bottom = 0.5
	_lang_btn.offset_left = -260.0
	_lang_btn.offset_top = -19.0
	_lang_btn.offset_right = -60.0
	_lang_btn.offset_bottom = 19.0
	_lang_btn.focus_mode = Control.FOCUS_NONE
	_lang_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_lang_btn.add_theme_font_override("font", preload("res://assets/fonts/BeVietnamPro-Regular.ttf"))
	_lang_btn.add_theme_font_size_override("font_size", 13)
	_lang_btn.add_theme_color_override("font_color", Color(0.92, 0.92, 0.92))
	_lang_btn.add_theme_color_override("font_hover_color", Color(1.0, 0.9, 0.6))

	if has_node("%BtnQuit"):
		var quit_btn: Button = %BtnQuit
		var norm_sb := quit_btn.get_theme_stylebox("normal")
		var hov_sb := quit_btn.get_theme_stylebox("hover")
		if norm_sb:
			_lang_btn.add_theme_stylebox_override("normal", norm_sb)
		if hov_sb:
			_lang_btn.add_theme_stylebox_override("hover", hov_sb)
			_lang_btn.add_theme_stylebox_override("pressed", hov_sb)

	_populate_language_options()
	_lang_btn.item_selected.connect(_on_language_selected)
	footer.add_child(_lang_btn)

func _populate_language_options() -> void:
	if _lang_btn == null:
		return
	_lang_btn.clear()
	var loc_mgr: Node = get_node_or_null("/root/LocalizationManager")
	var current := "vi"
	if loc_mgr and loc_mgr.has_method("get_locale"):
		current = loc_mgr.get_locale()
	elif TranslationServer.get_locale() != "":
		current = TranslationServer.get_locale()

	var sel_idx := 0
	if loc_mgr and "SUPPORTED_LANGUAGES" in loc_mgr:
		var langs: Array = loc_mgr.SUPPORTED_LANGUAGES
		for i in langs.size():
			var lang: Dictionary = langs[i]
			var code: String = str(lang.get("code", ""))
			var disp: String = str(lang.get("display", lang.get("name", code)))
			_lang_btn.add_item("🌐 " + disp, i)
			_lang_btn.set_item_metadata(i, code)
			if code == current:
				sel_idx = i
	_lang_btn.select(sel_idx)

func _on_language_selected(index: int) -> void:
	var code: String = str(_lang_btn.get_item_metadata(index))
	var loc_mgr: Node = get_node_or_null("/root/LocalizationManager")
	if loc_mgr and loc_mgr.has_method("set_locale"):
		loc_mgr.set_locale(code, true)
	else:
		TranslationServer.set_locale(code)
	_update_locale_texts()

func _update_locale_texts() -> void:
	if not is_inside_tree() or not is_node_ready():
		return
	var title_lbl: Label = get_node_or_null("Stage/HeaderBar/TitleBox/Title")
	if title_lbl:
		title_lbl.text = tr("CHỌN CHẾ ĐỘ BÔN TẨU GIANG HỒ")
	var sub_lbl: Label = get_node_or_null("Stage/HeaderBar/TitleBox/Subtitle")
	if sub_lbl:
		sub_lbl.text = tr("Võ Lâm Truyền Kỳ • JX1 Idle Origin")

	if _network_status_label:
		_network_status_label.text = tr(_current_network_text)

	# Card Offline
	var badge_off: Label = get_node_or_null("Stage/CardsContainer/CardOffline/Margin/Content/BadgeBox/BadgeOffline")
	if badge_off:
		badge_off.text = tr("KHÔNG CẦN INTERNET")
	var title_off: Label = get_node_or_null("Stage/CardsContainer/CardOffline/Margin/Content/Title")
	if title_off:
		title_off.text = tr("CHẾ ĐỘ OFFLINE")
	var sub_off: Label = get_node_or_null("Stage/CardsContainer/CardOffline/Margin/Content/Subtitle")
	if sub_off:
		sub_off.text = tr("Độc Hành Giang Hồ • Luyện Võ Cùng Bot Giả Lập")

	var item1_off: Label = get_node_or_null("Stage/CardsContainer/CardOffline/Margin/Content/FeaturesList/Item1")
	if item1_off:
		item1_off.text = tr("🗡️  Chiến Đấu Cùng Bot AI Thông Minh\n     Đấu trường PK, tỉ võ, săn quái mượt mà không lo giật lag")
	var item2_off: Label = get_node_or_null("Stage/CardsContainer/CardOffline/Margin/Content/FeaturesList/Item2")
	if item2_off:
		item2_off.text = tr("📶  Chơi Mọi Lúc Mọi Nơi\n     Hoàn toàn không cần kết nối mạng hoặc khi mạng chập chờn")
	var item3_off: Label = get_node_or_null("Stage/CardsContainer/CardOffline/Margin/Content/FeaturesList/Item3")
	if item3_off:
		item3_off.text = tr("💾  Tiến Trình Lưu Trực Tiếp Trên Máy\n     Dữ liệu nhân vật, trang bị, bí kíp được lưu bảo mật trong thiết bị")
	var item4_off: Label = get_node_or_null("Stage/CardsContainer/CardOffline/Margin/Content/FeaturesList/Item4")
	if item4_off:
		item4_off.text = tr("🗺️  Tự Do Khám Phá & Luyện Công\n     Trải nghiệm trọn vẹn 10 môn phái, hệ thống kỹ năng & vượt ải")
	if _btn_offline:
		_btn_offline.text = tr("ĐĂNG NHẬP CHƠI OFFLINE")

	# Card Online
	var badge_on: Label = get_node_or_null("Stage/CardsContainer/CardOnline/Margin/Content/BadgeBox/BadgeOnline")
	if badge_on:
		badge_on.text = tr("CẦN KẾT NỐI MẠNG")
	var title_on: Label = get_node_or_null("Stage/CardsContainer/CardOnline/Margin/Content/Title")
	if title_on:
		title_on.text = tr("CHẾ ĐỘ ONLINE")
	var sub_on: Label = get_node_or_null("Stage/CardsContainer/CardOnline/Margin/Content/Subtitle")
	if sub_on:
		sub_on.text = tr("Chiến Trường Giang Hồ • Tương Tác Người Chơi Thật")

	var item1_on: Label = get_node_or_null("Stage/CardsContainer/CardOnline/Margin/Content/FeaturesList/Item1")
	if item1_on:
		item1_on.text = tr("👥  Hội Tụ Hiệp Khách Bốn Phương\n     Giao lưu, kết nghĩa huynh đệ, bang hội cùng người chơi thật")
	var item2_on: Label = get_node_or_null("Stage/CardsContainer/CardOnline/Margin/Content/FeaturesList/Item2")
	if item2_on:
		item2_on.text = tr("🏰  Chiến Trường Tống Kim Rực Lửa\n     Đại chiến ngàn người, săn Boss Hoàng Kim, Lôi Đài thời gian thực")
	var item3_on: Label = get_node_or_null("Stage/CardsContainer/CardOnline/Margin/Content/FeaturesList/Item3")
	if item3_on:
		item3_on.text = tr("🏪  Giao Dịch Tự Do & Thương Hội\n     Bày bán trực tiếp, trao đổi bảo vật Kỳ Trân Các, đấu giá liên server")
	var item4_on: Label = get_node_or_null("Stage/CardsContainer/CardOnline/Margin/Content/FeaturesList/Item4")
	if item4_on:
		item4_on.text = tr("☁️  Lưu Trữ Đám Mây Toàn Diện\n     Tài khoản và hồ sơ nhân vật được đồng bộ và bảo vệ an toàn")
	if _btn_online:
		_btn_online.text = tr("ĐĂNG NHẬP CHƠI ONLINE")

	# Footer
	if _btn_quit:
		_btn_quit.text = tr("Thoát Game")
	var ver_lbl: Label = get_node_or_null("Stage/FooterBar/VersionLabel")
	if ver_lbl:
		ver_lbl.text = tr("JX1 Idle Origin • Phiên bản 1.0.0 • Hỗ trợ Đa Nền Tảng")

	# Dialog
	var diag_title: Label = get_node_or_null("Stage/DialogOverlay/DialogBox/Margin/VBox/DialogTitle")
	if diag_title:
		diag_title.text = tr("THÔNG BÁO KẾT NỐI MẠNG")
	var diag_msg: Label = get_node_or_null("Stage/DialogOverlay/DialogBox/Margin/VBox/DialogMsg")
	if diag_msg:
		diag_msg.text = tr("Không thể kết nối Internet hoặc Máy chủ Giang Hồ chưa phản hồi!\n\nChế độ Online yêu cầu mạng để chơi cùng người khác. Bạn có muốn chuyển sang chơi Chế độ Offline cùng Bot để trải nghiệm ngay không?")
	if _btn_dialog_offline:
		_btn_dialog_offline.text = tr("Chơi Offline Luôn")
	if _btn_dialog_retry:
		_btn_dialog_retry.text = tr("Thử Lại Mạng")
	if _btn_dialog_close:
		_btn_dialog_close.text = tr("Đóng")

func _test_capture() -> void:
	await get_tree().create_timer(0.8).timeout
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png("C:/Users/Hieu Tran/.gemini/antigravity/brain/ae842886-9ea4-4c6c-85d0-15a1d919b1cf/mode_select_preview.png")
		print("MODE_SELECT_CAPTURE_SUCCESS")
	get_tree().quit()

func _setup_card_events(card: PanelContainer, button: Button, on_click: Callable) -> void:
	if button:
		button.pressed.connect(on_click)
		button.mouse_entered.connect(_on_card_hover.bind(card, true))
		button.mouse_exited.connect(_on_card_hover.bind(card, false))

	if card:
		card.gui_input.connect(func(event: InputEvent) -> void:
			if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
				on_click.call()
		)
		card.mouse_entered.connect(_on_card_hover.bind(card, true))
		card.mouse_exited.connect(_on_card_hover.bind(card, false))

func _on_card_hover(card: PanelContainer, is_hover: bool) -> void:
	if not is_instance_valid(card):
		return
	var target_scale := Vector2(1.025, 1.025) if is_hover else Vector2(1.0, 1.0)
	var tween := card.create_tween()
	tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(card, "scale", target_scale, 0.18)

## Kiểm tra lại mạng định kỳ: mất mạng thì ẩn thẻ Online, có mạng lại thì hiện lại (không cần vào lại màn hình).
const NET_RECHECK_SEC := 2.0
var _net_recheck_timer: Timer = null

func _start_net_recheck_timer() -> void:
	if _net_recheck_timer != null:
		return
	_net_recheck_timer = Timer.new()
	_net_recheck_timer.name = "NetRecheckTimer"
	_net_recheck_timer.wait_time = NET_RECHECK_SEC
	_net_recheck_timer.autostart = true
	_net_recheck_timer.timeout.connect(func() -> void: _check_internet_connection(true))
	add_child(_net_recheck_timer)

## Không có mạng (Wi-Fi / 3G / 4G / 5G...) -> ẩn hẳn thẻ Online, thẻ Offline tự nằm giữa (CardsContainer căn giữa).
func _set_online_card_visible(on: bool) -> void:
	if _card_online == null or _card_online.visible == on:
		return
	_card_online.visible = on
	_card_online.scale = Vector2.ONE
	if not on and _dialog_overlay:
		_dialog_overlay.visible = false
	_p_place_footer()

## Thẻ Online ẨN SẴN lúc mới vào, chỉ hiện khi đã chắc có mạng. KHÔNG gọi API máy chủ game
## (máy chủ sập vẫn hiện thẻ, để màn Đăng nhập Online báo lỗi). 2 lớp:
## 1) DeviceNetwork: máy có nối Wi-Fi / Ethernet / 4G... không — tắt Wi-Fi / máy bay là ẩn liền.
## 2) Có Internet thật không: hỏi CÙNG LÚC các trang kiểm tra Internet công cộng như Windows/Android vẫn làm
##    (Google / Cloudflare / Microsoft), 1 trang trả lời là hiện thẻ. Web bỏ lớp này (trình duyệt chặn gọi
##    chéo trang) — navigator.onLine của lớp 1 là đủ.
##    Đã hiện rồi thì quá giờ (mạng CHẬM — đã gặp mọi trang quá 5 giây) KHÔNG làm ẩn; chỉ ẩn khi mọi trang
##    lỗi hẳn (không tìm được tên miền / không nối được) INTERNET_FAIL_ROUNDS vòng liên tiếp.
const INTERNET_PROBES := [
	["http://connectivitycheck.gstatic.com/generate_204", 204],
	["http://cp.cloudflare.com/generate_204", 204],
	["http://www.msftconnecttest.com/connecttest.txt", 200],
]
const INTERNET_PROBE_EVERY_SEC := 4.0     ## đã có mạng: hỏi lại thưa; chưa có: hỏi liền vòng sau
const INTERNET_PROBE_TIMEOUT_SEC := 5.0
const INTERNET_FAIL_ROUNDS := 2
const TXT_CHECKING := "Đang kiểm tra kết nối mạng..."
const TXT_ONLINE := "Mạng trực tuyến: Sẵn sàng kết nối"
const TXT_OFFLINE := "Không có kết nối Internet (Chỉ Offline)"
var _internet_ok := false
var _probe_busy := false
var _probe_last_ms := -100000
var _probe_fail_rounds := 0

func _probe_internet() -> void:
	if _probe_busy:
		return
	if _internet_ok and Time.get_ticks_msec() - _probe_last_ms < int(INTERNET_PROBE_EVERY_SEC * 1000.0):
		return
	_probe_busy = true
	_probe_last_ms = Time.get_ticks_msec()
	var round := {"ok": false, "timeout": false, "left": INTERNET_PROBES.size(), "done": false}
	for p: Array in INTERNET_PROBES:
		var req := HTTPRequest.new()
		req.timeout = INTERNET_PROBE_TIMEOUT_SEC
		add_child(req)
		var want_code := int(p[1])
		req.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, _b: PackedByteArray) -> void:
			req.queue_free()
			if result == HTTPRequest.RESULT_SUCCESS and code == want_code:
				round.ok = true
			elif result == HTTPRequest.RESULT_TIMEOUT:
				round.timeout = true
			round.left -= 1
			_on_probe_progress(round)
		)
		if req.request(str(p[0])) != OK:
			req.queue_free()
			round.left -= 1
	_on_probe_progress(round)

## 1 trang trả lời là xong vòng ngay (không chờ các trang còn lại); không trang nào được thì chờ hết.
func _on_probe_progress(round: Dictionary) -> void:
	if round.done or not (round.ok or round.left <= 0):
		return
	round.done = true
	_probe_busy = false
	if not is_inside_tree():
		return
	if round.ok:
		_internet_ok = true
		_probe_fail_rounds = 0
	elif not round.timeout:
		_probe_fail_rounds += 1
		if _probe_fail_rounds >= INTERNET_FAIL_ROUNDS:
			_internet_ok = false
	_check_internet_connection(true)

func _check_internet_connection(_silent: bool = false) -> void:
	_start_net_recheck_timer()
	var device_ok := DeviceNetwork.has_network()
	if OS.has_feature("web"):
		_internet_ok = device_ok
	elif device_ok:
		_probe_internet()
	else:
		_internet_ok = false     ## mất Wi-Fi/4G: có lại thì phải hỏi được Internet mới hiện thẻ
		_probe_fail_rounds = 0
		_probe_last_ms = -100000
	var online := device_ok and _internet_ok
	var text := TXT_ONLINE
	if not online:
		var waiting := device_ok and _probe_fail_rounds < INTERNET_FAIL_ROUNDS
		text = TXT_CHECKING if waiting else TXT_OFFLINE
	_is_online_available = online
	if text == _current_network_text and _card_online and _card_online.visible == online:
		return
	_update_network_ui(online, text)

func _update_network_ui(online: bool, text: String) -> void:
	_current_network_text = text
	_set_online_card_visible(online)
	if _network_status_label:
		_network_status_label.text = tr(text)
	if _network_indicator:
		_network_indicator.color = Color(0.2, 0.85, 0.4) if online else Color(0.85, 0.3, 0.25)

func _on_select_offline() -> void:
	GameModeManager.set_mode(GameModeManager.Mode.OFFLINE)
	print("ModeSelect: Đã chọn chế độ OFFLINE (Chơi độc lập, không cần mạng)")
	_transition_to_offline()

func _on_select_online() -> void:
	GameModeManager.set_mode(GameModeManager.Mode.ONLINE)
	print("ModeSelect: Đã chọn chế độ ONLINE (Người chơi thật, cần mạng Internet, không có bot)")

	if not _is_online_available:
		_show_no_network_dialog()
		return

	_transition_to_online()

func _transition_to_offline() -> void:
	var tween := create_tween()
	tween.tween_property(self, "modulate:a", 0.0, 0.25)
	tween.tween_callback(func() -> void:
		get_tree().change_scene_to_file(CHARACTER_ROSTER_SCENE)
	)

func _transition_to_online() -> void:
	var tween := create_tween()
	tween.tween_property(self, "modulate:a", 0.0, 0.25)
	tween.tween_callback(func() -> void:
		get_tree().change_scene_to_file(LOGIN_SCENE)
	)

func _setup_dialog() -> void:
	if _dialog_overlay:
		_dialog_overlay.visible = false
	if _btn_dialog_offline:
		_btn_dialog_offline.pressed.connect(func() -> void:
			_dialog_overlay.visible = false
			_on_select_offline()
		)
	if _btn_dialog_retry:
		_btn_dialog_retry.pressed.connect(func() -> void:
			_dialog_overlay.visible = false
			_check_internet_connection()
		)
	if _btn_dialog_close:
		_btn_dialog_close.pressed.connect(func() -> void:
			_dialog_overlay.visible = false
		)

func _show_no_network_dialog() -> void:
	if _dialog_overlay:
		_dialog_overlay.visible = true
		_dialog_overlay.modulate.a = 0.0
		var tween := create_tween()
		tween.tween_property(_dialog_overlay, "modulate:a", 1.0, 0.2)
