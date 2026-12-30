extends RefCounted
class_name ItemDatabase
## Dữ liệu trang bị VLTK gốc (data/items/*.json, sinh bởi tools/import_vltk_items.py) — nạp 1 lần, dùng
## chung (chỉ đọc). Xem docs/vltk_equipment_reference.md.

const EQUIPMENT_PATH := "res://data/items/equipment.json"
const MAGIC_PATH := "res://data/items/magic_attribs.json"
const GOLD_PATH := "res://data/items/gold_equipment.json"
const PLATINA_PATH := "res://data/items/platina_equipment.json"
const DESC_PATH := "res://data/items/magic_desc.json"

## EQUIPDETAILTYPE gốc — đồng thời là chỉ số cột tỷ lệ rơi (nType) trong magicattrib.txt.
## 13 ẤN (equip_signet gốc, Hoàng Kim Ấn / Ngũ Hành Ấn) và 14 TRANG SỨC (equip_shipin) — chỉ có đồ hoàng kim.
enum Detail { MELEE, RANGE, ARMOR, RING, AMULET, BOOT, BELT, HELM, CUFF, PENDANT, HORSE, MASK, MANTLE, SIGNET, SHIPIN }
const DETAIL_NAMES := {
	Detail.MELEE: "Vũ khí", Detail.RANGE: "Ám khí", Detail.ARMOR: "Áo", Detail.RING: "Nhẫn",
	Detail.AMULET: "Dây chuyền", Detail.BOOT: "Giày", Detail.BELT: "Thắt lưng", Detail.HELM: "Mũ",
	Detail.CUFF: "Bao tay", Detail.PENDANT: "Ngọc bội", Detail.HORSE: "Ngựa", Detail.MASK: "Mặt nạ",
	Detail.MANTLE: "Phi phong", Detail.SIGNET: "Ấn", Detail.SHIPIN: "Trang sức",
}
## Tên loại cụ thể của vũ khí (ParticularType gốc) — loại khác dùng tên món cấp thấp nhất làm nhãn.
const WEAPON_PARTICULAR_NAMES := {
	Detail.MELEE: {0: "Kiếm", 1: "Đao", 2: "Côn (bổng)", 3: "Thương", 4: "Chùy", 5: "Song đao", 6: "Triền thủ",
		7: "Đao thuẫn", 8: "Thuẫn đao"},
	## 3 Cầm (Tiêu Dao), 4 Cung (Dương Gia) — bản 15 phái.
	Detail.RANGE: {0: "Phi tiêu", 1: "Phi đao", 2: "Tụ tiễn", 3: "Cầm", 4: "Cung"},
}

static var _equipment: Array = []
static var _magic: Array = []
static var _gold: Array = []
static var _platina: Dictionary = {}
static var _desc: Dictionary = {}
static var _magic_ranges: Dictionary = {}
## Bộ hoàng kim (Group) -> chỉ số các món trong bộ.
static var _gold_groups: Dictionary = {}
static var _sect_gold_indices: Array[int] = []
static var _horse_base_indices: Array[int] = []
## detail -> particular -> level -> chỉ số trong _equipment
static var _index: Dictionary = {}

static func _ensure_loaded() -> void:
	if not _equipment.is_empty():
		return
	_equipment = _load_json(EQUIPMENT_PATH)
	_magic = _load_json(MAGIC_PATH)
	for i in _equipment.size():
		var e: Dictionary = _equipment[i]
		if int(e.get("detail", -1)) == Detail.HORSE:
			_horse_base_indices.append(i)
		var by_particular: Dictionary = _index.get_or_add(int(e["detail"]), {})
		var by_level: Dictionary = by_particular.get_or_add(int(e["particular"]), {})
		if not by_level.has(int(e["level"])):
			by_level[int(e["level"])] = i

## Hoàng kim (~5MB) chỉ nạp khi thật sự cần (sinh/hiện đồ hoàng kim).
static func _ensure_gold_loaded() -> void:
	if not _gold.is_empty():
		return
	_gold = _load_json(GOLD_PATH)
	for i in _gold.size():
		var group := int(_gold[i]["group"])
		if group > 0:
			(_gold_groups.get_or_add(group, []) as Array).append(i)
		if int(_gold[i].get("menpai", -1)) >= 0:
			_sect_gold_indices.append(i)

