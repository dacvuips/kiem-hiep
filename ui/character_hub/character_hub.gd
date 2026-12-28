extends Control
class_name CharacterHubScreen
## Sảnh chính "Nhân Vật" — Bảng thông tin nhân vật, kinh nghiệm, thuộc tính chiến đấu,
## trang bị, PK / Vượt Ải và hệ thống 9 danh mục menu phải.
## Thiết kế chuẩn 100% theo Ảnh 1, các khung tạo bằng CSS (StyleBoxFlat) tái sử dụng cao.

const SELECT_SCENE_PATH := "res://ui/character_select/CharacterSelect.tscn"
const ROSTER_SCENE_PATH := "res://ui/character_roster/CharacterRoster.tscn"
const GAME_SCENE_PATH := "res://Main.tscn"
const FADE_DURATION := 0.3

const COLOR_GOLD := Color("f0d08a")
const COLOR_CREAM := Color("eadcc0")
const COLOR_OUTLINE := Color("120c06")
const COLOR_POTENTIAL := Color(0.95, 0.25, 0.2)

func _get_account_api() -> Node:
	if AccountApi != null:
		return AccountApi
	return get_node_or_null("/root/AccountApi")

const NAV_ITEMS := [
	["equipment", "Trang Bị"],
	["skills", "Kỹ Năng"],
	["events", "Sự Kiện"],
	["guild", "Bang Hội"],
	["social", "Giao Dịch"],
	["crafting", "Chế Tạo"],
	["ranking", "BXH"],
	["settings", "Cài Đặt"],
]

const SLOT_TO_PART := {
	"SlotLeft0": Equipment.Part.MASK,
	"SlotLeft1": Equipment.Part.CUFF,
	"SlotLeft2": Equipment.Part.RING1,
	"SlotLeft3": Equipment.Part.RING2,
	"SlotLeft4": Equipment.Part.PENDANT,
	"SlotLeft5": Equipment.Part.MANTLE,
	"SlotRight4": Equipment.Part.SIGNET,
	"SlotRight5": Equipment.Part.SHIPIN,
	"SlotRight1": Equipment.Part.AMULET,
	"SlotRight2": Equipment.Part.WEAPON,
	"SlotRight3": Equipment.Part.FOOT,
	"SlotHead": Equipment.Part.HEAD,
	"SlotBody": Equipment.Part.BODY,
	"SlotBelt": Equipment.Part.BELT,
	"SlotHorse": Equipment.Part.HORSE,
}

const SkillBookViewScript = preload("res://ui/character_hub/skill_book_view.gd")
const TouchScrollHelperScript = preload("res://ui/common/touch_scroll_helper.gd")

const TEX_EQUIP_BG_MALE := preload("res://assets/ui/bo_icon_nhan_vat/trang_bi/trang_bi_nam.png")
const TEX_EQUIP_BG_FEMALE := preload("res://assets/ui/bo_icon_nhan_vat/trang_bi/trang_bi_nu.png")
const ICON_CHECK := preload("res://ui/login/icon_check.png")

## Danh sách màn: KHÔNG preload — các .tres này tham chiếu quái/tài nguyên nằm trong gói tải ngầm, preload sẽ làm hỏng cả script hub
## khi gói chưa tải xong. Nạp lười qua GameManager.get_all_stages() khi cần.
@export var stages: Array[StageData] = []

var _profile: PlayerProfile
var _toast_tween: Tween
var _all_skills: Array[SkillDefinition] = []

var _room: ItemRoomView
var _current_bag: int = 0
var _current_view: String = "character"
var _events_view: EventScheduleWindow
var _skills_view: Control
var _guild_view: GuildWindow
var _market_view: MarketWindow
var _crafting_view: CompoundWindow
var _ranking_view: RankingWindow
var _settings_view: SettingsWindow
var _style_nav_active: StyleBox
var _style_nav_normal: StyleBox
var _style_tab_active: StyleBox
var _style_tab_normal: StyleBox
var _quick_sell_mode: bool = false
## Chế độ Sửa (nút "Sửa" cạnh "Bán"): bấm trang bị (trong túi hoặc đang mặc) thì thợ rèn sửa món đó (RepairActions).
var _repair_mode: bool = false
var _repair_btn: Button
const PORTRAIT_TURN_SECONDS := 1.5
var _portrait_timer: Timer
var _disguise_banner: PanelContainer
var _disguise_label: Label
var _disguise_icon: TextureRect
var _hub_custom_avatar_view: TextureRect
var _hub_avatar_upload_box: PanelContainer
var _hub_avatar_delete_btn: Button
var _is_test_mode: bool = false

func _ready() -> void:
	MusicManager.stop(0.5)
	if PlayerStats.has_method("reset"):
		PlayerStats.reset()
	add_to_group("character_hub")
	for arg in (OS.get_cmdline_args() + OS.get_cmdline_user_args()):
		if arg.begins_with("--test-") or arg == "--capture-screenshot":
			_is_test_mode = true
			break
	if "--capture-screenshot" in OS.get_cmdline_args() or "--test-open-popup" in OS.get_cmdline_args() or "--test-open-inventory" in OS.get_cmdline_args() or "--test-open-skills" in OS.get_cmdline_args() or "--test-equipment-red" in OS.get_cmdline_args() or "--test-open-events" in OS.get_cmdline_args() or "--test-tutorial-welcome" in OS.get_cmdline_args() or "--test-tutorial-spotlight" in OS.get_cmdline_args() or "--test-tutorial-mode1" in OS.get_cmdline_args() or "--test-tutorial-mode2" in OS.get_cmdline_args():
		_create_mock_profile()
	else:
		_profile = GameManager.local_profile
		if _profile == null:
			_profile = SaveManager.load_profile()
			GameManager.local_profile = _profile
		if _profile == null:
			if GameModeManager.is_offline():
				get_tree().change_scene_to_file.call_deferred(ROSTER_SCENE_PATH)
				return
			elif _is_test_mode:
				## Hồ sơ giả "HoaHieu" CHỈ cho chạy test (--test-*). Online mà mất hồ sơ (bị đá phiên...) thì về Danh sách /
				## Đăng nhập như bản phát hành — không cho chơi bằng hồ sơ giả.
				_create_mock_profile()
			else:
				var api := _get_account_api()
				get_tree().change_scene_to_file.call_deferred(ROSTER_SCENE_PATH if (api != null and api.is_logged_in()) else SELECT_SCENE_PATH)
				return

	_all_skills = _load_all_skills()

	# Gán sự kiện nút
	if has_node("%BackButton"):
		%BackButton.pressed.connect(_on_back_pressed)
	if has_node("%CloseButton"):
		%CloseButton.pressed.connect(_on_back_pressed)
	%PlayButton.pressed.connect(func() -> void: PkWindow.open(self, _profile, _enter_field_map))
	%ChallengeButton.pressed.connect(func() -> void: MapSelectWindow.open(self, _profile, _enter_field_map))
	if has_node("%SiegeButton"):
		%SiegeButton.pressed.connect(func() -> void: CityWarWindow.open(self, _profile, _enter_field_map))
	if has_node("%DaTauButton"):
		%DaTauButton.pressed.connect(func() -> void: DaTauWindow.open(self, _profile, _enter_field_map))
	if has_node("%PubgButton"):
		var pubg_btn: TextureButton = %PubgButton
		_setup_pubg_button(pubg_btn)
		pubg_btn.pressed.connect(func() -> void:
			if GameModeManager.is_offline():   ## Offline: PUBG đấu Bot nằm ở Vượt Ải > tab Ải
				_open_offline_ai_card("pubg_offline")
			else:
				PubgWindow.open(self, _profile, _enter_field_map))
	if has_node("%LonXonButton"):
		var lx_btn = %LonXonButton
		if lx_btn is TextureButton:
			_setup_lon_xon_button(lx_btn)
		lx_btn.pressed.connect(func() -> void:
			if GameModeManager.is_offline():   ## Offline: Hỗn Chiến đấu Bot nằm ở Vượt Ải > tab Ải
				_open_offline_ai_card("hon_chien_offline")
			else:
				LonXonWindow.open(self, _profile, _enter_field_map))
	if has_node("%ManorButton"):
		var manor_btn: TextureButton = %ManorButton
		_setup_manor_button(manor_btn)
		manor_btn.pressed.connect(_on_manor_pressed)

	# Nút Kỳ Trân Các trên TopBar (thay thế ô thể lực cuối)
	if has_node("%KyTranCacTopButton"):
		%KyTranCacTopButton.pressed.connect(func() -> void:
			KyTranCacWindow.open(self, func() -> void:
				refresh()
				_refresh_inventory_view()
				_refresh_equipment_display()
			, _profile)
		)

	# Nút Tiền Trang trên TopBar, ngay bên trái Kỳ Trân Các (cùng kiểu nút)
	if has_node("%KyTranCacTopButton"):
		var ktc_btn: Button = %KyTranCacTopButton
		var tt_btn := ktc_btn.duplicate() as Button
		tt_btn.name = "TienTrangTopButton"
		tt_btn.unique_name_in_owner = false
		tt_btn.text = tr("Tiền Trang")
		tt_btn.offset_left = ktc_btn.offset_left - 124.0
		tt_btn.offset_right = ktc_btn.offset_left - 8.0
		ktc_btn.add_sibling(tt_btn)
		tt_btn.pressed.connect(func() -> void:
			TienTrangWindow.open(self, func() -> void:
				refresh()
				_refresh_inventory_view()
			, _profile)
		)

	# Sự kiện nạp / mua thêm (Mở Tiền Trang & Kỳ Trân Các)
	%GoldPlusButton.pressed.connect(func() -> void:
		TienTrangWindow.open(self, func() -> void:
			refresh()
			_refresh_inventory_view()
		, _profile)
	)
	if has_node("%XuPlusButton"):
		%XuPlusButton.pressed.connect(func() -> void:
			KyTranCacWindow.open(self, func() -> void:
				refresh()
				_refresh_inventory_view()
			, _profile)
		)
	if has_node("%FrameCurrencyXu"):
		%FrameCurrencyXu.mouse_filter = Control.MOUSE_FILTER_STOP
		%FrameCurrencyXu.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		%FrameCurrencyXu.gui_input.connect(func(e: InputEvent) -> void:
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
				KyTranCacWindow.open(self, func() -> void:
					refresh()
					_refresh_inventory_view()
				, _profile)
		)
	%JadePlusButton.pressed.connect(func() -> void:
		TienTrangWindow.open(self, func() -> void:
			refresh()
			_refresh_inventory_view()
		, _profile)
	)
	if has_node("%StaminaPlusButton"):
		%StaminaPlusButton.pressed.connect(_show_toast.bind("Hồi Thể Lực: đang phát triển"))
	_use_currency_strip()

	# Nút cộng điểm tiềm năng
	%BaseStatButton0.pressed.connect(_add_stat.bind(0)) # Sức mạnh
	%BaseStatButton1.pressed.connect(_add_stat.bind(1)) # Thân pháp
	%BaseStatButton2.pressed.connect(_add_stat.bind(2)) # Sinh khí
	%BaseStatButton3.pressed.connect(_add_stat.bind(3)) # Nội công

	if has_node("%GmButton"):
		var api := _get_account_api()
		var has_perm: bool = api != null and api.has_method("has_gm_permission") and api.has_gm_permission()
		%GmButton.visible = has_perm
		if has_perm:
			%GmButton.pressed.connect(_toggle_gm_window)
			_update_gm_button_style()
			if api.has_signal("gm_mode_toggled"):
				api.gm_mode_toggled.connect(func(_act: bool) -> void:
					_update_gm_button_style()
				)
		else:
			%GmButton.queue_free()
	_layout_bottom_left_buttons()

	var gm: Node = get_node_or_null("/root/GmManager")
	if gm != null:
		if gm.has_signal("profile_modified"):
			gm.profile_modified.connect(_on_gm_profile_modified)
		if gm.has_signal("gm_state_changed"):
			gm.gm_state_changed.connect(func() -> void:
				_refresh_portrait()
				_refresh_mask_check()
			)
	if SaveManager != null and SaveManager.has_signal("profile_changed"):
		SaveManager.profile_changed.connect(_on_gm_profile_modified)

	if has_node("%ChatButton"):
		%ChatButton.pressed.connect(func() -> void:
			ChatPanel.toggle(self)
		)

	if has_node("%SocialButton"):
		%SocialButton.pressed.connect(func() -> void:
			TelegramCommunityPopup.open(self)
		)

	if has_node("%GuideButton"):
		%GuideButton.pressed.connect(func() -> void:
			var tm: Node = get_node_or_null("/root/TutorialManager")
			if tm and tm.has_method("start_explore_tutorial"):
				tm.start_explore_tutorial(self)
		)

	if has_node("%TestIntroButton"):
		%TestIntroButton.visible = false
		%TestIntroButton.pressed.connect(func() -> void:
			var tm: Node = get_node_or_null("/root/TutorialManager")
			if tm and tm.has_method("start_initial_tutorial"):
				tm.start_initial_tutorial(self)
		)

	_style_nav_active = %CharacterButton.get_theme_stylebox("normal")
	_style_nav_normal = %NavButton1.get_theme_stylebox("normal")
	_style_tab_active = %BagTabs.get_child(0).get_theme_stylebox("normal")
	_style_tab_normal = %BagTabs.get_child(1).get_theme_stylebox("normal")

	_setup_inventory_view()
	_setup_equipment_slots()
	_setup_nav_buttons()
	_setup_portrait()
	_apply_mode_ui()
	_set_view("character")

	var stage := get_node_or_null("Stage") as Control
	if stage:
		if stage.has_signal("layout_adapted"):
			stage.layout_adapted.connect(_on_stage_layout_adapted)
		if get_viewport():
			get_viewport().size_changed.connect(_update_responsive_layout)
	HudLayout.add_listener(_on_orientation_changed)   ## đổi ngang <-> dọc (GameSettings.apply_orientation báo qua đây)
	tree_exiting.connect(func() -> void: HudLayout.remove_listener(_on_orientation_changed))
	_update_responsive_layout.call_deferred()

	refresh()
	_sync_world_rank.call_deferred()

	var loc_mgr: Node = get_node_or_null("/root/LocalizationManager")
	if loc_mgr and loc_mgr.has_signal("locale_changed"):
		loc_mgr.locale_changed.connect(_on_locale_changed)
	_retranslate_tree(self)

	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, FADE_DURATION)
	_ask_sect_if_needed.call_deferred()

	## Về Sảnh = rời tổ đội (offline: bỏ đội người chơi giả; online: kết nối map đã đóng nên server đã cho rời đội).
	## Đội lập ngay ở Sảnh (online) vẫn giữ trong lúc ở Sảnh — lệnh này chỉ chạy lúc mở Sảnh, trước khi nối server.
	if _profile != null:
		SocialHub.of(_profile).team.reset_local()
	HubSession.attach(self)
	if NetWorldSync.is_online_mode():
		NetClient.pubg_message.connect(_on_pubg_hub_message)   ## ghép được trận PUBG (kể cả đã đóng cửa sổ PUBG) -> vào trận
	## Auto vừa dùng Thổ Địa Phù về thành: đếm ngược rồi tự quay lại điểm cũ / Bản đồ luyện công (có nút Huỷ).
	if not _is_test_mode:
		AutoReturn.on_hub_ready.call_deferred(self)

	for arg in (OS.get_cmdline_args() + OS.get_cmdline_user_args()):
		if arg == "--capture-screenshot":
			_capture_and_quit.call_deferred()
			break
		if arg == "--test-open-popup":
			_test_open_popup_and_quit.call_deferred()
			break
		if arg == "--test-open-inventory":
			_test_open_inventory_and_quit.call_deferred()
			break
		if arg == "--test-open-inv-popover":
			_test_open_inv_popover_and_quit.call_deferred()
			break
		if arg == "--test-open-skills":
			_test_open_skills_and_quit.call_deferred()
			break
		if arg == "--test-equipment-red":
			_test_equipment_red_and_quit.call_deferred()
			break
		if arg == "--test-open-crafting":
			_test_open_crafting_and_quit.call_deferred()
			break
		if arg == "--test-open-guild":
			_test_open_guild_and_quit.call_deferred()
			break
		if arg == "--test-open-events":
			_test_open_events_and_quit.call_deferred()
			break
		if arg == "--test-views":
			_test_all_views_and_quit.call_deferred()
			break
		if arg == "--test-open-chat":
			_test_open_chat_and_quit.call_deferred()
			break
		if arg == "--test-open-social":
			_test_open_social_and_quit.call_deferred()
			break
		if arg == "--test-tutorial-welcome":
			_test_tutorial_welcome_and_quit.call_deferred()
			break
		if arg == "--test-tutorial-spotlight" or arg == "--test-tutorial-mode1":
			_test_tutorial_spotlight_and_quit.call_deferred()
			break
		if arg == "--test-tutorial-mode2":
			_test_tutorial_mode2_and_quit.call_deferred()
			break

	# Chức năng Introduce / Hướng dẫn tân thủ khi người dùng vào game
	if _profile == null or not _profile.needs_sect():
		_check_and_start_intro_tutorial()

func _check_and_start_intro_tutorial() -> void:
	var tm_intro: Node = get_node_or_null("/root/TutorialManager")
	if tm_intro and tm_intro.has_method("should_show_intro") and tm_intro.should_show_intro():
		get_tree().create_timer(0.4).timeout.connect(func() -> void:
			var tm_inner: Node = get_node_or_null("/root/TutorialManager")
			if is_inside_tree() and tm_inner and tm_inner.has_method("should_show_intro") and tm_inner.should_show_intro():
				tm_inner.start_initial_tutorial(self)
		)

func _test_tutorial_welcome_and_quit() -> void:
	await get_tree().create_timer(0.4).timeout
	var tm: Node = get_node_or_null("/root/TutorialManager")
	if tm and tm.has_method("start_explore_tutorial"):
		tm.start_explore_tutorial(self)
	await get_tree().create_timer(0.6).timeout
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png("C:/Users/Hieu Tran/.gemini/antigravity/brain/00e47e0c-5398-4269-a7db-2fbd05431d77/tutorial_mode2_step1.png")
		print("TUTORIAL_MODE2_STEP1_CAPTURE_SUCCESS")
	get_tree().quit()

func _test_tutorial_spotlight_and_quit() -> void:
	await get_tree().create_timer(0.4).timeout
	var tm: Node = get_node_or_null("/root/TutorialManager")
	if tm and tm.has_method("start_initial_tutorial"):
		tm.start_initial_tutorial(self) # Dạng 1: Đầu game
	await get_tree().create_timer(0.8).timeout
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png("C:/Users/Hieu Tran/.gemini/antigravity/brain/00e47e0c-5398-4269-a7db-2fbd05431d77/tutorial_mode1_step1.png")
		print("TUTORIAL_MODE1_STEP1_CAPTURE_SUCCESS")
	
	# Thử nghiệm click vào vùng sáng để tự động chuyển sang Bước 2 (Trang Bị)
	if tm and is_instance_valid(tm._active_overlay):
		tm._active_overlay._handle_target_click()
	await get_tree().create_timer(0.8).timeout
	var img2 := get_viewport().get_texture().get_image()
	if img2:
		img2.save_png("C:/Users/Hieu Tran/.gemini/antigravity/brain/00e47e0c-5398-4269-a7db-2fbd05431d77/tutorial_mode1_step2.png")
		print("TUTORIAL_MODE1_STEP2_CAPTURE_SUCCESS")

	get_tree().quit()

