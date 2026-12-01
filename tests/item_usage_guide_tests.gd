extends Node
## Kiểm thử nút "Cách dùng" + nội dung hướng dẫn vật phẩm (ItemUsageGuide / ItemUsageGuidePopup).
## Chạy: Godot --headless res://tests/item_usage_guide_tests.tscn (KIEMHIEP_NO_SAVE=1).

var _pass := 0
var _fail := 0

func _ready() -> void:
	_test_every_misc_item_has_guide()
	_test_curated_ids_exist()
	_test_key_items()
	await _test_popup_button()
	print("RESULT item_usage_guide_tests: %d pass, %d fail" % [_pass, _fail])
	get_tree().quit(0 if _fail == 0 else 1)

func _check(ok: bool, msg: String) -> void:
	if ok:
		_pass += 1
	else:
		_fail += 1
		print("FAIL ", msg)

func _make(mid: String) -> ItemInstance:
	return ItemGenerator.generate_misc(mid, 1, 0, 1)

## Mọi vật phẩm không phải trang bị (kể cả thuốc Tống Kim, món Kỳ Trân Các, hộp sự kiện) đều có: công năng + cách dùng,
## không lộ thẻ VLTK thô / chỗ giữ {name}, BBCode cân thẻ màu.
func _test_every_misc_item_has_guide() -> void:
	ItemDatabase.get_misc("6_1_71")   ## nạp bảng
	var ids: Array = ItemDatabase._misc.keys()
	var bad := 0
	## Chỉ được dùng thẻ BBCode mình sinh ra; ngoặc vuông chữ thường phải là [lb]/[rb] (không thì RichTextLabel nuốt mất "[Uống]").
	var stray := RegEx.create_from_string("\\[(?!lb\\]|rb\\]|/?b\\]|/?color)")
	var t0 := Time.get_ticks_msec()
	for mid in ids:
		var it := _make(str(mid))
		if it == null:
			continue
		var g := ItemUsageGuide.build_data(it)
		var txt := ItemUsageGuide.build(it)
		var ok: bool = str(g["effect"]) != "" and not (g["how"] as Array).is_empty() and str(g["category"]) != "" \
			and not txt.contains("{name}") and not txt.to_lower().contains("<color") \
			and txt.count("[color=") == txt.count("[/color]") and stray.search(txt) == null
		if not ok:
			bad += 1
			if bad <= 10:
				print("FAIL thiếu/hỏng hướng dẫn: %s %s" % [mid, it.get_display_name()])
	print("  %d vật phẩm, %d ms" % [ids.size(), Time.get_ticks_msec() - t0])
	_check(ids.size() > 5000, "bảng vật phẩm khác đủ lớn (%d)" % ids.size())
	_check(bad == 0, "mọi vật phẩm có hướng dẫn hợp lệ (%d hỏng)" % bad)

## Mã trong usage_guides.json phải có thật (gõ sai mã = hướng dẫn không bao giờ hiện).
func _test_curated_ids_exist() -> void:
	var parsed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ItemUsageGuide.PATH))
	for gr in parsed["groups"]:
		for mid in gr["ids"]:
			_check(not ItemDatabase.get_misc(str(mid)).is_empty(), "mã trong usage_guides.json có thật: %s" % mid)

func _has(mid: String, needle: String) -> void:
	var txt := ItemText.plain(ItemUsageGuide.build(_make(mid)))
	_check(txt.contains(needle), "%s: hướng dẫn có '%s'" % [mid, needle])

func _test_key_items() -> void:
	_has("6_1_71", "Nhân đôi kinh nghiệm")          ## Tiên Thảo Lộ
	_has("6_1_71", "Không cộng dồn")
	_has("6_1_122", "LẬP BANG HỘI")                  ## Phúc Duyên Lộ
	_has("6_1_122", "Vật phẩm phụ")                  ## tự thêm từ Compound alt
	_has("6_1_147", "Chế tạo đồ tím")                ## Huyền Tinh
	_has("6_1_147", "Khảm nạm")
	_has("4_238_1", "Vật phẩm phụ")                  ## Thủy Tinh
	_has("6_1_200", "Khảm")                          ## khoáng thuộc tính
	_has("1_0_0_1", "Sinh lực")                      ## Kim Sáng Dược: công năng tính từ hiệu ứng
	_has("1_0_0_1", "ô thuốc nhanh")
	_has("1_0_0_1", "[Uống]")                        ## tên nút hiện nguyên ngoặc vuông
	_has("ev_box_trung_thu", "[Mở Hộp]")
	_has("ev_box_trung_thu", "nguyên liệu ngẫu nhiên")   ## hộp sự kiện
	## Nguyên liệu sự kiện Tết: Lá bánh (6_1_1653) dùng gói bánh chưng
	_has("6_1_1653", "Bánh chưng")
	_has("6_1_1653", "Sự kiện Năm")
	## Món tiêu hao chung (rương / bao) lấy nút Dùng thật từ ItemConsumer
	_has("ky_tui_thuoc_lac", "Mở Túi")
	## Vật phẩm nhiệm vụ không có chức năng: nói thật, không hứa
	_has("4_0_0", "không dùng trực tiếp")

func _test_popup_button() -> void:
	var it := _make("6_1_71")
	var pop := ItemDetailPopup.open(self, ItemText.build(it, null, -1, -1, false), [], it)
	await get_tree().process_frame
	var btn: Button = pop.find_child("GuideButton", true, false)
	_check(btn != null and btn.text == "Cách dùng", "khung chi tiết vật phẩm khác có nút Cách dùng")
	if btn != null:
		btn.pressed.emit()
		await get_tree().process_frame
		var guides := get_tree().root.find_children("*", "ItemUsageGuidePopup", true, false)
		_check(guides.size() == 1, "bấm Cách dùng mở khung hướng dẫn")
		_check(is_instance_valid(pop) and not pop.is_queued_for_deletion(), "khung chi tiết vẫn còn sau khi mở hướng dẫn")
		if guides.size() == 1:
			var g: ItemUsageGuidePopup = guides[0]
			await get_tree().process_frame
			_check(ItemText.plain(g.body.text).contains("Cách dùng"), "khung hướng dẫn có mục Cách dùng")
			g.queue_free()
	pop.queue_free()
	## Trang bị: không có nút Cách dùng
	var eq := ItemGenerator.random_equipment(10)
	if eq != null:
		var pop2 := ItemDetailPopup.open(self, "x", [], eq)
		await get_tree().process_frame
		_check(pop2.find_child("GuideButton", true, false) == null, "trang bị không có nút Cách dùng")
		pop2.queue_free()
	await get_tree().process_frame