static func get_sect_gold_indices() -> Array[int]:
	_ensure_gold_loaded()
	return _sect_gold_indices

static func get_horse_base_indices() -> Array[int]:
	_ensure_loaded()
	return _horse_base_indices

static func find_gold_by_name(gold_name: String) -> int:
	_ensure_gold_loaded()
	var clean := gold_name.strip_edges().to_lower()
	for i in _gold.size():
		if str(_gold[i].get("name", "")).to_lower() == clean:
			return i
	for i in _gold.size():
		var n := str(_gold[i].get("name", "")).to_lower()
		if clean in n or n in clean:
			return i
	return -1

static var _skill_names: Dictionary = {}
static var _remap: Dictionary = {}

## Chỉ số đồ trong save CŨ (dữ liệu trước khi nhập lại bản 15 phái) -> chỉ số hiện tại; -1 = món không còn trong
## dữ liệu mới. `table` = "base" / "gold". Bảng data/items/index_remap.json do tools/import_vltk_items.py sinh.
static func remap_index(table: String, old_index: int) -> int:
	if old_index < 0:
		return old_index
	if _remap.is_empty():
		var file := FileAccess.open("res://data/items/index_remap.json", FileAccess.READ)
		var data = JSON.parse_string(file.get_as_text()) if file else null
		_remap = data if data is Dictionary else {"_": ""}
	var arr: Array = _remap.get(table, [])
	return int(arr[old_index]) if old_index < arr.size() else -1

## Tên kỹ năng VLTK theo SkillId số (Skills.txt) — cho dòng "Kỹ năng [ <tên> ]: +N cấp".
static func get_vltk_skill_name(skill_id: int) -> String:
	if _skill_names.is_empty():
		var file := FileAccess.open("res://data/items/skill_names.json", FileAccess.READ)
		if file:
			var data = JSON.parse_string(file.get_as_text())
			_skill_names = data if data is Dictionary else {"_": ""}
	return str(_skill_names.get(str(skill_id), ""))

## Mẫu câu hiển thị thuộc tính (settings/MagicDesc.ini gốc) — "" nếu không có.
static func get_desc_template(attrib_name: String) -> String:
	if _desc.is_empty():
		var file := FileAccess.open(DESC_PATH, FileAccess.READ)
		if file:
			var data = JSON.parse_string(file.get_as_text())
			_desc = data if data is Dictionary else {"_": ""}
	return str(_desc.get(attrib_name, ""))

## Các món CÙNG BỘ hoàng kim (mỗi loại đồ 1 món, theo thứ tự ô) — để hiện danh sách bộ trong mô tả.
## Bộ TỰ DỰNG của phái mới (Group >= 674, tools/new_sects_gold_sets.py) có thể có 2 nhẫn khác tên (VD Anh Hào Bá
## Khí Ngự Quân / Trấn Sơn Chỉ Hoàn) -> giữ cả hai. Bộ gốc giữ 1 nhẫn: cùng nhóm còn lẫn bản [Định thời] /
## [Tống Kim] / [Cực phẩm] của chính nhẫn đó.
const CUSTOM_GOLD_GROUP_MIN := 674

## Các bộ hoàng kim TỰ DỰNG của phái mới (Group >= CUSTOM_GOLD_GROUP_MIN), tăng dần — cho bảng Tạo đồ (test).
static func list_custom_gold_groups() -> Array[int]:
	_ensure_gold_loaded()
	var out: Array[int] = []
	for group in _gold_groups:
		if int(group) >= CUSTOM_GOLD_GROUP_MIN:
			out.append(int(group))
	out.sort()
	return out

