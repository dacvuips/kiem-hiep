extends Node
## Phi phong hiện trên nhân vật (lớp 16 gốc, KNpcRes::SetArmor): món -> mã hình theo cấp, lớp có hình + có thứ tự vẽ,
## đi qua mạng (NetProto v9), server tính đúng cho người khác thấy.  godot --headless --path . res://tests/mantle_look_tests.tscn

var _passes := 0
var _fails := 0

func _ready() -> void:
	print("\n--- TEST PHI PHONG TRÊN NHÂN VẬT ---")
	for gender in ["male", "female"]:
		_test_gender(gender)
	_test_proto()
	_test_server_look()
	_test_press_data()
	_test_press()
	await _test_item_creator()
	_test_gold_mantles()
	_test_new_over_old()
	await _test_creator_gold_mantle()
	print("RESULT %d/%d" % [_passes, _passes + _fails])
	get_tree().quit(0 if _fails == 0 else 1)

func _test_gender(gender: String) -> void:
	var data := AvatarData.get_for(gender)
	check("%s: có lớp phi phong số 16" % gender, int(data.data.get("layer_ids", {}).get("mantle", -1)) == 16)
	var seen := {}
	for lv in range(1, 8):
		var res := data.res_for_mantle(lv)
		check("%s: phi phong cấp %d có hình" % [gender, lv], res >= 0)
		seen[res] = true
	check("%s: 7 cấp là 7 mẫu khác nhau" % gender, seen.size() == 7)
	check("%s: cấp quá cao lùi về cấp 7" % gender, data.res_for_mantle(9) == data.res_for_mantle(7))
	check("%s: không có cấp -> không vẽ" % gender, data.res_for_mantle(0) == -1)

	var equipped := {}
	check("%s: chưa khoác -> mantle -1" % gender, int(Equipment.get_appearance(equipped, gender, false).get("mantle", 0)) == -1)
	var mantle := ItemGenerator.generate(ItemDatabase.Detail.MANTLE, 0, 5, 0, [])
	check("%s: tạo được phi phong cấp 5" % gender, mantle != null)
	if mantle == null:
		return
	equipped[Equipment.Part.MANTLE] = mantle
	var look := Equipment.get_appearance(equipped, gender, false)
	check("%s: ngoại hình có mã phi phong cấp 5" % gender, int(look.get("mantle", -1)) == data.res_for_mantle(5))

	var av := CharacterAvatar.new()
	av.gender = gender
	add_child(av)
	av.set_appearance(look["helm"], look["armor"], look["weapon"], -1, int(look["mantle"]))
	for action in ["stand", "run", "attack", "cast", "sit", "jump"]:
		av.play(action)
		var layer: Sprite2D = av._layers.get(16)
		check("%s: lớp phi phong hiện khi %s" % [gender, action], layer != null and layer.visible and layer.texture != null)
	for d in 8:
		av.set_direction8(d)
		var order := data.get_draw_order(av._vltk_action, d, 0)
		check("%s: hướng %d có thứ tự vẽ cho phi phong" % [gender, d], order.has(16.0) or order.has(16))
	## Cưỡi ngựa: vẫn khoác phi phong (gốc vẽ lớp 16 cả khi cưỡi).
	var horse_res: int = data.data.get("exported", {}).get("horse", [-1])[0]
	av.set_appearance(look["helm"], look["armor"], look["weapon"], horse_res, int(look["mantle"]))
	av.play("stand")
	check("%s: cưỡi ngựa vẫn có phi phong" % gender, av._layers[16].visible)
	av.set_appearance(look["helm"], look["armor"], look["weapon"], -1, -1)
	check("%s: tháo phi phong -> ẩn lớp" % gender, not av._layers[16].visible)
	av.queue_free()

