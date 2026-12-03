extends Node
## Ô ẤN (itempart_signet) và TRANG SỨC (itempart_shipin) gốc: loại đồ 13/14 -> ô riêng, dữ liệu hoàng kim nhập từ
## goldequip.txt 15 phái, chỉ số vào nhân vật, lưu/đọc save, ô trên Hub + cửa sổ trạng thái + xem trang bị.
##   godot --headless --path . res://tests/signet_shipin_tests.tscn   (đặt KIEMHIEP_NO_SAVE=1)

var _passes := 0
var _fails := 0

func _ready() -> void:
	print("\n--- TEST Ô ẤN + TRANG SỨC ---")
	_test_mapping()
	_test_data()
	_test_equip_stats()
	_test_save_roundtrip()
	await _test_hub_slots()
	await _test_status_slots()
	await _test_creator()
	await _test_creator_groups()
	_test_gm_give()
	print("RESULT %d/%d" % [_passes, _passes + _fails])
	get_tree().quit(0 if _fails == 0 else 1)

func _find(detail: int, name_prefix: String) -> int:
	for i in ItemDatabase.find_gold(detail, -2, -1):
		if str(ItemDatabase.get_gold(i).get("name", "")).begins_with(name_prefix):
			return i
	return -1

func _test_mapping() -> void:
	check("Ô mới nối cuối enum (save cũ giữ số ô)", Equipment.Part.SIGNET == 13 and Equipment.Part.SHIPIN == 14)
	check("Loại đồ 13/14 = equip_signet/shipin gốc", ItemDatabase.Detail.SIGNET == 13 and ItemDatabase.Detail.SHIPIN == 14)
	check("Ấn -> ô Ấn", Equipment.DETAIL_TO_PARTS[ItemDatabase.Detail.SIGNET] == [Equipment.Part.SIGNET])
	check("Trang sức -> ô Trang sức", Equipment.DETAIL_TO_PARTS[ItemDatabase.Detail.SHIPIN] == [Equipment.Part.SHIPIN])
	check("Tên ô", Equipment.PART_NAMES[Equipment.Part.SIGNET] == "Ấn" and Equipment.PART_NAMES[Equipment.Part.SHIPIN] == "Trang sức")

func _test_data() -> void:
	var signets := ItemDatabase.find_gold(ItemDatabase.Detail.SIGNET, -2, -1)
	var shipins := ItemDatabase.find_gold(ItemDatabase.Detail.SHIPIN, -2, -1)
	check("Có 30 Ấn (Cường hóa/Nhược hóa/Ngũ Hành x10 cấp) — có %d" % signets.size(), signets.size() == 30)
	check("Có Trang sức — %d món" % shipins.size(), shipins.size() >= 20)
	var hk10 := _find(ItemDatabase.Detail.SIGNET, "Hoàng Kim Ấn (Cường hóa) cấp 10")
	check("Hoàng Kim Ấn (Cường hóa) cấp 10 có trong dữ liệu", hk10 >= 0)
	var item := ItemGenerator.generate_gold(hk10, 10)
	check("Sinh được Ấn + có ảnh", item != null and item.get_icon() != null)
	check("Tên Ấn không kèm hệ", item != null and item.get_display_name() == "Hoàng Kim Ấn (Cường hóa) cấp 10")
	var ts := ItemGenerator.generate_gold(_find(ItemDatabase.Detail.SHIPIN, "Trường sinh"), 10)
	check("Sinh được Trang sức Trường sinh + có ảnh", ts != null and ts.get_icon() != null)
	check("Mô tả Trang sức không ghi hệ (gốc không có hệ)", ts != null and not ItemText.build(ts, PlayerProfile.new()).contains("Thuộc tính ngũ hành"))