func _test_tutorial_mode2_and_quit() -> void:
	await get_tree().create_timer(0.4).timeout
	var tm: Node = get_node_or_null("/root/TutorialManager")
	if tm and tm.has_method("start_explore_tutorial"):
		tm.start_explore_tutorial(self) # Dạng 2: Khám phá toàn bộ nút
	await get_tree().create_timer(0.8).timeout
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png("C:/Users/Hieu Tran/.gemini/antigravity/brain/00e47e0c-5398-4269-a7db-2fbd05431d77/tutorial_mode2_tour_step1.png")
		print("TUTORIAL_MODE2_STEP1_CAPTURE_SUCCESS")

	# Test bấm nút Next
	if tm and is_instance_valid(tm._active_overlay):
		tm._active_overlay._on_next_step_pressed()
	await get_tree().create_timer(0.8).timeout
	var img2 := get_viewport().get_texture().get_image()
	if img2:
		img2.save_png("C:/Users/Hieu Tran/.gemini/antigravity/brain/00e47e0c-5398-4269-a7db-2fbd05431d77/tutorial_mode2_tour_step2.png")
		print("TUTORIAL_MODE2_STEP2_CAPTURE_SUCCESS")

	# Test bấm tiếp để xem 1 nút khác (nút Kỹ Năng)
	if tm and is_instance_valid(tm._active_overlay):
		tm._active_overlay._on_next_step_pressed() # sang step 3: CharacterButton
		tm._active_overlay._on_next_step_pressed() # sang step 4: NavButton0
		tm._active_overlay._on_next_step_pressed() # sang step 5: NavButton1
	await get_tree().create_timer(0.8).timeout
	var img3 := get_viewport().get_texture().get_image()
	if img3:
		img3.save_png("C:/Users/Hieu Tran/.gemini/antigravity/brain/00e47e0c-5398-4269-a7db-2fbd05431d77/tutorial_mode2_tour_skills.png")
		print("TUTORIAL_MODE2_SKILLS_CAPTURE_SUCCESS")

	get_tree().quit()

func _test_open_social_and_quit() -> void:
	await get_tree().create_timer(0.4).timeout
	TelegramCommunityPopup.open(self)
	await get_tree().create_timer(0.5).timeout
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png("res://telegram_popup_rendered.png")
		print("SOCIAL_POPUP_SUCCESS")
	get_tree().quit()

func _test_open_chat_and_quit() -> void:
	await get_tree().create_timer(0.4).timeout
	var panel := ChatPanel.open(self)
	await get_tree().create_timer(0.4).timeout
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png("C:/Users/Hieu Tran/.gemini/antigravity/brain/d6888eb9-bf62-47ed-a3a2-f742759dfa21/chat_slideout_world.png")

	panel.set_channel(ChatServer.PRIVATE, "ĐộcCôCầuBại")
	panel._input.text = "Huynh đệ, tối nay cùng đi Tống Kim nhé!"
	panel._send()
	await get_tree().create_timer(0.4).timeout
	var img2 := get_viewport().get_texture().get_image()
	if img2:
		img2.save_png("C:/Users/Hieu Tran/.gemini/antigravity/brain/d6888eb9-bf62-47ed-a3a2-f742759dfa21/chat_slideout_private.png")
		print("CHAT_SLIDEOUT_SUCCESS")
	get_tree().quit()

func _test_open_events_and_quit() -> void:
	await get_tree().create_timer(0.4).timeout
	_set_view("events")
	await get_tree().create_timer(0.5).timeout
	get_tree().quit()

func _test_open_guild_and_quit() -> void:
	await get_tree().create_timer(0.4).timeout
	if _profile.guild.is_empty():
		_profile.guild = {
			"name": "Hồng Hưng",
			"camp": 1,
			"level": 1,
			"exp": 0,
			"fund": 0,
			"tendency": "—",
			"created_at": Time.get_unix_time_from_system() - 100,
			"trial_until": Time.get_unix_time_from_system() + 86400 * 14,
			"members": [
				{"name": _profile.display_name if not _profile.display_name.is_empty() else "Vũ hồn", "figure": 1, "level": 50, "local": true, "online": true}
			]
		}
	_set_view("guild")
	await get_tree().create_timer(0.5).timeout
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png("C:/Users/Hieu Tran/.gemini/antigravity/brain/02b816c9-d996-4099-b452-5c92e02c29d5/guild_view_rendered.png")
		print("GUILD_CAPTURE_SUCCESS")
	get_tree().quit()

func _test_open_crafting_and_quit() -> void:
	await get_tree().create_timer(0.4).timeout
	_set_view("crafting")
	await get_tree().create_timer(0.5).timeout
	var art_dir := "C:/Users/Hieu Tran/.gemini/antigravity/brain/df8b09dc-a236-4d3a-b238-b41d8124b85f"
	if _crafting_view:
		for tab_idx in 5:
			_crafting_view._switch_tab(tab_idx)
			await get_tree().create_timer(0.3).timeout
			var img := get_viewport().get_texture().get_image()
			if img:
				img.save_png("%s/crafting_tab_%d.png" % [art_dir, tab_idx])
		# Also capture overall view on tab 1 (Lấy)
		_crafting_view._switch_tab(1)
		await get_tree().create_timer(0.3).timeout
		var img_main := get_viewport().get_texture().get_image()
		if img_main:
			img_main.save_png("%s/crafting_view_rendered.png" % art_dir)
			print("CRAFTING_ALL_TABS_CAPTURE_SUCCESS")
	get_tree().quit()

func _test_open_skills_and_quit() -> void:
	await get_tree().create_timer(0.4).timeout
	_set_view("skills")
	await get_tree().create_timer(0.6).timeout
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png("C:/Users/Hieu Tran/.gemini/antigravity/brain/df8b09dc-a236-4d3a-b238-b41d8124b85f/skills_view_rendered.png")
		print("SKILLS_CAPTURE_SUCCESS")
	get_tree().quit()

func _test_all_views_and_quit() -> void:
	var art_dir := "C:/Users/Hieu Tran/.gemini/antigravity/brain/0dce5cdf-eaa7-4ea2-90f8-52b8023e74b5"
	_profile.strength = 500
	_profile.dexterity = 500
	for idx in range(mini(20, _profile.inventory.size()) - 1, -1, -1):
		_equip_item_from_inv(idx)
	var gold_item := ItemGenerator.generate_gold(0)
	if gold_item:
		_profile.equipment[Equipment.Part.HEAD] = gold_item
	var purple_armor := ItemGenerator.random_equipment(60)
	if purple_armor:
		purple_armor.quality = ItemInstance.QUALITY_PURPLE
		_profile.equipment[Equipment.Part.BODY] = purple_armor
	var gold_belt := ItemGenerator.generate_gold(1)
	if gold_belt:
		_profile.equipment[Equipment.Part.BELT] = gold_belt
	await get_tree().create_timer(0.3).timeout
	var views := ["skills", "guild", "social", "crafting", "ranking", "settings", "character"]
	for v in views:
		_set_view(v)
		await get_tree().create_timer(0.4).timeout
		var img := get_viewport().get_texture().get_image()
		if img:
			img.save_png("%s/view_%s.png" % [art_dir, v])
			print("CAPTURED_%s" % v.to_upper())
	get_tree().quit()

func _test_open_inventory_and_quit() -> void:
	await get_tree().create_timer(0.4).timeout
	_set_view("equipment")
	await get_tree().create_timer(0.4).timeout
	_profile.strength = 500
	_profile.dexterity = 500
	for idx in range(mini(6, _profile.inventory.size()) - 1, -1, -1):
		_equip_item_from_inv(idx)
	await get_tree().create_timer(0.5).timeout
	if %ToastLabel:
		%ToastLabel.visible = false
	var inv_box: Control = %InventoryView.get_node("InvBox")
	var equip_box: Control = %CenterPanel.get_node("EquipBox")
	print("VERIFY_HEIGHTS: inv_box pos=", inv_box.global_position, " size=", inv_box.size, " | equip_box pos=", equip_box.global_position, " size=", equip_box.size)
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png("C:/Users/Hieu Tran/.gemini/antigravity/brain/df8b09dc-a236-4d3a-b238-b41d8124b85f/character_hub_inventory_rendered.png")
		print("INVENTORY_CAPTURE_SUCCESS")
	get_tree().quit()

func _test_open_inv_popover_and_quit() -> void:
	await get_tree().create_timer(0.4).timeout
	_set_view("equipment")
	await get_tree().create_timer(0.4).timeout
	if not _profile.inventory.is_empty():
		_on_room_item_pressed(_profile.inventory[0])
	await get_tree().create_timer(0.5).timeout
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png("C:/Users/Hieu Tran/.gemini/antigravity/brain/e7181ab1-2eee-4037-a34b-915ce2905884/character_hub_popover_rendered.png")
		print("POPOVER_CAPTURE_SUCCESS")
	get_tree().quit()

func _test_open_popup_and_quit() -> void:
	await get_tree().create_timer(0.4).timeout
	%BaseStatButton0.pressed.emit()
	await get_tree().create_timer(0.4).timeout
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png("C:/Users/Hieu Tran/.gemini/antigravity/brain/e7181ab1-2eee-4037-a34b-915ce2905884/character_hub_popup_rendered.png")
		print("POPUP_CAPTURE_SUCCESS")
	get_tree().quit()

func _capture_and_quit() -> void:
	await get_tree().create_timer(0.5).timeout
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png("C:/Users/Hieu Tran/.gemini/antigravity/brain/71930568-ecf3-412d-924b-1c1d4144f4a7/character_hub_rendered.png")
		print("CAPTURE_SUCCESS")
	get_tree().quit()

func _test_equipment_red_and_quit() -> void:
	await get_tree().create_timer(0.4).timeout
	_profile.level = 100
	_profile.strength = 500
	_profile.dexterity = 500
	_profile.vitality = 500
	_profile.energy = 500
	_set_view("equipment")
	await get_tree().create_timer(0.4).timeout

	# Trang bị các món đúng loại: Hoàng kim, Đồ tím, Đồ thường
	var gold_helm := ItemGenerator.generate_gold(0)
	if gold_helm:
		_profile.equipment[Equipment.Part.HEAD] = gold_helm

	var purple_body := ItemGenerator.generate(ItemDatabase.Detail.ARMOR, 0, 5, 0, [5, 5])
	if purple_body:
		purple_body.quality = ItemInstance.QUALITY_PURPLE
		_profile.equipment[Equipment.Part.BODY] = purple_body

	var normal_belt := ItemGenerator.generate(ItemDatabase.Detail.BELT, 0, 5, 0, [5, 5])
	if normal_belt:
		_profile.equipment[Equipment.Part.BELT] = normal_belt

	var purple_foot := ItemGenerator.generate(ItemDatabase.Detail.BOOT, 0, 5, 0, [5, 5])
	if purple_foot:
		purple_foot.quality = ItemInstance.QUALITY_PURPLE
		_profile.equipment[Equipment.Part.FOOT] = purple_foot

	var normal_weap := ItemGenerator.generate(ItemDatabase.Detail.MELEE, 0, 5, 0, [5, 5])
	if normal_weap:
		_profile.equipment[Equipment.Part.WEAPON] = normal_weap

	var normal_ring := ItemGenerator.generate(ItemDatabase.Detail.RING, 0, 5, 0, [5, 5])
	if normal_ring:
		_profile.equipment[Equipment.Part.RING1] = normal_ring

	var purple_cuff := ItemGenerator.generate(ItemDatabase.Detail.CUFF, 0, 5, 0, [5, 5])
	if purple_cuff:
		purple_cuff.quality = ItemInstance.QUALITY_PURPLE
		_profile.equipment[Equipment.Part.CUFF] = purple_cuff

	var gold_pendant := ItemGenerator.generate_gold(2)
	if gold_pendant:
		_profile.equipment[Equipment.Part.PENDANT] = gold_pendant

	var normal_horse := ItemGenerator.generate(ItemDatabase.Detail.HORSE, 0, 1, 0, [])
	if normal_horse:
		_profile.equipment[Equipment.Part.HORSE] = normal_horse

	var normal_amulet := ItemGenerator.generate(ItemDatabase.Detail.AMULET, 0, 5, 0, [5, 5])
	if normal_amulet:
		_profile.equipment[Equipment.Part.AMULET] = normal_amulet

	var sample_mask := ItemGenerator.generate(ItemDatabase.Detail.MASK, 0, 1, 0, [])
	if sample_mask:
		_profile.equipment[Equipment.Part.MASK] = sample_mask

	var sample_mantle := ItemGenerator.generate(ItemDatabase.Detail.MANTLE, 0, 5, 0, [])
	if sample_mantle:
		_profile.equipment[Equipment.Part.MANTLE] = sample_mantle

	# 1. Chụp ảnh Nam
	_profile.gender = PlayerProfile.Gender.MALE
	_refresh_equipment_display()
	_refresh_inventory_view()
	await get_tree().create_timer(0.6).timeout
	var img_male := get_viewport().get_texture().get_image()
	if img_male:
		img_male.save_png("C:/Users/Hieu Tran/.gemini/antigravity/brain/5fbd93d4-c6cf-49b3-9068-e209de66311c/male_equip_captured.png")
		print("MALE_EQUIP_CAPTURE_SUCCESS")

	# 2. Chụp ảnh Nữ
	_profile.gender = PlayerProfile.Gender.FEMALE
	_refresh_equipment_display()
	_refresh_inventory_view()
	await get_tree().create_timer(0.6).timeout
	var img_female := get_viewport().get_texture().get_image()
	if img_female:
		img_female.save_png("C:/Users/Hieu Tran/.gemini/antigravity/brain/5fbd93d4-c6cf-49b3-9068-e209de66311c/female_equip_captured.png")
		print("FEMALE_EQUIP_CAPTURE_SUCCESS")

	get_tree().quit()

## Tạo hồ sơ mẫu khi chạy F6 test trực tiếp
func _create_mock_profile() -> void:
	_profile = PlayerProfile.new()
	_profile.id = 1001
	_profile.display_name = "HoaHieu"
	_profile.title = ""
	_profile.fuyuan = 0
	_profile.prestige = 0
	_profile.level = 200
	_profile.world_rank = ""
	_profile.gold = 998800
	_profile.jade = 0
	_profile.stamina = 1918
	_profile.max_stamina = 1918
	_profile.potential_points = 1010
	_profile.strength = 30
	_profile.dexterity = 20
	_profile.vitality = 30
	_profile.energy = 20
	_profile.current_exp = 62
	_profile.sect_id = "cai_bang"
	if _profile.inventory.is_empty():
		for i in 12:
			var it: ItemInstance = ItemGenerator.random_equipment(_profile.level)
			if it:
				_profile.add_item(it)
	GameManager.local_profile = _profile
	SaveManager.save_profile(_profile)

func _on_gm_profile_modified(target_profile: PlayerProfile) -> void:
	if target_profile == null or target_profile == _profile or (GameManager != null and target_profile == GameManager.local_profile):
		if GameManager != null and GameManager.local_profile != null:
			_profile = GameManager.local_profile
		refresh()
		_refresh_inventory_view()
		_refresh_equipment_display()
		_refresh_pk_label()
		_refresh_portrait()
		_refresh_mask_check()
		if _skills_view and is_instance_valid(_skills_view) and _skills_view.visible:
			_skills_view._profile = _profile
			if _skills_view.has_method("_refresh"):
				_skills_view._refresh()
		if _market_view and is_instance_valid(_market_view) and _market_view.visible:
			if _market_view.has_method("_refresh_money"):
				_market_view._refresh_money()
			if _market_view.has_method("_refresh_bag"):
				_market_view._refresh_bag()
		if _crafting_view and is_instance_valid(_crafting_view) and _crafting_view.visible:
			_crafting_view._profile = _profile
			if _crafting_view.has_method("_refresh"):
				_crafting_view._refresh()
		if _events_view and is_instance_valid(_events_view) and _events_view.visible and _events_view.has_method("refresh"):
			_events_view.refresh()