## Tên hiển thị 1 bộ: phần tên chung của các món (bỏ tiền tố "[TB] ") + mô tả bộ của món đầu (bỏ "(n)").
static func gold_set_label(group: int) -> String:
	var members := get_gold_set_members(group)
	if members.is_empty():
		return "Bộ %d" % group
	var common: PackedStringArray = []
	for i in members.size():
		var words := str(get_gold(members[i])["name"]).trim_prefix("[TB] ").split(" ")
		if i == 0:
			common = words
			continue
		var n := 0
		while n < mini(common.size(), words.size()) and common[n] == words[n]:
			n += 1
		common = common.slice(0, n)
	var intro := str(get_gold(members[0]).get("intro", "")).split(" (")[0]
	return "%s — %s (%d món)" % [" ".join(common), intro, members.size()]

## Nhóm đồ Hoàng Kim Môn Phái mặc định theo mã môn phái (chuẩn 15 phái VLTK) — GM cấp bộ HKMP (GmManager ở game, GmServer ở server).
static func default_gold_group_for_sect(sect_id: String) -> int:
	match sect_id:
		"shaolin", "thieu_lam": return 1    # Thiếu Lâm Mộng Long
		"tianwang", "thien_vuong_bang", "thien_vuong": return 4   # Thiên Vương Hám Thiên
		"tangmen", "duong_mon": return 12   # Đường Môn U Lung
		"wudu", "ngu_doc_giao", "ngu_doc": return 25      # Ngũ Độc U Minh
		"emei", "nga_mi": return 7       # Nga My Vô Gian
		"cuiyan", "thuy_yen_mon", "thuy_yen": return 10    # Thúy Yên Tê Hoàng
		"gaibang", "cai_bang": return 18   # Cái Bang Địch Khái
		"tianren", "thien_nhan_giao", "thien_nhan": return 22   # Thiên Nhẫn Ma Viêm
		"wudang", "vo_dang": return 29    # Võ Đang Lăng Nhược
		"kunlun", "con_lon": return 32    # Côn Lôn Sương Tinh
		"huashan", "hoa_son": return 35   # Hoa Sơn
		"xiaoyao", "tieu_dao": return 686   # Tiêu Dao cầm cực phẩm Huyền Âm (bộ 1)
		"mingjiao", "minh_giao": return 40  # Minh Giáo
		"duong_gia": return 12 # Dương Gia / Đường Môn
		"vu_hon": return 682 # Vũ Hồn thuẫn cực phẩm Trấn Nhạc (bộ 1)
		_: return 1

static func get_gold_set_members(group: int) -> Array[int]:
	_ensure_gold_loaded()
	var out: Array[int] = []
	var seen := {}
	for idx in _gold_groups.get(group, []):
		var detail := int(_gold[idx]["detail"])
		var key: Variant = detail
		if detail == Detail.RING and group >= CUSTOM_GOLD_GROUP_MIN:
			key = "ring:" + str(_gold[idx]["name"])
			if not seen.has(key) and int(seen.get("rings", 0)) >= 2:
				continue
		if seen.has(key):
			continue
		seen[key] = true
		if detail == Detail.RING:
			seen["rings"] = int(seen.get("rings", 0)) + 1
		out.append(idx)
	return out

static func _load_json(path: String) -> Array:
	if not JsonFile.exists(path):
		push_error("ItemDatabase: không mở được %s" % path)
		return []
	var data = JSON.parse_string(JsonFile.read_text(path))
	return data if data is Array else []

static func get_base(base_index: int) -> Dictionary:
	_ensure_loaded()
	return _equipment[base_index] if base_index >= 0 and base_index < _equipment.size() else {}

## Ảnh vật phẩm (icon hành trang/ô trang bị) từ cột Image gốc — assets/items/icons/<tên file>.png (kích thước gốc,
## có mipmap) và icons_small/ (đã thu nhỏ Lanczos vừa ô hành trang 48px), sinh bởi tools/import_vltk_item_icons.py.
## null nếu món không có ảnh (vài ảnh không có trong dữ liệu gốc).
const ICON_DIR := "res://assets/items/icons/"
const ICON_SMALL_DIR := "res://assets/items/icons_small/"
static var _icons: Dictionary = {}