func _test_proto() -> void:
	var b := StreamPeerBuffer.new()
	NetProto.put_look(b, {"gender": 1, "helm": 3, "armor": 4, "weapon": 5, "horse": -1, "mantle": 9, "aura_state": 7})
	b.seek(0)
	var got := NetProto.get_look(b)
	check("NetProto: phi phong qua mạng", int(got.get("mantle", -1)) == 9)
	check("NetProto: các mã khác vẫn đúng", int(got["helm"]) == 3 and int(got["horse"]) == -1 and int(got["aura_state"]) == 7)
	check("NetProto: đọc hết gói", b.get_available_bytes() == 0)
	var b2 := StreamPeerBuffer.new()
	NetProto.put_look(b2, {"helm": 1})
	b2.seek(0)
	check("NetProto: thiếu phi phong -> -1", int(NetProto.get_look(b2).get("mantle", 0)) == -1)

func _test_server_look() -> void:
	var p := PlayerProfile.new()
	p.equipment[Equipment.Part.MANTLE] = ItemGenerator.generate(ItemDatabase.Detail.MANTLE, 0, 7, p.get_element(), [])
	var gender := "female" if p.gender == PlayerProfile.Gender.FEMALE else "male"
	var look := GameServer.look_from_profile(p.to_dict())
	check("Server tính ngoại hình có phi phong cấp 7", int(look.get("mantle", -1)) == AvatarData.get_for(gender).res_for_mantle(7))

## Áo mã 14..27 phải là bản sao đúng của 0..13 (cùng chỉ số gốc) — ép chỉ đổi mã loại nên dòng gốc phải khớp.
func _test_press_data() -> void:
	var missing := 0
	var differ := 0
	for p in range(0, MantlePress.MAX_PLAIN_PARTICULAR + 1):
		for lv in ItemDatabase.get_levels(ItemDatabase.Detail.ARMOR, p):
			var a := ItemDatabase.find_base(ItemDatabase.Detail.ARMOR, p, int(lv))
			var b := ItemDatabase.find_base(ItemDatabase.Detail.ARMOR, p + MantlePress.CAPE_OFFSET, int(lv))
			if b < 0:
				missing += 1
				continue
			var ba := ItemDatabase.get_base(a)
			var bb := ItemDatabase.get_base(b)
			if ba.get("base") != bb.get("base") or ba.get("require") != bb.get("require") or ba.get("series") != bb.get("series") \
					or str(bb.get("name")) != str(ba.get("name")) + " (có phi phong)":
				differ += 1
	check("Mọi áo thường đều có bản phi phong (+14)", missing == 0)
	check("Bản phi phong cùng chỉ số gốc/yêu cầu, tên thêm (có phi phong)", differ == 0)