func refresh() -> void:
	if _profile == null or not is_inside_tree() or not has_node("%GoldValueLabel"):
		return

	# Dải tiền tệ dưới khung Hành trang
	%GoldValueLabel.text = _format_number(_profile.gold)
	if has_node("%XuValueLabel"):
		%XuValueLabel.text = _format_number(_profile.xu)
	%JadeValueLabel.text = _format_number(_profile.jade if _profile.jade > 0 else 0)
	if has_node("%StaminaValueLabel"):
		%StaminaValueLabel.text = "%d/%d" % [_profile.stamina, _profile.max_stamina]

	# Thông tin nhân vật
	%NameValue.text = _profile.display_name
	%TitleValue.text = _profile.title if not _profile.title.is_empty() else "—"
	%FuyuanValue.text = str(_profile.fuyuan)
	%PrestigeValue.text = str(_profile.prestige)
	%LevelValue.text = str(_profile.level)
	%RankValue.text = _profile.world_rank if not _profile.world_rank.is_empty() else "—"

	var s := _profile.get_combat_stats()
	var max_hp: int = s.max_hp if s.max_hp > 0 else 859
	var max_mp: int = s.max_mana if s.max_mana > 0 else 250
	var cur_hp: int = max_hp
	var cur_mp: int = max_mp
	var max_stam: int = _profile.max_stamina if _profile.max_stamina > 0 else 1918
	var cur_stam: int = _profile.stamina

	%LifeValue.text = "%d/%d" % [cur_hp, max_hp]
	if %HpBar is ProgressBar:
		%HpBar.max_value = 100.0
		%HpBar.value = (float(cur_hp) / float(maxi(max_hp, 1))) * 100.0

	%ManaValue.text = "%d/%d" % [cur_mp, max_mp]
	if %MpBar is ProgressBar:
		%MpBar.max_value = 100.0
		%MpBar.value = (float(cur_mp) / float(maxi(max_mp, 1))) * 100.0

	%StaminaValue.text = "%d/%d" % [cur_stam, max_stam]
	if %StaminaBar is ProgressBar:
		%StaminaBar.max_value = 100.0
		%StaminaBar.value = (float(cur_stam) / float(maxi(max_stam, 1))) * 100.0

	var elem_name := "Vô Hệ"
	if _profile.sect_id != "":
		elem_name = ElementTypes.ELEMENT_NAME.get(_sect_element(), "Hỏa")
	elif _profile.has_method("get_element"):
		elem_name = ElementTypes.ELEMENT_NAME.get(_profile.get_element(), "Vô Hệ")
	%ElementValue.text = elem_name

	if has_node("%LeadValue"):
		var next_lead_exp := SocialRules.lead_exp_to_next(_profile.lead_level)
		if next_lead_exp > 0:
			%LeadValue.text = "Cấp %d (%s/%s)" % [_profile.lead_level, _format_number(_profile.lead_exp), _format_number(next_lead_exp)]
		else:
			%LeadValue.text = "Cấp %d (Tối đa)" % _profile.lead_level
	if has_node("%LeadRow"):
		var cap := SocialRules.team_size(_profile.lead_level)
		var next_exp_str := _format_number(SocialRules.lead_exp_to_next(_profile.lead_level)) if SocialRules.lead_exp_to_next(_profile.lead_level) > 0 else "Tối đa"
		(%LeadRow as Control).tooltip_text = "Cấp Lãnh Đạo: %d\nKinh nghiệm: %s / %s\nSố thành viên tổ đội tối đa: %d người" % [
			_profile.lead_level,
			_format_number(_profile.lead_exp),
			next_exp_str,
			cap
		]

	# Kinh nghiệm
	var max_e: int = _profile.get_exp_to_next_level() if _profile.get_exp_to_next_level() > 0 else 15200
	%ExpValue.text = "%s/%s" % [_format_number(_profile.current_exp), _format_number(max_e)]
	if %ExpBar is ProgressBar:
		%ExpBar.max_value = 100.0
		%ExpBar.value = (float(_profile.current_exp) / float(maxi(max_e, 1))) * 100.0

	# 4 chỉ số cơ bản
	%BaseStatValue0.text = str(_profile.strength)
	%BaseStatValue1.text = str(_profile.dexterity)
	%BaseStatValue2.text = str(_profile.vitality)
	%BaseStatValue3.text = str(_profile.energy)

	var has_pts: bool = _profile.potential_points > 0
	%BaseStatButton0.disabled = not has_pts
	%BaseStatButton1.disabled = not has_pts
	%BaseStatButton2.disabled = not has_pts
	%BaseStatButton3.disabled = not has_pts

	# Thuộc tính chiến đấu
	var min_dmg: int = s.unarmed_min_damage if s.unarmed_min_damage > 0 else 6
	var max_dmg: int = s.unarmed_max_damage if s.unarmed_max_damage > 0 else 6
	var player := get_tree().get_first_node_in_group("player") if is_inside_tree() else null
	var left_info := SectSkillController.get_left_hand_info(_profile, player)
	var left_damage: Vector2i = left_info.damage
	var left_uses_ar: bool = left_info.use_ar
	%DamageLeftValue.text = "%d/%d" % [left_damage.x, left_damage.y]
	%DamageRightValue.text = "%d/%d" % [min_dmg, max_dmg]
	%ChinhXacValue.text = "%s/%d" % [str(s.attack_rating) if left_uses_ar else "-", s.attack_rating if s.attack_rating > 0 else 52]
	%NeTranhValue.text = str(s.defense if s.defense != 0 else -20)
	var base_run: int = 10
	if s.move_speed_p > 0:
		%ChayValue.text = "%d (+%d%%)" % [base_run, s.move_speed_p]
		%ChayValue.tooltip_text = "Tốc độ chạy cơ bản: %d\nTăng thêm: +%d%% (giày, ngựa, bùa...)" % [base_run, s.move_speed_p]
	else:
		%ChayValue.text = str(base_run)
		%ChayValue.tooltip_text = "Tốc độ chạy cơ bản: %d" % base_run
	%CongKichValue.text = "%d/%d" % [s.attack_speed, s.cast_speed]
	%TiemNangValue.text = str(_profile.potential_points)
	%DefenseValue.text = "%d%%" % s.get_capped_resist(CombatFormulas.DamageType.PHYSICS)
	%ResistValue0.text = "%d%%" % s.get_capped_resist(CombatFormulas.DamageType.PHYSICS)
	%ResistValue1.text = "%d%%" % s.get_capped_resist(CombatFormulas.DamageType.COLD)
	%ResistValue2.text = "%d%%" % s.get_capped_resist(CombatFormulas.DamageType.LIGHT)
	%ResistValue3.text = "%d%%" % s.get_capped_resist(CombatFormulas.DamageType.FIRE)
	%ResistValue4.text = "%d%%" % s.get_capped_resist(CombatFormulas.DamageType.POISON)

	# Cập nhật hiển thị trang bị đang mặc trên hình nhân vật
	_refresh_equipment_display()
	_refresh_portrait()

	if has_node("%SecurityButton"):
		var sec_btn: Button = %SecurityButton
		## Khoá bảo vệ (khoá rương gốc — KPlayer::SetLockState/CheckSavePw): chưa có mật mã -> bấm để đặt; đang khoá -> nhập mật mã để mở;
		## đang mở -> bấm để khoá lại ngay.
		if SecurityLock.is_locked(_profile):
			sec_btn.text = "🔒 Mở Khóa"
			sec_btn.tooltip_text = "Đang khoá bảo vệ: không giao dịch, mua bán, bày bán, vứt đồ, mở rương. Bấm để nhập mật mã mở khoá."
		else:
			sec_btn.text = "Khóa"
			sec_btn.tooltip_text = "Đặt mật mã khoá bảo vệ." if not SecurityLock.has_password(_profile) 				else "Bấm để khoá bảo vệ ngay (giống khoá rương)."

func _sync_world_rank() -> void:
	if _profile == null:
		return
	var rank_str := await RankingWindow.fetch_my_rank(_profile)
	if not rank_str.is_empty() and rank_str != "—":
		_profile.world_rank = rank_str
		if has_node("%RankValue"):
			%RankValue.text = _profile.world_rank

func _setup_portrait() -> void:
	if not has_node("%PortraitBox"):
		return
	var box: Control = %PortraitBox
	box.clip_contents = true
	box.resized.connect(_place_portrait)

	if _hub_custom_avatar_view == null:
		_hub_custom_avatar_view = TextureRect.new()
		_hub_custom_avatar_view.name = "CustomAvatarView"
		_hub_custom_avatar_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_hub_custom_avatar_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_hub_custom_avatar_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_hub_custom_avatar_view.mouse_filter = Control.MOUSE_FILTER_STOP
		_hub_custom_avatar_view.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		_hub_custom_avatar_view.tooltip_text = "Nhấp để đổi ảnh đại diện (200×200)"
		_hub_custom_avatar_view.gui_input.connect(func(e: InputEvent) -> void:
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
				_open_avatar_uploader()
		)
		box.add_child(_hub_custom_avatar_view)

	if _hub_avatar_upload_box == null:
		_hub_avatar_upload_box = PanelContainer.new()
		_hub_avatar_upload_box.name = "AvatarUploadBox"
		_hub_avatar_upload_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_hub_avatar_upload_box.mouse_filter = Control.MOUSE_FILTER_STOP
		_hub_avatar_upload_box.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.06, 0.08, 0.12, 0.85)
		sb.border_width_left = 1
		sb.border_width_top = 1
		sb.border_width_right = 1
		sb.border_width_bottom = 1
		sb.border_color = Color(0.35, 0.6, 0.85, 0.7)
		sb.corner_radius_top_left = 4
		sb.corner_radius_top_right = 4
		sb.corner_radius_bottom_left = 4
		sb.corner_radius_bottom_right = 4
		_hub_avatar_upload_box.add_theme_stylebox_override("panel", sb)

		var v_box := VBoxContainer.new()
		v_box.alignment = BoxContainer.ALIGNMENT_CENTER
		v_box.add_theme_constant_override("separation", 4)
		_hub_avatar_upload_box.add_child(v_box)

		var cam_icon := TextureRect.new()
		if ResourceLoader.exists("res://assets/ui/icon_camera.png"):
			cam_icon.texture = load("res://assets/ui/icon_camera.png")
		cam_icon.custom_minimum_size = Vector2(0, 22)
		cam_icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		v_box.add_child(cam_icon)

		var upload_lbl := Label.new()
		upload_lbl.text = "Tải ảnh lên"
		upload_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		upload_lbl.add_theme_font_size_override("font_size", 13)
		upload_lbl.add_theme_color_override("font_color", Color(1.0, 0.88, 0.35))
		v_box.add_child(upload_lbl)

		var size_hint := Label.new()
		size_hint.text = "200×200 px"
		size_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		size_hint.add_theme_font_size_override("font_size", 10)
		size_hint.add_theme_color_override("font_color", Color(0.7, 0.75, 0.8))
		v_box.add_child(size_hint)

		_hub_avatar_upload_box.gui_input.connect(func(e: InputEvent) -> void:
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
				_open_avatar_uploader()
		)
		box.add_child(_hub_avatar_upload_box)

	if _hub_avatar_delete_btn == null:
		_hub_avatar_delete_btn = Button.new()
		_hub_avatar_delete_btn.name = "AvatarDeleteBtn"
		_hub_avatar_delete_btn.text = "✕"
		_hub_avatar_delete_btn.custom_minimum_size = Vector2(22, 22)
		_hub_avatar_delete_btn.size = Vector2(22, 22)
		_hub_avatar_delete_btn.tooltip_text = "Xóa ảnh đại diện"
		_hub_avatar_delete_btn.focus_mode = Control.FOCUS_NONE
		_hub_avatar_delete_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

		var b_style := StyleBoxFlat.new()
		b_style.bg_color = Color(0.75, 0.15, 0.15, 0.85)
		b_style.border_width_left = 1
		b_style.border_width_top = 1
		b_style.border_width_right = 1
		b_style.border_width_bottom = 1
		b_style.border_color = Color(1.0, 0.4, 0.4, 0.9)
		b_style.corner_radius_top_left = 11
		b_style.corner_radius_top_right = 11
		b_style.corner_radius_bottom_left = 11
		b_style.corner_radius_bottom_right = 11
		_hub_avatar_delete_btn.add_theme_stylebox_override("normal", b_style)
		_hub_avatar_delete_btn.add_theme_color_override("font_color", Color.WHITE)
		_hub_avatar_delete_btn.add_theme_font_size_override("font_size", 11)

		_hub_avatar_delete_btn.pressed.connect(_on_delete_avatar_pressed)
		box.add_child(_hub_avatar_delete_btn)

	_place_portrait()

func _open_avatar_uploader() -> void:
	CustomAvatarHelper.pick_image_file(self, func(img: Image) -> void:
		if img == null:
			return
		AvatarCropPopup.open(self, img, func(jpg_bytes: PackedByteArray) -> void:
			if jpg_bytes.is_empty():
				return
			if _profile:
				_profile.set_custom_avatar_from_jpg(jpg_bytes)
				CustomAvatarHelper.save_avatar_cache(_profile.display_name, SaveManager.online_character_id, jpg_bytes)
				SaveManager.save_profile(_profile)
				SaveManager.flush_online()
			if _hub_custom_avatar_view:
				var res_img := CustomAvatarHelper.load_image_from_bytes(jpg_bytes)
				if res_img:
					_hub_custom_avatar_view.texture = ImageTexture.create_from_image(res_img)
			_refresh_portrait()
			_show_toast("Đã cập nhật ảnh đại diện thành công!")
		)
	)

func _on_delete_avatar_pressed() -> void:
	SocialWindow.ask_yes_no(self, "Xóa Ảnh Đại Diện", "Bạn có chắc chắn muốn xóa ảnh đại diện này không?", func(yes: bool) -> void:
		if yes:
			if _profile:
				_profile.clear_custom_avatar()
				CustomAvatarHelper.delete_avatar_cache(_profile.display_name, SaveManager.online_character_id)
				SaveManager.save_profile(_profile)
				SaveManager.flush_online()
			_refresh_portrait()
			_show_toast("Đã xóa ảnh đại diện!")
	)

func _place_portrait() -> void:
	if not has_node("%PortraitBox"):
		return
	var box: Control = %PortraitBox
	if has_node("%PortraitAvatar"):
		var avatar: Node2D = %PortraitAvatar
		avatar.scale = Vector2(1.4, 1.4)
		avatar.position = Vector2(box.size.x * 0.5, box.size.y - 6.0)
	if _disguise_icon:
		_disguise_icon.position = Vector2(box.size.x - 24.0, 4.0)
	if _hub_avatar_delete_btn:
		_hub_avatar_delete_btn.position = Vector2(box.size.x - 26.0, 4.0)

func _turn_portrait() -> void:
	if not has_node("%PortraitAvatar"):
		return
	var avatar: CharacterAvatar = %PortraitAvatar
	avatar.face(Vector2.DOWN.rotated(deg_to_rad(45.0 * ((avatar.direction + 1) % 8))))

func _setup_disguise_ui() -> void:
	if not has_node("%PortraitBox"):
		return
	var box: Control = %PortraitBox
	if _disguise_banner == null:
		_disguise_banner = PanelContainer.new()
		_disguise_banner.name = "DisguiseBanner"
		_disguise_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_disguise_banner.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		_disguise_banner.offset_top = -24.0
		_disguise_banner.offset_bottom = 0.0
		_disguise_banner.offset_left = 2.0
		_disguise_banner.offset_right = -2.0
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.06, 0.04, 0.08, 0.92)
		sb.border_width_top = 1
		sb.border_color = Color(0.85, 0.7, 0.25, 0.9)
		sb.corner_radius_bottom_left = 4
		sb.corner_radius_bottom_right = 4
		sb.content_margin_top = 2
		sb.content_margin_bottom = 2
		_disguise_banner.add_theme_stylebox_override("panel", sb)

		_disguise_label = Label.new()
		_disguise_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_disguise_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_disguise_label.add_theme_font_size_override("font_size", 11)
		_disguise_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.4))
		_disguise_label.add_theme_color_override("font_outline_color", Color.BLACK)
		_disguise_label.add_theme_constant_override("outline_size", 3)
		_disguise_banner.add_child(_disguise_label)
		box.add_child(_disguise_banner)

	if _disguise_icon == null:
		_disguise_icon = TextureRect.new()
		_disguise_icon.name = "DisguiseIcon"
		_disguise_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_disguise_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_disguise_icon.custom_minimum_size = Vector2(20, 20)
		_disguise_icon.size = Vector2(20, 20)
		_disguise_icon.position = Vector2(box.size.x - 24.0, 4.0)
		box.add_child(_disguise_icon)

func _refresh_portrait() -> void:
	if not has_node("%PortraitBox") or _profile == null:
		return
	if _hub_avatar_upload_box == null:
		_setup_portrait()
	_setup_disguise_ui()

	# Luôn ẩn mannequin nhân vật/ngựa để dành trọn vẹn ô cho Avatar / Tải ảnh lên
	if has_node("%PortraitAvatar"):
		(%PortraitAvatar as Node2D).visible = false
	if _portrait_timer and not _portrait_timer.is_stopped():
		_portrait_timer.stop()

	if not _profile.has_custom_avatar() and _profile.display_name != "":
		var cached := CustomAvatarHelper.get_avatar_base64_cache(_profile.display_name, SaveManager.online_character_id)
		if cached != "":
			_profile.custom_avatar = cached

	var has_custom: bool = _profile.has_custom_avatar()
	if has_custom:
		var tex: ImageTexture = _profile.get_custom_avatar_texture()
		if tex and _hub_custom_avatar_view:
			_hub_custom_avatar_view.texture = tex
			_hub_custom_avatar_view.visible = true
			if _hub_avatar_upload_box:
				_hub_avatar_upload_box.visible = false
			if _hub_avatar_delete_btn:
				_hub_avatar_delete_btn.visible = true
				_hub_avatar_delete_btn.move_to_front()
	else:
		# Chưa có avatar: Hiển thị ô "Tải ảnh lên" 📷
		if _hub_custom_avatar_view:
			_hub_custom_avatar_view.visible = false
		if _hub_avatar_upload_box:
			_hub_avatar_upload_box.visible = true
			_hub_avatar_upload_box.move_to_front()
		if _hub_avatar_delete_btn:
			_hub_avatar_delete_btn.visible = false

	# Cập nhật hiển thị dịch dung (nếu có mặt nạ)
	var gender_str := "female" if _profile.gender == PlayerProfile.Gender.FEMALE else "male"
	var look := Equipment.get_appearance(_profile.equipment, gender_str, _profile.riding, _profile.show_mask)
	var is_masked: bool = bool(look.get("is_masked", false))
	if _disguise_banner:
		_disguise_banner.visible = is_masked
		if is_masked:
			_disguise_label.text = "🎭 %s" % str(look.get("disguise_title", "Dịch Dung"))
			_disguise_banner.move_to_front()
	if is_instance_valid(_disguise_icon):
		_disguise_icon.visible = is_masked
		if is_masked:
			_disguise_icon.texture = look.get("mask_icon")
			_disguise_icon.tooltip_text = "Đang dịch dung: %s" % str(look.get("mask_name", ""))
			_disguise_icon.move_to_front()

func _sect_element() -> ElementTypes.ElementType:
	var sect := SectRegistry.get_by_id(_profile.sect_id)
	return sect.element if sect else ElementTypes.ElementType.HOA

func _add_stat(idx: int) -> void:
	if _profile == null or _profile.potential_points <= 0:
		_show_toast("Không còn điểm tiềm năng", true)
		return
	PotentialPointPopup.open(self, _profile, idx, func(added: int) -> void:
		if added > 0:
			SaveManager.save_profile(_profile)
			SaveManager.flush_online()
			refresh()
	)

func _setup_inventory_view() -> void:
	if %InvGrid:
		%InvGrid.queue_free()
	if _room == null:
		_room = ItemRoomView.new()
		_room.cell = 37
		_room.item_pressed.connect(_on_room_item_pressed)
		_room.item_right_clicked.connect(_on_room_item_right_clicked)
		_room.changed.connect(func() -> void:
			SaveManager.save_profile(_profile)
			SaveManager.flush_online()
			refresh()
			_refresh_inventory_view()
		)
		_room.transfer_handler = func(item: ItemInstance, source: Variant, _target: Object, x: int, y: int, bag: int) -> bool:
			if (source is Object) and source == _profile.storage:
				return StorageService.transfer(_profile, item, source, _profile, x, y, bag)
			if str(source) == "mannequin":
				var part: int = -1
				for p in _profile.equipment:
					if _profile.equipment[p] == item:
						part = p
						break
				if part >= 0:
					if _profile.can_place(item, x, y, bag, _profile.get_room_height(bag)):
						item.room_x = x
						item.room_y = y
						item.room_bag = bag
						_profile.inventory.append(item)
						_profile.equipment.erase(part)
						if part == Equipment.Part.HORSE:
							_profile.riding = false
						return true
			return false
		%InvScroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		%InvScroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		%InvScroll.add_child(_room)
		var inv_body := get_node_or_null("Stage/LeftPanel/InventoryView/InvBox/Body") as Control
		TouchScrollHelperScript.attach(%InvScroll, inv_body if inv_body != null else %InvScroll)

	if _profile and _profile.storage and not _profile.storage.changed.is_connected(_on_storage_changed):
		_profile.storage.changed.connect(_on_storage_changed)

	var bags := %BagTabs.get_children()
	for i in bags.size():
		var btn := bags[i] as Button
		if btn:
			btn.pressed.connect(_select_bag.bind(i))
			btn.set_drag_forwarding(Callable(), _can_drop_on_tab.bind(i), _drop_on_tab.bind(i))

	%SortButton.text = tr(%SortButton.text)
	%SortButton.pressed.connect(_on_sort_pressed)
	if has_node("%SellButton"):
		%SellButton.text = tr(%SellButton.text)
		%SellButton.tooltip_text = tr("Bật/Tắt chế độ bán nhanh: Nhấp vào món đồ để bán ngay.")
		%SellButton.pressed.connect(_toggle_quick_sell_mode)
		_repair_btn = RepairActions.make_button(%SellButton)
		_repair_btn.pressed.connect(func() -> void: _set_repair_mode(not _repair_mode))
	if has_node("%ShopButton"):
		%ShopButton.text = tr(%ShopButton.text)
		%ShopButton.pressed.connect(func() -> void:
			PotionShopWindow.open(self, func() -> void:
				refresh()
				_refresh_inventory_view()
			, _profile)
		)
	if has_node("%StorageButton"):
		%StorageButton.text = tr(%StorageButton.text)
		%StorageButton.pressed.connect(_toggle_storage_window)
	if has_node("%SecurityButton"):
		%SecurityButton.text = tr(%SecurityButton.text)
		%SecurityButton.pressed.connect(func() -> void:
			if not SecurityLock.has_password(_profile):
				var win := SecurityWindow.open(self, _profile)
				if win != null:
					win.tree_exited.connect(func() -> void:
						if is_instance_valid(self):
							refresh()
					)
			elif SecurityLock.is_locked(_profile):
				KeypadWindow.ask(self, "Mở khóa bảo vệ", "Nhập mật mã để mở khóa.", func(code: String) -> void:
					var err := SecurityLock.unlock(_profile, code)
					if err == "":
						_show_toast("Giải mã khóa bảo vệ thành công!")
					else:
						_show_toast("Mật mã kiểm chứng không chính xác!", true)
					refresh()
				)
			else:
				var _err := SecurityLock.lock(_profile)
				_show_toast("Đã bật khóa bảo vệ!")
				refresh()
		)
	if has_node("%CloseInvBtn"):
		%CloseInvBtn.pressed.connect(func() -> void:
			_set_view("character")
		)