static func get_icon(base: Dictionary, small: bool = false) -> Texture2D:
	var image: String = base.get("image", "")
	## Vật phẩm khác (misc_items.json) có sẵn tên ảnh "icon" (tên ảnh gốc chữ Hán / trùng tên đã đổi sang ASCII).
	var key: String = base.get("icon", "")
	if key.begins_with("res://"):
		if not _icons.has(key):
			_icons[key] = load(key) if ResourceLoader.exists(key) else null
		return _icons[key]
	if key == "" and image != "":
		key = image.replace("\\", "/").get_file().get_basename().to_lower()
	if key == "avatar_player" or (key == "" and int(base.get("detail", -1)) == Detail.MASK):
		key = "tongmask"
	if key == "":
		return null
	var path := (ICON_SMALL_DIR if small else ICON_DIR) + key + ".png"
	if not _icons.has(path):
		var tex: Texture2D = null
		if ResourceLoader.exists(path):
			tex = load(path)
		elif FileAccess.file_exists(path):
			var img := Image.load_from_file(ProjectSettings.globalize_path(path))
			if img and not img.is_empty():
				tex = ImageTexture.create_from_image(img)
		_icons[path] = tex
	return _icons[path]

## Kích thước món trong hành trang tính bằng Ô (rộng × cao) — cột Width/Height của bảng đồ gốc. Đồ hoàng kim không có
## cột này trong dữ liệu nhập nên lấy theo kích thước phổ biến nhất của cùng loại (loại + loại cụ thể), rồi cùng loại, rồi 1×1.
static var _kind_sizes: Dictionary = {}

static func size_of(base: Dictionary) -> Vector2i:
	var w := int(base.get("width", 0))
	var h := int(base.get("height", 0))
	if w > 0 and h > 0:
		return Vector2i(w, h)
	_ensure_loaded()
	if _kind_sizes.is_empty():
		var counts := {}
		for e in _equipment:
			var size := Vector2i(int(e.get("width", 1)), int(e.get("height", 1)))
			for key in ["%d:%d" % [int(e["detail"]), int(e["particular"])], str(int(e["detail"]))]:
				var by_size: Dictionary = counts.get_or_add(key, {})
				by_size[size] = int(by_size.get(size, 0)) + 1
		for key in counts:
			var best := Vector2i(1, 1)
			var best_count := -1
			for size in counts[key]:
				if counts[key][size] > best_count:
					best_count = counts[key][size]
					best = size
			_kind_sizes[key] = best
	var detail := int(base.get("detail", -1))
	var particular := int(base.get("particular", 0))
	var by_particular := "%d:%d" % [detail, particular]
	if _kind_sizes.has(by_particular):
		return _kind_sizes[by_particular]
	return _kind_sizes.get(str(detail), Vector2i(1, 1))

static func get_gold(gold_index: int) -> Dictionary:
	_ensure_gold_loaded()
	return _gold[gold_index] if gold_index >= 0 and gold_index < _gold.size() else {}

static func get_gold_count() -> int:
	_ensure_gold_loaded()
	return _gold.size()

## Chỉ số hoàng kim của dòng gốc `row` (cột "row" = số dòng trong goldequip.txt, AddGoldItem(0, row + 1) của script gốc). -1 nếu không có.
static func gold_index_of_row(row: int) -> int:
	_ensure_gold_loaded()
	for i in _gold.size():
		if int(_gold[i].get("row", -1)) == row:
			return i
	return -1

## ---- Dữ liệu TRANG BỊ BẠCH KIM (data/items/platina_equipment.json, tools/export_platina_data.py) ----
static func _ensure_platina_loaded() -> void:
	if not _platina.is_empty():
		return
	if JsonFile.exists(PLATINA_PATH):
		var parsed = JSON.parse_string(JsonFile.read_text(PLATINA_PATH))
		if parsed is Dictionary:
			_platina = parsed
	if _platina.is_empty():
		_platina = {"_": {}}

static func get_platina_for_gold_row(gold_row: int) -> Dictionary:
	_ensure_platina_loaded()
	var rec: Variant = _platina.get(str(gold_row))
	return rec if rec is Dictionary else {}

static func get_platina_for_gold_index(gold_index: int) -> Dictionary:
	if gold_index < 0:
		return {}
	var g := get_gold(gold_index)
	if g.is_empty():
		return {}
	return get_platina_for_gold_row(int(g.get("row", -1)))

