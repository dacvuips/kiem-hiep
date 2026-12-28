extends RefCounted
class_name StarterKit
## QUÀ TÂN THỦ cho nhân vật MỚI TẠO — theo script gốc VLTK 15 phái: script/global/login.lua gọi HoTroTanThu() (cfg_server.lua
## CFG_HoTroTanThu = 1) khi nhân vật cấp 1 đăng nhập lần đầu; danh sách đồ trong script/global/nobitaxd/config/cfg_activity_bonus.lua:
##   Thần Hành Phù (6,1,1266), Hồi thành phù (6,1,438 = Thổ địa phù dùng vô hạn), 9 món Trang Bị Kim Phong (AddGoldItem 177..185),
##   Nhẫn tân thủ (AddGoldItem 514 = Thuần Tịnh Chi Giới), ngựa Túc Sương (0,10,2,9).
##   Thần Hành Phù + Hồi thành phù bỏ theo yêu cầu người dùng. Mặt nạ tân thủ (0,11,561) bỏ qua — game chưa có ô mặt nạ. Lệnh bài tân thủ (6,1,4258) không có trong dữ liệu vật phẩm.
## Khác gốc (người dùng yêu cầu): cấp khởi đầu START_LEVEL (gốc Level_KhoiTao = 1) + thuốc hồi sinh lực / nội lực (gốc không phát),
## và 1 vũ khí đúng loại môn phái khi gia nhập phái (give_sect_weapon — bộ Kim Phong gốc không có vũ khí).
##
## Online: CHỈ game server phát (GameServer lần đầu nhân vật vào map, server_seen == 0) để đồ có uid server biết; offline: lúc tạo.

const ITEMS := 1                   ## bit của PlayerProfile.starter_kit
const WEAPON := 2
const START_LEVEL := 10            ## = PlayerProfile.NEWBIE_LEVEL: vào game là đủ cấp chọn phái
const GOLD_ROWS := [176, 177, 178, 179, 180, 181, 182, 183, 184, 513]   ## AddGoldItem 177..185 (Kim Phong) + 514 (nhẫn tân thủ)
## Đồ Hoàng Kim tân thủ: VẬT PHẨM KHOÁ (không giao dịch / bán / vứt) + hạn sử dụng GOLD_EXPIRE_DAYS ngày kể từ lúc phát (yêu cầu người dùng).
const GOLD_EXPIRE_DAYS := 30
const HORSE := [ItemDatabase.Detail.HORSE, 2, 9]                       ## Túc Sương
## [mã thuốc, số bình]: Kim Sáng Dược (trung) hồi sinh lực, Ngưng Thần đan (trung) hồi nội lực — thuốc không chồng nên mỗi bình 1 ô.
const POTIONS := [["1_0_0_2", 10], ["1_1_0_2", 10]]

## Phát quà tân thủ (1 lần / nhân vật): lên START_LEVEL (cộng đủ điểm tiềm năng / kỹ năng như lên cấp thường) + đồ vào túi.
## Trả số món đã thêm (0 = đã nhận rồi). Món không đủ chỗ thì bỏ.
static func apply(p: PlayerProfile) -> int:
	if p == null or p.starter_kit & ITEMS:
		return 0
	p.starter_kit |= ITEMS
	while p.level < START_LEVEL:
		p.level_up()
	var added := 0
	for row in GOLD_ROWS:
		var gold := ItemGenerator.generate_gold(ItemDatabase.gold_index_of_row(row))
		if gold != null:
			gold.set_bound(true, true, true)
			gold.set_expire_days(GOLD_EXPIRE_DAYS)
		added += _add(p, gold)
	var horse := ItemDatabase.find_base(HORSE[0], HORSE[1], HORSE[2])
	if horse >= 0:
		added += _add(p, ItemGenerator.generate(HORSE[0], HORSE[1], HORSE[2], p.get_element(), []))
	for pot in POTIONS:
		for i in int(pot[1]):
			added += _add(p, ItemGenerator.generate_misc(str(pot[0])))
	## Nhân vật hệ Hỏa: cấp cả 2 vũ khí Côn và Thương ngay khi vào game
	if p.get_element() == ElementTypes.ElementType.HOA:
		p.starter_kit |= WEAPON
		var stick := _generate_weapon(ItemDatabase.Detail.MELEE, 2, p.get_element())
		var spear := _generate_weapon(ItemDatabase.Detail.MELEE, 3, p.get_element())
		if stick != null:
			added += _add(p, stick)
		if spear != null:
			added += _add(p, spear)
	return added