func _can_drop_on_tab(_at: Vector2, data: Variant, bag: int) -> bool:
	return data is Dictionary and data.get("type") == ItemRoomView.DRAG_TYPE and bag < PlayerProfile.OPEN_BAGS and (data["item"] as ItemInstance).room_bag != bag

func _drop_on_tab(_at: Vector2, data: Variant, bag: int) -> void:
	if _profile == null or not (data is Dictionary and data.get("item") is ItemInstance):
		return
	var item: ItemInstance = data["item"]
	if _profile.move_to_bag(item, bag):
		SaveManager.save_profile(_profile)
		_select_bag(bag)
	else:
		_show_toast("Túi %d đã đầy chỗ cho món này" % (bag + 1), true)

func _setup_equipment_slots() -> void:
	if has_node("%MaskVisualCheck"):
		%MaskVisualCheck.toggled.connect(_on_mask_visual_check_toggled)
	for slot_name in SLOT_TO_PART:
		var btn: Button = get_node_or_null("%" + slot_name)
		if btn:
			if not (btn is HubEquipSlot):
				btn.set_script(preload("res://ui/character_hub/hub_equip_slot.gd"))
			var part: int = SLOT_TO_PART[slot_name]
			btn.set_meta("draggable", true)
			btn.pressed.connect(_on_equip_slot_pressed.bind(part))
			btn.gui_input.connect(func(event: InputEvent) -> void:
				if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
					if _profile != null and _profile.equipment.has(part):
						ItemDetailPopup.close_all(get_tree())
						var it: ItemInstance = _profile.equipment[part]
						_unequip_item(part, it)
					btn.accept_event()
			)
			btn.set_drag_forwarding(Callable(), _can_drop_on_equip_slot.bind(part), _drop_on_equip_slot.bind(part))

func _can_drop_on_equip_slot(_at: Vector2, data: Variant, part: int) -> bool:
	if not (data is Dictionary and data.get("type") == ItemRoomView.DRAG_TYPE):
		return false
	var item: ItemInstance = data.get("item")
	if item == null:
		return false
	var parts: Array = Equipment.DETAIL_TO_PARTS.get(item.get_detail(), [])
	return part in parts

func _drop_on_equip_slot(_at: Vector2, data: Variant, _part: int) -> void:
	var item: ItemInstance = data.get("item")
	if item == null or _profile == null:
		return
	var index := _profile.inventory.find(item)
	if index >= 0:
		_equip_item_from_inv(index)

func _drag_equipped_item(at_position: Vector2, part: int, item: ItemInstance, widget: Control) -> Variant:
	var preview := Control.new()
	var icon = item.get_icon(false)
	if icon != null:
		var tex := TextureRect.new()
		tex.texture = icon
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex.size = widget.size
		tex.position = -at_position
		tex.modulate.a = 0.85
		preview.add_child(tex)
	widget.set_drag_preview(preview)
	return {"type": ItemRoomView.DRAG_TYPE, "item": item, "source": "mannequin", "part": part, "grab": Vector2i.ZERO}

func _refresh_equipment_display() -> void:
	if _profile == null:
		return
	var equip_bg: TextureRect = get_node_or_null("%EquipBackground")
	if equip_bg == null and %CenterPanel:
		equip_bg = %CenterPanel.get_node_or_null("EquipBox/EquipBackground")
	if equip_bg:
		equip_bg.self_modulate = Color.WHITE
		if _profile.gender == PlayerProfile.Gender.FEMALE:
			equip_bg.texture = TEX_EQUIP_BG_FEMALE
		else:
			equip_bg.texture = TEX_EQUIP_BG_MALE

	var ctx := Equipment.get_requirement_context(_profile)
	var series := _profile.get_element() if _profile.has_method("get_element") else _sect_element()
	var counts := Equipment.get_active_counts(_profile.equipment, series)
	for slot_name in SLOT_TO_PART:
		var btn: Button = get_node_or_null("%" + slot_name)
		if btn == null:
			continue
		if not (btn is HubEquipSlot):
			btn.set_script(preload("res://ui/character_hub/hub_equip_slot.gd"))
		var part: int = SLOT_TO_PART[slot_name]
		var icon: TextureRect = btn.get_node_or_null("Icon")
		var item: ItemInstance = _profile.equipment.get(part)
		var unusable: bool = (item != null and not Equipment.can_use(item, _profile, ctx))
		_update_slot_backdrop(btn, item != null, unusable, item)
		_update_slot_rarity(btn, item)
		btn.set_meta("draggable", true)
		if item != null:
			btn.set_drag_forwarding(_drag_equipped_item.bind(part, item, btn), _can_drop_on_equip_slot.bind(part), _drop_on_equip_slot.bind(part))
			if icon:
				icon.texture = item.get_icon()
				var tex_sz := icon.texture.get_size()
				if tex_sz.x > btn.size.x or tex_sz.y > btn.size.y:
					icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				else:
					icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
				icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				icon.visible = true
			var bbcode := ItemText.build(item, _profile, counts.get(part, 0), part)
			btn.item_bbcode = bbcode
			btn.tooltip_text = " "  ## khác rỗng để Godot gọi _make_custom_tooltip
		else:
			btn.set_drag_forwarding(Callable(), _can_drop_on_equip_slot.bind(part), _drop_on_equip_slot.bind(part))
			if icon:
				icon.texture = null
				icon.visible = false
			btn.item_bbcode = ""
			btn.tooltip_text = ""

	for unused_slot in ["SlotRight0"]:
		var btn: Button = get_node_or_null("%" + unused_slot)
		if btn:
			var icon: TextureRect = btn.get_node_or_null("Icon")
			if icon:
				icon.texture = null
				icon.visible = false
			_update_slot_backdrop(btn, false)
			_update_slot_rarity(btn, null)
			if "item_bbcode" in btn:
				btn.item_bbcode = ""
			btn.tooltip_text = ""
	_refresh_mask_check()
	_refresh_pk_label()

func _refresh_pk_label() -> void:
	if not has_node("%PkValueLabel"):
		return
	var pk_val: int = _profile.pk_value if _profile else 0
	var lbl: Label = %PkValueLabel
	lbl.text = str(pk_val)
	if pk_val > 0:
		lbl.add_theme_color_override("font_color", Color(0.95, 0.25, 0.2))
	else:
		lbl.add_theme_color_override("font_color", Color(0.98, 0.78, 0.12))
	lbl.tooltip_text = "Điểm PK: %d\n(Mỗi lần đồ sát người chơi sẽ tăng 1 điểm PK)" % pk_val

func _refresh_mask_check() -> void:
	if not has_node("%MaskVisualCheck") or _profile == null:
		return
	var btn: Button = %MaskVisualCheck
	var mask_item: ItemInstance = _profile.equipment.get(Equipment.Part.MASK)
	if mask_item == null:
		btn.disabled = true
		btn.button_pressed = false
		btn.icon = null
		btn.tooltip_text = "Chưa đeo mặt nạ"
	else:
		btn.disabled = false
		btn.set_pressed_no_signal(_profile.show_mask)
		btn.icon = ICON_CHECK if _profile.show_mask else null
		btn.tooltip_text = "Ngoại hình mặt nạ: Đang bật\n(Bấm để tắt hiển thị giao diện bên ngoài)" if _profile.show_mask else "Ngoại hình mặt nạ: Đang tắt\n(Bấm để mở hiển thị giao diện bên ngoài)"

func _on_mask_visual_check_toggled(pressed: bool) -> void:
	if _profile == null:
		return
	_profile.show_mask = pressed
	SaveManager.save_profile(_profile)
	SaveManager.flush_online()
	_refresh_mask_check()
	_refresh_portrait()
	_sync_game_player_appearance()

func _sync_game_player_appearance() -> void:
	var tree := get_tree() if is_inside_tree() else Engine.get_main_loop() as SceneTree
	if tree != null:
		var player = tree.get_first_node_in_group("player")
		if player != null and player.has_method("refresh_appearance"):
			player.refresh_appearance()

func _update_slot_rarity(btn: Control, item: ItemInstance) -> void:
	RarityRing.attach(btn, item)

func _update_slot_backdrop(btn: Button, show: bool, unusable: bool = false, item: ItemInstance = null) -> void:
	var bg: Panel = btn.get_node_or_null("Backdrop")
	if bg == null:
		if not show:
			return
		bg = Panel.new()
		bg.name = "Backdrop"
		bg.show_behind_parent = true
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		var style := StyleBoxFlat.new()
		style.border_width_left = 1
		style.border_width_top = 1
		style.border_width_right = 1
		style.border_width_bottom = 1
		style.set_corner_radius_all(2)
		bg.add_theme_stylebox_override("panel", style)
		btn.add_child(bg)
		btn.move_child(bg, 0)
	if not show:
		bg.visible = false
		return
	bg.visible = true
	var style: StyleBoxFlat = bg.get_theme_stylebox("panel")
	style.set_border_width_all(1)
	if unusable:
		style.bg_color = Color(0.26, 0.06, 0.05, 1.0)
		if item != null and item.is_gold():
			style.border_color = Color(1.0, 0.78, 0.0, 0.40)
		elif item != null and item.is_purple():
			style.border_color = Color(0.85, 0.28, 1.0, 0.40)
		else:
			style.border_color = Color(0.50, 0.12, 0.10, 0.85)
	else:
		style.bg_color = Color(0.04, 0.05, 0.06, 1.0)
		if item != null and item.is_gold():
			style.border_color = Color(1.0, 0.78, 0.0, 0.40)
		elif item != null and item.is_purple():
			style.border_color = Color(0.85, 0.28, 1.0, 0.40)
		else:
			style.border_color = Color(0.18, 0.28, 0.28, 0.5)

	# Cập nhật style hover phù hợp với chất lượng món đồ
	var hover_style := StyleBoxFlat.new()
	hover_style.set_corner_radius_all(2)
	hover_style.set_border_width_all(2)
	if item != null and item.is_purple():
		hover_style.bg_color = Color(0.85, 0.28, 1.0, 0.15)
		hover_style.border_color = Color(0.88, 0.45, 1.0, 0.95)
		hover_style.shadow_color = Color(0.85, 0.28, 1.0, 0.4)
		hover_style.shadow_size = 3
	elif item != null and item.is_gold():
		hover_style.bg_color = Color(1.0, 0.85, 0.3, 0.15)
		hover_style.border_color = Color(1.0, 0.88, 0.45, 0.95)
		hover_style.shadow_color = Color(1.0, 0.82, 0.2, 0.4)
		hover_style.shadow_size = 3
	else:
		hover_style.bg_color = Color(0.2, 0.6, 0.5, 0.15)
		hover_style.border_color = Color(0.3, 0.8, 0.7, 0.8)
		hover_style.shadow_color = Color(0, 0, 0, 0)
		hover_style.shadow_size = 0
	btn.add_theme_stylebox_override("hover", hover_style)

func _on_equip_slot_pressed(part: int) -> void:
	if _profile == null:
		return
	var item: ItemInstance = _profile.equipment.get(part)
	if item == null:
		_set_view("equipment")
		return
	if _repair_mode:
		RepairActions.click(_profile, item, self, _after_repair, _show_toast)
		return
	var series := _profile.get_element() if _profile.has_method("get_element") else _sect_element()
	var counts := Equipment.get_active_counts(_profile.equipment, series)
	var desc := ItemText.build(item, _profile, counts.get(part, 0), part, false)
	var actions: Array = [
		["Tháo đồ", func() -> void: _unequip_item(part, item)]
	]
	actions.append_array(RepairActions.for_item(_profile, item, _after_repair, _show_toast))
	ItemDetailPopup.open(self, desc, actions, item)

func _unequip_item(part: int, item: ItemInstance) -> void:
	if _profile.unequip(part):
		SaveManager.save_profile(_profile)
		SaveManager.flush_online()
		_show_toast("Đã tháo %s" % item.get_display_name())
		_sync_game_player_appearance()
		refresh()
		_refresh_inventory_view()
	else:
		_show_toast("Hành trang đã đầy, không thể tháo đồ!", true)

func _set_view(view: String) -> void:
	if not _is_test_mode and GameModeManager.is_offline() and view in ["events", "guild", "social", "ranking"]:
		_show_toast("Tính năng này chỉ khả dụng ở chế độ Online", true)
		return
	if _quick_sell_mode and not (view in ["character", "equipment", "crafting"]):
		_set_quick_sell_mode(false)
	if _repair_mode and not (view in ["character", "equipment", "crafting"]):
		_set_repair_mode(false)
	if view != _current_view:
		_portrait_tab = 0   ## màn dọc: đổi menu thì về tab đầu
	_current_view = view
	var show_char: bool = (view == "character")
	%InfoBox.visible = show_char

	# Trang bị (CenterPanel) CHỈ hiện khi ở màn "Nhân vật" hoặc "Trang bị"
	# Các màn "Kỹ năng", "Bang hội", "Giao dịch", "BXH", "Cài đặt", "Chế tạo" đều ẩn Trang bị
	%CenterPanel.visible = (view in ["character", "equipment"])

	# Riêng "Chế tạo" thì đổi vị trí: Hành trang bên trái, Chế tạo bên phải
	if view == "crafting":
		%InventoryView.visible = true
		%InventoryView.position = Vector2.ZERO
	elif view == "equipment":
		%InventoryView.visible = true
		%InventoryView.position = Vector2.ZERO
	else:
		%InventoryView.visible = false
		%InventoryView.position = Vector2.ZERO

	if _events_view:
		_events_view.visible = (view == "events")
	if _skills_view:
		_skills_view.visible = (view == "skills")
	if _guild_view:
		_guild_view.visible = (view == "guild")
	if _market_view:
		_market_view.visible = (view == "social")
	if _crafting_view:
		if view != "crafting" and is_instance_valid(_crafting_view):
			_crafting_view.clear_all_slots()
		_crafting_view.visible = (view == "crafting")
	if _ranking_view:
		_ranking_view.visible = (view == "ranking")
	if _settings_view:
		_settings_view.visible = (view == "settings")

	_update_nav_styles(view)

	match view:
		"character":
			refresh()
		"events":
			_show_events_view()
		"equipment":
			_refresh_equipment_display()
			_refresh_inventory_view()
		"skills":
			_show_skills_view()
		"guild":
			_show_guild_view()
		"social":
			_show_social_view()
		"crafting":
			_show_crafting_view()
		"ranking":
			_show_ranking_view()
		"settings":
			_show_settings_view()

	_update_responsive_layout.call_deferred()

func _update_nav_styles(active_view: String) -> void:
	_style_button(%CharacterButton, active_view == "character")

	for i in NAV_ITEMS.size():
		var id: String = NAV_ITEMS[i][0]
		var btn: Button = get_node_or_null("%%NavButton%d" % i)
		if btn:
			_style_button(btn, id == active_view)

func _style_button(btn: Button, active: bool) -> void:
	if active:
		if _style_nav_active:
			btn.add_theme_stylebox_override("normal", _style_nav_active)
			btn.add_theme_stylebox_override("hover", _style_nav_active)
		btn.add_theme_color_override("font_color", Color.WHITE)
	else:
		if _style_nav_normal:
			btn.add_theme_stylebox_override("normal", _style_nav_normal)
			btn.add_theme_stylebox_override("hover", %NavButton0.get_theme_stylebox("hover"))
		btn.add_theme_color_override("font_color", Color(0.92, 0.88, 0.82, 1))

func _show_skills_view() -> void:
	if _all_skills.is_empty():
		_all_skills = _load_all_skills()
	if _all_skills.is_empty():
		if _profile != null and _profile.needs_sect():
			_ask_sect_if_needed()
		else:
			_show_toast("Chưa gia nhập môn phái — đạt cấp %d để chọn phái" % PlayerProfile.NEWBIE_LEVEL, true)
		_set_view("character")
		return
	if _skills_view == null:
		_skills_view = SkillBookViewScript.new(_profile, _all_skills)
		_skills_view.set_docked(true, true)
		_skills_view.close_requested.connect(func() -> void: _set_view("character"))
		_skills_view.skill_changed.connect(func() -> void: refresh())
		%LeftPanel.add_child(_skills_view)
		_watch_docked_window(_skills_view)
	else:
		_skills_view._profile = _profile
	_skills_view.set_docked(true, true)
	_skills_view.visible = true
	_skills_view._refresh()

func _show_guild_view() -> void:
	if _guild_view == null:
		_guild_view = GuildWindow.new(SocialHub.of(_profile))
		_guild_view.set_docked(true, true)
		_guild_view.close_requested.connect(func() -> void: _set_view("character"))
		_guild_view.enter_map_requested.connect(_enter_field_map)
		%LeftPanel.add_child(_guild_view)
		_watch_docked_window(_guild_view)
	_guild_view.set_docked(true, true)
	_guild_view.visible = true
	_guild_view._rebuild()
	_update_responsive_layout.call_deferred()

func _show_social_view() -> void:
	if _market_view == null:
		_market_view = MarketWindow.new(SocialHub.of(_profile))
		_market_view.set_docked(true, true)
		_market_view.close_requested.connect(func() -> void: _set_view("character"))
		_market_view.layout_changed.connect(_update_responsive_layout, CONNECT_DEFERRED)
		%LeftPanel.add_child(_market_view)
		_watch_docked_window(_market_view)
	_market_view.set_docked(true, true)
	_market_view.visible = true
	_market_view._refresh_money()

## Lúc mới dựng, nhãn tự xuống dòng chưa có bề ngang nên báo chiều cao rất lớn, khung bị kéo dài theo. Control không tự
## co lại khi cỡ tối thiểu giảm -> trả về chiều cao chuẩn (nội dung thật cần cao hơn thì engine tự giữ).
func _shrink_crafting_view() -> void:
	if _crafting_view == null or not is_instance_valid(_crafting_view):
		return
	## màn dọc: cao theo vùng giữa (_show_portrait_tab đặt custom_minimum_size)
	var max_h := _crafting_view.custom_minimum_size.y if GameSettings.portrait() else 585.0
	if _crafting_view.size.y > max_h:
		_crafting_view.size.y = max_h