## Tính khoảng [min, max] 3 tham số của 1 dòng thuộc tính Bạch Kim ở cấp `level` (0..10), nội suy tuyến tính giữa r0 và r10.
static func compute_platina_magic_range(m_def: Dictionary, level: int) -> Array:
	var lv := clampi(level, 0, 10)
	var r0: Array = m_def.get("r0", [[0, 0], [-1, -1], [0, 0]])
	var r10: Array = m_def.get("r10", r0)
	var out := []
	for k in 3:
		var lo0 := int(r0[k][0])
		var hi0 := int(r0[k][1])
		var lo10 := int(r10[k][0])
		var hi10 := int(r10[k][1])
		if lo0 < 0 and hi0 < 0 and lo10 < 0 and hi10 < 0:
			out.append([-1, -1])
		else:
			var lo := int(round(float(lo0) + float(lo10 - lo0) * float(lv) / 10.0))
			var hi := int(round(float(hi0) + float(hi10 - hi0) * float(lv) / 10.0))
			out.append([lo, hi])
	return out

## Tính dòng magic Bạch Kim ở cấp `level` (0..10) với tỷ lệ hoàn mỹ `ratio` (0.0..1.0 giữ từ đồ Hoàng Kim gốc).
static func compute_platina_magic_line(m_def: Dictionary, level: int, ratio: float, line_idx: int) -> Dictionary:
	var lv := clampi(level, 0, 10)
	var attr := str(m_def.get("attrib10", m_def.get("attrib", ""))) if (lv >= 10 and m_def.has("attrib10")) else str(m_def.get("attrib", ""))
	var ranges := compute_platina_magic_range(m_def, lv)
	var val := []
	var rt := clampf(ratio, 0.0, 1.0)
	for k in 3:
		var lo := int(ranges[k][0])
		var hi := int(ranges[k][1])
		if lo < 0 and hi < 0:
			val.append(-1)
		else:
			val.append(int(round(float(lo) + float(hi - lo) * rt)))
	return {"attrib": attr, "value": val, "name": attr, "prefix": line_idx % 2 == 0}

## ---- Vật phẩm KHÔNG phải trang bị (misc_items.json: thuốc, khoáng thạch, lệnh bài...) ----
## Mã "genre_detail_particular" (thuốc thêm "_cấp") — ItemInstance lưu mã này (không lưu chỉ số) để nhập lại dữ liệu không lệch.
const MISC_PATH := "res://data/items/misc_items.json"
## Thuốc Tống Kim (tools/import_vltk_songjin_potions.py): nạp chung bảng vật phẩm khác với nguồn "songjin" — giá "points" = điểm tích
## lũy Tống Kim (PlayerProfile.songjin_points), "money" = lượng; mỗi bình 1 ô; "songjin_only" = chỉ dùng trong chiến trường.
const SONGJIN_PATH := "res://data/items/songjin_potions.json"
static var _misc: Dictionary = {}