func _test_press() -> void:
	var p := PlayerProfile.new()
	## Phi Phong gốc không chồng (stack 0) -> 2 món riêng.
	var cape := ItemGenerator.generate_misc(MantlePress.ITEM_ID)
	var cape2 := ItemGenerator.generate_misc(MantlePress.ITEM_ID)
	check("Tạo được vật phẩm Phi Phong", cape != null and cape2 != null and MantlePress.is_item(cape))
	if cape == null or cape2 == null:
		return
	cape.ensure_uid()
	cape2.ensure_uid()
	p.inventory.append(cape)
	p.inventory.append(cape2)
	check("Phi Phong dùng được, nút [Khoác Lên Áo]", ItemConsumer.is_usable(cape) and ItemConsumer.get_action_label(cape) == "Khoác Lên Áo")

	var r := MantlePress.apply(p, cape.uid)
	check("Chưa mặc áo -> không ép, không mất Phi Phong", not r["ok"] and p.inventory.has(cape))

	var armor := ItemGenerator.generate(ItemDatabase.Detail.ARMOR, 3, 9, 1, [6, 6, 6])
	armor.ensure_uid()
	armor.durability = 17
	p.equipment[Equipment.Part.BODY] = armor
	var before := armor.to_dict() if armor.has_method("to_dict") else {}
	var uid := armor.uid
	var magic := armor.magic.duplicate(true)
	var base_values := armor.base_values.duplicate(true)
	var plain_res := int(Equipment.get_appearance(p.equipment, "male", false)["armor"])

	r = ItemConsumer.use_item(p, cape)
	check("Dùng Phi Phong (offline) thành công", r.get("ok", false))
	var now: ItemInstance = p.equipment.get(Equipment.Part.BODY)
	check("Vẫn là chính chiếc áo (cùng uid)", now == armor and now.uid == uid)
	check("Mã loại áo + 14", int(now.get_base()["particular"]) == 17 and int(now.get_base()["level"]) == 9)
	check("Giữ dòng thuộc tính, chỉ số gốc, độ bền", now.magic == magic and now.base_values == base_values and now.durability == 17)
	check("Tên áo có (có phi phong)", now.get_display_name().contains("(có phi phong)"))
	check("Mất đúng 1 Phi Phong", not p.inventory.has(cape) and p.inventory.has(cape2))
	check("Áo đã có phi phong -> has_cape", MantlePress.has_cape(now))
	for g in ["male", "female"]:
		var res := int(Equipment.get_appearance(p.equipment, g, false)["armor"])
		check("%s: hình áo chuyển sang hàng có phi phong (21..41)" % g, res >= 21 and res <= 41 and res != plain_res)
	## Có lớp vai (phi phong) lúc cưỡi ngựa.
	var data := AvatarData.get_for("male")
	var res_m := int(Equipment.get_appearance(p.equipment, "male", false)["armor"])
	var ride: Dictionary = data.get_action_set(data.default_res("weapon"), true)
	check("Cưỡi ngựa có hình phi phong (lớp vai)", data.get_sprite_key("shoulder", res_m, str(ride.get("stand", ""))) != "")

	r = MantlePress.apply(p, cape2.uid)
	check("Ép lần 2 -> 'đã có phi phong', không mất Phi Phong", not r["ok"] and str(r["message"]).contains("đã có phi phong") and p.inventory.has(cape2))

	var back := PlayerProfile.from_dict(p.to_dict())
	var saved: ItemInstance = back.equipment.get(Equipment.Part.BODY)
	check("Lưu/đọc giữ áo có phi phong", saved != null and int(saved.get_base()["particular"]) == 17)
	var look := GameServer.look_from_profile(p.to_dict())
	check("Server tính ngoại hình áo có phi phong", int(look["armor"]) >= 21 and int(look["armor"]) <= 41)

	## Đồ tím vẫn ép được; hoàng kim thì không.
	var purple := ItemGenerator.generate(ItemDatabase.Detail.ARMOR, 0, 5, 1, [])
	purple.quality = ItemInstance.QUALITY_PURPLE
	p.equipment[Equipment.Part.BODY] = purple
	check("Áo tím ép được", MantlePress.block_reason(p) == "")
	var gold := ItemInstance.new()
	gold.gold_index = 0
	p.equipment[Equipment.Part.BODY] = gold
	check("Áo hoàng kim không ép được", MantlePress.block_reason(p) != "")

	## Phi Phong cuối cùng: dùng xong thì mất khỏi túi.
	p.equipment[Equipment.Part.BODY] = purple
	r = MantlePress.apply(p, cape2.uid)
	check("Dùng nốt Phi Phong cuối -> mất khỏi hành trang", r["ok"] and not p.inventory.has(cape2))
	check("Uid không phải Phi Phong -> từ chối", not MantlePress.apply(p, purple.ensure_uid())["ok"])

## Màn Tạo đồ (TEST): nhóm "Phi phong cũ (ép vào áo)" tạo đúng vật phẩm 6-1-15, dùng được ngay để ép áo.
func _test_item_creator() -> void:
	var p := PlayerProfile.new()
	var popup := ItemCreatorPopup.open(self, p, Callable())
	await get_tree().process_frame
	var q: OptionButton = popup._quality
	check("Tạo đồ: có nhóm Phi phong cũ", q.get_item_text(ItemCreatorPopup.Quality.OLD_MANTLE) == "Phi phong cũ (ép vào áo)")
	q.select(ItemCreatorPopup.Quality.OLD_MANTLE)
	popup._on_quality_changed()
	check("Tạo đồ: xem trước là Phi Phong", popup._preview != null and MantlePress.is_item(popup._preview))
	check("Tạo đồ: danh sách loại có Phi Phong", popup._type.item_count == 1 and popup._type.get_item_text(0) == "Phi Phong")
	popup._amount.select(1)  ## 5 món
	popup._on_create(false)
	var capes := p.inventory.filter(func(it: ItemInstance) -> bool: return MantlePress.is_item(it))
	check("Tạo đồ: thêm 5 Phi Phong vào hành trang (mỗi món 1 ô)", capes.size() == 5)
	## Mặc áo thường rồi dùng Phi Phong vừa tạo.
	p.equipment[Equipment.Part.BODY] = ItemGenerator.generate(ItemDatabase.Detail.ARMOR, 0, 8, 1, [])
	var r := ItemConsumer.use_item(p, capes[0])
	check("Tạo đồ: Phi Phong vừa tạo ép được áo cấp 8 (đỏ rồng)", r.get("ok", false) and MantlePress.has_cape(p.equipment[Equipment.Part.BODY]))
	popup.queue_free()