func _show_crafting_view() -> void:
	if _crafting_view == null:
		_crafting_view = CompoundWindow.new()
		_crafting_view._profile = _profile
		_crafting_view.set_docked(true, false, 475.0, Vector2(565.0, 68.0))
		_crafting_view.close_requested.connect(func() -> void: _set_view("character"))
		_crafting_view.slots_changed.connect(func() -> void: _refresh_inventory_view())
		_crafting_view._on_changed = func() -> void:
			_refresh_inventory_view()
			refresh()
		%LeftPanel.add_child(_crafting_view)
		_crafting_view.minimum_size_changed.connect(_shrink_crafting_view, CONNECT_DEFERRED)
		_watch_docked_window(_crafting_view)
	_crafting_view.set_docked(true, false, 475.0, Vector2(565.0, 68.0))
	_crafting_view.visible = true
	_refresh_inventory_view()
	_update_responsive_layout.call_deferred()

func _show_ranking_view() -> void:
	if _ranking_view == null:
		_ranking_view = RankingWindow.new(_profile)
		_ranking_view.set_docked(true, true)
		_ranking_view.close_requested.connect(func() -> void: _set_view("character"))
		%LeftPanel.add_child(_ranking_view)
		_watch_docked_window(_ranking_view)
	_ranking_view.set_docked(true, true)
	_ranking_view.visible = true
	_ranking_view._load()

func _show_settings_view() -> void:
	if _settings_view == null:
		_settings_view = SettingsWindow.new(true)
		_settings_view.set_docked(true, true)
		_settings_view.close_requested.connect(func() -> void: _set_view("character"))
		_settings_view.setup_hub_actions(_on_change_server_pressed, _on_quit_game_pressed, _on_change_character_pressed)
		%LeftPanel.add_child(_settings_view)
		_watch_docked_window(_settings_view)
	_settings_view.set_docked(true, true)
	_settings_view.visible = true

func _show_events_view() -> void:
	if _events_view == null:
		_events_view = EventScheduleWindow.new(_profile, _enter_field_map)
		_events_view.set_docked(true, true)
		_events_view.close_requested.connect(func() -> void: _set_view("character"))
		_events_view.event_action_requested.connect(_on_event_action)
		_events_view.profile_changed.connect(func() -> void:
			_refresh_inventory_view()
			refresh())
		%LeftPanel.add_child(_events_view)
		_watch_docked_window(_events_view)
	_events_view.set_docked(true, true)
	_events_view.visible = true
	_events_view.refresh()

func _on_event_action(event_id: String) -> void:
	match event_id:
		"battle", "time_challenge", "ferry":
			var win := MapSelectWindow.open(self, _profile, _enter_field_map)
			win.select_tab_name("Ải", event_id)
		"world_boss":
			if GameModeManager.is_offline():
				_show_toast(tr("Hoạt động Săn Boss chỉ mở ở chế độ Trực tuyến!"))
				return
			var win := MapSelectWindow.open(self, _profile, _enter_field_map)
			win.select_tab_name("Boss")
		"pk_arena":
			PkWindow.open(self, _profile, _enter_field_map)
		"hoa_dang":
			LanternWindow.open(self, _profile)
		"escort":
			var pk_win := PkWindow.open(self, _profile, _enter_field_map)
			pk_win._select_mode(PkRules.Mode.VAN_TIEU)
		"siege":
			CityWarWindow.open(self, _profile, _enter_field_map)
		"da_tau":
			DaTauWindow.open(self, _profile, _enter_field_map)
		"huy_hoang":
			HuyHoangWindow.open(self, _profile, _enter_field_map)
		"bat_nha":
			BatNhaWindow.open(self, _profile)
		"viem_de":
			ViemDeWindow.open(self, _profile, _enter_field_map)

func _setup_nav_buttons() -> void:
	%CharacterButton.pressed.connect(func() -> void:
		_set_view("character")
	)

	for i in NAV_ITEMS.size():
		var id: String = NAV_ITEMS[i][0]
		var label_text: String = NAV_ITEMS[i][1]
		var btn: Button = get_node_or_null("%%NavButton%d" % i)
		if btn == null:
			continue
		match id:
			"events", "equipment", "skills", "guild", "social", "crafting", "ranking", "settings":
				btn.pressed.connect(_set_view.bind(id))
			_:
				btn.pressed.connect(_show_toast.bind("%s: đang phát triển" % label_text))

func _select_bag(bag_idx: int) -> void:
	if bag_idx >= PlayerProfile.OPEN_BAGS:
		_show_toast("Túi %d chưa mở" % (bag_idx + 1), true)
		return
	_current_bag = bag_idx
	if _room:
		_room.bag = bag_idx
	_refresh_inventory_view()

func _refresh_inventory_view() -> void:
	if _profile == null or not is_inside_tree() or not has_node("%BagTabs"):
		return

	var bags := %BagTabs.get_children()
	for i in bags.size():
		var btn := bags[i] as Button
		if btn:
			var is_open: bool = (i < PlayerProfile.OPEN_BAGS)
			btn.disabled = not is_open
			if _style_tab_active and _style_tab_normal:
				btn.add_theme_stylebox_override("normal", _style_tab_active if i == _current_bag else _style_tab_normal)

	if _room:
		_room.bag = _current_bag
		if _current_view == "crafting" and _crafting_view and is_instance_valid(_crafting_view):
			_room.slotted_counts = _crafting_view.get_used_counts()
		else:
			_room.slotted_counts = {}
		_room.setup(_profile)

## Dải tiền dưới Hành trang: thay 3 ô ảnh cố định 140px trong cảnh (số dài bị cắt) bằng CurrencyStrip dùng chung — ô tự nở theo
## số, Lượng ghi kiểu "2533 vạn 9485" như rương, offline tự ẩn Xu / KNB, nút + mở Tiền Trang / Kỳ Trân Các.
var _currency_strip: CurrencyStrip

func _use_currency_strip() -> void:
	if not has_node("%FrameCurrencyGold"):
		return
	var old_gold := %FrameCurrencyGold as Control
	for n in ["%FrameCurrencyGold", "%FrameCurrencyXu", "%FrameCurrencyJade"]:
		if has_node(n):
			(get_node(n) as Control).visible = false
	_currency_strip = CurrencyStrip.new(func() -> PlayerProfile: return _profile, func() -> void:
		if is_instance_valid(self):
			refresh()
			_refresh_inventory_view())
	_currency_strip.name = "CurrencyStrip"
	_currency_strip.position = old_gold.position
	old_gold.add_sibling(_currency_strip)

func _toggle_storage_window() -> void:
	if GameModeManager.is_offline():   ## rương chỉ có ở bản Online
		return
	for w in get_tree().get_nodes_in_group("social_windows"):
		if w is StorageWindow and is_instance_valid(w):
			w.close_requested.emit()
			return
	var win := StorageWindow.open(self, _profile)
	if win:
		win.position = Vector2(560.0, 68.0)
		win.size = Vector2(StorageWindow.WIN_WIDTH, StorageWindow.WIN_HEIGHT)

func _on_storage_changed() -> void:
	refresh()
	_refresh_inventory_view()

func _on_room_item_right_clicked(item: ItemInstance) -> void:
	if _profile == null or item == null:
		return
	ItemDetailPopup.close_all(get_tree())

	# 1. Nếu có mở rương chứa đồ -> cất vào rương ngay
	var storage_win: StorageWindow = null
	for w in get_tree().get_nodes_in_group("social_windows"):
		if w is StorageWindow and is_instance_valid(w):
			storage_win = w
			break
	if storage_win != null:
		var blocked := SecurityLock.check(_profile, SecurityLock.A_STORAGE)
		if blocked != "":
			_show_toast(blocked, true)
			return
		var err := StorageService.store_item(_profile, item, storage_win._box)
		if err != "":
			_show_toast(err, true)
		else:
			_show_toast("Đã cất %s vào rương." % item.get_display_name())
			SaveManager.save_profile(_profile)
			SaveManager.flush_online()
			refresh()
			_refresh_inventory_view()
			storage_win._refresh()
		return

	# 2. Nếu rương không mở:
	var index := _profile.inventory.find(item)
	if index < 0:
		return

	# 2a. Nếu là trang bị -> mặc ngay
	if not item.is_misc():
		_equip_item_from_inv(index)
		return

	# 2b. Nếu là vật phẩm dùng được -> dùng ngay
	if ItemConsumer.is_usable(item):
		_use_item_from_inv(index)
		return

func _on_room_item_pressed(item: ItemInstance) -> void:
	if _profile == null or item == null:
		return
	var index := _profile.inventory.find(item)
	if index < 0:
		return
	if _repair_mode:
		RepairActions.click(_profile, item, self, _after_repair, _show_toast)
		return
	if _quick_sell_mode:
		_sell_item_from_inv(index)
		return
	var actions: Array = []
	if not item.is_misc():
		actions.append(["Trang bị", func() -> void: _equip_item_from_inv(index)])
		actions.append_array(RepairActions.for_item(_profile, item, _after_repair, _show_toast))
	elif ItemConsumer.is_usable(item):
		var use_label := ItemConsumer.get_action_label(item)
		if use_label != "":
			actions.append([use_label, func() -> void: _use_item_from_inv(index)])

	# Thêm các nút tính năng đặc biệt của Lệnh bài / Tín vật sự kiện / Nguyên liệu ép đồ
	var special_acts := ItemConsumer.get_special_actions(item, self, _profile, _enter_field_map, func() -> void:
		refresh()
		_refresh_inventory_view()
	)
	for sa in special_acts:
		actions.append(sa)

	if item.can_sell():
		var label := "Bán (%s Lượng)" % InventoryPopup.format_money(item.get_sale_price())
		actions.append([label, func() -> void: _sell_item_from_inv(index)])
	var split := InventoryPopup.split_action(self, _profile, item, func(msg: String, is_error: bool) -> void:
		_show_toast(msg, is_error)
		if not is_error:
			if not NetClient.is_in_world():
				SaveManager.save_profile(_profile)
			refresh()
			_refresh_inventory_view())
	if not split.is_empty():
		actions.append(split)
	if PubgManager.discard_block_reason(item, PubgManager.gold_discard_allowed_here()) == "":
		actions.append(["Vứt bỏ", func() -> void: _drop_item_from_inv(index)])   ## đồ Hoàng Kim: chỉ vứt trong trận PUBG / Lộn Xộn
	if _current_view == "crafting" and _crafting_view and is_instance_valid(_crafting_view):
		actions.insert(0, ["Đặt vào chế tạo", func() -> void: _crafting_view._put(item)])

	var storage_win: StorageWindow = null
	for w in get_tree().get_nodes_in_group("social_windows"):
		if w is StorageWindow and is_instance_valid(w):
			storage_win = w
			break
	if storage_win:
		actions.insert(0, ["Cất vào rương", func() -> void:
			var err := StorageService.store_item(_profile, item, storage_win._box)
			if err != "":
				_show_toast(err, true)
			else:
				_show_toast("Đã cất %s vào rương." % item.get_display_name())
				SaveManager.save_profile(_profile)
				SaveManager.flush_online()
				refresh()
				_refresh_inventory_view()
				storage_win._refresh()
		])

	ItemDetailPopup.open(self, ItemText.build(item, _profile, -1, -1, false), actions, item)

func _equip_item_from_inv(index: int) -> void:
	if _profile == null or index < 0 or index >= _profile.inventory.size():
		return
	var item: ItemInstance = _profile.inventory[index]
	var item_name: String = str(item.get_display_name())
	var err := _profile.equip_from_inventory(index)
	if err != "":
		_show_toast(err, true)
	else:
		_show_toast("Đã trang bị %s!" % item_name)
		SaveManager.save_profile(_profile)
		_sync_game_player_appearance()
		refresh()
		_refresh_inventory_view()

func _drop_item_from_inv(index: int) -> void:
	if _profile == null or index < 0 or index >= _profile.inventory.size():
		return
	var item: ItemInstance = _profile.inventory[index]
	var blocked := SecurityLock.check(_profile, SecurityLock.A_DROP_ITEM)
	if blocked == "" and SecurityLock.is_item_locked(item):
		blocked = "Món đồ đang bị khoá, không vứt được."
	if blocked == "" and item.lock_drop:
		blocked = "Vật phẩm khoá, không thể vứt ra đất."
	if blocked == "":
		blocked = PubgManager.discard_block_reason(item, PubgManager.gold_discard_allowed_here())
	if blocked != "":
		_show_toast(blocked, true)
		return
	_profile.inventory.remove_at(index)
	if NetClient.is_in_world():
		GroundDrop.mark_discarded(item.ensure_uid())
		NetClient.send_discard(item.uid)
		_show_toast("Đã vứt %s xuống đất" % item.get_display_name())
	else:
		var player := get_tree().get_first_node_in_group("player") as Node2D
		if player != null:
			var parent: Node = VltkWorld.entity_parent()
			if parent == null:
				parent = player.get_parent()
			var feet := player.global_position + Vector2(0, 30)
			GroundDrop.spawn_drops(parent, feet + Vector2(randf_range(-14, 14), 6), [{"type": "item", "item": item, "discarded": true}])
			_show_toast("Đã vứt %s xuống đất" % item.get_display_name())
		else:
			_show_toast("Đã vứt %s" % item.get_display_name())
	SaveManager.save_profile(_profile)
	refresh()
	_refresh_inventory_view()

func _sell_item_from_inv(index: int) -> void:
	if _profile == null or index < 0 or index >= _profile.inventory.size():
		return
	var item: ItemInstance = _profile.inventory[index]
	var blocked := SecurityLock.check(_profile, SecurityLock.A_NPC_SELL)
	if blocked == "" and SecurityLock.is_item_locked(item):
		blocked = "Món đồ đang bị khoá, không thể bán."
	if blocked == "" and item.lock_sell:
		blocked = "Vật phẩm khoá, không thể bán cho cửa hàng."
	if blocked != "":
		_show_toast(blocked, true)
		return
	if not item.can_sell():
		_show_toast("Vật phẩm này không thể bán.", true)
		return

	var sale_price: int = int(item.get_sale_price())
	var item_name: String = str(item.get_display_name())

	if item.is_gold() or item.is_purple():
		InventoryPopup.confirm_sell(self, item, sale_price, func() -> void: _execute_sell_from_inv(index, item_name, sale_price))
		return

	_execute_sell_from_inv(index, item_name, sale_price)

func _execute_sell_from_inv(index: int, item_name: String, sale_price: int) -> void:
	if _profile == null or index < 0 or index >= _profile.inventory.size():
		return
	_profile.inventory.remove_at(index)
	_profile.gold += sale_price
	if SfxManager != null and VltkSound != null:
		SfxManager.play_ui(VltkSound.ui(VltkSound.UI_ITEM))
	_show_toast("Đã bán %s nhận được %s Lượng." % [item_name, InventoryPopup.format_money(sale_price)])
	SaveManager.save_profile(_profile)
	SaveManager.flush_online()
	refresh()
	_refresh_inventory_view()

func _toggle_quick_sell_mode() -> void:
	_set_quick_sell_mode(not _quick_sell_mode)

func _after_repair() -> void:
	SaveManager.flush_online()
	refresh()
	_refresh_inventory_view()

func _set_repair_mode(enabled: bool) -> void:
	_repair_mode = enabled
	RepairActions.set_button_active(_repair_btn, enabled)
	if enabled:
		if _quick_sell_mode:
			_set_quick_sell_mode(false)
		_show_toast(RepairActions.mode_hint(_profile))
	else:
		_show_toast("Đã tắt chế độ Sửa.")

func _set_quick_sell_mode(enabled: bool) -> void:
	if enabled and _repair_mode:
		_set_repair_mode(false)
	_quick_sell_mode = enabled
	_update_sell_button_visual()
	if _quick_sell_mode:
		_show_toast("Chế độ Bán: Nhấp chuột vào món đồ để bán nhanh (Bấm nút Bán để tắt).")
	else:
		_show_toast("Đã tắt chế độ Bán.")

func _update_sell_button_visual() -> void:
	if not has_node("%SellButton"):
		return
	var btn := %SellButton as Button
	if _quick_sell_mode:
		btn.text = tr("Đang Bán")
		var active_style := StyleBoxFlat.new()
		active_style.bg_color = Color(0.65, 0.14, 0.08, 0.95)
		active_style.border_color = Color(1.0, 0.55, 0.25, 1.0)
		active_style.set_border_width_all(1)
		active_style.set_corner_radius_all(6)
		active_style.shadow_color = Color(0.95, 0.25, 0.1, 0.6)
		active_style.shadow_size = 4
		btn.add_theme_stylebox_override("normal", active_style)
		btn.add_theme_stylebox_override("hover", active_style)
		btn.add_theme_stylebox_override("pressed", active_style)
		btn.add_theme_color_override("font_color", Color(1.0, 0.95, 0.5))
	else:
		btn.text = tr("Bán")
		btn.remove_theme_stylebox_override("normal")
		btn.remove_theme_stylebox_override("hover")
		btn.remove_theme_stylebox_override("pressed")
		btn.remove_theme_color_override("font_color")

func _use_item_from_inv(index: int) -> void:
	if _profile == null or index < 0 or index >= _profile.inventory.size():
		return
	var item: ItemInstance = _profile.inventory[index]
	var player := get_tree().get_first_node_in_group("player")
	var res := ItemConsumer.use_item(_profile, item, player, self)
	if res.has("message") and str(res["message"]) != "":
		_show_toast(str(res["message"]), not res.get("ok", false))
	if res.get("ok", false):
		SaveManager.save_profile(_profile)
		SaveManager.flush_online()
		refresh()
		_refresh_inventory_view()

func _open_viem_de_chest_hub(index: int) -> void:
	if _profile == null or index < 0 or index >= _profile.inventory.size():
		return
	var item: ItemInstance = _profile.inventory[index]
	if item.count > 1:
		item.count -= 1
	else:
		_profile.inventory.remove_at(index)

	var gained_exp := randi_range(1500000, 3500000)
	var gained_gold := randi_range(150000, 350000)
	_profile.add_exp(gained_exp)
	_profile.gold += gained_gold

	var frags := randi_range(1, 3)
	for i in frags:
		var frag_it := ItemGenerator.generate_misc("6_1_1685")
		if frag_it != null:
			_profile.add_item(frag_it)

	var tt_ids := ["4_238_1", "4_239_1", "4_240_1"]
	var tt_pick: String = tt_ids.pick_random()
	var tt_it := ItemGenerator.generate_misc(tt_pick)
	var tt_name := "Thủy Tinh"
	if tt_it != null:
		tt_name = tt_it.get_name()
		_profile.add_item(tt_it)

	var w_script: GDScript = load("res://ui/events/viem_de_window.gd")
	if w_script != null:
		var rec: Dictionary = w_script._get_records_for(_profile)
		rec["chests"] = maxi(0, int(rec.get("chests", 0)) - 1)
		rec["totem_fragments"] = int(rec.get("totem_fragments", 0)) + frags
		w_script._save_records_for(rec, _profile)

	_show_toast("Mở [Viêm Đế Bí Bảo] thành công!\n+ %s EXP\n+ %s Lượng\n+ %d Mảnh Đồ Đằng\n+ 1 %s" % [
		InventoryPopup.format_money(gained_exp),
		InventoryPopup.format_money(gained_gold),
		frags,
		tt_name
	])
	SaveManager.save_profile(_profile)
	SaveManager.flush_online()
	refresh()
	_refresh_inventory_view()