## ~2.4MB — chỉ nạp khi thật sự cần (tạo/hiện vật phẩm khác).
static func get_misc(misc_id: String) -> Dictionary:
	if _misc.is_empty():
		for m in _load_json(MISC_PATH):
			_misc[str(m["id"])] = m
		for m in _load_json(SONGJIN_PATH):
			var rec: Dictionary = (m as Dictionary).duplicate(true)
			rec["source"] = "songjin"
			rec["intro"] = str(m.get("desc", ""))
			rec["price"] = int(m.get("money", 0))
			rec["width"] = 1
			rec["height"] = 1
			_misc[str(m["id"])] = rec
		for it in TongKimLolRules.SHOP_ITEMS:
			var sid: String = str(it.get("id"))
			var effs: Array = []
			match str(it.get("type", "")):
				"speed":
					effs = [["fastwalkrun_p", 40, int(float(it.get("duration", 20.0)) * 18.0)]]
				"heal_instant":
					effs = [["heal_v", int(it.get("value", 1500)), 0]]
				"heal_hot":
					var dur: float = float(it.get("duration", 10.0))
					var val_per_tick: int = int(float(it.get("value", 3000)) / maxf(1.0, dur * 1.8))
					effs = [["lifepotion_v", val_per_tick, int(dur * 18.0)]]
				"damage_buff":
					effs = [["addphysicsdamage_p", 25, int(float(it.get("duration", 30.0)) * 18.0)]]
				"armor_buff":
					effs = [["allres_p", 25, int(float(it.get("duration", 30.0)) * 18.0)]]
			_misc[sid] = {
				"id": sid,
				"name": it.get("name", ""),
				"intro": it.get("desc", ""),
				"desc": it.get("desc", ""),
				"price": int(it.get("price", 0)),
				"icon": it.get("icon", ""),
				"source": "songjin",
				"songjin_only": true,
				"stack": 50,
				"width": 1,
				"height": 1,
				"effects": effs
			}
		var custom_ky_items: Array[Dictionary] = [
			{
				"id": "ky_datau_hoanthanh",
				"name": "Lệnh Bài Hoàn Thành Dã Tẩu",
				"intro": "Lệnh bài thần kỳ giúp lập tức hoàn thành một nhiệm vụ Dã Tẩu.",
				"icon": "wulinlingpai",
				"price": 20000,
				"stack": 100,
				"width": 1,
				"height": 1,
			},
			{
				"id": "ky_datau_huy",
				"name": "Lệnh Bài Hủy Dã Tẩu",
				"intro": "Lệnh bài cho phép hủy miễn phí 1 nhiệm vụ Dã Tẩu khi hết lượt bỏ miễn phí ngày, giữ nguyên chuỗi nhiệm vụ không bị reset về #1.",
				"icon": "xiakeling",
				"price": 10000,
				"stack": 100,
				"width": 1,
				"height": 1,
			},
			{
				"id": "ky_tui_thuoc_lac",
				"name": "Túi Thuốc Lắc",
				"intro": "Túi gấm chứa đan dược quý, hỗ trợ gia tăng thuộc tính khi giao chiến.",
				"icon": "yiyaobao",
				"price": 50000,
				"stack": 50,
				"width": 1,
				"height": 1,
			},
			{
				"id": "ky_thien_nien_tran_lo",
				"name": "Thiên Niên Trần Lộ",
				"intro": "Tiên sương ngàn năm, uống vào nâng cao công lực và tu vi.",
				"icon": "zhenlu_avd1",
				"price": 20000,
				"stack": 100,
				"width": 1,
				"height": 1,
			},
			{
				"id": "ky_tui_lenh_bai_datau",
				"name": "Túi Lệnh Bài Dã Tẩu",
				"intro": "Rương bạc chứa lệnh bài Dã Tẩu, hỗ trợ chuỗi nhiệm vụ giang hồ.",
				"icon": "item_silverbox",
				"price": 150000,
				"stack": 10,
				"width": 1,
				"height": 1,
			},
			{
				"id": "4_999_0",
				"name": "Lệnh Bài Linh Lung Tháp",
				"intro": "Lệnh bài phong ấn cổ xưa của Linh Lung Tháp. Sử dụng để báo danh khiêu chiến vượt 7 tầng ải Linh Lung Tháp tại tab Ải hoặc NPC Nhạc Xung.",
				"icon": "taskobj126",
				"price": 50000,
				"level": 110,
				"stack": 100,
				"width": 1,
				"height": 1,
				"source": "questkey"
			},
			{
				"id": "4_999_1",
				"name": "Rương Linh Lung Tháp Đoạt Khôi",
				"intro": "Bảo rương vinh danh dũng sĩ đoạt ngôi vị cao nhất Linh Lung Tháp. Mở ra nhận Đúc Thiết, Tinh Thiết Quặng, Huyền Tinh và lượng lớn kinh nghiệm giang hồ.",
				"icon": "item_goldenbox",
				"price": 200000,
				"level": 110,
				"stack": 10,
				"width": 1,
				"height": 1,
				"source": "questkey"
			},
			{
				"id": "ruong_bach_thu_son_trang",
				"name": "Rương Bách Thú Sơn Trang",
				"intro": "Bảo rương quý giá thu được khi đổi thịt thú nuôi cho Trù Thần. Mở ra nhận Trang Bị Quý, Tiên Thảo Lộ, Thủy Tinh, và tỷ lệ CỰC HIẾM rớt Tuyệt Kỹ 150, Bí Kíp 180!",
				"icon": "item_goldenbox",
				"price": 100000,
				"level": 1,
				"stack": 50,
				"width": 1,
				"height": 1,
				"source": "questkey"
			}
		]
		for c_it in custom_ky_items:
			_misc[str(c_it["id"])] = c_it
		## Hộp sự kiện năm (quái rơi trong đợt — data/events/seasonal_events.json "boxes")
		for b_it in SeasonalEvents.box_records():
			_misc[str(b_it["id"])] = b_it
		## Nguyên liệu sự kiện năm: cho chồng (nhiều món gốc stack 0 = không chồng)
		var ev_stack := SeasonalEvents.event_stack()
		for s_id in SeasonalEvents.stack_items():
			if _misc.has(s_id):
				_misc[s_id]["stack"] = maxi(int(_misc[s_id].get("stack", 0)), ev_stack)
		## Đại Thành Bí Kíp của màn Lộn Xộn (LonXonRules.BOOK_IDS) — mỗi cuốn +1 cấp 1 kỹ năng đúng tầng, chỉ dùng trong Lộn Xộn.
		for tier in LonXonRules.BOOK_IDS:
			var bid: String = LonXonRules.BOOK_IDS[tier]
			_misc[bid] = {
				"id": bid,
				"name": "Đại Thành Bí Kíp %dx" % tier,
				"intro": "Bí kíp chỉ dùng được trong màn Lộn Xộn. Mỗi cuốn tăng 1 cấp cho 1 kỹ năng %dx của môn phái (cần đủ đẳng cấp yêu cầu của kỹ năng)." % tier,
				"icon": "obj_item_lection",
				"price": 0,
				"stack": 50,
				"width": 1,
				"height": 1,
				"source": "lonxon",
			}
		_misc[LonXonRules.TOKEN_ITEM_ID] = {
			"id": LonXonRules.TOKEN_ITEM_ID,
			"name": "Lệnh Bài Lộn Xộn",
			"intro": "Rớt ra khi có người bị hạ trong màn Lộn Xộn. Mỗi Lệnh Bài đang giữ: +1000 điểm, nhân vật to hơn 10%, bán kính skill +5%, tầm nhìn +10%.",
			"icon": "wulinlingpai",
			"price": 0,
			"stack": 9999,
			"width": 1,
			"height": 1,
			"source": "lonxon",
		}
		## Thuốc / đan / Thổ Địa Phù (5_0_0) chồng được POTION_STACK cái 1 ô (gốc potion.txt / misc_items MaxStack = 0 — game này nới ra).
		for rec in _misc.values():
			if str(rec.get("source", "")) in ["potion", "songjin", "townportal"]:
				rec["stack"] = maxi(int(rec.get("stack", 0)), POTION_STACK)
		## Bạch Câu Hoàn (UyThac): chồng được như thuốc.
		for mid in UyThac.ITEMS:
			if _misc.has(mid):
				_misc[mid]["stack"] = maxi(int(_misc[mid].get("stack", 0)), UyThac.STACK)
				if UyThac.ITEMS[mid].has("icon"):
					_misc[mid]["icon"] = UyThac.ITEMS[mid]["icon"]
		## Nguyên liệu ép Bạch Kim (Bổ Thiên Thạch, Thần bí khoáng thạch, Bắc Đẩu Luyện Kim Thuật): cho chồng tối đa 50.
		for mid in ["6_1_1308", "6_1_1309", "6_1_1310", "6_1_398", "6_1_2127", "6_1_2160", "6_1_2161", "6_1_2162"]:
			if _misc.has(mid):
				_misc[mid]["stack"] = maxi(int(_misc[mid].get("stack", 0)), POTION_STACK)
	return _misc.get(misc_id, {})

