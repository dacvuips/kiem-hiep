extends Node

func _ready() -> void:
	print("=== TEST: TAB LUYỆN & TINH ANH — BỎ TAB BẢN ĐỒ + POPUP TẠO PHÒNG ===")

	var saved_account: Dictionary = AccountApi.account.duplicate(true)
	var saved_char_id: int = SaveManager.online_character_id
	var saved_gm: bool = AccountApi.gm_mode_enabled

	var prof := PlayerProfile.new()
	prof.display_name = "TestRoomPopup"
	prof.level = 120
	prof.sect_id = "vo_dang"
	GameManager.local_profile = prof

	# -------------------------------------------------------------
	# 1. CHẾ ĐỘ ONLINE (đã đăng nhập nhân vật)
	# -------------------------------------------------------------
	GameModeManager.set_mode(GameModeManager.Mode.ONLINE)
	AccountApi.account = {"id": 1, "username": "test_user"}
	SaveManager.online_character_id = 1001
	AccountApi.gm_mode_enabled = true

	var win := MapSelectWindow.new(prof, Callable())
	add_child(win)
	await get_tree().process_frame

	# Tab Luyện phải vào thẳng Danh sách phòng, không còn nút tab con "Bản đồ"
	assert(win.get_current_tab_name() == "Luyện", "Tab mặc định phải là Luyện")
	assert(win._rooms_box != null, "Tab Luyện online phải hiển thị thẳng danh sách phòng")
	assert(win._rooms_hell == false, "Danh sách phòng tab Luyện phải có _rooms_hell = false")
	assert(win._join_row.visible == true, "Hàng nhập ID phòng phải hiển thị ở tab Luyện online")
	assert(win._map_list_scroll == null, "Tab Luyện online không được hiển thị lưới bản đồ trực tiếp")

	for b in win.find_children("*", "Button", true, false):
		var btn := b as Button
		assert(btn.text != "Bản đồ" and btn.text != "Danh sách phòng",
			"Không được còn nút tab con 'Bản đồ' hoặc 'Danh sách phòng': %s" % btn.text)

	var create_btn := win.find_child("CreateRoomButton", true, false) as Button
	assert(create_btn != null and create_btn.visible, "Danh sách phòng tab Luyện phải có nút Tạo phòng")
	print("  -> PASS: Tab Luyện online bỏ tab Bản đồ, mở thẳng Danh sách phòng + nút Tạo phòng")

	# Nhấp nút Tạo phòng -> mở popup bản đồ + danh sách mốc 1x..12x
	create_btn.pressed.emit()
	await get_tree().process_frame
	assert(win._create_popup != null and is_instance_valid(win._create_popup),
		"Nhấp nút Tạo phòng phải mở popup bản đồ")
	assert(win._tier_buttons.size() == MapCatalog.TIER_COUNT,
		"Popup tạo phòng Luyện phải có đủ %d mốc cấp (thực tế: %d)" % [MapCatalog.TIER_COUNT, win._tier_buttons.size()])
	assert(win._map_list_scroll != null and win._map_list_scroll.get_child_count() > 0,
		"Popup tạo phòng Luyện phải có danh sách bản đồ")
	var normal_cards := win._create_popup.find_children("*", "Button", true, false).filter(
		func(b: Button) -> bool: return b.is_in_group("map_card"))
	assert(normal_cards.size() > 0, "Popup tạo phòng Luyện phải có thẻ bản đồ")

	# Đổi mốc cấp 1x trong popup
	win._tier_buttons[0].pressed.emit()
	await get_tree().process_frame
	assert(win._tier == 1, "Bấm mốc 1x trong popup phải đổi _tier = 1")
	assert(win._map_list_scroll.get_child_count() > 0, "Sau khi đổi mốc 1x phải có lưới bản đồ")
	print("  -> PASS: Popup tạo phòng tab Luyện hiển thị đầy đủ mốc 1x..12x và lưới bản đồ")

	# Chuyển sang tab Tinh anh -> tự đóng popup cũ và mở thẳng Danh sách phòng Tinh anh
	win.select_tab_name("Tinh anh")
	await get_tree().process_frame
	assert(win._create_popup == null, "Đổi tab phải đóng popup tạo phòng đang mở")
	assert(win._rooms_box != null, "Tab Tinh anh online phải hiển thị thẳng danh sách phòng")
	assert(win._rooms_hell == true, "Danh sách phòng tab Tinh anh phải có _rooms_hell = true")
	assert(win._join_row.visible == true, "Hàng nhập ID phòng phải hiển thị ở tab Tinh anh online")

	var hell_create_btn := win.find_child("CreateRoomButton", true, false) as Button
	assert(hell_create_btn != null and hell_create_btn.visible, "Danh sách phòng tab Tinh anh phải có nút Tạo phòng")
	print("  -> PASS: Tab Tinh anh online bỏ tab Bản đồ, mở thẳng Danh sách phòng + nút Tạo phòng")

	# Nhấp nút Tạo phòng ở tab Tinh anh -> mở popup Tinh anh (mốc 10x..12x + thẻ map có chọn sao)
	hell_create_btn.pressed.emit()
	await get_tree().process_frame
	assert(win._create_popup != null and is_instance_valid(win._create_popup),
		"Nhấp nút Tạo phòng ở tab Tinh anh phải mở popup bản đồ Tinh anh")
	assert(win._hell_tier_buttons.size() == MapCatalog.HELL_TIERS.size(),
		"Popup tạo phòng Tinh anh phải có đủ mốc %s" % str(MapCatalog.HELL_TIERS))
	assert(win._hell_list_scroll != null and win._hell_list_scroll.get_child_count() > 0,
		"Popup tạo phòng Tinh anh phải có danh sách bản đồ Tinh anh")
	var hell_cards := win._create_popup.find_children("*", "Button", true, false).filter(
		func(b: Button) -> bool: return b.is_in_group("map_card"))
	assert(hell_cards.size() > 0, "Popup tạo phòng Tinh anh phải có thẻ bản đồ Tinh anh")
	print("  -> PASS: Popup tạo phòng tab Tinh anh hiển thị đầy đủ mốc Tinh anh và thẻ bản đồ")

	# Đóng popup bằng close_requested -> _create_popup về null, danh sách phòng vẫn còn
	win._create_popup.close_requested.emit()
	await get_tree().process_frame
	assert(win._create_popup == null, "Đóng popup phải xóa tham chiếu _create_popup")
	assert(win._rooms_box != null and is_instance_valid(win._rooms_box),
		"Đóng popup phải giữ nguyên danh sách phòng phía sau")

	# -------------------------------------------------------------
	# 1B. TAB ẢI — DẠNG GRID + NÚT "?" MỞ POPUP MÔ TẢ
	# -------------------------------------------------------------
	win.select_tab_name("Ải")
	await get_tree().process_frame
	assert(win._ai_scroll != null, "Tab Ải phải có _ai_scroll")
	var ai_grid := win._ai_scroll.get_child(0) as GridContainer
	assert(ai_grid != null and ai_grid.name == "AiGrid", "Tab Ải phải hiển thị danh sách dạng GridContainer")
	assert(ai_grid.columns >= 2, "Grid tab Ải phải có ít nhất 2 cột")
	assert(win._ai_cards.size() == ai_grid.get_child_count() and win._ai_cards.size() > 0,
		"Mỗi màn chơi trong tab Ải phải là 1 thẻ trong Grid")

	for key in win._ai_cards:
		var card: Control = win._ai_cards[key]
		var help_btn := card.find_child("HelpButton", true, false) as Button
		assert(help_btn != null and help_btn.text == "?", "Thẻ Ải '%s' phải có nút '?'" % str(key))

	# Nhấp nút "?" của 1 thẻ -> mở popup mô tả
	var tc_card: Control = win._ai_cards["time_challenge"]
	var tc_help := tc_card.find_child("HelpButton", true, false) as Button
	tc_help.pressed.emit()
	await get_tree().process_frame
	assert(win._ai_info_popup != null and is_instance_valid(win._ai_info_popup),
		"Nhấp nút '?' phải mở popup thông tin mô tả màn chơi")
	win._ai_info_popup.close_requested.emit()
	await get_tree().process_frame
	assert(win._ai_info_popup == null, "Đóng popup '?' phải xóa tham chiếu _ai_info_popup")
	print("  -> PASS: Tab Ải hiển thị dạng Grid + nút '?' mở popup mô tả đầy đủ")

	win.queue_free()
	await get_tree().process_frame

	# -------------------------------------------------------------
	# 2. CHẾ ĐỘ OFFLINE (giữ nguyên hiển thị bản đồ trực tiếp)
	# -------------------------------------------------------------
	AccountApi.account = {}
	SaveManager.online_character_id = 0
	GameModeManager.set_mode(GameModeManager.Mode.OFFLINE)

	var win_off := MapSelectWindow.new(prof, Callable())
	add_child(win_off)
	await get_tree().process_frame
	assert(win_off._map_list_scroll != null and win_off._rooms_box == null,
		"Chế độ Offline tab Luyện vẫn hiển thị trực tiếp bản đồ")
	win_off.select_tab_name("Tinh anh")
	await get_tree().process_frame
	assert(win_off._hell_list_scroll != null and win_off._rooms_box == null,
		"Chế độ Offline tab Tinh anh vẫn hiển thị trực tiếp bản đồ")
	win_off.queue_free()

	# Khôi phục trạng thái ban đầu
	AccountApi.account = saved_account
	SaveManager.online_character_id = saved_char_id
	AccountApi.gm_mode_enabled = saved_gm

	print("=== PASS 100%: TAB LUYỆN & TINH ANH + POPUP TẠO PHÒNG HOẠT ĐỘNG CHÍNH XÁC! ===")
	get_tree().quit(0)