func _test_equip_stats() -> void:
	var p := PlayerProfile.new()
	p.level = 150
	var base_stats := p.get_combat_stats()
	var an := ItemGenerator.generate_gold(_find(ItemDatabase.Detail.SIGNET, "Ngũ Hành Ấn cấp 10"), 10)
	var ts := ItemGenerator.generate_gold(_find(ItemDatabase.Detail.SHIPIN, "Trường sinh"), 10)
	p.add_item(an)
	check("Mặc Ấn từ hành trang", p.equip_from_inventory(p.inventory.find(an)) == "")
	p.add_item(ts)
	check("Mặc Trang sức từ hành trang", p.equip_from_inventory(p.inventory.find(ts)) == "")
	check("Đồ nằm đúng ô", p.equipment.get(Equipment.Part.SIGNET) == an and p.equipment.get(Equipment.Part.SHIPIN) == ts)
	var s := p.get_combat_stats()
	check("Ấn: +1000 ngũ hành cường hóa / nhược hóa (%d/%d)" % [s.five_elements_enhance, s.five_elements_resist],
			s.five_elements_enhance - base_stats.five_elements_enhance == 1000 and s.five_elements_resist - base_stats.five_elements_resist == 1000)
	check("Trường sinh: +sinh lực tối đa (%d -> %d)" % [base_stats.max_hp, s.max_hp], s.max_hp > base_stats.max_hp)
	var low := PlayerProfile.new()
	low.level = 50
	var an2 := ItemGenerator.generate_gold(_find(ItemDatabase.Detail.SIGNET, "Hoàng Kim Ấn (Cường hóa) cấp 1"), 10)
	low.add_item(an2)
	check("Ấn cần cấp 120: cấp 50 không mặc được", low.equip_from_inventory(low.inventory.find(an2)) != "")
	check("Tháo Ấn", p.unequip(Equipment.Part.SIGNET) and not p.equipment.has(Equipment.Part.SIGNET))

func _test_save_roundtrip() -> void:
	var p := PlayerProfile.new()
	p.level = 150
	p.equipment[Equipment.Part.SIGNET] = ItemGenerator.generate_gold(_find(ItemDatabase.Detail.SIGNET, "Hoàng Kim Ấn (Nhược hóa) cấp 5"), 10)
	p.equipment[Equipment.Part.SHIPIN] = ItemGenerator.generate_gold(_find(ItemDatabase.Detail.SHIPIN, "Hồng Anh"), 10)
	var back := PlayerProfile.from_dict(JSON.parse_string(JSON.stringify(p.to_dict())))
	var an: ItemInstance = back.equipment.get(Equipment.Part.SIGNET)
	var ts: ItemInstance = back.equipment.get(Equipment.Part.SHIPIN)
	check("Lưu/đọc: Ấn còn ở ô Ấn", an != null and an.get_display_name() == "Hoàng Kim Ấn (Nhược hóa) cấp 5")
	check("Lưu/đọc: Trang sức còn ở ô Trang sức", ts != null and ts.get_display_name() == "Hồng Anh")

func _test_hub_slots() -> void:
	var hub: Node = load("res://ui/character_hub/CharacterHub.tscn").instantiate()
	add_child(hub)
	await get_tree().process_frame
	check("Hub: ô Ấn (SlotRight4) gắn Part.SIGNET", CharacterHubScreen.SLOT_TO_PART.get("SlotRight4") == Equipment.Part.SIGNET)
	check("Hub: ô Trang sức (SlotRight5) gắn Part.SHIPIN", CharacterHubScreen.SLOT_TO_PART.get("SlotRight5") == Equipment.Part.SHIPIN)
	check("Hub: có nút SlotRight4/5", hub.get_node_or_null("%SlotRight4") != null and hub.get_node_or_null("%SlotRight5") != null)
	hub.queue_free()
	await get_tree().process_frame