## Số bình thuốc tối đa trong 1 chồng (1 ô hành trang).
const POTION_STACK := 50

## Số lượng tối đa của 1 chồng món `misc_id` (1 = không chồng được).
static func max_stack(misc_id: String) -> int:
	if misc_id == "":
		return 1
	return maxi(int(get_misc(misc_id).get("stack", 0)), 1)

## Các món cùng nguồn (cột "source": potion / questkey / magicscript / townportal), đúng thứ tự file gốc.
static func list_misc(source: String) -> Array:
	get_misc("")
	return _misc.values().filter(func(m: Dictionary) -> bool: return m.get("source", "") == source)

## Chỉ số đồ gốc theo (loại chi tiết, loại cụ thể, cấp 1-10) — -1 nếu không có.
static func find_base(detail: int, particular: int, level: int) -> int:
	_ensure_loaded()
	return int(_index.get(detail, {}).get(particular, {}).get(level, -1))

static func get_particulars(detail: int) -> Array:
	_ensure_loaded()
	var keys: Array = _index.get(detail, {}).keys()
	keys.sort()
	return keys

static func get_levels(detail: int, particular: int) -> Array:
	_ensure_loaded()
	var keys: Array = _index.get(detail, {}).get(particular, {}).keys()
	keys.sort()
	return keys

