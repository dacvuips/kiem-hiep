extends RefCounted
class_name ItemGenerator
## Sinh trang bị — NGUYÊN VĂN KItemGenerator::Gen_Equipment + Gen_MagicAttrib gốc VLTK:
##   1. Đồ gốc theo (loại chi tiết, loại cụ thể, cấp 1-10); thuộc tính gốc roll trong [min, max].
##   2. Mỗi dòng magic i có 1 "cấp magic" (magic_levels[i], 0 = dừng). Dòng chẵn = TIỀN TỐ, lẻ = HẬU TỐ.
##      Ứng viên = thuộc tính đúng tiền/hậu tố, có tỷ lệ rơi cho loại đồ này, ngũ hành khớp món đồ (-1 =
##      mọi hệ), CẤP thuộc tính <= cấp magic của dòng, chưa trùng loại với dòng trước.
##   3. Ngưỡng = ngẫu_nhiên(0..99) / (1 + may_mắn × 20 / 100) — chỉ giữ ứng viên có tỷ lệ rơi > ngưỡng;
##      chọn ngẫu nhiên 1, giá trị 3 tham số ngẫu nhiên trong khoảng.
## Dùng RandomNumberGenerator với seed riêng -> cùng seed + tham số ra cùng món đồ (server/client khớp).

static func generate(detail: int, particular: int, level: int, series: int, magic_levels: Array,
		luck: int = 0, gen_seed: int = -1) -> ItemInstance:
	var base_index := ItemDatabase.find_base(detail, particular, clampi(level, 1, 10))
	if base_index < 0:
		return null
	var rng := RandomNumberGenerator.new()
	rng.seed = gen_seed if gen_seed >= 0 else randi()
	var item := ItemInstance.new()
	item.base_index = base_index
	item.series = series
	item.gen_seed = rng.seed
	item.luck = luck
	for entry in item.get_base().get("base", []):
		item.base_values.append([entry[0], rng.randi_range(int(entry[1]), int(entry[2]))])
	item.durability = item.get_max_durability()
	item.magic = _gen_magic(detail, series, magic_levels, luck, rng)
	return item

static func _gen_magic(detail: int, series: int, magic_levels: Array, luck: int, rng: RandomNumberGenerator) -> Array:
	var lines := []
	var used_kinds := {}
	for i in mini(magic_levels.size(), ItemInstance.MAX_MAGIC):
		var magic_level := int(magic_levels[i])
		if magic_level <= 0:
			break
		var want_prefix := 1 if i % 2 == 0 else 0
		var decide := int(rng.randi_range(0, 99) / (1.0 + luck * 20.0 / 100.0))
		var candidates := []
		for rec in ItemDatabase.get_magic_records():
			if int(rec["prefix"]) != want_prefix or used_kinds.has(rec["attrib"]):
				continue
			var rec_series := int(rec["series"])
			if rec_series != -1 and rec_series != series:
				continue
			if int(rec["level"]) > magic_level:
				continue
			var drop: Array = rec["drop"]
			var drop_idx: int = detail if detail < drop.size() else (ItemDatabase.Detail.PENDANT if detail == ItemDatabase.Detail.MASK else ItemDatabase.Detail.ARMOR)
			if int(drop[drop_idx]) <= decide:
				continue
			candidates.append(rec)
		if candidates.is_empty():
			break
		var pick: Dictionary = candidates[rng.randi_range(0, candidates.size() - 1)]
		used_kinds[pick["attrib"]] = true
		var ranges: Array = pick["range"]
		var value := []
		for k in 3:
			value.append(rng.randi_range(int(ranges[k][0]), int(ranges[k][1])))
		lines.append({"attrib": pick["attrib"], "value": value, "name": pick["name"], "prefix": want_prefix == 1})
	return lines

## Sinh đồ HOÀNG KIM — KItemGenerator::Gen_GoldEquipment gốc: thuộc tính gốc + 6 dòng cố định (DefMagic) +
## 2 dòng mở rộng (ExpandMagic); mỗi dòng = min + (max - min) × độ_hoàn_mỹ / 10 (nGeneratorLevel/
## MAX_ITEM_LUCK). Ngũ hành cố định theo bảng hoàng kim.
static func generate_gold(gold_index: int, perfection: int = 10, gen_seed: int = -1) -> ItemInstance:
	var record := ItemDatabase.get_gold(gold_index)
	if record.is_empty():
		return null
	var rng := RandomNumberGenerator.new()
	rng.seed = gen_seed if gen_seed >= 0 else randi()
	var lv := clampi(perfection, 0, 10)
	var item := ItemInstance.new()
	item.gold_index = gold_index
	item.series = clampi(int(record["series"]), 0, 4)
	item.gen_seed = rng.seed
	item.luck = lv
	for entry in record["base"]:
		item.base_values.append([entry[0], rng.randi_range(int(entry[1]), int(entry[2]))])
	item.durability = item.get_max_durability()
	var lines: Array = record["magic"]
	for i in lines.size():
		var line = lines[i]
		if line == null:
			## Giữ chỗ trống để dòng sau không lệch chẵn/lẻ (tiền tố/ẩn) — gốc cũng giữ vị trí.
			if i < ItemInstance.MAX_MAGIC:
				item.magic.append({"attrib": "", "value": [0, 0, 0], "name": "", "prefix": i % 2 == 0})
			continue
		var value := []
		for k in 3:
			var lo := int(line["range"][k][0])
			var hi := int(line["range"][k][1])
			value.append(lo + (hi - lo) * lv / 10)
		var entry := {"attrib": line["attrib"], "value": value, "name": line["name"], "prefix": i % 2 == 0}
		if i < ItemInstance.MAX_MAGIC:
			item.magic.append(entry)
		else:
			item.expand_magic.append(entry)
	return item