func _craft_viem_de_totem_hub(_index: int) -> void:
	if _profile == null:
		return
	var res: Dictionary = ViemDeWindow.craft_totem_quick(_profile)
	_show_toast(str(res.get("message", "")), not res.get("ok", false))
	refresh()
	_refresh_inventory_view()

func _on_sort_pressed() -> void:
	if _profile == null:
		return
	_profile.sort_inventory()
	SaveManager.save_profile(_profile)
	_show_toast("Đã sắp xếp hành trang")
	_refresh_inventory_view()

func _on_skills_nav_pressed() -> void:
	_set_view("skills")

func _on_change_character_pressed() -> void:
	SocialWindow.confirm(self, "Chọn Nhân Vật", "Lưu dữ liệu và trở về màn hình chọn nhân vật?", func() -> void:
		if _profile != null:
			SaveManager.save_profile(_profile)
			await SaveManager.flush_online()
		var api := _get_account_api()
		if (api != null and api.is_logged_in()) or GameModeManager.is_offline():
			get_tree().change_scene_to_file(ROSTER_SCENE_PATH)
			return
		get_tree().change_scene_to_file(SELECT_SCENE_PATH)
	)

func _on_change_server_pressed() -> void:
	if GameModeManager.is_offline():
		return
	SocialWindow.confirm(self, "Chọn Máy Chủ", "Lưu dữ liệu và trở về màn hình chọn máy chủ?", func() -> void:
		if _profile != null:
			SaveManager.save_profile(_profile)
			await SaveManager.flush_online()
		get_tree().change_scene_to_file("res://ui/server_select/ServerSelect.tscn")
	)

func _on_quit_game_pressed() -> void:
	SocialWindow.confirm(self, "Thoát Game", "Lưu dữ liệu và thoát khỏi trò chơi?", func() -> void:
		if _profile != null:
			SaveManager.save_profile(_profile)
			await SaveManager.flush_online()
		get_tree().quit()
	)

func _on_back_pressed() -> void:
	if _profile != null:
		SaveManager.save_profile(_profile)
		await SaveManager.flush_online()
	var api := _get_account_api()
	if (api != null and api.is_logged_in()) or GameModeManager.is_offline():
		get_tree().change_scene_to_file(ROSTER_SCENE_PATH)
		return
	get_tree().change_scene_to_file(SELECT_SCENE_PATH)

## PubgServer báo đã ghép trận (đội chờ của mình vừa được đưa vào 1 trận): chuẩn bị trận online rồi vào map của trận (SurvivalMaps).
func _on_pubg_hub_message(msg: Dictionary) -> void:
	if str(msg.get("op", "")) != "match" or PubgManager.is_active or _profile == null:
		return
	_show_toast("⚔️ Đã tìm được trận Chiến Trường Sinh Tồn — đang vào trận…")
	_enter_field_map(PubgManager.start_online_match(_profile, msg))

func _enter_field_map(entry: Variant) -> void:
	var map_entry: Dictionary = {}
	if entry is int:
		map_entry = MapCatalog.get_by_id(entry)
		if map_entry.is_empty():
			map_entry = {
				"id": entry,
				"name": "Bản đồ %d" % entry,
				"dir": "res://world/maps/map_%d" % entry,
				"level": 1
			}
	elif entry is Dictionary:
		map_entry = entry
	else:
		push_error("Invalid map entry type: %s" % typeof(entry))
		return

	var is_admin := AccountApi.is_gm()
	## Cấp 11-20 vào được map 2x, 21-30 vào 3x ... (MapCatalog.unlocked_tier), không đòi bằng cấp quái.
	var req_lvl := MapCatalog.min_level_for_tier(MapCatalog.tier_of_level(int(map_entry.get("level", 1))))
	if not is_admin and not map_entry.get("huy_hoang", false) and _profile != null and _profile.level < req_lvl:
		_show_toast(tr("⚠️ Cấp độ của bạn chưa đủ (%d/%d) để vào bản đồ này!") % [_profile.level, req_lvl])
		return
	## Vượt Ải / Luyện offline: chiêu được chọn theo vũ khí đang cầm -> bắt cầm vũ khí trước khi vào.
	if not is_admin and SurvivorManager.entry_needs_weapon(map_entry):
		var weapon_msg := SurvivorManager.weapon_required_reason(_profile)
		if weapon_msg != "":
			_show_toast(tr(weapon_msg), true)
			return

	var is_pubg_map: bool = bool(map_entry.get("pubg", false)) or bool(map_entry.get("is_pubg", false))
	if _profile != null and not is_pubg_map:
		SaveManager.save_profile(_profile)
		await SaveManager.flush_online()
	if map_entry.get("thu_thanh_mode", false):
		GameManager.game_mode = GameManager.GameMode.MAIN_MAP
		GameManager.field_map = map_entry
		GameManager.current_stage = null
	elif map_entry.get("survivor_mode", false):
		GameManager.game_mode = GameManager.GameMode.MAIN_MAP
		GameManager.field_map = map_entry
		GameManager.current_stage = null
	elif map_entry.has("stage") and map_entry["stage"] is StageData:
		GameManager.game_mode = GameManager.GameMode.STAGE
		GameManager.field_map = {}
		GameManager.current_stage = map_entry["stage"]
	else:
		GameManager.game_mode = GameManager.GameMode.MAIN_MAP
		GameManager.field_map = map_entry
		GameManager.current_stage = null
	GameManager.is_game_over = false
	var map_title: String = str(map_entry.get("name", map_entry.get("title", "")))
	if has_node("/root/SceneTransition"):
		get_node("/root/SceneTransition").change_scene(GAME_SCENE_PATH, map_title)
	else:
		get_tree().change_scene_to_file(GAME_SCENE_PATH)

## Offline: mở Vượt Ải ở tab Ải và cuộn tới thẻ đấu Bot (pubg_offline / hon_chien_offline).
func _open_offline_ai_card(card_id: String) -> void:
	var win := MapSelectWindow.open(self, _profile, _enter_field_map)
	if win != null and is_instance_valid(win):
		win.select_tab_name("Ải", card_id)

func _setup_pubg_button(btn: TextureButton) -> void:
	btn.tooltip_text = "Chiến Trường Sinh Tồn (PUBG Võ Lâm)"
	var path := "res://ui/character_hub/btn_pubg.png"
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path)
	elif FileAccess.file_exists(path):
		var img := Image.load_from_file(ProjectSettings.globalize_path(path))
		if img != null:
			tex = ImageTexture.create_from_image(img)
	if tex != null:
		btn.texture_normal = tex
		if btn.has_node("PubgLabel"):
			btn.get_node("PubgLabel").visible = false
	else:
		if btn.has_node("PubgLabel"):
			btn.get_node("PubgLabel").visible = true

func _setup_lon_xon_button(btn: TextureButton) -> void:
	btn.tooltip_text = "Lộn Xộn — hỗn chiến tự do, chết hồi sinh, rớt hết đồ"
	if btn.texture_normal == null:
		var path := "res://ui/character_hub/btn_lon_xon.png"
		var tex: Texture2D = null
		if ResourceLoader.exists(path):
			tex = load(path)
		elif FileAccess.file_exists(path):
			var img := Image.load_from_file(ProjectSettings.globalize_path(path))
			if img != null:
				tex = ImageTexture.create_from_image(img)
		if tex != null:
			btn.texture_normal = tex

func _setup_manor_button(btn: TextureButton) -> void:
	btn.tooltip_text = "Sơn Trang"
	if btn.texture_normal == null:
		var path := "res://ui/character_hub/btn_son_trang.png"
		if ResourceLoader.exists(path):
			btn.texture_normal = load(path)
		elif FileAccess.file_exists(path):
			var img := Image.load_from_file(ProjectSettings.globalize_path(path))
			if img != null:
				btn.texture_normal = ImageTexture.create_from_image(img)

func _on_manor_pressed() -> void:
	var entry: Dictionary = {
		"id": 1041,
		"name": "Nguyệt Ca Đảo",
		"title": "Nguyệt Ca Đảo",
		"kind": "Field",
		"dir": "res://world/maps/map_1041",
		"start": [90, 91],
		"arena_center": [46464, 46976],
		"no_monsters": true,
		"manor": true,
		"monster_count": 0,
		"monsters": []
	}
	_enter_field_map(entry)

func _show_toast(message: String, is_error: bool = false) -> void:
	var toast: Label = %ToastLabel
	if toast == null:
		return

	# Tự động nhận diện thông báo lỗi nếu chưa gán is_error rõ ràng
	if not is_error:
		var lower := message.to_lower()
		for kw in [
			"cảnh giới", "không thể", "thất bại", "chưa đủ", "không đủ",
			"đã đầy", "chưa mở", "không chính xác", "không còn", "đã tối đa",
			"bị khóa", "chưa gia nhập", "không hợp lệ", "lỗi", "chưa học"
		]:
			if kw in lower:
				is_error = true
				break

	toast.text = message
	toast.visible = true
	toast.modulate.a = 1.0

	# Thiết lập kiểu dáng (StyleBox + Màu chữ)
	if is_error:
		# Nền đỏ cho lỗi
		var box_err := StyleBoxFlat.new()
		box_err.bg_color = Color(0.42, 0.07, 0.07, 0.94)  ## Nền đỏ đô/đỏ sẫm rõ ràng
		box_err.border_color = Color(0.92, 0.28, 0.28, 0.98)  ## Viền đỏ tươi nổi bật
		box_err.set_border_width_all(1)
		box_err.set_corner_radius_all(6)
		box_err.content_margin_left = 22.0
		box_err.content_margin_right = 22.0
		box_err.content_margin_top = 8.0
		box_err.content_margin_bottom = 8.0
		box_err.shadow_color = Color(0, 0, 0, 0.6)
		box_err.shadow_size = 5
		toast.add_theme_stylebox_override("normal", box_err)

		# Chữ hơi đỏ đậm xíu (viền outline đen sắc nét bảo đảm độ tương phản tối đa)
		toast.add_theme_color_override("font_color", Color(1.0, 0.38, 0.38, 1.0))
		toast.add_theme_color_override("font_outline_color", Color(0.05, 0.0, 0.0, 1.0))
		toast.add_theme_constant_override("outline_size", 4)
	else:
		# Toast thông thường (thành công / thông tin)
		var box_ok := StyleBoxFlat.new()
		box_ok.bg_color = Color(0.08, 0.08, 0.07, 0.94)  ## Nền tối kiếm hiệp
		box_ok.border_color = Color(0.78, 0.62, 0.28, 0.9)  ## Viền vàng kim
		box_ok.set_border_width_all(1)
		box_ok.set_corner_radius_all(6)
		box_ok.content_margin_left = 22.0
		box_ok.content_margin_right = 22.0
		box_ok.content_margin_top = 8.0
		box_ok.content_margin_bottom = 8.0
		box_ok.shadow_color = Color(0, 0, 0, 0.6)
		box_ok.shadow_size = 5
		toast.add_theme_stylebox_override("normal", box_ok)

		toast.add_theme_color_override("font_color", Color(1.0, 0.95, 0.75, 1.0))
		toast.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
		toast.add_theme_constant_override("outline_size", 4)

	# Tính toán kích thước tự động vừa vặn nội dung và căn giữa
	var font := toast.get_theme_font("font")
	var font_size := toast.get_theme_font_size("font_size")
	if font_size <= 0:
		font_size = 18
	var text_w := 0.0
	if font:
		text_w = font.get_string_size(message, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size).x
	else:
		text_w = float(message.length() * 11)

	var vw := get_viewport_rect().size.x
	if vw <= 0:
		vw = 1280.0
	var toast_w := clampf(text_w + 48.0, 260.0, minf(vw - 60.0, 960.0))
	toast.size.x = toast_w
	toast.offset_left = (vw - toast_w) * 0.5
	toast.offset_right = toast.offset_left + toast_w

	# Tự động giãn chiều cao nếu thông báo có nhiều dòng
	var lines := message.split("\n")
	var toast_h := maxf(40.0, float(lines.size() * 24 + 16))
	toast.size.y = toast_h
	toast.offset_top = 550.0 - (toast_h - 40.0) * 0.5
	toast.offset_bottom = toast.offset_top + toast_h

	if _toast_tween:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(2.0)
	_toast_tween.tween_property(toast, "modulate:a", 0.0, 0.4)
	_toast_tween.tween_callback(toast.hide)

func _load_all_skills() -> Array[SkillDefinition]:
	if _profile == null or _profile.sect_id == "":
		return []
	var sect := SectRegistry.get_by_id(_profile.sect_id)
	return sect.skills if sect else []

func _ask_sect_if_needed() -> void:
	if _profile == null or not _profile.needs_sect():
		return
	var win := SectChoiceWindow.open(self, _profile)
	win.chosen.connect(func(sect: SectDefinition) -> void:
		StarterKit.give_sect_weapon(_profile)
		_all_skills = _load_all_skills()
		SaveManager.save_profile(_profile)
		SaveManager.flush_online()
		refresh()
		_check_and_start_intro_tutorial()
	)

static func format_number(value: int) -> String:
	var digits := str(absi(value))
	var result := ""
	while digits.length() > 3:
		result = "." + digits.substr(digits.length() - 3) + result
		digits = digits.substr(0, digits.length() - 3)
	return ("-" if value < 0 else "") + digits + result

static func _format_number(value: int) -> String:
	return format_number(value)

# ================================================================ Thích ứng màn hình dài (Full 2 bên / Responsive)
func _on_stage_layout_adapted(virtual_w: float, virtual_h: float, extra_w: float) -> void:
	if GameSettings.portrait():
		_apply_portrait_layout(virtual_h)
		return
	_restore_landscape()
	_apply_responsive_offsets(virtual_w, extra_w)

func _on_orientation_changed() -> void:
	_update_responsive_layout.call_deferred()

func _update_responsive_layout() -> void:
	var stage := get_node_or_null("Stage") as Control
	if stage == null or not is_inside_tree():
		return
	var vp_size := get_viewport_rect().size
	if vp_size.y <= 0.0 or vp_size.x <= 0.0:
		return
	var want_pw := PORTRAIT_W if GameSettings.portrait() else 0.0
	if "portrait_width" in stage and stage.portrait_width != want_pw:
		stage.portrait_width = want_pw
		stage.call("_fit")   ## đổi ngang <-> dọc: co lại khung, layout_adapted gọi xếp lại
		return
	if want_pw > 0.0:
		_apply_portrait_layout(stage.size.y)   ## StageFit đã tính chiều cao ảo (giữ tối thiểu 1280 ở máy bè)
		return
	_restore_landscape()
	var s := vp_size.y / 720.0
	var vw := vp_size.x / s
	var extra_w := maxf(0.0, vw - 1280.0)
	_apply_responsive_offsets(vw, extra_w)

const LAND_NAV_H := 70.0
const LAND_BOTTOM_H := 52.0
const LAND_CONTENT_TOP := 64.0
const LAND_CONTENT_BOTTOM := 588.0   ## chừa 6px phía trên thanh menu đáy (y = 594)
const LAND_CONTENT_H := LAND_CONTENT_BOTTOM - LAND_CONTENT_TOP   ## 524.0
const LAND_NATIVE_H := 585.0
const LAND_PANEL_GAP := 16.0
const LAND_NATIVE_LEFT_W := 527.0
const LAND_NATIVE_RIGHT_W := 475.0

func _apply_responsive_offsets(vw: float, extra_w: float) -> void:
	var stage := get_node_or_null("Stage") as Control
	if stage == null:
		return

	# 1. TopBar: nút Kỳ Trân Các bám mép phải (Lượng/Xu/KNB nằm TRONG khung Hành trang — InvBox, dưới lưới ô)
	var top_bar := stage.get_node_or_null("TopBar") as Control
	if top_bar:
		top_bar.size.x = vw
		var ktc := top_bar.get_node_or_null("KyTranCacTopButton") as Control
		var stam := top_bar.get_node_or_null("FrameCurrencyStamina") as Control
		if ktc:
			ktc.offset_left = 1140.0 + extra_w
			ktc.offset_right = 1256.0 + extra_w
		var tt := top_bar.get_node_or_null("TienTrangTopButton") as Control
		if tt:
			tt.offset_left = 1016.0 + extra_w
			tt.offset_right = 1132.0 + extra_w
		elif stam:
			stam.offset_left = 1140.0 + extra_w
			stam.offset_right = 1256.0 + extra_w

	# 2. Thanh menu 9 nút nằm ngang phía trên thanh đáy (giống bố cục màn dọc, hiện đủ cả 9 nút dàn đều)
	var nav_bottom := 720.0 - LAND_BOTTOM_H - 4.0
	var nav_top := nav_bottom - LAND_NAV_H
	var right_panel := stage.get_node_or_null("RightPanel") as Control
	if right_panel:
		right_panel.offset_left = 18.0
		right_panel.offset_top = nav_top
		right_panel.offset_right = vw - 18.0
		right_panel.offset_bottom = nav_bottom

	# 3. BottomBar sát đáy (GM / chat / bạn / hướng dẫn ... Sơn Trang)
	var bot_bar := stage.get_node_or_null("BottomBar") as Control
	if bot_bar:
		bot_bar.offset_top = 720.0 - LAND_BOTTOM_H
		bot_bar.offset_bottom = 720.0
		bot_bar.size.x = vw
		var manor_btn := bot_bar.get_node_or_null("%ManorButton") as Control
		if manor_btn:
			manor_btn.offset_left = vw - 18.0 - 148.0
			manor_btn.offset_right = vw - 18.0
			manor_btn.offset_top = -2.0
			manor_btn.offset_bottom = 50.0

	# 4. ToastLabel căn giữa màn hình
	var toast := stage.get_node_or_null("%ToastLabel") as Control
	if toast:
		var toast_w := toast.size.x if toast.size.x > 0.0 else 480.0
		toast.offset_left = (vw - toast_w) * 0.5
		toast.offset_right = toast.offset_left + toast_w

	# 5. Khu vực giữa trải FULL bề ngang màn hình (x = 18 .. vw - 18) và KHÓA chặt trong y = 64 .. 588 (không tràn xuống thanh menu đáy)
	var left_panel := stage.get_node_or_null("%LeftPanel") as Control
	var center_panel := stage.get_node_or_null("%CenterPanel") as Control
	var k := LAND_CONTENT_H / LAND_NATIVE_H
	var full_w := (vw - 36.0) / k
	var w_left := floorf((full_w - LAND_PANEL_GAP) * (LAND_NATIVE_LEFT_W / (LAND_NATIVE_LEFT_W + LAND_NATIVE_RIGHT_W)))
	var w_right := full_w - LAND_PANEL_GAP - w_left
	var panel_top := LAND_CONTENT_TOP - 68.0 * k
	_apply_two_panel_widths(stage, w_left, w_right)
	if left_panel and center_panel:
		left_panel.scale = Vector2.ONE * k
		left_panel.clip_contents = true
		left_panel.offset_left = 18.0 - 18.0 * k
		left_panel.offset_top = panel_top
		left_panel.offset_right = left_panel.offset_left + 18.0 + full_w
		left_panel.offset_bottom = left_panel.offset_top + 68.0 + LAND_NATIVE_H
		center_panel.scale = Vector2.ONE * k
		center_panel.clip_contents = true
		center_panel.offset_left = 18.0 + (w_left + LAND_PANEL_GAP) * k
		center_panel.offset_top = panel_top
		center_panel.offset_right = center_panel.offset_left + w_right
		center_panel.offset_bottom = center_panel.offset_top + 68.0 + LAND_NATIVE_H

	# 6. Cửa sổ Chế Tạo (nửa phải song song Hành trang) & các cửa sổ docked toàn chiều ngang — khóa chặt trong khung giữa
	if _crafting_view and is_instance_valid(_crafting_view) and _crafting_view.visible:
		_lock_docked_window(_crafting_view, 18.0 + w_left + LAND_PANEL_GAP, 68.0, w_right, LAND_NATIVE_H)
	for win in [_skills_view, _guild_view, _market_view, _ranking_view, _settings_view, _events_view]:
		if win and is_instance_valid(win) and win.visible:
			_reposition_docked_window(win, vw, extra_w)

	# 7. Căn chỉnh các nút ở chế độ Offline
	if GameModeManager.is_offline():
		_apply_mode_ui()