func _gold_mantles() -> Array[int]:
	var out: Array[int] = []
	for i in ItemDatabase.get_gold_count():
		if int(ItemDatabase.get_gold(i).get("detail", -1)) == ItemDatabase.Detail.MANTLE:
			out.append(i)
	return out

## 26 phi phong hoàng kim bản 15 phái: dữ liệu, hình theo GoldEquipRes, chỉ số cộng vào nhân vật.
func _test_gold_mantles() -> void:
	var idx := _gold_mantles()
	check("Có 26 phi phong hoàng kim", idx.size() == 26)
	if idx.is_empty():
		return
	var bad_attrib := 0
	var with_skill := 0
	for i in idx:
		var g := ItemDatabase.get_gold(i)
		for b in g["base"]:
			if not str(b[0]) in ["lifemax_yan_v", "lifemax_yan_p", "manamax_yan_v", "manamax_yan_p", "skill_enhance", "enhancehit_rate"]:
				bad_attrib += 1
		if (g["magic"] as Array).size() > 0:
			bad_attrib += 1
		if g.get("mantle_skill") != null:
			with_skill += 1
	check("Chỉ số gốc đúng bảng 15 phái, không có dòng magic nhầm", bad_attrib == 0)
	check("24 món kèm kỹ năng (từ Phá Quân)", with_skill == 24)
	## Hình: Lăng Vân -> hàng 0, Cao Cấp Vô Cực -> hàng 10 (GoldEquipRes - 2), cả nam lẫn nữ đều có hình.
	var first := ItemGenerator.generate_gold(idx[0], 10)
	var last := ItemGenerator.generate_gold(idx[idx.size() - 1], 10)
	check("Tên phi phong hoàng kim không kèm hệ", first.get_display_name() == "Phi phong Lăng Vân")
	for g in ["male", "female"]:
		var data := AvatarData.get_for(g)
		check("%s: Lăng Vân dùng mẫu 01 (hàng 0)" % g, int(Equipment.get_appearance({Equipment.Part.MANTLE: first}, g, false)["mantle"]) == 0)
		check("%s: Cao Cấp Vô Cực dùng mẫu cuối (hàng 10)" % g, int(Equipment.get_appearance({Equipment.Part.MANTLE: last}, g, false)["mantle"]) == 10)
		var rows := {}
		for i in idx:
			var r := int(Equipment.get_appearance({Equipment.Part.MANTLE: ItemGenerator.generate_gold(i, 10)}, g, false)["mantle"])
			rows[r] = true
			if data.get_sprite_key("mantle", r, "FreeRun") == "" and data.get_sprite_key("mantle", r, "MeleeWRun") == "":
				rows[-100] = true
		check("%s: 26 món dùng đủ 11 mẫu, mẫu nào cũng có hình" % g, rows.size() == 11 and not rows.has(-100))
	## Chỉ số: đeo Lăng Vân -> +484 sinh lực +3%, +360 nội lực +3%.
	var p := PlayerProfile.new()
	var before := p.get_combat_stats()
	var hp0 := before.max_hp
	var mp0 := before.max_mana
	var base_hp := before.base_max_hp
	var base_mp := before.base_max_mana
	p.equipment[Equipment.Part.MANTLE] = first
	var after := p.get_combat_stats()
	check("Đeo Lăng Vân: Sinh lực +484 +3%%", after.max_hp == hp0 + 484 + base_hp * 3 / 100)
	check("Đeo Lăng Vân: Nội lực +360 +3%%", after.max_mana == mp0 + 360 + base_mp * 3 / 100)
	check("Đeo Lăng Vân: Tăng kỹ năng tấn công +7%%", after.skill_enhance_p == before.skill_enhance_p + 7)
	check("Yêu cầu Tài Phú chưa có hệ thống -> vẫn mặc được", Equipment.get_unmet_requirements(first, p).is_empty())