## Nhãn 1 loại cụ thể: tên loại vũ khí, hoặc tên món cấp thấp nhất (VD "Áo — Sa Di phục").
static func get_particular_label(detail: int, particular: int) -> String:
	var names: Dictionary = WEAPON_PARTICULAR_NAMES.get(detail, {})
	if names.has(particular):
		return "%s — %s" % [DETAIL_NAMES.get(detail, "?"), names[particular]]
	var levels := get_levels(detail, particular)
	var first := get_base(find_base(detail, particular, levels[0])) if not levels.is_empty() else {}
	return "%s — %s" % [DETAIL_NAMES.get(detail, "?"), first.get("name", str(particular))]

static func get_magic_records() -> Array:
	_ensure_loaded()
	return _magic

## Khoảng giá trị [min, max] của 1 thuộc tính magic theo magic_attribs.json.
static func get_magic_range(attrib_name: String, series: int = -1) -> Vector2i:
	_ensure_loaded()
	if _magic_ranges.is_empty():
		_build_magic_ranges()
	if series >= 0:
		var key_series := "%s_%d" % [attrib_name, series]
		if _magic_ranges.has(key_series):
			return _magic_ranges[key_series]
	return _magic_ranges.get(attrib_name, Vector2i.ZERO)

static func _build_magic_ranges() -> void:
	_magic_ranges.clear()
	for rec in _magic:
		if not (rec is Dictionary):
			continue
		var attrib: String = str(rec.get("attrib", ""))
		if attrib == "":
			continue
		var ranges: Array = rec.get("range", [])
		if ranges.is_empty() or ranges[0].size() < 2:
			continue
		var lo := int(ranges[0][0])
		var hi := int(ranges[0][1])
		if lo == -1 and hi == -1:
			continue
		var s := int(rec.get("series", -1))
		_update_range_entry(attrib, lo, hi)
		if s >= 0:
			_update_range_entry("%s_%d" % [attrib, s], lo, hi)

static func _update_range_entry(key: String, lo: int, hi: int) -> void:
	if not _magic_ranges.has(key):
		_magic_ranges[key] = Vector2i(lo, hi)
	else:
		var cur: Vector2i = _magic_ranges[key]
		_magic_ranges[key] = Vector2i(mini(cur.x, lo), maxi(cur.y, hi))

## Chỉ số hoàng kim khớp bộ lọc. `menpai`: -2 = tất cả, -1 = không môn phái, 0-14 = MENPAI_ORDER.
static func find_gold(detail: int, menpai: int = -2, particular: int = -1) -> Array[int]:
	_ensure_gold_loaded()
	var out: Array[int] = []
	for i in _gold.size():
		var g: Dictionary = _gold[i]
		if int(g["detail"]) != detail:
			continue
		if particular >= 0 and int(g["particular"]) != particular:
			continue
		if menpai != -2 and int(g["menpai"]) != menpai:
			continue
		out.append(i)
	return out