func _test_status_slots() -> void:
	var scene: Node = load("res://ui/character_status/CharacterStatusScreen.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame
	check("Cửa sổ trạng thái: có EquipSlot13 (Ấn) + EquipSlot14 (Trang sức)",
			scene.get_node_or_null("%EquipSlot13") != null and scene.get_node_or_null("%EquipSlot14") != null)
	scene.queue_free()
	await get_tree().process_frame
	check("Xem trang bị: có vị trí ô Ấn/Trang sức", ViewEquipWindow.SLOT_RECTS.has(Equipment.Part.SIGNET) and ViewEquipWindow.SLOT_RECTS.has(Equipment.Part.SHIPIN))

func _test_creator() -> void:
	var p := PlayerProfile.new()
	p.level = 150
	var popup := ItemCreatorPopup.open(self, p, Callable())
	await get_tree().process_frame
	popup._quality.select(ItemCreatorPopup.Quality.GOLD)
	popup._on_quality_changed()
	var idx := -1
	for i in popup._type.item_count:
		if popup._type.get_item_text(i) == "Ấn":
			idx = i
	check("Tạo đồ > Hoàng kim: có loại Ấn", idx >= 0)
	popup._type.select(idx)
	popup._on_type_changed()
	check("Tạo đồ: liệt kê 30 Ấn", popup._gold_item.item_count == 30)
	popup._on_create(true)
	check("Tạo đồ: tạo + mặc Ấn", p.equipment.get(Equipment.Part.SIGNET) != null)
	popup.queue_free()

func _test_creator_groups() -> void:
	var p := PlayerProfile.new()
	p.level = 150
	var popup := ItemCreatorPopup.open(self, p, Callable())
	await get_tree().process_frame
	check("Test đồ: có nhóm Ấn + Trang sức", popup._quality.get_item_text(ItemCreatorPopup.Quality.SIGNET) == "Ấn"
			and popup._quality.get_item_text(ItemCreatorPopup.Quality.SHIPIN) == "Trang sức")
	popup._quality.select(ItemCreatorPopup.Quality.SIGNET)
	popup._on_quality_changed()
	check("Nhóm Ấn: 30 món ở dòng Loại", popup._type.item_count == 30)
	popup._type.select(29)
	popup._on_type_changed()
	check("Nhóm Ấn: xem trước Ngũ Hành Ấn cấp 10", popup._preview != null and popup._preview.get_display_name() == "Ngũ Hành Ấn cấp 10")
	popup._on_create(true)
	check("Nhóm Ấn: tạo + mặc", p.equipment.get(Equipment.Part.SIGNET) != null)
	popup._quality.select(ItemCreatorPopup.Quality.SHIPIN)
	popup._on_quality_changed()
	check("Nhóm Trang sức: 39 món, nhãn có chỉ số (%s)" % popup._type.get_item_text(0),
			popup._type.item_count == 39 and popup._type.get_item_text(0) == "Trường sinh (520)")
	popup._on_create(true)
	check("Nhóm Trang sức: tạo + mặc", p.equipment.get(Equipment.Part.SHIPIN) != null)
	var before := p.inventory.size()
	popup._on_quick_add_signets()
	check("Nhận nhanh Ấn & Trang sức: +%d món" % (p.inventory.size() - before), p.inventory.size() - before == ItemGenerator.signet_shipin_test_items().size())
	popup.queue_free()

func _test_gm_give() -> void:
	var p := PlayerProfile.new()
	var items := ItemGenerator.signet_shipin_test_items()
	var signets := items.filter(func(it: ItemInstance) -> bool: return it.get_detail() == ItemDatabase.Detail.SIGNET)
	check("Bộ test: 3 Ấn cấp 10 + %d Trang sức khác tên" % (items.size() - signets.size()), signets.size() == 3 and items.size() > 10)
	var n := GmManager.give_signet_shipin_set(p)
	check("GM: cấp bộ Ấn + Trang sức vào hành trang (%d món)" % n, n == items.size() and p.inventory.size() == n)

func check(name: String, ok: bool) -> void:
	if ok:
		_passes += 1
		print("PASS ", name)
	else:
		_fails += 1
		print("FAIL ", name)