## Áo đã ép phi phong cũ + đeo phi phong mới: cưỡi ngựa chỉ hiện phi phong mới (ẩn lớp vai = phi phong cũ).
func _test_new_over_old() -> void:
	var idx := _gold_mantles()
	if idx.is_empty():
		return
	var data := AvatarData.get_for("male")
	var equipped := {Equipment.Part.BODY: ItemGenerator.generate(ItemDatabase.Detail.ARMOR, 14, 8, 1, [])}
	var look := Equipment.get_appearance(equipped, "male", false)
	check("Áo phi phong cũ nằm trong ride_cape_armor", data.is_ride_cape_armor(int(look["armor"])))
	check("Áo thường KHÔNG nằm trong ride_cape_armor", not data.is_ride_cape_armor(0))
	var horse: int = data.data["exported"]["horse"][0]
	var av := CharacterAvatar.new()
	add_child(av)
	av.set_appearance(look["helm"], look["armor"], look["weapon"], horse, -1)
	av.play("stand")
	check("Chỉ phi phong cũ: cưỡi ngựa thấy lớp vai (phi phong cũ)", av._layers[4].visible and not av._layers[16].visible)
	equipped[Equipment.Part.MANTLE] = ItemGenerator.generate_gold(idx[5], 10)
	look = Equipment.get_appearance(equipped, "male", false)
	av.set_appearance(look["helm"], look["armor"], look["weapon"], horse, int(look["mantle"]))
	av.play("stand")
	check("Cả hai: chỉ hiện phi phong mới (lớp 16), ẩn phi phong cũ", av._layers[16].visible and not av._layers[4].visible)
	av.set_appearance(look["helm"], look["armor"], look["weapon"], -1, int(look["mantle"]))
	av.play("stand")
	check("Đi bộ: phi phong mới vẫn hiện", av._layers[16].visible)
	## Áo thời trang có lớp vai thật (không phải phi phong) thì không bị ẩn.
	var fashion := -1
	for r in data.data["sprites"]["shoulder"]:
		if not data.is_ride_cape_armor(int(r)):
			fashion = int(r)
			break
	if fashion >= 0:
		av.set_appearance(look["helm"], fashion, look["weapon"], -1, int(look["mantle"]))
		av.play("stand")
		check("Áo có vai thật + phi phong mới: vẫn giữ lớp vai", av._layers[4].visible)
	av.queue_free()

func _test_creator_gold_mantle() -> void:
	var p := PlayerProfile.new()
	var popup := ItemCreatorPopup.open(self, p, Callable())
	await get_tree().process_frame
	popup._quality.select(ItemCreatorPopup.Quality.MANTLE)
	popup._on_quality_changed()
	var hk := -1
	for i in popup._type.item_count:
		if popup._type.get_item_text(i).begins_with("[HK] Phi phong Ngự Phong"):
			hk = i
			break
	check("Tạo đồ: nhóm Phi phong có 7 món cũ + 26 hoàng kim", popup._type.item_count == 33 and hk >= 7)
	popup._type.select(hk)
	popup._on_type_changed()
	popup._on_create(true)
	var worn: ItemInstance = p.equipment.get(Equipment.Part.MANTLE)
	check("Tạo đồ: tạo + mặc Ngự Phong hoàng kim", worn != null and worn.is_gold() and worn.get_display_name().begins_with("Phi phong Ngự Phong"))
	popup._type.select(0)
	popup._on_type_changed()
	check("Tạo đồ: món cũ cấp 1 vẫn tạo được", popup._preview != null and not popup._preview.is_gold() and popup._preview.get_level() == 1)
	popup.queue_free()

func check(name: String, ok: bool) -> void:
	if ok:
		_passes += 1
		print("PASS ", name)
	else:
		_fails += 1
		print("FAIL ", name)