## Dãn / trả bề rộng 2 khung InfoBox / InvBox (trái) và EquipBox (phải) theo màn ngang full hay màn dọc gốc (527 / 475).
func _apply_two_panel_widths(stage: Control, w_left: float, w_right: float) -> void:
	var info := stage.get_node_or_null("%InfoBox") as Control
	if info:
		info.offset_left = 18.0
		info.offset_right = 18.0 + w_left
		for hdr_name in ["ExpHeader", "CombatHeader"]:
			var hdr := info.get_node_or_null(hdr_name) as Control
			if hdr:
				hdr.offset_right = w_left - 12.0
		for row_pair in [["HpRow", "HpBar"], ["MpRow", "MpBar"], ["StaminaRow", "StaminaBar"]]:
			var row := info.get_node_or_null(row_pair[0]) as Control
			if row:
				row.offset_right = w_left - 11.0
				var bar := row.get_node_or_null(row_pair[1]) as Control
				if bar:
					bar.offset_right = (w_left - 11.0 - 156.0) - 4.0
		var exp_bar := info.get_node_or_null("ExpBar") as Control
		if exp_bar:
			exp_bar.offset_right = w_left - 111.0
		var exp_val := info.get_node_or_null("ExpValue") as Control
		if exp_val:
			exp_val.offset_left = w_left - 107.0
			exp_val.offset_right = w_left - 15.0
		var wide := w_left > LAND_NATIVE_LEFT_W + 4.0
		for sr_name in ["StatRow1", "StatRow2"]:
			var sr := info.get_node_or_null(sr_name) as Control
			if sr:
				sr.offset_right = w_left - 11.0
				var sp := sr.get_node_or_null("Spacer") as Control
				if sp:
					sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL if wide else Control.SIZE_FILL
		var col_l := info.get_node_or_null("ColLeft") as Control
		if col_l:
			col_l.offset_left = 16.0
			col_l.offset_right = floorf(w_left * 0.455)
			for r in col_l.get_children():
				if r is HBoxContainer and r.get_child_count() >= 2:
					(r.get_child(1) as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL if wide else Control.SIZE_FILL
		var col_r := info.get_node_or_null("ColRight") as Control
		if col_r:
			col_r.offset_left = floorf(w_left * 0.512)
			col_r.offset_right = w_left - 15.0
			for r in col_r.get_children():
				if r is HBoxContainer and r.get_child_count() >= 2:
					(r.get_child(1) as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL if wide else Control.SIZE_FILL
		var rx := floorf(w_left * 0.474)
		for lbl_name in ["LabelDanhVong", "LabelXepHang"]:
			var l := info.get_node_or_null(lbl_name) as Control
			if l:
				l.offset_left = rx
				l.offset_right = rx + 110.0
		for val_name in ["PrestigeValue", "RankValue"]:
			var v := info.get_node_or_null(val_name) as Control
			if v:
				v.offset_left = rx + 100.0
				v.offset_right = w_left - 15.0
		for top_val in ["NameValue", "TitleValue"]:
			var tv := info.get_node_or_null(top_val) as Control
			if tv:
				tv.offset_right = w_left - 27.0

	var inv_box := stage.get_node_or_null("LeftPanel/InventoryView/InvBox") as Control
	if inv_box:
		inv_box.offset_left = 18.0
		inv_box.offset_right = 18.0 + w_left
		var inv_body := inv_box.get_node_or_null("Body") as Control
		if inv_body:
			inv_body.offset_right = w_left - 12.0
		if _room != null:
			var want_cell := 37
			if w_left > LAND_NATIVE_LEFT_W + 4.0:
				var grid_avail := w_left - 24.0 - 100.0 - 10.0 - 20.0
				want_cell = clampi(int(grid_avail / float(PlayerProfile.ROOM_WIDTH)), 37, 64)
			if _room.cell != want_cell:
				_room.cell = want_cell
				_room.rebuild()

	var equip_box := stage.get_node_or_null("%EquipBox") as Control
	if equip_box:
		equip_box.offset_left = 0.0
		equip_box.offset_right = w_right
		var bg := equip_box.get_node_or_null("EquipBackground") as Control
		if bg:
			var bg_vis_w := 402.0 * bg.scale.x
			bg.offset_left = floorf((w_right - bg_vis_w) * 0.5)
			bg.offset_right = bg.offset_left + 402.0

# ================================================================ Màn DỌC (khung 720 rộng)
## Bố cục user chốt 2026-12-08: 6 nút chế độ chơi 1 hàng vuốt ngang (không hiện thanh cuộn); Tiền Trang / Kỳ Trân Các 1 hàng nhỏ canh phải; 2 bảng giữa
## chia 2 TAB (Nhân vật: Trang bị | Thông tin nhân vật; Trang bị: Hành trang | Trang bị; Chế tạo: Hành trang | Chế tạo),
## thu / phóng cho vừa chỗ; cột menu 9 nút thành thanh tab ngang dưới đáy; thanh GM / chat / Sơn Trang sát đáy.
## Cửa sổ gắn trong Hub (Kỹ năng, Bang hội...) trải hết bề ngang. Không dựng cảnh mới: dời các khối có sẵn, nhớ giá trị
## màn ngang (_land_snapshot) để quay lại ngang trả đúng chỗ.
const PORTRAIT_W := 720.0
const P_MARGIN := 8.0
const P_MODE_SCALE := 1.15   ## ~4,6 nút trên bề ngang: nút cuối lấp ló báo còn nữa
const P_MODE_SEP := 6.0
const P_MODE_BUTTONS := ["ChallengeButton", "PlayButton", "SiegeButton", "DaTauButton", "PubgButton", "LonXonButton"]
const P_TAB_H := 52.0
const P_TABS := {"character": ["Trang bị", "Thông tin nhân vật"], "equipment": ["Hành trang", "Trang bị"],
	"crafting": ["Hành trang", "Chế tạo"]}
var _portrait_tab := 0
const P_TAB_HOVER := 0.45
var _tab_hover := -1
const P_NAV_H := 88.0
const P_NAV_VISIBLE := 5.5   ## số nút tab thấy cùng lúc ở màn dọc, còn lại vuốt ngang
const P_NAV_SEP := 3.0
const P_BOTTOM_H := 58.0
const P_GAP := 8.0
var _land_snapshot := {}

func _snap(c: Control) -> void:
	if c == null or _land_snapshot.has(c):
		return
	var d := {"o": [c.offset_left, c.offset_top, c.offset_right, c.offset_bottom], "scale": c.scale,
		"min": c.custom_minimum_size, "flags_h": c.size_flags_horizontal}
	if c is Button:
		d["font"] = c.get_theme_font_size("font_size") if c.has_theme_font_size_override("font_size") else -1
		d["icon_align"] = (c as Button).icon_alignment
		d["v_icon_align"] = (c as Button).vertical_icon_alignment
		d["align"] = (c as Button).alignment
	_land_snapshot[c] = d

## Cột menu (NavList là VBoxContainer — không đổi được sang ngang) -> chuyển các nút sang 1 HBox "NavRow" cùng chỗ; quay lại
## ngang thì trả về NavList đúng thứ tự. Giữ owner để %CharacterButton / %NavButtonN vẫn tìm được.
func _portrait_nav_row(right_panel: Control) -> HBoxContainer:
	var col := right_panel.get_node_or_null("NavList") as Control
	## Thanh tab ngang trong khung cuộn: thấy 5,5 nút (nửa nút cuối báo còn nữa), vuốt / kéo chuột sang ngang xem tiếp,
	## không hiện thanh cuộn (TouchScrollHelper: chạm nhẹ vẫn bấm nút, kéo quá ngưỡng mới cuộn).
	var scroll := right_panel.get_node_or_null("NavScroll") as ScrollContainer
	if scroll == null:
		scroll = ScrollContainer.new()
		scroll.name = "NavScroll"
		scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		right_panel.add_child(scroll)
		TouchScrollHelper.attach(scroll)
	var row := scroll.get_node_or_null("NavRow") as HBoxContainer
	if row == null:
		row = HBoxContainer.new()
		row.name = "NavRow"
		row.add_theme_constant_override("separation", P_NAV_SEP)
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.add_child(row)
	if col:
		for c in col.get_children():
			c.reparent(row, false)
			c.owner = self
		col.visible = false
	row.visible = true
	return row

func _restore_nav_column() -> void:
	var rp := get_node_or_null("Stage/RightPanel") as Control
	if rp == null:
		return
	var scroll := rp.get_node_or_null("NavScroll") as Control
	var row := scroll.get_node_or_null("NavRow") as Control if scroll else null
	var col := rp.get_node_or_null("NavList") as Control
	if row == null or col == null:
		return
	for c in row.get_children():
		c.reparent(col, false)
		c.owner = self
	col.visible = true
	rp.remove_child(scroll)
	scroll.queue_free()

## Hàng nút chế độ chơi vuốt ngang. Nội dung là Control thường (không dùng HBox: Container sẽ đặt lại scale của nút).
func _portrait_mode_row(top_bar: Control) -> Control:
	var scroll := top_bar.get_node_or_null("ModeScroll") as ScrollContainer
	if scroll == null:
		scroll = ScrollContainer.new()
		scroll.name = "ModeScroll"
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		var content := Control.new()
		content.name = "ModeRow"
		content.mouse_filter = Control.MOUSE_FILTER_PASS
		scroll.add_child(content)
		top_bar.add_child(scroll)
		TouchScrollHelper.attach(scroll)
	var row := scroll.get_node("ModeRow") as Control
	for n in P_MODE_BUTTONS:
		var b := top_bar.get_node_or_null(n) as Control
		if b:
			b.reparent(row, false)
			b.owner = self
	return row

func _restore_mode_row() -> void:
	var top_bar := get_node_or_null("Stage/TopBar") as Control
	var scroll := top_bar.get_node_or_null("ModeScroll") as Control if top_bar else null
	if scroll == null:
		return
	for c in scroll.get_node("ModeRow").get_children():
		c.reparent(top_bar, false)
		c.owner = self
	top_bar.remove_child(scroll)
	scroll.queue_free()

## 2 tab của màn Nhân vật / Trang bị (chỉ màn dọc).
func _portrait_tab_bar(stage: Control) -> HBoxContainer:
	var bar := stage.get_node_or_null("PortraitTabs") as HBoxContainer
	if bar == null:
		bar = HBoxContainer.new()
		bar.name = "PortraitTabs"
		bar.add_theme_constant_override("separation", 6)
		for i in 2:
			var b := Button.new()
			b.name = "Tab%d" % i
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.focus_mode = Control.FOCUS_NONE
			b.add_theme_font_size_override("font_size", 18)
			b.pressed.connect(func() -> void:
				_portrait_tab = i
				_update_responsive_layout())
			b.set_drag_forwarding(Callable(), _can_drop_on_view_tab.bind(i), _drop_on_view_tab.bind(i))
			bar.add_child(b)
		stage.add_child(bar)
		stage.move_child(bar, stage.get_node("RightPanel").get_index())   ## dưới thông báo / cửa sổ nổi
	return bar

## Kéo thả qua tab (2 bảng không cùng hiện): giữ đồ trên nút tab P_TAB_HOVER giây thì chuyển sang tab đó (vẫn đang kéo);
## thả thẳng lên nút tab thì mặc / đặt vào lò / tháo / gỡ khỏi lò luôn.
func _can_drop_on_view_tab(_at: Vector2, data: Variant, i: int) -> bool:
	if not (data is Dictionary and data.get("type") == ItemRoomView.DRAG_TYPE):
		return false
	if i != _portrait_tab and _tab_hover != i:
		_tab_hover = i
		get_tree().create_timer(P_TAB_HOVER).timeout.connect(_on_tab_hover_timeout.bind(i))
	return _view_tab_action(data, i).is_valid()

func _on_tab_hover_timeout(i: int) -> void:
	_tab_hover = -1
	var b := get_node_or_null("Stage/PortraitTabs/Tab%d" % i) as Control
	if b and b.is_visible_in_tree() and get_viewport().gui_is_dragging() 			and get_viewport().gui_get_hovered_control() == b:
		_portrait_tab = i
		_update_responsive_layout()

func _drop_on_view_tab(_at: Vector2, data: Variant, i: int) -> void:
	var action := _view_tab_action(data, i)
	if action.is_valid():
		action.call()

## Việc làm khi thả `data` lên tab i của màn đang mở (Callable rỗng = tab đó không nhận).
func _view_tab_action(data: Dictionary, i: int) -> Callable:
	var item := data.get("item") as ItemInstance
	if item == null or _profile == null or not P_TABS.has(_current_view):
		return Callable()
	var source := str(data.get("source", ""))
	match P_TABS[_current_view][i]:
		"Trang bị":
			var index := _profile.inventory.find(item)
			if source != "mannequin" and index >= 0 and Equipment.DETAIL_TO_PARTS.has(item.get_detail()):
				return _equip_item_from_inv.bind(index)
		"Hành trang":
			if source == "mannequin":
				return _unequip_item.bind(int(data["part"]), item)
			if source.begins_with("craft_") and _crafting_view and is_instance_valid(_crafting_view):
				return _crafting_view._drop_on_remove_zone.bind(Vector2.ZERO, data)
		"Chế tạo":
			if not source.begins_with("craft_") and _profile.inventory.has(item) and _crafting_view and is_instance_valid(_crafting_view):
				return _crafting_view._put.bind(item)
	return Callable()

func _show_portrait_tab(stage: Control, equip_rect: Rect2, info_rect: Rect2, area: Rect2) -> void:
	var bar := _portrait_tab_bar(stage)
	bar.visible = true
	for i in 2:
		var b := bar.get_child(i) as Button
		b.text = tr(P_TABS[_current_view][i])
		_style_button(b, i == _portrait_tab)
	var body := Rect2(area.position.x, area.position.y + P_TAB_H + P_GAP, area.size.x, area.size.y - P_TAB_H - P_GAP)
	## Nhân vật: Trang bị trước; Trang bị: Hành trang trước
	var show_equip := (_portrait_tab == 0) == (_current_view == "character")
	var left_panel := stage.get_node("%LeftPanel") as Control
	var center_panel := stage.get_node("%CenterPanel") as Control
	if _current_view == "crafting":
		## Hành trang và Chế tạo cùng nằm trong LeftPanel, cùng một chỗ
		show_equip = false
		%InventoryView.visible = _portrait_tab == 0
		if _crafting_view and is_instance_valid(_crafting_view):
			_crafting_view.visible = _portrait_tab == 1
			if _portrait_tab == 1:
				## Tab Chế tạo: không thu phóng (thu phóng làm mờ chữ) — LeftPanel về gốc, cửa sổ trải hết vùng dưới tab
				_crafting_view.set_portrait_layout(true)
				left_panel.visible = true
				center_panel.visible = false
				left_panel.scale = Vector2.ONE
				_place(left_panel, 0.0, 0.0, 545.0, area.end.y)
				_crafting_view.custom_minimum_size = body.size
				_crafting_view.position = body.position
				_crafting_view.size = body.size
				_place(bar, area.position.x, area.position.y, area.size.x, P_TAB_H)
				return
			_crafting_view.set_portrait_layout(false)
			_crafting_view.custom_minimum_size = Vector2(475.0, 585.0)
			_crafting_view.position = info_rect.position
			_crafting_view.size = info_rect.size
	left_panel.visible = not show_equip
	center_panel.visible = show_equip
	## 2 tab rộng bằng nhau
	var bw := minf(body.size.x, body.size.y * minf(equip_rect.size.x / equip_rect.size.y, info_rect.size.x / info_rect.size.y))
	var block := equip_rect if show_equip else info_rect
	var x := area.position.x + (area.size.x - bw) * 0.5
	_put_block(center_panel if show_equip else left_panel, block, bw / block.size.x, Vector2(x, body.position.y))
	_place(bar, x, area.position.y, bw, P_TAB_H)

func _restore_landscape() -> void:
	if _land_snapshot.is_empty():
		return
	for c in _land_snapshot:
		if not is_instance_valid(c):
			continue
		var d: Dictionary = _land_snapshot[c]
		var ctl := c as Control
		ctl.offset_left = d["o"][0]
		ctl.offset_top = d["o"][1]
		ctl.offset_right = d["o"][2]
		ctl.offset_bottom = d["o"][3]
		ctl.scale = d["scale"]
		ctl.custom_minimum_size = d["min"]
		ctl.size_flags_horizontal = d["flags_h"]
		if ctl is Button:
			var b := ctl as Button
			if int(d["font"]) < 0:
				b.remove_theme_font_size_override("font_size")
			else:
				b.add_theme_font_size_override("font_size", int(d["font"]))
			b.icon_alignment = d["icon_align"]
			b.vertical_icon_alignment = d["v_icon_align"]
			b.alignment = d["align"]
	_land_snapshot.clear()
	_restore_nav_column()
	_restore_mode_row()
	var tabs := get_node_or_null("Stage/PortraitTabs") as Control
	if tabs:
		tabs.visible = false
	%LeftPanel.visible = true
	%CenterPanel.visible = _current_view in ["character", "equipment"]
	for win in _docked_views():
		win.scale = Vector2.ONE
		if win.has_method("set_portrait_layout"):
			win.call("set_portrait_layout", false)
	if _current_view == "crafting":
		%InventoryView.visible = true
	if _crafting_view and is_instance_valid(_crafting_view):
		_crafting_view.visible = _current_view == "crafting"
		_crafting_view.set_portrait_layout(false)
		_crafting_view.custom_minimum_size = Vector2(475.0, 585.0)
		_crafting_view.position = Vector2(565.0, 68.0)
		_crafting_view.size = Vector2(475.0, 585.0)

func _docked_views() -> Array[Control]:
	var out: Array[Control] = []
	for win in [_skills_view, _guild_view, _market_view, _ranking_view, _settings_view, _events_view]:
		if win and is_instance_valid(win):
			out.append(win)
	return out

## Đặt c theo toạ độ (x, y) góc trên trái, giữ cỡ gốc (offset neo trái-trên của Stage).
static func _place(c: Control, x: float, y: float, w: float, h: float) -> void:
	c.offset_left = x
	c.offset_top = y
	c.offset_right = x + w
	c.offset_bottom = y + h

func _apply_portrait_layout(h: float) -> void:
	var stage := get_node_or_null("Stage") as Control
	if stage == null:
		return
	var w := PORTRAIT_W
	# 1. Thanh chế độ chơi: 1 hàng vuốt ngang
	var top_bar := stage.get_node_or_null("TopBar") as Control
	var top_h := 0.0
	if top_bar:
		_snap(top_bar)
		var row := _portrait_mode_row(top_bar)
		var bw := 130.0
		var bh := 58.0
		var x := 0.0
		for n in P_MODE_BUTTONS:
			var b := row.get_node_or_null(n) as Control
			if b == null or not b.visible:
				continue
			_snap(b)
			b.scale = Vector2.ONE * P_MODE_SCALE
			_place(b, x, 0.0, bw, bh)
			x += bw * P_MODE_SCALE + P_MODE_SEP
		row.custom_minimum_size = Vector2(maxf(0.0, x - P_MODE_SEP), bh * P_MODE_SCALE)
		_place(row.get_parent() as Control, P_MARGIN, 4.0, w - P_MARGIN * 2.0, bh * P_MODE_SCALE)
		var row2_y := 4.0 + bh * P_MODE_SCALE + 6.0
		## Tiền Trang / Kỳ Trân Các: 1 hàng canh phải ngay dưới
		var ktc := top_bar.get_node_or_null("KyTranCacTopButton") as Control
		var tt := top_bar.get_node_or_null("TienTrangTopButton") as Control
		var x_right := w - 12.0
		for b in [ktc, tt]:
			if b and b.visible:
				_snap(b)
				_place(b, x_right - 116.0, row2_y, 116.0, 38.0)
				x_right -= 124.0
		top_h = row2_y + 44.0
		_place(top_bar, 0.0, 0.0, w, top_h)
	# 2. Thanh đáy (GM / chat / bạn / hướng dẫn ... Sơn Trang)
	var bot_bar := stage.get_node_or_null("BottomBar") as Control
	if bot_bar:
		_snap(bot_bar)
		_place(bot_bar, 0.0, h - P_BOTTOM_H, w, P_BOTTOM_H)
		var manor := bot_bar.get_node_or_null("%ManorButton") as Control
		if manor:
			_snap(manor)
			_place(manor, w - 12.0 - 154.0, -11.0, 154.0, 66.0)
	# 3. Cột menu -> thanh tab ngang trên thanh đáy
	var right_panel := stage.get_node_or_null("RightPanel") as Control
	var nav_top := h - P_BOTTOM_H - P_NAV_H - 4.0
	if right_panel:
		_snap(right_panel)
		_place(right_panel, 6.0, nav_top, w - 12.0, P_NAV_H)
		var nav := _portrait_nav_row(right_panel)
		## 5,5 nút trên bề ngang thanh: (rộng - 5 khe) / 5,5
		var nav_btn_w := floorf((w - 12.0 - P_NAV_SEP * 5.0) / P_NAV_VISIBLE)
		if nav:
			for c in nav.get_children():
				var b := c as Button
				if b == null:
					continue
				_snap(b)
				b.custom_minimum_size = Vector2(nav_btn_w, P_NAV_H)
				b.size_flags_horizontal = Control.SIZE_FILL
				b.add_theme_font_size_override("font_size", 12)
				b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
				b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
				b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	# 4. Vùng giữa (trả 2 khung về bề rộng gốc 527 / 475 trước khi co giãn theo màn dọc)
	_apply_two_panel_widths(stage, LAND_NATIVE_LEFT_W, LAND_NATIVE_RIGHT_W)
	var area := Rect2(P_MARGIN, top_h + 4.0, w - P_MARGIN * 2.0, nav_top - P_GAP - top_h - 4.0)
	var left_panel := stage.get_node_or_null("%LeftPanel") as Control
	var center_panel := stage.get_node_or_null("%CenterPanel") as Control
	_snap(left_panel)
	_snap(center_panel)
	left_panel.clip_contents = false
	center_panel.clip_contents = false
	var info_rect := Rect2(18.0, 68.0, 527.0, 585.0)   ## InfoBox / InvBox trong LeftPanel
	var info := stage.get_node_or_null("%InfoBox") as Control
	if info:
		info_rect = Rect2(info.position, info.size)
	var equip_rect := Rect2(0.0, 68.0, 475.0, 585.0)
	var equip := center_panel.get_node_or_null("EquipBox") as Control if center_panel else null
	if equip:
		equip_rect = Rect2(equip.position, equip.size)
	left_panel.visible = true
	var tabs := stage.get_node_or_null("PortraitTabs") as Control
	if tabs:
		tabs.visible = false
	match _current_view:
		"character", "equipment":
			_show_portrait_tab(stage, equip_rect, info_rect, area)
		"crafting":
			_show_portrait_tab(stage, equip_rect, info_rect, area)
		_:
			## Cửa sổ gắn trong Hub: LeftPanel về gốc, cửa sổ trải hết vùng giữa
			left_panel.scale = Vector2.ONE
			_place(left_panel, 0.0, 0.0, 545.0, h)
			for win in _docked_views():
				if win.visible:
					_fit_docked(win, area)
	# 5. Thông báo giữa màn
	var toast := stage.get_node_or_null("%ToastLabel") as Control
	if toast:
		var toast_w := minf(toast.size.x if toast.size.x > 0.0 else 480.0, w - 40.0)
		toast.offset_left = (w - toast_w) * 0.5
		toast.offset_right = toast.offset_left + toast_w

func _put_block(panel: Control, block: Rect2, k: float, at: Vector2) -> void:
	var psize := Vector2(panel.offset_right - panel.offset_left, panel.offset_bottom - panel.offset_top)
	panel.scale = Vector2.ONE * k
	var pos := at - block.position * k
	_place(panel, pos.x, pos.y, psize.x, psize.y)

## Cửa sổ gắn: rộng đúng vùng giữa; nội dung cần rộng hơn thì thu nhỏ cả cửa sổ.
func _fit_docked(win: Control, area: Rect2) -> void:
	if win is SocialWindow:
		(win as SocialWindow).docked_width = 0.0
	if win.has_method("set_portrait_layout"):
		win.call("set_portrait_layout", true)   ## VD Kỹ năng: 3 cột xếp chồng dọc
	win.scale = Vector2.ONE
	win.custom_minimum_size = Vector2.ZERO
	var cmin := win.get_combined_minimum_size()
	## Nội dung cần rộng / cao hơn vùng giữa thì thu nhỏ cả cửa sổ (không tràn xuống thanh tab).
	var k := minf(1.0, minf(area.size.x / maxf(cmin.x, 1.0), area.size.y / maxf(cmin.y, 1.0)))
	win.scale = Vector2.ONE * k
	win.custom_minimum_size = area.size / k
	win.size = win.custom_minimum_size
	win.position = area.position   ## LeftPanel ở gốc Stage, scale 1

func _apply_mode_ui() -> void:
	if not GameModeManager.is_offline():
		return

	# 1. TopBar: Ẩn các nút bị đánh chéo ở bản offline (PK, Công Thành Chiến, Dã Tẩu, Xu, Kim Bảo)
	if has_node("%PlayButton"):
		%PlayButton.visible = false
		%PlayButton.process_mode = Node.PROCESS_MODE_DISABLED
	if has_node("%SiegeButton"):
		%SiegeButton.visible = false
		%SiegeButton.process_mode = Node.PROCESS_MODE_DISABLED
	if has_node("%DaTauButton"):
		%DaTauButton.visible = false
		%DaTauButton.process_mode = Node.PROCESS_MODE_DISABLED
	## PUBG / Hỗn Chiến vẫn hiện ở Offline (đấu Bot, mở thẻ tương ứng trong Vượt Ải > Ải), dồn sang trái lấp chỗ nút đã ẩn.
	var mode_x := 154.0
	for btn_name in ["PubgButton", "LonXonButton"]:
		var mb := get_node_or_null("%" + btn_name) as Control
		if mb == null:
			continue
		var mw := mb.offset_right - mb.offset_left
		mb.offset_left = mode_x
		mb.offset_right = mode_x + mw
		mode_x += mw + 6.0
	if has_node("%FrameCurrencyXu"):
		%FrameCurrencyXu.visible = false
		%FrameCurrencyXu.process_mode = Node.PROCESS_MODE_DISABLED
	## Rương chứa đồ chỉ có ở bản Online.
	if has_node("%StorageButton"):
		%StorageButton.visible = false
		%StorageButton.process_mode = Node.PROCESS_MODE_DISABLED
	if has_node("%FrameCurrencyJade"):
		%FrameCurrencyJade.visible = false
		%FrameCurrencyJade.process_mode = Node.PROCESS_MODE_DISABLED

	# Căn chỉnh lại nút Vượt Ải trên TopBar: bắt đầu từ x=18
	if has_node("%ChallengeButton"):
		%ChallengeButton.offset_left = 18.0
		%ChallengeButton.offset_right = 148.0

	# 2. RightPanel / NavList: Ẩn Sự Kiện (NavButton2), Bang Hội (NavButton3), Giao Dịch (NavButton4), BXH (NavButton6)
	var hidden_navs := [2, 3, 4, 6]
	for idx in hidden_navs:
		var btn: Button = get_node_or_null("%%NavButton%d" % idx)
		if btn:
			btn.visible = false
			btn.process_mode = Node.PROCESS_MODE_DISABLED

	# 3. BottomBar: Ẩn Chat, Social
	if has_node("%ChatButton"):
		%ChatButton.visible = false
		%ChatButton.process_mode = Node.PROCESS_MODE_DISABLED
	if has_node("%SocialButton"):
		%SocialButton.visible = false
		%SocialButton.process_mode = Node.PROCESS_MODE_DISABLED

	_layout_bottom_left_buttons()

## Xếp nhóm nút góc trái BottomBar (GM, Chat, Cộng đồng, Hướng Dẫn...) sát lề trái,
## bỏ qua nút đang ẩn/đã xoá — không có GM thì Chat dồn về x=18.
func _layout_bottom_left_buttons() -> void:
	var x := 18.0
	for btn_name in ["GmButton", "ChatButton", "SocialButton", "GuideButton", "TestIntroButton"]:
		var btn := get_node_or_null("%" + btn_name) as Control
		if btn == null or not is_instance_valid(btn) or btn.is_queued_for_deletion() or not btn.visible:
			continue
		var w := btn.offset_right - btn.offset_left
		btn.offset_left = x
		btn.offset_right = x + w
		x += w + 8.0

var _locking_docked := false

func _watch_docked_window(win: Control) -> void:
	if win == null or not is_instance_valid(win):
		return
	if not win.minimum_size_changed.is_connected(_on_docked_min_size_changed):
		win.minimum_size_changed.connect(_on_docked_min_size_changed)

func _on_docked_min_size_changed() -> void:
	if _locking_docked or not is_inside_tree():
		return
	_update_responsive_layout.call_deferred()

## Khóa chặt 1 cửa sổ docked vào đúng hộp (box_x, box_y, box_w, box_h) bên trong LeftPanel:
## nếu nội dung bên trong có cỡ tối thiểu lớn hơn hộp thì tự thu nhẹ cửa sổ để mép đáy KHÔNG BAO GIỜ tràn xuống thanh menu.
func _lock_docked_window(win: Control, box_x: float, box_y: float, box_w: float, box_h: float) -> void:
	if win == null or not is_instance_valid(win):
		return
	_locking_docked = true
	win.scale = Vector2.ONE
	win.custom_minimum_size = Vector2.ZERO
	var cmin := win.get_combined_minimum_size()
	var sub_k := minf(1.0, minf(box_w / maxf(cmin.x, 1.0), box_h / maxf(cmin.y, 1.0)))
	var target_sz := Vector2(box_w / sub_k, box_h / sub_k)
	if win is SocialWindow:
		(win as SocialWindow).docked_width = target_sz.x
	win.scale = Vector2.ONE * sub_k
	win.custom_minimum_size = target_sz
	win.size = target_sz
	win.position = Vector2(box_x, box_y)
	win.clip_contents = true
	_locking_docked = false

func _reposition_docked_window(win: Control, vw: float, _extra_w: float) -> void:
	if win == null or not is_instance_valid(win):
		return
	var left_p := %LeftPanel as Control
	var left_p_offset := left_p.offset_left if left_p else 0.0
	var k := left_p.scale.x if (left_p and left_p.scale.x > 0.0) else 1.0
	var full_w := (vw - 36.0) / k
	var box_w := full_w if (win is SocialWindow and (win as SocialWindow).is_full_width) else (win.size.x if win.size.x > 0 else full_w)
	var desired_x := 18.0 if box_w >= full_w - 1.0 else (vw - box_w * k) * 0.5
	_lock_docked_window(win, (desired_x - left_p_offset) / k, 68.0, box_w, LAND_NATIVE_H)

func _on_locale_changed(_code: String) -> void:
	_retranslate_tree(self)

	# Làm mới các tab túi nếu có
	if has_node("%BagTabs"):
		var bags := %BagTabs.get_children()
		for i in bags.size():
			var btn := bags[i] as Button
			if btn:
				btn.text = tr("Túi %d" % (i + 1))

	# Làm mới các cửa sổ docked đang mở để tải lại bằng ngôn ngữ mới
	if _skills_view != null and is_instance_valid(_skills_view):
		var was_vis := _skills_view.visible
		_skills_view.queue_free()
		_skills_view = null
		if was_vis:
			_show_skills_view()
	if _events_view != null and is_instance_valid(_events_view):
		var was_vis := _events_view.visible
		_events_view.queue_free()
		_events_view = null
		if was_vis:
			_show_events_view()
	if _guild_view != null and is_instance_valid(_guild_view):
		var was_vis := _guild_view.visible
		_guild_view.queue_free()
		_guild_view = null
		if was_vis:
			_show_guild_view()
	if _ranking_view != null and is_instance_valid(_ranking_view):
		var was_vis := _ranking_view.visible
		_ranking_view.queue_free()
		_ranking_view = null
		if was_vis:
			_show_ranking_view()
	if _crafting_view != null and is_instance_valid(_crafting_view):
		var was_vis := _crafting_view.visible
		_crafting_view.queue_free()
		_crafting_view = null
		if was_vis:
			_show_crafting_view()
	if _market_view != null and is_instance_valid(_market_view):
		var was_vis := _market_view.visible
		_market_view.queue_free()
		_market_view = null
		if was_vis:
			_show_social_view()

	refresh()

func _retranslate_tree(node: Node) -> void:
	if node is Button:
		var btn := node as Button
		if not btn.text.is_empty():
			var key: String = btn.get_meta(&"orig_text", btn.text)
			btn.set_meta(&"orig_text", key)
			btn.text = tr(key)
		if not btn.tooltip_text.is_empty():
			var t_key: String = btn.get_meta(&"orig_tooltip", btn.tooltip_text)
			btn.set_meta(&"orig_tooltip", t_key)
			btn.tooltip_text = tr(t_key)
	elif node is Label:
		var lbl := node as Label
		if not lbl.text.is_empty():
			var key: String = lbl.get_meta(&"orig_text", lbl.text)
			lbl.set_meta(&"orig_text", key)
			var loc_mgr: Node = get_node_or_null("/root/LocalizationManager")
			if loc_mgr and ("TRANSLATIONS" in loc_mgr) and loc_mgr.TRANSLATIONS.has(key):
				lbl.text = tr(key)
	for child in node.get_children():
		_retranslate_tree(child)

func _update_gm_button_style() -> void:
	if not has_node("%GmButton") or not is_instance_valid(%GmButton):
		return
	var api := _get_account_api()
	var is_active: bool = (api != null and api.has_method("is_gm") and api.is_gm() == true)
	var gm_btn: Button = %GmButton
	if is_active:
		gm_btn.text = "★ GM (BẬT)"
		gm_btn.modulate = Color(1.0, 1.0, 1.0)
		gm_btn.tooltip_text = "Trung tâm điều hành Game Master (Đang BẬT quyền hạn GM - Bấm hoặc F12 để mở)"
	else:
		gm_btn.text = "☆ GM (TẮT)"
		gm_btn.modulate = Color(0.7, 0.7, 0.7)
		gm_btn.tooltip_text = "Chế độ GM đang TẮT (Bạn đang chơi như người chơi thường - Bấm để mở bảng BẬT lại)"

func _toggle_gm_window() -> void:
	var api := _get_account_api()
	if api == null or not api.has_method("has_gm_permission") or not api.has_gm_permission():
		return
	var existing := get_tree().current_scene.find_child("GmControlWindow", true, false)
	if existing:
		existing.queue_free()
	else:
		var gm_script: GDScript = load("res://ui/gm/gm_control_window.gd")
		if gm_script:
			gm_script.open(self)

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var key_ev := event as InputEventKey

	# Phím ESC đóng các cửa sổ / popup đang mở
	if key_ev.keycode == KEY_ESCAPE:
		if _quick_sell_mode:
			_set_quick_sell_mode(false)
			get_viewport().set_input_as_handled()
			return
		if _repair_mode:
			_set_repair_mode(false)
			get_viewport().set_input_as_handled()
			return
		var f := get_viewport().gui_get_focus_owner()
		if f is LineEdit or f is TextEdit:
			f.release_focus()
			get_viewport().set_input_as_handled()
			return
		var closed_any := false
		for w in get_tree().get_nodes_in_group("social_windows"):
			if is_instance_valid(w) and w is SocialWindow:
				w.close_requested.emit()
				closed_any = true
				break
		if not closed_any:
			var existing := get_tree().current_scene.find_child("GmControlWindow", true, false)
			if existing and is_instance_valid(existing):
				existing.queue_free()
				closed_any = true
		if closed_any:
			get_viewport().set_input_as_handled()
			return

	var is_typing := false
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		is_typing = true

	if key_ev.keycode == KEY_F12:
		var api := _get_account_api()
		if api != null and api.has_method("has_gm_permission") and api.has_gm_permission():
			_toggle_gm_window()
			get_viewport().set_input_as_handled()
			return
	elif key_ev.keycode == KEY_F1:
		KeyGuideWindow.open(self)
		get_viewport().set_input_as_handled()
		return
	elif key_ev.keycode == KEY_F2:
		_set_view("settings")
		get_viewport().set_input_as_handled()
		return
	elif key_ev.keycode == KEY_F3 or (not is_typing and key_ev.keycode == KEY_C):
		_set_view("character")
		get_viewport().set_input_as_handled()
		return
	elif key_ev.keycode == KEY_F4 or (not is_typing and (key_ev.keycode == KEY_B or key_ev.keycode == KEY_I)):
		_set_view("equipment")
		get_viewport().set_input_as_handled()
		return
	elif key_ev.keycode == KEY_F5 or (not is_typing and (key_ev.keycode == KEY_K or key_ev.keycode == KEY_G)):
		_set_view("skills")
		get_viewport().set_input_as_handled()
		return
	elif key_ev.keycode == KEY_F6:
		_set_view("guild")
		get_viewport().set_input_as_handled()
		return
	elif key_ev.keycode == KEY_F8 or (not is_typing and key_ev.keycode == KEY_P):
		_set_view("social")
		get_viewport().set_input_as_handled()
		return
	elif key_ev.keycode == KEY_F11:
		if has_node("%KyTranCacTopButton"):
			var btn: Button = %KyTranCacTopButton
			if btn and not btn.disabled:
				btn.pressed.emit()
				get_viewport().set_input_as_handled()
				return