## Bộ đồ TEST Ấn + Trang sức (nút GM / Test đồ): 3 Ấn cấp 10 (Cường hóa, Nhược hóa, Ngũ Hành) + mỗi loại Trang sức
## 1 món (bản đầu tiên theo tên, chỉ số tối đa). Dùng chung cho GmManager và ItemCreatorPopup.
static func signet_shipin_test_items() -> Array[ItemInstance]:
	var out: Array[ItemInstance] = []
	for i in ItemDatabase.find_gold(ItemDatabase.Detail.SIGNET, -2, -1):
		var g := ItemDatabase.get_gold(i)
		if int(g.get("level", 0)) == 10:
			out.append(generate_gold(i, 10))
	var seen := {}
	for i in ItemDatabase.find_gold(ItemDatabase.Detail.SHIPIN, -2, -1):
		var n := str(ItemDatabase.get_gold(i).get("name", ""))
		if not seen.has(n):
			seen[n] = true
			out.append(generate_gold(i, 10))
	return out

## Sinh đồ HOÀNG KIM giữ nguyên đúng các dòng gốc (1–6 dòng magic + dòng mở rộng nếu có)
## nhưng mỗi dòng đều được roll chỉ số ngẫu nhiên độc lập trong khoảng [min, max].
static func generate_gold_random(gold_index: int, gen_seed: int = -1) -> ItemInstance:
	var item := generate_gold(gold_index, 10, gen_seed)
	if item == null:
		return null
	var record := ItemDatabase.get_gold(gold_index)
	var rng := RandomNumberGenerator.new()
	rng.seed = item.gen_seed

	var lines: Array = record.get("magic", [])
	var expand_idx := 0
	for i in lines.size():
		var line = lines[i]
		if line == null:
			continue
		var value := []
		for k in 3:
			var lo := int(line["range"][k][0])
			var hi := int(line["range"][k][1])
			value.append(rng.randi_range(mini(lo, hi), maxi(lo, hi)))
		if i < ItemInstance.MAX_MAGIC:
			item.magic[i]["value"] = value
		elif expand_idx < item.expand_magic.size():
			item.expand_magic[expand_idx]["value"] = value
			expand_idx += 1
	return item

## Vật phẩm KHÔNG phải trang bị (AddItem(genre, detail, particular, cấp, hệ) gốc): `misc_id` trong misc_items.json,
## `level` = cấp vật phẩm (0 = theo bảng), `series` = hệ (chỉ món có hệ: Sát Thủ lệnh/giản, Nguyên thạch), `amount` =
## số lượng chồng — tối đa cột Stack gốc (0/1 = không chồng được). null nếu mã không có.
static func generate_misc(misc_id: String, level: int = 0, series: int = 0, amount: int = 1) -> ItemInstance:
	var record := ItemDatabase.get_misc(misc_id)
	if record.is_empty():
		return null
	var item := ItemInstance.new()
	item.misc_id = misc_id
	item.item_level = level
	item.series = clampi(series, 0, 4)
	if misc_id == "6_1_438":
		item.count = 2000 if amount <= 1 else clampi(amount, 1, 2000)
	else:
		item.count = clampi(amount, 1, maxi(int(record.get("stack", 0)), 1))
	return item

## Đồ ngẫu nhiên cho nút TEST / rơi đồ thử: loại + loại cụ thể ngẫu nhiên, cấp đồ theo cấp nhân vật
## (cấp 10 nhân vật = đồ cấp 1, tối đa cấp 10), ngũ hành ngẫu nhiên, 0-6 dòng magic cùng cấp đồ.
static func random_equipment(character_level: int, luck: int = 0) -> ItemInstance:
	var valid_details := []
	for d in ItemDatabase.Detail.values():
		if not ItemDatabase.get_particulars(d).is_empty():
			valid_details.append(d)
	if valid_details.is_empty():
		return null
	var detail: int = valid_details[randi_range(0, valid_details.size() - 1)]
	var particulars := ItemDatabase.get_particulars(detail)
	var particular: int = particulars[randi_range(0, particulars.size() - 1)]
	var available_levels := ItemDatabase.get_levels(detail, particular)
	if available_levels.is_empty():
		return null
	var wanted_level := clampi(ceili(character_level / 10.0), 1, 10)
	var level: int = available_levels[0]
	for lv in available_levels:
		if lv <= wanted_level:
			level = lv
	var magic_levels := []
	for i in randi_range(0, ItemInstance.MAX_MAGIC):
		magic_levels.append(level)
	return generate(detail, particular, level, randi_range(0, 4), magic_levels, luck)