## Vũ khí tân thủ khi vừa gia nhập phái (1 lần): đúng loại vũ khí đòn chính của phái đòi hỏi (hạn chế vũ khí EqtLimit), cấp 1, hệ
## của nhân vật. Phái đánh tay không (quyền thủ) thì không có vũ khí. Trả món đã thêm (null = không phát).
## Riêng phái Cái Bang & Thiên Nhẫn (hệ Hỏa): cấp CẢ 2 VŨ KHÍ Côn và Thương.
static func give_sect_weapon(p: PlayerProfile) -> ItemInstance:
	if p == null or p.starter_kit & WEAPON or not p.has_sect():
		return null
	p.starter_kit |= WEAPON

	## Phái Cái Bang & Thiên Nhẫn (hệ Hỏa): cấp CẢ 2 vũ khí tân thủ (Côn và Thương)
	if p.sect_id in ["cai_bang", "thien_nhan_giao"] or p.get_element() == ElementTypes.ElementType.HOA:
		var stick := _generate_weapon(ItemDatabase.Detail.MELEE, 2, p.get_element())
		var spear := _generate_weapon(ItemDatabase.Detail.MELEE, 3, p.get_element())
		var primary: ItemInstance = stick if p.sect_id == "cai_bang" else spear
		var secondary: ItemInstance = spear if p.sect_id == "cai_bang" else stick
		var res: ItemInstance = null
		if primary != null and _add(p, primary) > 0:
			res = primary
		if secondary != null and _add(p, secondary) > 0:
			if res == null:
				res = secondary
		return res

	var limit := weapon_limit_of(SectRegistry.get_by_id(p.sect_id))
	var detail := -1
	var particular := 0
	if limit >= 100:
		detail = ItemDatabase.Detail.RANGE
		particular = limit - 100
	elif limit >= 0:
		detail = ItemDatabase.Detail.MELEE
		particular = limit
	elif limit == -2:
		detail = ItemDatabase.Detail.MELEE   ## không hạn chế: kiếm
	if detail < 0:
		return null
	var item := _generate_weapon(detail, particular, p.get_element())
	return item if _add(p, item) > 0 else null

static func _generate_weapon(detail: int, particular: int, element: int) -> ItemInstance:
	var levels := ItemDatabase.get_levels(detail, particular)
	if levels.is_empty():
		return null
	return ItemGenerator.generate(detail, particular, int(levels[0]), element, [])

## Phái mới bản 15 phái: skill không ghi EqtLimit -> vũ khí riêng của phái (ItemDatabase.WEAPON_PARTICULAR_NAMES: ám khí 3 = Cầm
## của Tiêu Dao, 4 = Cung của Dương Gia).
const SECT_WEAPON := {"tieu_dao": 103, "duong_gia": 104}

## Hạn chế vũ khí của phái: theo đòn chính của phái (is_main_attack), không có thì loại vũ khí nhiều skill đánh dùng nhất.
static func weapon_limit_of(sect: SectDefinition) -> int:
	if sect == null:
		return -2
	if SECT_WEAPON.has(sect.id):
		return int(SECT_WEAPON[sect.id])
	var count := {}
	for s in sect.skills:
		if s.is_main_attack and s.weapon_limit != -2:
			return s.weapon_limit
		if PkBotProfile.is_attack_skill(s) and s.weapon_limit != -2:
			count[s.weapon_limit] = int(count.get(s.weapon_limit, 0)) + 1
	var best := -2
	for k in count:
		if best == -2 or int(count[k]) > int(count[best]):
			best = k
	return best

## BỘ MAY MẮN — CHỈ OFFLINE (yêu cầu người dùng): 9 món Hoàng Kim "[Không hạn chế] Thiên Hoàng Long Khí" (cấp yêu cầu 0 nên
## nhân vật mới mặc được ngay), chỉ số tối đa = mỗi món May mắn +3% (+ Sinh lực / Nội lực 200). Vào túi, khoá giao dịch, không hạn.
## Phát 1 lần / nhân vật (bit LUCKY_SET): lúc tạo nhân vật offline + nhân vật offline cũ lần đầu vào game sau bản này.
## Online KHÔNG phát (server không gọi hàm này).
const LUCKY_SET := 4
const LUCKY_ROWS := [520, 521, 522, 523, 524, 525, 526, 527, 528]

static func give_offline_lucky_set(p: PlayerProfile) -> int:
	if p == null or p.starter_kit & LUCKY_SET or not GameModeManager.is_offline():
		return 0
	p.starter_kit |= LUCKY_SET
	var added := 0
	for row in LUCKY_ROWS:
		var gold := ItemGenerator.generate_gold(ItemDatabase.gold_index_of_row(row), 10)
		if gold != null:
			gold.set_bound(true, true, true)
		added += _add(p, gold)
	return added

static func _add(p: PlayerProfile, item: ItemInstance) -> int:
	return 1 if item != null and p.add_item(item) else 0
