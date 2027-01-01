extends RefCounted
class_name PlayerProfile
## Thông tin nhân vật NGOÀI trận (tên, giới tính, cấp, tiền tệ, tiến độ ải, ô ngọc) — hiển thị ở
## màn Nhân Vật. Chỉ chứa DỮ LIỆU thuần, có to_dict()/from_dict() để lưu save hoặc gửi lên server
## khi chơi online (mỗi player trong phòng có 1 PlayerProfile riêng, không dùng chung).
##
## Khác PlayerStats (autoload): PlayerStats là cấp/EXP TRONG 1 lượt chơi, reset mỗi lượt.

enum Gender { MALE, FEMALE }

## Phát ra khi trang bị thay đổi (mặc/tháo đồ) để các bên liên quan (Player runtime, UI...) đồng bộ ngay.
signal equipment_changed()

## Cấp nhân vật cần đạt để mở từng ô gắn ngọc (ô i mở khi level >= GEM_SLOT_UNLOCK_LEVELS[i]).
const GEM_SLOT_UNLOCK_LEVELS: Array[int] = [1, 10, 20, 30, 40, 50]
const MAX_LEVEL := 200

var id: int = 0
var display_name: String = ""
var gender: Gender = Gender.MALE
var level: int = 1
var current_exp: int = 0
## Danh xưng hiển thị trong màn Thuộc Tính (VD "Lục Các Trưởng Lão" trong VLTK gốc) — game CHƯA có
## hệ thống cấp danh xưng, khởi điểm rỗng cho đến khi có tính năng đó.
var title: String = ""
## Phúc duyên/Danh vọng/Xếp hạng thế giới — game CHƯA có hệ thống tính các chỉ số này, khởi điểm
## 0/rỗng thay vì hard-code trong UI, sẵn sàng gắn logic thật khi tính năng tương ứng ra đời.
var fuyuan: int = 0
var prestige: int = 0
## Điểm tích lũy Tống Kim (PL_BATTLEPOINT gốc): cộng dồn qua mọi trận chiến trường — chỉ battle server cộng (ProfileGuard giữ bản server).
var songjin_points: int = 0
## Bộ đếm tuần của Quân Nhu Quan (SongjinExchange): {w, p, pw, pp, ex, cl} — điểm tuần (bảng vô song mãnh tướng), điểm đã đổi EXP,
## tuần đã nhận thưởng top. Chỉ game server ghi.
var songjin_week: Dictionary = {}
## Thịt chăn nuôi Sơn Trang lúc online (MeatExchange): {id: số miếng, _q, _t}. Chỉ game server ghi.
var farm_meat: Dictionary = {}
## Điểm xếp hạng Đấu Trường Võ Lâm (PK): thắng +10, thua -2 ở Đại hội võ lâm & Võ lâm Liên đấu.
var pk_points: int = 0
## Ô vật phẩm nhanh: mã vật phẩm (misc_items) gán vào từng ô, "" = trống. Bản thường dùng 4 ô đầu (QuickItemBar); bản web
## dùng đủ 9 ô như thanh dưới VLTK gốc (WebHudBar, [Item_0..8], phím 1-9). Hồ sơ cũ 4 ô đọc vẫn được (from_dict).
const QUICK_ITEM_COUNT := 9
var quick_items: Array = ["", "", "", "", "", "", "", "", ""]
var world_rank: String = ""
## Đã hoàn thành hoặc trải nghiệm hướng dẫn bắt buộc đầu game (Introduce tân thủ)
var intro_completed: bool = false
## id trong SectDefinition. "" = VÔ MÔN PHÁI: nhân vật mới chỉ chọn hệ, đủ NEWBIE_LEVEL mới gia nhập 1 phái của hệ
## (SectPrompt, giống VLTK gốc) — trước đó chỉ có đánh thường, không có skill phái.
var sect_id: String = ""
const NO_SECT_NAME := "Vô Môn Phái"
var sect_name: String = NO_SECT_NAME
## Hệ ngũ hành chọn lúc tạo nhân vật (ElementTypes.ElementType); -1 = save cũ, lấy theo phái. Đã có phái thì luôn = hệ của phái.
var element: int = -1
## Phe hiện tại (Camp.Type) = MÀU TÊN, quyết định ai là đồng đội (cùng màu). -1 = theo phe mặc định của
## môn phái (Camp.default_for_sect); đặt giá trị khác khi nhân vật đổi phe (sự kiện, bang chiến...).
var camp: int = -1

## Tên hiển thị kèm ID theo định dạng: tên(ID), ví dụ "HoaHieu(1001)".
## Nếu không có ID thì trả về display_name thuần.
func get_display_name_with_id() -> String:
	var char_id := id
	if char_id <= 0:
		var loop := Engine.get_main_loop()
		var root: Node = loop.root if (loop and "root" in loop) else null
		var sm: Node = root.get_node_or_null("SaveManager") if root else null
		if sm != null and "online_character_id" in sm and int(sm.online_character_id) > 0:
			char_id = int(sm.online_character_id)
		elif sm != null and "current_offline_slot" in sm and int(sm.current_offline_slot) >= 0:
			char_id = int(sm.current_offline_slot) + 1
	if char_id > 0:
		if display_name.is_empty():
			return "(%d)" % char_id
		return "%s(%d)" % [display_name, char_id]
	return display_name

## Hệ ngũ hành của nhân vật (theo phái nếu đã vào phái, không thì theo lúc tạo).
func get_element() -> ElementTypes.ElementType:
	var sect := SectRegistry.get_by_id(sect_id)
	if sect:
		return sect.element
	return (element if element >= 0 else ElementTypes.ElementType.KIM) as ElementTypes.ElementType

func has_sect() -> bool:
	return SectRegistry.get_by_id(sect_id) != null

## Đủ cấp mà chưa vào phái -> game phải hỏi (SectPrompt).
func needs_sect() -> bool:
	return not has_sect() and level >= NEWBIE_LEVEL

## Gia nhập phái được không: chưa có phái, đủ NEWBIE_LEVEL, phái thuộc đúng hệ đã chọn lúc tạo nhân vật, phái nhận giới tính này.
func can_join_sect(sect_def: SectDefinition) -> bool:
	return sect_def != null and needs_sect() and sect_def.element == get_element() and gender_fits(sect_def)

func gender_fits(sect_def: SectDefinition) -> bool:
	return sect_def.required_gender < 0 or sect_def.required_gender == int(gender)

## Gia nhập phái (1 lần, không đổi được) — false nếu không đủ điều kiện (can_join_sect).
func join_sect(sect_def: SectDefinition) -> bool:
	if not can_join_sect(sect_def):
		return false
	set_sect(sect_def)
	return true

## Tạo nhân vật: chỉ chọn hệ, chưa vào phái (Vô Môn Phái). Giới tính + 4 chỉ số khởi điểm theo hệ.
func choose_element(e: ElementTypes.ElementType) -> void:
	sect_id = ""
	sect_name = NO_SECT_NAME
	element = int(e)
	var need := required_gender(int(e))
	if need >= 0:
		gender = need as Gender
	apply_start_stats()

## VLTK gốc (KPlayerFaction::GetGurFactionCamp):
## - Chưa gia nhập môn phái (Vô Môn Phái) -> thuộc phe Tân thủ (Camp.Type.BEGIN — tên trắng, miễn nhiễm PK).
## - Đã gia nhập môn phái -> phe mặc định theo môn phái (Chính phái: Thiếu Lâm, Cái Bang, Nga My, Võ Đang = Cam;
##   Tà phái: Ngũ Độc, Thiên Nhẫn = Tím hồng; Trung lập: Thiên Vương, Đường Môn, Thúy Yên, Côn Lôn, Hoa Sơn = Xanh lục).
## - Phe chỉ bị ghi đè khi có phe bang hội, sự kiện, hoặc bật PK Đồ sát (Camp.Type.FREE > 0).
const NEWBIE_LEVEL := 10

func get_current_camp() -> int:
	if camp >= 0:
		return camp
	if not has_sect():
		return Camp.Type.BEGIN
	return Camp.default_for_sect(SectRegistry.get_by_id(sect_id))

## 4 chỉ số gốc VLTK (Lực/Nhanh nhẹn/Sinh khí/Nội công) — người chơi tự cộng bằng "điểm tiềm
## năng" nhận mỗi khi lên cấp (xem UiStatus.ini gốc: Strength/Dexterity/Vitality/Energy +
## RemainPoint). Khởi điểm CHÍNH XÁC 100% VLTK — NGUYÊN VĂN settings/npc/player/NewPlayerIni00-09.ini
## (ipower=35, iagility=25, iouter=25, iinside=15, xem docs/vltk_player_stats_reference.md mục 1) —
## KHÔNG phải số áng chừng. Quan trọng: Dexterity < 32 sẽ cho AttackRating âm (CombatFormulas.
## calc_base_attack_rating = Dexterity×4−28) → luôn Miss 100%, xem CombatFormulas.calc_hit_percent.
var strength: int = 35
var dexterity: int = 25
var vitality: int = 25
var energy: int = 15

## Alias tương thích ngược nếu có module gọi str_point / dex_point / vit_point / eng_point
var str_point: int:
	get: return strength
	set(v): strength = v
var dex_point: int:
	get: return dexterity
	set(v): dexterity = v
var vit_point: int:
	get: return vitality
	set(v): vitality = v
var eng_point: int:
	get: return energy
	set(v): energy = v

## Thuộc tính tương thích cho Nội lực (Mana)
var max_mana: int = 250
var mana: int = 250
## Chỉ số khởi điểm cấp 1 THEO HỆ — settings/npc/player/NewPlayerIni<Hệ*2+Giới>.ini gốc (KPlayer.cpp: Series * 2 + Sex), cột
## ipower/iagility/iouter/iinside = Sức mạnh/Thân pháp/Sinh khí/Nội công; 2 giới cùng số. Thứ tự hệ = ElementTypes (Kim, Mộc, Thủy, Hỏa, Thổ).
## (NewPlayerBaseAttribute.ini gốc toàn 0 nên không có tác dụng.)
const START_STATS := [[35, 25, 25, 15], [20, 35, 20, 25], [25, 25, 25, 25], [30, 20, 30, 20], [20, 15, 25, 40]]

## [Sức mạnh, Thân pháp, Sinh khí, Nội công] khởi điểm của hệ môn phái hiện tại (chưa chọn phái = Kim).
func get_start_stats() -> Array:
	return START_STATS[clampi(int(get_element()), 0, START_STATS.size() - 1)]

## Đặt 4 chỉ số gốc về khởi điểm của hệ (chỉ dùng khi tạo nhân vật / tẩy điểm — không đụng điểm tiềm năng).
func apply_start_stats() -> void:
	var st := get_start_stats()
	strength = st[0]
	dexterity = st[1]
	vitality = st[2]
	energy = st[3]

## Điểm tiềm năng chưa phân bổ — nhận mỗi khi lên cấp, dùng cộng vào 1 trong 4 chỉ số gốc trên
## (KHÁC skill_points, vốn dùng riêng để học/nâng skill).
var potential_points: int = 0
const POTENTIAL_POINTS_PER_LEVEL := 5

## Điểm kỹ năng chưa dùng — nhận mỗi khi lên level, dùng để học/nâng cấp skill phụ của môn phái.
var skill_points: int = 0
## skill_id (String) -> cấp đã học (int), 0/không có key = chưa học. Áp dụng cho MỌI skill kể cả
## đòn chính (đòn chính dùng được ngay ở cấp 0, cộng điểm để nâng sức mạnh).
var skill_levels: Dictionary = {}
## skill_id -> độ thành thạo đang tích của skill luyện 90/120/150 (SkillPractice), về 0 mỗi lần lên cấp.
var skill_exp: Dictionary = {}

## Tiến độ nâng cấp kỹ năng & điểm kỹ năng trong chế độ Thủ Thành (Zombies vs Plants JX1)
var thu_thanh_level: int = 10
var thu_thanh_exp: int = 0
var thu_thanh_skill_levels: Dictionary = {}
var thu_thanh_skill_points: int = 10
var thu_thanh_selected_skills: Array = []

const SKILL_POINTS_PER_LEVEL := 1

## Ô skill phụ ngoài màn chơi do người chơi TỰ GẮN (bảng Kỹ năng) — skill_id từng ô, "" = ô trống. 2 TRANG x 8 ô
## (nút "1"/"2" trên cụm nút skill đổi trang): ô thứ i của trang p = chỉ số p * HOTBAR_SLOTS_PER_PAGE + i. Luôn đủ
## HOTBAR_SLOT_COUNT phần tử. Phím skill_1-4 = 4 ô đầu của trang đang chọn.
const HOTBAR_SLOTS_PER_PAGE := 8
const HOTBAR_PAGES := 2
const HOTBAR_SLOT_COUNT := HOTBAR_SLOTS_PER_PAGE * HOTBAR_PAGES
var hotbar_skill_ids: Array[String] = []
## Ô THI TRIỂN LIÊN TỤC (LOOP_SLOT_COUNT ô): skill gắn vào đây tự ra chiêu mỗi khi hồi xong (VD Vô Hình Độc) — xem
## Player._tick_loop_skills. Mỗi skill chỉ nằm ở 1 chỗ (nút chính / hotbar / ô liên tục).
const LOOP_SLOT_COUNT := 1
var loop_skill_ids: Array[String] = []
## Trang thanh skill đang chọn (0/1).
var hotbar_page: int = 0
## Vị trí / bật-tắt / cỡ các nút trên cụm nút skill do người chơi tự sắp xếp: cài đặt của MÁY, lưu ở
## user://settings.cfg qua SkillSlotPrefs — KHÔNG nằm trong hồ sơ nhân vật, không gửi lên server.
## Khoá: "main", "s0".."s7", "loop0", nút tiện ích "sit" / "jump" / "horse". Độ dời [dx, dy] tính so với vị trí mặc định
## trong SkillBarUI.tscn. Thiếu khoá = mặc định: đúng chỗ, DEFAULT_HIDDEN_SLOTS tắt, còn lại bật, cỡ 1.
const DEFAULT_HIDDEN_SLOTS := ["s4", "s5", "s7"]
const SKILL_SLOT_MIN_SIZE := 0.6
const SKILL_SLOT_MAX_SIZE := 1.6

func is_skill_slot_on(key: String) -> bool:
	SkillSlotPrefs.ensure_loaded()
	var v: Variant = SkillSlotPrefs.slots.get(key)
	if v is Dictionary and (v as Dictionary).has("on"):
		return bool(v["on"])
	return not DEFAULT_HIDDEN_SLOTS.has(key)

func set_skill_slot_on(key: String, on: bool) -> void:
	SkillSlotPrefs.ensure_loaded()
	var slots: Dictionary = SkillSlotPrefs.slots
	var v: Dictionary = slots.get(key, {}) if slots.get(key) is Dictionary else {}
	v["on"] = on
	slots[key] = v
	SkillSlotPrefs.save()

func get_skill_slot_size(key: String) -> float:
	SkillSlotPrefs.ensure_loaded()
	var v: Variant = SkillSlotPrefs.slots.get(key)
	return clampf(float(v.get("size", 1.0)), SKILL_SLOT_MIN_SIZE, SKILL_SLOT_MAX_SIZE) if v is Dictionary else 1.0

func set_skill_slot_size(key: String, size: float) -> void:
	SkillSlotPrefs.ensure_loaded()
	var slots: Dictionary = SkillSlotPrefs.slots
	var v: Dictionary = slots.get(key, {}) if slots.get(key) is Dictionary else {}
	v["size"] = snappedf(clampf(size, SKILL_SLOT_MIN_SIZE, SKILL_SLOT_MAX_SIZE), 0.05)
	slots[key] = v
	SkillSlotPrefs.save()

func get_layout_offset(key: String) -> Vector2:
	SkillSlotPrefs.ensure_loaded()
	var v: Variant = SkillSlotPrefs.layout.get(key)
	return Vector2(float(v[0]), float(v[1])) if v is Array and v.size() >= 2 else Vector2.ZERO

func set_layout_offset(key: String, offset: Vector2) -> void:
	SkillSlotPrefs.ensure_loaded()
	if offset.length() < 0.5:
		SkillSlotPrefs.layout.erase(key)
	else:
		SkillSlotPrefs.layout[key] = [snappedf(offset.x, 0.1), snappedf(offset.y, 0.1)]
	SkillSlotPrefs.save()

## Về bố cục mặc định (nút "Mặc định" ở bảng Kỹ năng -> Sắp xếp).
func reset_skill_layout() -> void:
	SkillSlotPrefs.reset()
## Hào quang đang BẬT (skill is_aura — La Hán Trận, Thất Tinh Trận...): bấm skill để bật/tắt, chỉ 1 hào quang cùng
## lúc như chuột phải VLTK gốc. "" = không bật. Thuộc tính hào quang cộng vào chỉ số khi đang bật (CombatantBuild).
var active_aura_id: String = ""
## Hào quang đặc biệt do GM cấp (state_id trong states.json). 0 = không có.
var gm_aura_state: int = 0
## Các buff thuốc có thời hạn (Tiên Thảo Lộ, Thiên Sơn Bảo Lộ, đan dược...) lưu theo nhân vật để giữ khi
## dùng từ Hub vào map hoặc khi chuyển map: [{"source_id", "misc_id", "attribs", "time", "duration", "name", "state_id"}].
var active_states: Array = []

func has_active_state(source_id: String) -> bool:
	for st in active_states:
		if st is Dictionary and str(st.get("source_id", "")) == source_id and float(st.get("time", 0.0)) > 0.0:
			return true
	return false

func set_active_state(source_id: String, attribs: Dictionary, seconds: float, duration: float, meta: Dictionary = {}) -> void:
	if source_id == "":
		return
	if seconds <= 0.0:
		remove_active_state(source_id)
		return
	var ser_attribs := {}
	for k in attribs:
		var v: Variant = attribs[k]
		if v is Vector3i:
			ser_attribs[str(k)] = [v.x, v.y, v.z]
		elif v is Array and v.size() >= 3:
			ser_attribs[str(k)] = [int(v[0]), int(v[1]), int(v[2])]
	var entry := {
		"source_id": source_id,
		"misc_id": str(meta.get("misc_id", "")),
		"attribs": ser_attribs,
		"time": seconds,
		"duration": maxf(duration, seconds),
		"name": str(meta.get("name", "")),
		"state_id": int(meta.get("state_id", 0)),
	}
	for i in active_states.size():
		if active_states[i] is Dictionary and str(active_states[i].get("source_id", "")) == source_id:
			if entry["misc_id"] == "":
				entry["misc_id"] = str(active_states[i].get("misc_id", ""))
			if entry["name"] == "":
				entry["name"] = str(active_states[i].get("name", ""))
			if int(entry["state_id"]) <= 0:
				entry["state_id"] = int(active_states[i].get("state_id", 0))
			active_states[i] = entry
			return
	active_states.append(entry)

func remove_active_state(source_id: String) -> void:
	for i in range(active_states.size() - 1, -1, -1):
		if active_states[i] is Dictionary and str(active_states[i].get("source_id", "")) == source_id:
			active_states.remove_at(i)

## Tổng % tăng kinh nghiệm (expenhance_p) của nhân vật: dòng trên đồ đang mặc (chỉ dòng đã kích hoạt, như chỉ số)
## + thuốc / trạng thái đang có (Tiên Thảo Lộ...). Server dùng khi cộng kinh nghiệm giết quái.
func get_exp_enhance_p() -> int:
	return _sum_attrib_x("expenhance_p", get_active_exp_enhance_p())

## Tổng điểm may mắn (lucky_v) từ toàn bộ trang bị đang mặc (đã kích hoạt) + thuốc / trạng thái đang có.
func get_lucky_v() -> int:
	return _sum_attrib_x("lucky_v", _get_active_attrib_x("lucky_v"))

func _sum_attrib_x(attrib_key: String, initial: int = 0) -> int:
	var total := initial
	for source in Equipment.get_attrib_sources(equipment, int(get_element())):
		var v: Variant = source.get(attrib_key)
		if v is Vector3i:
			total += v.x
	return total

## Xoá mọi món HẾT HẠN SỬ DỤNG (ItemInstance.expire_at) khỏi hành trang, đồ đang mặc và rương. Trả tên các món đã xoá.
## Offline: GameManager kiểm định kỳ; online: chỉ game server gọi (lúc vào game + định kỳ) rồi gửi bản chuẩn xuống.
func remove_expired_items(at: int = -1) -> Array[String]:
	var now_s := at if at >= 0 else int(Time.get_unix_time_from_system())
	var gone: Array[String] = []
	for i in range(inventory.size() - 1, -1, -1):
		var it: ItemInstance = inventory[i]
		if it != null and it.is_expired(now_s):
			gone.append(it.get_display_name())
			inventory.remove_at(i)
	var took_off := false
	for part in equipment.keys():
		var worn: ItemInstance = equipment[part]
		if worn != null and worn.is_expired(now_s):
			gone.append(worn.get_display_name())
			equipment.erase(part)
			took_off = true
	for i in range(storage.inventory.size() - 1, -1, -1):
		var st: ItemInstance = storage.inventory[i]
		if st != null and st.is_expired(now_s):
			gone.append(st.get_display_name())
			storage.inventory.remove_at(i)
	if took_off:
		equipment_changed.emit()
	return gone

func get_active_exp_enhance_p() -> int:
	return _get_active_attrib_x("expenhance_p")

func _get_active_attrib_x(attrib_key: String) -> int:
	var total := 0
	for st in active_states:
		if not st is Dictionary or float(st.get("time", 0.0)) <= 0.0:
			continue
		var attr: Variant = st.get("attribs", {})
		if attr is Dictionary and attr.has(attrib_key):
			var v: Variant = attr[attrib_key]
			if v is Array and not v.is_empty():
				total += int(v[0])
			elif v is Vector3i:
				total += v.x
	return total

func tick_active_states(delta: float) -> void:
	if delta <= 0.0 or active_states.is_empty():
		return
	for i in range(active_states.size() - 1, -1, -1):
		if not active_states[i] is Dictionary:
			active_states.remove_at(i)
			continue
		var rem := float(active_states[i].get("time", 0.0)) - delta
		if rem <= 0.0:
			active_states.remove_at(i)
		else:
			active_states[i]["time"] = rem
## Khung "Tùy chỉnh kỹ năng" (bảng Kỹ năng): no_target = không có quái gần vẫn ra chiêu về phía trước mặt;
## face_direction = luôn ra chiêu theo hướng nhân vật đang quay (không tự nhắm quái gần nhất); tap_release = nút skill
## ra chiêu khi NHẢ tay (tắt = ra chiêu ngay lúc chạm). Chế độ Auto vẫn tự nhắm quái.
var skill_settings: Dictionary = {"no_target": false, "face_direction": false, "tap_release": false}

func get_skill_setting(key: String) -> bool:
	return bool(skill_settings.get(key, false))

## Thiết lập auto đánh: 2 bộ [AUTO - Luyện công, AUTO - PK] (AutoSettings) + bộ đang dùng (auto_mode = AutoSettings.Mode).
## auto_log = chiến báo gần đây [{t: giây unix, kind, text}], tối đa AUTO_LOG_MAX dòng. kind: "death" / "tdp" / "report" / "".
const AUTO_LOG_MAX := 50
var auto_mode: int = AutoSettings.Mode.TRAIN
var auto_presets: Array[AutoSettings] = [AutoSettings.new(), AutoSettings.pk_default()]
var auto_log: Array = []

func get_auto_settings() -> AutoSettings:
	return auto_presets[clampi(auto_mode, 0, auto_presets.size() - 1)]

## Số dòng chiến báo loại `kind` trong `minutes` phút gần nhất.
func count_auto_log(kind: String, minutes: int) -> int:
	var since := int(Time.get_unix_time_from_system()) - minutes * 60
	var n := 0
	for e in auto_log:
		if str(e.get("kind", "")) == kind and int(e.get("t", 0)) >= since:
			n += 1
	return n

func add_auto_log(text: String, kind := "") -> void:
	auto_log.append({"t": int(Time.get_unix_time_from_system()), "kind": kind, "text": text})
	if auto_log.size() > AUTO_LOG_MAX:
		auto_log = auto_log.slice(auto_log.size() - AUTO_LOG_MAX)
## Skill người chơi tự gắn vào NÚT CHÍNH (nút lớn, cũng là skill chế độ Auto tự đánh) — "" = dùng
## đòn chính mặc định của môn phái (SkillDefinition.is_main_attack).
var main_skill_id: String = ""

## Túi đồ (hành trang) và đồ đang mặc — ItemInstance (dữ liệu thuần). equipment: Equipment.Part -> ItemInstance.
var inventory: Array[ItemInstance] = []
var equipment: Dictionary = {}
## Đang cưỡi ngựa (m_bRideHorse gốc). Chỉ có nghĩa khi ô Ngựa có đồ: mặc ngựa -> tự lên ngựa, tháo ngựa -> xuống
## (KItemList::Equip/UnEquip). Chỉ số/dòng magic của ngựa CHỈ có hiệu lực khi đang cưỡi (KNpc::SwitchRideHorse).
var riding: bool = true
## Hiển thị ngoại hình mặt nạ (dịch dung). Cho phép khi đeo mặt nạ nhưng vẫn tắt/mở giao diện bên ngoài.
var show_mask: bool = true
## Ảnh đại diện tùy chỉnh (Custom Avatar) — chuỗi base64 của ảnh 200x200 JPG. Rỗng = chưa tải ảnh lên.
var custom_avatar: String = ""

func has_custom_avatar() -> bool:
	return custom_avatar.strip_edges() != ""

func get_custom_avatar_texture() -> ImageTexture:
	if custom_avatar.strip_edges() == "":
		return null
	return CustomAvatarHelper.base64_to_texture(custom_avatar)

func set_custom_avatar_from_jpg(jpg_bytes: PackedByteArray) -> void:
	custom_avatar = CustomAvatarHelper.bytes_to_base64(jpg_bytes)
	if display_name != "":
		CustomAvatarHelper.save_avatar_cache(display_name, 0, jpg_bytes)

func clear_custom_avatar() -> void:
	custom_avatar = ""
	if display_name != "":
		CustomAvatarHelper.delete_avatar_cache(display_name, 0)
## HÀNH TRANG kiểu VLTK: lưới ROOM_WIDTH × ROOM_HEIGHT ô, mỗi món chiếm số ô rộng × cao riêng (ItemInstance.get_size) tại
## (room_x, room_y). Hết chỗ trống đủ lớn = túi đầy. 16 × 20 theo bản VLTK mở rộng trong ảnh mẫu của người dùng
## (source gốc GameDataDef.h: EQUIPMENT_ROOM_WIDTH/HEIGHT = 6 × 10) — đổi 2 hằng số này là đổi cỡ lưới, mọi thứ tự co theo.
const ROOM_WIDTH := 10
const ROOM_HEIGHT := 20
## Số túi (Túi 1..BAG_COUNT trên cột bên phải) và số túi ĐÃ MỞ — túi chưa mở bị khoá, mở thêm bằng cách tăng OPEN_BAGS.
const BAG_COUNT := 5
const OPEN_BAGS := 3
const INVENTORY_CAPACITY := ROOM_WIDTH * ROOM_HEIGHT * OPEN_BAGS  ## tổng số ô của các túi đang mở

const MAX_GOLD: int = 2_000_000_000
const MAX_JADE: int = 10_000_000
const MAX_STORAGE_GOLD: int = 2_000_000_000

var gold: int = 0
var xu: int = 0
var jade: int = 0

## ---- Xã hội: rương, khoá bảo vệ, lãnh đạo, bang hội, bày bán (logic ở systems/social/*) ----
## Rương chứa đồ (REPOSITORY gốc): 1 rương chính STORAGE_WIDTH × STORAGE_HEIGHT + tối đa 5 rương mở rộng (storage_extra = số đã
## mở); tiền gửi riêng. Gốc 6 × 8 — game này nới ngang thành 10 (bằng hành trang), dọc giữ 8. Đồ cũ (cột 0-5) vẫn đúng chỗ.
const STORAGE_WIDTH := 10
const STORAGE_HEIGHT := 8
var storage := ItemContainer.new(STORAGE_WIDTH, STORAGE_HEIGHT, 1)
var storage_extra: int = 0
var storage_gold: int = 0
## Khoá bảo vệ: mật khẩu 1-16 ký tự (chỉ lưu mã băm); đang khoá thì chặn mở bày bán/giao dịch/mua bán NPC/gửi tiền/vứt đồ.
var security_hash: String = ""
var security_locked: bool = false
## Cấp lãnh đạo (KPlayer::m_nLeadLevel/m_nLeadExp): quyết định số người tối đa trong tổ đội và điều kiện lập bang.
var lead_level: int = 0
var lead_exp: int = 0
## Bang hội (KPlayerTong + dữ liệu bang chạy cục bộ): rỗng = chưa vào bang.
var guild: Dictionary = {}
## Thời điểm (giây unix) sớm nhất được xin vào bang khác sau khi rời bang (LeaveTm gốc).
var guild_join_after: int = 0
## Hảo hữu (tên nhân vật) — online do game server thêm/xoá. Sổ đen: tên bị chặn tin nhắn (chỉ lọc ở máy mình, như gốc).
var friends: Array = []
var blacklist: Array = []
const MAX_BLACKLIST := 100
## Điểm PK (KPlayerPK::m_nPKValue gốc, 0..10) — do game server tính.
var pk_value: int = 0
## Câu rao bán khi mở quầy bày bán.
var stall_title: String = ""
## Hàng mình đang treo ở CHỢ GIAO THƯƠNG khi chơi một mình (MarketBook listing dict). Online: chợ nằm ở server, mục này luôn rỗng.
var market: Array = []
## Đồ web Admin tặng, CHƯA sinh thành món thật (web không có bộ sinh đồ): [{kind: "equip", detail, particular, level, series,
## magic: [cấp 6 dòng], luck, seed} | {kind: "gold", gold, perfection, seed}]. Game server sinh khi nhân vật vào map
## (apply_admin_grants) — seed cố định nên sinh lại vẫn ra đúng món đó. Hết chỗ trong hành trang thì để chờ lần sau.
var admin_grants: Array = []
## Bộ đếm SỰ KIỆN NĂM (SeasonalEvents): "<sự kiện>:<năm đợt>:use:<mã vật phẩm>" / "...:craft:<công thức>" -> số lần — giới hạn dùng
## và thưởng mốc mỗi đợt. Online chỉ server ghi (ProfileGuard giữ bản server).
var event_counters: Dictionary = {}
## Trạng thái ĐANG chạy (không lưu): đang bày bán / đang mở giao dịch (nhận lời xin giao dịch). Hai trạng thái loại trừ nhau.
var stall_open: bool = false
var trade_open: bool = false
var stamina: int = 100   ## khởi điểm gốc 100 (imaxstamina của NewPlayerIni)
var max_stamina: int = 100

## Số ải đã vượt (0 = chưa vượt ải nào) — ải đang chơi tiếp theo là index này.
var stages_cleared: int = 0
## Lưu kết quả đánh giá 3 sao cho từng ải: stage_index (String) -> stars (int, 1..3)
var stage_stars: Dictionary = {}

func get_stage_stars(stage_index: int) -> int:
	return int(stage_stars.get(str(stage_index), stage_stars.get(stage_index, 0)))

func set_stage_stars(stage_index: int, stars: int) -> void:
	var prev := get_stage_stars(stage_index)
	stage_stars[str(stage_index)] = maxi(prev, clamp(stars, 1, 3))

## Luyện offline (Vượt Ải từng map): map_id (String) -> số sao tốt nhất 1..3 — có mặt = đã hạ boss cuối, qua map đó.
var luyen_stars: Dictionary = {}

func get_luyen_stars(map_id: int) -> int:
	return int(luyen_stars.get(str(map_id), 0))

func set_luyen_stars(map_id: int, stars: int) -> void:
	luyen_stars[str(map_id)] = maxi(get_luyen_stars(map_id), clampi(stars, 1, 3))
var herb_garden_level: int = 1
var pending_quest_count: int = 0
## Trạng thái hệ thống Dã Tẩu (TaskLink) — lưu save
var da_tau: Dictionary = {}
## id gem trong từng ô ("" = trống), luôn đủ GEM_SLOT_UNLOCK_LEVELS.size() phần tử.
var gem_slots: Array[String] = []

func _init() -> void:
	gem_slots.resize(GEM_SLOT_UNLOCK_LEVELS.size())
	gem_slots.fill("")
	hotbar_skill_ids.resize(HOTBAR_SLOT_COUNT)
	hotbar_skill_ids.fill("")
	loop_skill_ids.resize(LOOP_SLOT_COUNT)
	loop_skill_ids.fill("")

## Mốc EXP lên cấp = nguyên bảng gốc settings/npc/player/level_exp.txt (cột 2: cấp n → n+1), không chia/nhân.
## Xuất lại: python tools/export_level_exp.py → data/player/level_exp.json [cấp 1..200].
const LEVEL_EXP_PATH := "res://data/player/level_exp.json"
static var _level_exp: PackedInt64Array = PackedInt64Array()

static func exp_to_next_level_at(lvl: int) -> int:
	if _level_exp.is_empty():
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(LEVEL_EXP_PATH))
		if data is Array:
			for v in data:
				_level_exp.append(int(v))
		if _level_exp.is_empty():
			push_error("PlayerProfile: thiếu bảng " + LEVEL_EXP_PATH)
			return 2000000000
	return _level_exp[clampi(lvl, 1, _level_exp.size()) - 1]

func get_exp_to_next_level() -> int:
	return exp_to_next_level_at(level)

func is_gem_slot_unlocked(index: int) -> bool:
	return level >= GEM_SLOT_UNLOCK_LEVELS[index]

func get_combat_stats(state_sources: Array[Dictionary] = []) -> CombatantStats:
	return CombatantStats.from_profile(self, state_sources)

## Bản dựng combat của nhân vật này — CÙNG định dạng với quái/người chơi khác (CombatantBuild), gửi
## lên server khi online bằng to_build().to_dict().
func to_build() -> CombatantBuild:
	var b := CombatantBuild.new()
	b.level = level
	b.element = get_element()
	b.strength = strength
	b.dexterity = dexterity
	b.vitality = vitality
	b.energy = energy
	b.female = gender == Gender.FEMALE
	b.sect_id = sect_id
	b.skill_levels = skill_levels.duplicate()
	b.camp = get_current_camp()
	## Mọi đồ đang mặc đều có tác dụng — kể cả khi chỉ số tụt dưới yêu cầu (tẩy điểm, tháo món cộng chỉ số):
	## đúng VLTK gốc, yêu cầu CHỈ chặn lúc mặc từ Hành trang vào (equip_from_inventory).
	b.equipment = equipment.duplicate()
	b.riding = riding
	b.active_aura_id = active_aura_id
	for k in test_attribs:   ## thuộc tính VLTK = Vector3i (giá trị ở x), như dòng thuộc tính trang bị
		b.extra_attribs[k] = Vector3i(int(test_attribs[k]), 0, 0)
	return b

## Gán môn phái đã chọn ở màn Chọn Nhân Vật — cập nhật cả sect_id (nguồn sự thật) lẫn sect_name
## (cache hiển thị, CharacterHub đang đọc trực tiếp field này) để luôn đồng bộ.
func set_sect(sect_def: SectDefinition) -> void:
	## Chưa cộng điểm nào (đang đúng khởi điểm của hệ cũ) thì đổi sang khởi điểm của hệ mới; đã cộng điểm thì giữ nguyên.
	## Cấp 1 và chưa có điểm tiềm năng thì không thể đã cộng gì -> luôn lấy khởi điểm hệ mới (kể cả save cũ mang bộ chỉ số sai).
	var untouched: bool = (level == 1 and potential_points == 0) or [strength, dexterity, vitality, energy] == get_start_stats()
	sect_id = sect_def.id
	sect_name = sect_def.sect_name
	element = int(sect_def.element)
	if sect_def.required_gender >= 0:
		gender = sect_def.required_gender as Gender
	if untouched:
		apply_start_stats()

## Cộng EXP nhân vật (lâu dài, khác PlayerStats.current_exp trong-trận) — lên level thì cấp thêm
## điểm kỹ năng để học/nâng skill phụ. Dùng while thay vì if để xử lý đúng khi cộng đủ EXP nhảy
## nhiều level cùng lúc trong 1 lần gọi. Giới hạn tối đa MAX_LEVEL (200).
func add_exp(amount: int) -> void:
	if amount > 0:
		DaTauManager.on_exp_gained(self, amount)
	if level >= MAX_LEVEL:
		current_exp = 0
		return
	current_exp += amount
	while level < MAX_LEVEL and current_exp >= get_exp_to_next_level():
		current_exp -= get_exp_to_next_level()
		level_up()
	if level >= MAX_LEVEL:
		current_exp = 0

## Tương thích ngược: alias cho add_exp()
func gain_exp(amount: int) -> void:
	add_exp(amount)

## Lên 1 cấp + nhận điểm kỹ năng/tiềm năng tương ứng — dùng chung cho add_exp() và nút test lên cấp
## (DebugCheatPanel), để 2 đường lên cấp luôn cộng điểm giống hệt nhau.
func level_up() -> void:
	if level >= MAX_LEVEL:
		return
	level += 1
	max_stamina = _stamina_for_level()
	stamina = max_stamina
	skill_points += SKILL_POINTS_PER_LEVEL
	potential_points += POTENTIAL_POINTS_PER_LEVEL

## GM đặt cấp (dùng chung cho GM ở game và lệnh /gmlevel ở server): lên cấp đi qua level_up() để cộng
## điểm tiềm năng/kỹ năng/thể lực như thật; hạ cấp không trừ điểm (có thể đã cộng/học), chỉ chỉnh thể lực.
func gm_set_level(target_level: int) -> void:
	var new_lv := clampi(target_level, 1, MAX_LEVEL)
	if new_lv > level:
		while level < new_lv:
			level_up()
	elif new_lv < level:
		level = new_lv
		max_stamina = _stamina_for_level()
		stamina = mini(stamina, max_stamina)
	current_exp = 0

## Học mới/nâng 1 cấp cho skill phụ thuộc môn phái hiện tại — false nếu hết điểm, đã max level,
## hoặc skill không tồn tại trong môn phái đã chọn (VD id gõ sai/môn phái đổi giữa chừng).
func learn_skill(skill_id: String) -> bool:
	if skill_points <= 0:
		return false
	var sect := SectRegistry.get_by_id(sect_id)
	if sect == null:
		return false
	var skill: SkillDefinition = null
	for candidate in sect.skills:
		if candidate.id == skill_id:
			skill = candidate
			break
	## Đòn chính (is_main_attack) cũng học/nâng được — dùng được sẵn từ cấp 0, nhưng cộng điểm để
	## mạnh lên theo cấp như VLTK gốc (VD Phích Lịch đơn req_level 10, max_level 20).
	if skill == null:
		return false
	if level < skill.req_level:
		return false
	## Skill luyện (90/120/150) không cộng điểm — dùng learn_practice_skill (lĩnh hội cấp 1).
	if skill.practice_only:
		return false
	var current: int = skill_levels.get(skill_id, 0)
	if current >= skill.max_level:
		return false
	skill_levels[skill_id] = current + 1
	skill_points -= 1
	return true

## Cấp skill vượt cấp tối đa (dữ liệu skill đã đồng bộ lại theo Skills.txt gốc — VD max 26 -> 20) thì hạ về tối đa,
## hoàn lại điểm kỹ năng phần vượt (skill luyện không mua bằng điểm thì không hoàn).
func _clamp_skill_levels() -> void:
	for skill_id in skill_levels.keys():
		var skill := _find_sect_skill(skill_id)
		if skill == null or int(skill_levels[skill_id]) <= skill.max_level:
			continue
		if not skill.practice_only:
			skill_points += int(skill_levels[skill_id]) - skill.max_level
		skill_levels[skill_id] = skill.max_level

func _find_sect_skill(skill_id: String) -> SkillDefinition:
	var sect := SectRegistry.get_by_id(sect_id)
	if sect:
		for candidate in sect.skills:
			if candidate.id == skill_id:
				return candidate
	return null

## Skill luyện (practice_only): đủ cấp thì lĩnh hội CẤP 1 miễn phí, không tốn điểm (như đọc bí kíp VLTK gốc).
func learn_practice_skill(skill_id: String) -> bool:
	var skill := _find_sect_skill(skill_id)
	if skill == null or not skill.practice_only or level < skill.req_level or get_skill_level(skill_id) > 0:
		return false
	skill_levels[skill_id] = 1
	return true

## CHỈ dùng cho nút TEST (bản debug): +1 cấp bỏ qua cấp nhân vật/điểm kỹ năng/skill luyện, không tốn điểm.
func debug_raise_skill(skill_id: String) -> bool:
	var skill := _find_sect_skill(skill_id)
	if skill == null or get_skill_level(skill_id) >= skill.max_level:
		return false
	skill_levels[skill_id] = get_skill_level(skill_id) + 1
	return true

## Về cấp 1 như nhân vật mới tạo: cấp/EXP về đầu, bỏ luôn toàn bộ điểm kiếm được từ các cấp đã lên
## (tẩy điểm rồi xoá sạch điểm tiềm năng/kỹ năng về khởi điểm). GIỮ tên/giới tính/môn phái/tiền
## tệ/tiến độ ải. Dùng cho nút "Về cấp 1" của DebugCheatPanel.
func reset_to_level_1() -> void:
	refund_all_points()
	var fresh := PlayerProfile.new()
	level = fresh.level
	current_exp = fresh.current_exp
	potential_points = fresh.potential_points
	skill_points = fresh.skill_points
	skill_levels.clear()  ## kể cả skill luyện (tẩy điểm thường giữ lại chúng)
	skill_exp.clear()

## Tẩy điểm (giữ nguyên cấp/EXP): 4 chỉ số gốc về khởi điểm, số điểm đã cộng HOÀN LẠI vào
## potential_points; bỏ học mọi skill, tổng số cấp đã học HOÀN LẠI vào skill_points. Thanh skill về
## trống vì skill không còn học. Khởi điểm lấy từ 1 PlayerProfile mới để không lặp lại hằng số.
## Dùng cho nút Tẩy điểm của DebugCheatPanel. Trả về số điểm đã hoàn:
## {"potential": int, "skill": int}.
func refund_all_points() -> Dictionary:
	var fresh := PlayerProfile.new()
	var start: Array = get_start_stats()
	var spent_potential: int = (strength - start[0]) + (dexterity - start[1]) + (vitality - start[2]) + (energy - start[3])
	potential_points += maxi(spent_potential, 0)
	apply_start_stats()

	## Skill luyện (90/120/150) không mua bằng điểm -> không hoàn điểm và GIỮ nguyên khi tẩy điểm.
	var spent_skill := 0
	var kept := {}
	for skill_id in skill_levels:
		var skill := _find_sect_skill(skill_id)
		if skill and skill.practice_only:
			kept[skill_id] = skill_levels[skill_id]
		else:
			spent_skill += int(skill_levels[skill_id])
	skill_points += spent_skill
	skill_levels = kept
	hotbar_skill_ids = fresh.hotbar_skill_ids
	loop_skill_ids = fresh.loop_skill_ids
	main_skill_id = fresh.main_skill_id
	return {"potential": maxi(spent_potential, 0), "skill": spent_skill}

## Giới tính bắt buộc của HỆ (lúc tạo nhân vật): chỉ khi MỌI phái của hệ cùng đòi 1 giới tính (SectDefinition.required_gender).
## Bản 15 phái: Thủy có Hoa Sơn, Kim có Dương Môn nhận cả nam lẫn nữ -> mọi hệ đều -1 (cả hai); giới tính lệch phái thì bảng
## chọn phái không cho vào (gender_fits). Trả về -1 = cả hai.
static func required_gender(element: int) -> int:
	var need := -2
	for sect in SectRegistry.get_by_element(element as ElementTypes.ElementType):
		if need == -2:
			need = sect.required_gender
		elif need != sect.required_gender:
			return -1
	return maxi(need, -1)

## Nhân vật lưu từ bản cũ: (1) giới tính không hợp hệ -> đổi theo hệ; (2) còn nguyên khởi điểm Kim dù hệ khác, cấp 1 và chưa có điểm
## tiềm năng nào (không thể đã cộng) -> đổi sang khởi điểm đúng của hệ; (3) thể lực khởi điểm cũ 120 -> 100 (bản gốc).
func _migrate_vltk_start_values() -> void:
	if not has_sect() and element < 0:
		return
	var need := required_gender(int(get_element()))
	if need >= 0 and gender != need:
		gender = need as Gender
	if level == 1 and potential_points == 0 and [strength, dexterity, vitality, energy] == START_STATS[0]:
		apply_start_stats()
	var full := stamina >= max_stamina
	max_stamina = _stamina_for_level()
	stamina = max_stamina if full else mini(stamina, max_stamina)

## Thể lực tối đa theo cấp/giới (xem CombatantStats.STAMINA_PER_LEVEL_*).
func _stamina_for_level() -> int:
	var per_level := CombatantStats.STAMINA_PER_LEVEL_FEMALE if gender == Gender.FEMALE else CombatantStats.STAMINA_PER_LEVEL_MALE
	return CombatantStats.STAMINA_BASE + (level - 1) * per_level

## Khoá JSON là chuỗi (JSON không có khoá số) — from_dict đổi lại về int.
func _equipment_to_dict() -> Dictionary:
	var out := {}
	for part in equipment:
		if equipment[part] != null:
			out[str(part)] = (equipment[part] as ItemInstance).to_dict()
	return out

func get_skill_level(skill_id: String) -> int:
	return int(skill_levels.get(skill_id, 0))

## ---- Trang bị ----
## Thêm vào túi, xếp vào chỗ trống đủ lớn đầu tiên của túi đầu tiên còn chỗ — false nếu hết chỗ ở mọi túi đang mở.
func add_item(item: ItemInstance) -> bool:
	if item == null:
		return false
	var spot := find_free_spot_any(item.get_size())
	if spot.z < 0:
		return false
	item.room_x = spot.x
	item.room_y = spot.y
	item.room_bag = spot.z
	inventory.append(item)
	return true

## Hai món gộp chung 1 chồng được không: cùng mã vật phẩm khác, cấp, hệ, trạng thái khoá; chưa đặt giá bán.
static func can_stack(a: ItemInstance, b: ItemInstance) -> bool:
	return a != null and b != null and a != b and a.is_misc() and a.misc_id == b.misc_id \
		and a.item_level == b.item_level and a.series == b.series and a.lock_state == b.lock_state \
		and a.lock_trade == b.lock_trade and a.lock_sell == b.lock_sell and a.lock_drop == b.lock_drop and a.expire_at == b.expire_at \
		and a.trade_price == 0 and b.trade_price == 0 and ItemDatabase.max_stack(a.misc_id) > 1

## Thêm vào túi, GỘP vào các chồng cùng loại còn chỗ trước (tối đa ItemDatabase.max_stack), phần dư mới chiếm ô mới.
## true = đã nhận hết. false = hết chỗ: `item.count` còn lại số chưa nhận được (phần đã gộp vẫn giữ trong túi).
func add_item_stacked(item: ItemInstance) -> bool:
	if item == null:
		return false
	var cap := ItemDatabase.max_stack(item.misc_id) if item.is_misc() else 1
	if cap > 1:
		for it in inventory:
			if item.count <= 0:
				break
			if it.count < cap and can_stack(it, item):
				var take := mini(cap - it.count, item.count)
				it.count += take
				item.count -= take
		while item.count > cap:   ## dư hơn 1 chồng: tách thành chồng đầy ở ô mới
			var part := ItemInstance.from_dict(item.to_dict())
			part.uid = ItemInstance.new_uid()
			part.count = cap
			if not add_item(part):
				return false
			item.count -= cap
		if item.count <= 0:
			return true
	return add_item(item)

## Tách `n` cái khỏi chồng `uid` thành chồng mới ở ô trống (giữ nguyên khoá / hạn / cấp). "" = được, khác = lý do.
## Online: server làm (C_ITEM_OP "split") rồi gửi bản chuẩn — game không tự tách (ProfileGuard bỏ uid lạ).
func split_stack(uid: String, n: int) -> String:
	var src: ItemInstance = null
	for it in inventory:
		if it.uid == uid:
			src = it
			break
	if src == null:
		return "Vật phẩm không còn trong hành trang."
	if not src.is_misc() or src.count < 2:
		return "Chỉ tách được chồng từ 2 cái trở lên."
	if src.trade_price > 0:
		return "Vật phẩm đang đặt giá bán, không tách được."
	if n < 1 or n >= src.count:
		return "Số lượng tách phải từ 1 đến %d." % (src.count - 1)
	var part := ItemInstance.from_dict(src.to_dict())
	part.uid = ItemInstance.new_uid()
	part.count = n
	if not add_item(part):
		return "Hành trang không còn ô trống để tách."
	src.count -= n
	return ""

## Gộp chồng `from_uid` vào chồng `to_uid` (kéo thả món lên món cùng loại): chuyển tối đa tới ItemDatabase.max_stack,
## chồng nguồn hết thì bỏ khỏi túi, còn dư thì giữ chỗ cũ. "" = được, khác = lý do.
## Online: server làm (C_ITEM_OP "merge") rồi gửi bản chuẩn — ProfileGuard giữ số lượng theo server.
func merge_stack(from_uid: String, to_uid: String) -> String:
	var src: ItemInstance = null
	var dst: ItemInstance = null
	for it in inventory:
		if it.uid == from_uid:
			src = it
		elif it.uid == to_uid:
			dst = it
	if src == null or dst == null:
		return "Vật phẩm không còn trong hành trang."
	if not can_stack(src, dst):
		return "Hai vật phẩm này không gộp được."
	var take := mini(ItemDatabase.max_stack(dst.misc_id) - dst.count, src.count)
	if take <= 0:
		return "Chồng này đã đầy."
	dst.count += take
	src.count -= take
	if src.count <= 0:
		inventory.erase(src)
	return ""

## Sinh đồ web Admin tặng (admin_grants) vào hành trang — trả số món đã thêm; món không đủ chỗ / hỏng thì giữ / bỏ.
func apply_admin_grants() -> int:
	var added := 0
	var left: Array = []
	for g in admin_grants:
		if not g is Dictionary:
			continue
		var item := _make_admin_item(g)
		if item == null:
			push_warning("Bỏ đồ Admin tặng không hợp lệ: %s" % g)
			continue
		if add_item(item):
			added += 1
		else:
			left.append(g)
	admin_grants = left
	return added

static func _make_admin_item(g: Dictionary) -> ItemInstance:
	var gen_seed := int(g.get("seed", -1))
	var item: ItemInstance
	if str(g.get("kind", "")) == "gold":
		item = ItemGenerator.generate_gold(int(g.get("gold", -1)), int(g.get("perfection", 10)), gen_seed)
	else:
		var levels: Array = []
		for v in g.get("magic", []):
			levels.append(clampi(int(v), 0, 10))
		item = ItemGenerator.generate(int(g.get("detail", 0)), int(g.get("particular", 0)), int(g.get("level", 1)),
			clampi(int(g.get("series", 0)), 0, 4), levels, clampi(int(g.get("luck", 0)), 0, 100), gen_seed)
	if item != null and g.has("lock"):
		item.lock_state = int(g.get("lock", ItemInstance.LOCK_NORMAL))
	return item

## Số hàng đang hiển thị của túi `bag`: tối thiểu ROOM_HEIGHT, dài hơn nếu có món (từ save cũ) nằm dưới hàng cuối.
func get_room_height(bag: int = 0) -> int:
	var rows := ROOM_HEIGHT
	for it in inventory:
		if it.room_bag == bag:
			rows = maxi(rows, it.room_y + it.get_size().y)
	return rows

## Số ô đang bị chiếm (mọi túi).
func get_used_cells() -> int:
	var used := 0
	for it in inventory:
		var size := it.get_size()
		used += size.x * size.y
	return used

## Ô (x, y) của túi `bag` có bị món nào (trừ `except`) chiếm không.
func _cell_blocked(x: int, y: int, bag: int, except: ItemInstance) -> bool:
	for it in inventory:
		if it == except or it.room_x < 0 or it.room_bag != bag:
			continue
		var size := it.get_size()
		if x >= it.room_x and x < it.room_x + size.x and y >= it.room_y and y < it.room_y + size.y:
			return true
	return false

## Đặt món `item` tại ô trên-trái (x, y) của túi `bag` có hợp lệ không (trong lưới + không đè món khác; chính nó được bỏ qua).
func can_place(item: ItemInstance, x: int, y: int, bag: int, rows: int = ROOM_HEIGHT) -> bool:
	if bag < 0 or bag >= OPEN_BAGS:
		return false
	var size := item.get_size()
	if x < 0 or y < 0 or x + size.x > ROOM_WIDTH or y + size.y > rows:
		return false
	for cy in range(y, y + size.y):
		for cx in range(x, x + size.x):
			if _cell_blocked(cx, cy, bag, item):
				return false
	return true

## Chỗ trống đầu tiên trong túi `bag` cho món kích thước `size` (Vector2i(-1, -1) nếu không có).
func find_free_spot(size: Vector2i, bag: int, except: ItemInstance = null, rows: int = ROOM_HEIGHT) -> Vector2i:
	for y in range(0, rows - size.y + 1):
		for x in range(0, ROOM_WIDTH - size.x + 1):
			var free := true
			for cy in range(y, y + size.y):
				for cx in range(x, x + size.x):
					if _cell_blocked(cx, cy, bag, except):
						free = false
						break
				if not free:
					break
			if free:
				return Vector2i(x, y)
	return Vector2i(-1, -1)

## Chỗ trống đầu tiên ở BẤT KỲ túi đang mở (duyệt Túi 1 -> ...): Vector3i(x, y, túi); z = -1 nếu hết chỗ.
func find_free_spot_any(size: Vector2i, except: ItemInstance = null) -> Vector3i:
	for bag in OPEN_BAGS:
		var spot := find_free_spot(size, bag, except)
		if spot.x >= 0:
			return Vector3i(spot.x, spot.y, bag)
	return Vector3i(-1, -1, -1)

## Kéo món sang ô (x, y) của túi `bag` — false nếu không vừa chỗ.
func move_item(item: ItemInstance, x: int, y: int, bag: int) -> bool:
	if not inventory.has(item) or not can_place(item, x, y, bag, get_room_height(bag)):
		return false
	item.room_x = x
	item.room_y = y
	item.room_bag = bag
	return true

## Chuyển món sang túi `bag` (vào chỗ trống đầu tiên của túi đó) — false nếu túi chưa mở / hết chỗ.
func move_to_bag(item: ItemInstance, bag: int) -> bool:
	if not inventory.has(item) or bag < 0 or bag >= OPEN_BAGS:
		return false
	var spot := find_free_spot(item.get_size(), bag, item)
	if spot.x < 0:
		return false
	item.room_x = spot.x
	item.room_y = spot.y
	item.room_bag = bag
	return true

## Sắp xếp: theo loại đồ (vũ khí, áo, mũ...), hoàng kim trước, cấp cao trước — rồi xếp lại từ Túi 1. Món nào không vừa
## trong các túi đang mở (chỉ khi save cũ đã tràn) được đặt xuống hàng thêm của Túi 1 thay vì mất.
func sort_inventory() -> void:
	inventory.sort_custom(func(a: ItemInstance, b: ItemInstance) -> bool:
		if a.get_detail() != b.get_detail():
			return a.get_detail() < b.get_detail()
		if a.is_gold() != b.is_gold():
			return a.is_gold()
		return a.get_level() > b.get_level())
	_repack(inventory.duplicate())

## Xếp lại danh sách `items` first-fit từ ô đầu của Túi 1.
func _repack(items: Array) -> void:
	for it in items:
		it.room_x = -1
		it.room_y = -1
	for it in items:
		_place_anywhere(it)

## Đặt `it` vào chỗ trống đầu tiên của các túi đang mở; hết chỗ thì xuống hàng thêm của Túi 1 (không bao giờ làm mất món).
func _place_anywhere(it: ItemInstance) -> void:
	var spot := find_free_spot_any(it.get_size(), it)
	if spot.z >= 0:
		it.room_x = spot.x
		it.room_y = spot.y
		it.room_bag = spot.z
		return
	var overflow := find_free_spot(it.get_size(), 0, it, 200)
	it.room_x = overflow.x
	it.room_y = overflow.y
	it.room_bag = 0

## Sau khi nạp save: món chưa có vị trí / trùng chỗ / ngoài lưới / túi chưa mở thì xếp lại first-fit (save cũ không lưu vị trí).
func _layout_inventory() -> void:
	var settled: Array = []
	var pending: Array = []
	for it in inventory:
		var ok: bool = it.room_x >= 0 and it.room_y >= 0 and it.room_x + it.get_size().x <= ROOM_WIDTH \
				and it.room_bag >= 0 and it.room_bag < OPEN_BAGS
		if ok:
			for other in settled:
				if other.room_bag != it.room_bag:
					continue
				var a := Rect2i(it.room_x, it.room_y, it.get_size().x, it.get_size().y)
				var b := Rect2i(other.room_x, other.room_y, other.get_size().x, other.get_size().y)
				if a.intersects(b):
					ok = false
					break
		(settled if ok else pending).append(it)
	for it in pending:
		it.room_x = -1
		it.room_y = -1
	for it in pending:
		_place_anywhere(it)

## Mặc món thứ `index` trong túi. Trả về "" nếu thành công, không thì lý do (chưa đủ yêu cầu...). Ô đang
## có đồ thì đồ cũ về túi. Nhẫn: ưu tiên ô Nhẫn 1 trống, rồi Nhẫn 2, đều có thì thay Nhẫn 1.
func equip_from_inventory(index: int) -> String:
	if index < 0 or index >= inventory.size():
		return "Không có món đồ này"
	var item := inventory[index]
	if item.trade_price > 0:
		return "Vật phẩm đang được đặt giá bán, không thể mặc"
	if ItemDurability.is_broken(item):
		return "Trang bị đã hỏng, hãy đến thợ rèn sửa trước khi mặc"   ## KItemList::CanEquip gốc: độ bền 0 không mặc được
	var parts: Array = Equipment.DETAIL_TO_PARTS.get(item.get_detail(), [])
	if parts.is_empty():
		return "Không mặc được món này"
	var part: int = parts[0]
	for p in parts:
		if not equipment.has(p):
			part = p
			break
	## Xét yêu cầu với chỉ số SAU KHI bỏ món đang ở ô đó (không tính chỉ số của món sắp bị thay).
	var ctx := Equipment.get_requirement_context(self, part)
	var unmet := Equipment.get_unmet_requirements(item, self, ctx)
	if not unmet.is_empty():
		return "Chưa đủ yêu cầu: " + ", ".join(unmet)
	inventory.remove_at(index)
	if equipment.has(part):
		## Đồ cũ về túi: ưu tiên đúng chỗ món mới vừa rời, không vừa thì chỗ trống đầu tiên; hết chỗ thì huỷ việc mặc.
		var old: ItemInstance = equipment[part]
		var spot := Vector3i(item.room_x, item.room_y, item.room_bag)
		if not can_place(old, spot.x, spot.y, spot.z):
			spot = find_free_spot_any(old.get_size())
		if spot.z < 0:
			inventory.insert(index, item)
			return "Hành trang không đủ chỗ để đổi đồ"
		old.room_x = spot.x
		old.room_y = spot.y
		old.room_bag = spot.z
		inventory.append(old)
	equipment[part] = item
	if part == Equipment.Part.HORSE:
		riding = true
	equipment_changed.emit()
	return ""

## Tháo đồ ở ô `part` về túi — false nếu ô trống hoặc túi đầy.
func unequip(part: int) -> bool:
	if not equipment.has(part):
		return false
	var worn: ItemInstance = equipment[part]
	var spot := find_free_spot_any(worn.get_size())
	if spot.z < 0:
		return false  ## không còn chỗ trống đủ lớn ở túi nào
	worn.room_x = spot.x
	worn.room_y = spot.y
	worn.room_bag = spot.z
	inventory.append(worn)
	equipment.erase(part)
	if part == Equipment.Part.HORSE:
		riding = false
	equipment_changed.emit()
	return true

## Trả về Dictionary ngoại hình theo trang bị, giới tính và trạng thái cưỡi ngựa (xem Equipment.get_appearance).
func get_equipped_look() -> Dictionary:
	var gender_key := "female" if gender == Gender.FEMALE else "male"
	return Equipment.get_appearance(equipment, gender_key, riding, show_mask)

## Gắn skill vào ô hotbar `index` — skill đã nằm ở ô khác thì chuyển sang ô mới (không cho 1 skill
## chiếm 2 ô). Việc kiểm tra skill có được phép gắn không (ACTIVE, đã học) do nơi gọi đảm nhận, xem
## SkillDefinition.can_assign_to_hotbar().
func set_hotbar_slot(index: int, skill_id: String) -> void:
	if index < 0 or index >= HOTBAR_SLOT_COUNT:
		return
	for i in HOTBAR_SLOT_COUNT:
		if hotbar_skill_ids[i] == skill_id:
			hotbar_skill_ids[i] = ""
	hotbar_skill_ids[index] = skill_id
	if main_skill_id == skill_id:
		main_skill_id = ""
	clear_loop_skill(skill_id)

## Gắn skill vào ô thi triển liên tục `index` ("" = bỏ trống ô) — rời mọi chỗ khác của skill đó.
func set_loop_slot(index: int, skill_id: String) -> void:
	if index < 0 or index >= LOOP_SLOT_COUNT:
		return
	var old_id := loop_skill_ids[index] if index < loop_skill_ids.size() else ""
	if skill_id != "":
		clear_hotbar_skill(skill_id)
		clear_loop_skill(skill_id)
		if main_skill_id == skill_id:
			main_skill_id = ""
	loop_skill_ids[index] = skill_id
	if old_id != "" and active_aura_id == old_id and old_id != skill_id:
		active_aura_id = ""
	if skill_id != "":
		var sect := SectRegistry.get_by_id(sect_id)
		if sect:
			for s in sect.skills:
				if s.id == skill_id and s.is_aura:
					active_aura_id = skill_id
					break

func clear_loop_skill(skill_id: String) -> void:
	if skill_id == "":
		return
	for i in LOOP_SLOT_COUNT:
		if loop_skill_ids[i] == skill_id:
			loop_skill_ids[i] = ""
			if active_aura_id == skill_id:
				active_aura_id = ""

## Gắn skill vào nút chính — skill đang nằm ở nút phụ nào thì rời nút đó. "" = về đòn chính mặc định.
func set_main_skill(skill_id: String) -> void:
	if skill_id != "":
		clear_hotbar_skill(skill_id)
		clear_loop_skill(skill_id)
	main_skill_id = skill_id

func clear_hotbar_skill(skill_id: String) -> void:
	for i in HOTBAR_SLOT_COUNT:
		if hotbar_skill_ids[i] == skill_id:
			hotbar_skill_ids[i] = ""

## -1 nếu skill không nằm trong ô hotbar nào.
func get_hotbar_index(skill_id: String) -> int:
	return hotbar_skill_ids.find(skill_id)

enum BaseStat { STRENGTH, DEXTERITY, VITALITY, ENERGY }

## Cộng 1 điểm tiềm năng vào 1 trong 4 chỉ số gốc — false nếu hết điểm. Không giới hạn tối đa
## (VLTK gốc cũng không giới hạn cứng, chỉ bị giới hạn tự nhiên bởi tổng điểm tiềm năng kiếm được).
func add_potential_point(stat: BaseStat) -> bool:
	if potential_points <= 0:
		return false
	match stat:
		BaseStat.STRENGTH:
			strength += 1
		BaseStat.DEXTERITY:
			dexterity += 1
		BaseStat.VITALITY:
			vitality += 1
		BaseStat.ENERGY:
			energy += 1
	potential_points -= 1
	return true

## Cộng nhiều điểm tiềm năng 1 lần (popup nhập số) — tự kẹp trong số điểm đang có; trả về số điểm đã cộng.
func add_potential_points(stat: BaseStat, amount: int) -> int:
	var added := 0
	while added < amount and add_potential_point(stat):
		added += 1
	return added

## Chép toàn bộ dữ liệu từ `other` vào chính hồ sơ này (giữ nguyên đối tượng — UI / SocialHub đang tham chiếu nó).
## Online: server gửi bản nhân vật chuẩn (S_PROFILE) -> game chép vào hồ sơ đang dùng.
static func _name_list(v: Variant, limit: int) -> Array:
	var out := []
	if v is Array:
		for n in v:
			var s := str(n).strip_edges()
			if s != "" and not out.has(s) and out.size() < limit:
				out.append(s)
	return out

func copy_from(other: PlayerProfile) -> void:
	for p in get_property_list():
		if (int(p.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0:
			var val = other.get(p.name)
			if p.name == "da_tau" and (val == null or (val is Dictionary and val.is_empty())) and not da_tau.is_empty():
				continue
			set(p.name, val)

## CHỈ ĐỂ THỬ (nút TEST trên màn chơi, bản debug): thuộc tính cộng thêm theo tên VLTK (lifemax_v, fastwalkrun_p...) -> giá trị — cộng vào
## chỉ số như 1 món trang bị (CombatantBuild.extra_attribs). Server chỉ nhận khi bật chế độ dev (GAME_DEV_TRUST_CLIENT / DEV_TRUST_CLIENT_SAVES).
var test_attribs: Dictionary = {}

## Online: game server đã kiểm tra / khởi tạo phần kinh tế của nhân vật này (lần đầu vào map). 0 = chưa.
var server_seen: int = 0
## Quà tân thủ (StarterKit): bit STARTER_ITEMS = đã nhận đồ + lên cấp khởi đầu, STARTER_WEAPON = đã nhận vũ khí sau khi vào phái.
## Online chỉ game server đặt (ProfileGuard.merge / guardClientSave giữ bản server).
var starter_kit: int = 0
## Ủy thác (UyThac): mốc giờ (giây unix) lần cuối nhân vật còn trong game + báo cáo lần ủy thác gần nhất.
## Online chỉ game server đặt (ProfileGuard.merge / guardClientSave giữ bản server).
var uy_thac_seen: int = 0
var uy_thac_report: Dictionary = {}
## Quỹ giờ ủy thác (giây) theo hệ số EXP ("1.0" / "1.5" / "2.0") — cộng khi dùng Bạch Câu Hoàn (UyThac.use).
var uy_thac_bank: Dictionary = {}

func to_dict() -> Dictionary:
	return {
		"server_seen": server_seen,
		"starter_kit": starter_kit,
		"uy_thac_seen": uy_thac_seen,
		"uy_thac_report": uy_thac_report.duplicate(),
		"uy_thac_bank": uy_thac_bank.duplicate(),
		"event_counters": event_counters.duplicate(),
		"id": id,
		"name": display_name,
		"gender": gender,
		"level": level,
		"exp": current_exp,
		"title": title,
		"fuyuan": fuyuan,
		"prestige": prestige,
		"songjin_points": songjin_points,
		"songjin_week": songjin_week.duplicate(),
		"farm_meat": farm_meat.duplicate(),
		"pk_points": pk_points,
		"quick_items": quick_items.duplicate(),
		"world_rank": world_rank,
		"intro_completed": intro_completed,
		"sect_id": sect_id,
		"sect_name": sect_name,
		"element": element,
		"camp": camp,
		"show_mask": show_mask,
		"riding": riding,   ## đang cưỡi / đã xuống ngựa — server tính ngoại hình (look_from_profile) từ đây
		"custom_avatar": custom_avatar,
		"inventory": inventory.map(func(it: ItemInstance) -> Dictionary: return it.to_dict()),
		"equipment": _equipment_to_dict(),
		"strength": strength,
		"dexterity": dexterity,
		"vitality": vitality,
		"energy": energy,
		"potential_points": potential_points,
		"skill_points": skill_points,
		"skill_levels": skill_levels.duplicate(true),
		"skill_exp": skill_exp.duplicate(),
		"thu_thanh_level": thu_thanh_level,
		"thu_thanh_exp": thu_thanh_exp,
		"thu_thanh_skill_levels": thu_thanh_skill_levels.duplicate(),
		"thu_thanh_skill_points": thu_thanh_skill_points,
		"thu_thanh_selected_skills": thu_thanh_selected_skills.duplicate(),
		"gold": gold,
		"xu": xu,
		"jade": jade,
		"stamina": stamina,
		"max_stamina": max_stamina,
		"stages_cleared": stages_cleared,
		"stage_stars": stage_stars.duplicate(),
		"luyen_stars": luyen_stars.duplicate(),
		"herb_garden_level": herb_garden_level,
		"pending_quest_count": pending_quest_count,
		"gem_slots": gem_slots,
		"hotbar_skill_ids": hotbar_skill_ids,
		"hotbar_page": hotbar_page,
		"loop_skill_ids": loop_skill_ids,
		"active_aura_id": active_aura_id,
		"gm_aura_state": gm_aura_state,
		"active_states": active_states.duplicate(true),
		"skill_settings": skill_settings,
		"auto": {"mode": auto_mode, "presets": auto_presets.map(func(a: AutoSettings) -> Dictionary: return a.to_dict()),
			"log": auto_log},
		"main_skill_id": main_skill_id,
		"storage": storage.to_array(),
		"storage_extra": storage_extra,
		"storage_gold": storage_gold,
		"security_hash": security_hash,
		"security_locked": security_locked,
		"lead_level": lead_level,
		"lead_exp": lead_exp,
		"guild": guild,
		"guild_join_after": guild_join_after,
		"stall_title": stall_title,
		"market": market.duplicate(true),
		"friends": friends.duplicate(),
		"blacklist": blacklist.duplicate(),
		"pk_value": pk_value,
		"admin_grants": admin_grants.duplicate(true),
		"test_attribs": test_attribs.duplicate(),
		"da_tau": da_tau.duplicate(true),
	}

static func from_dict(data: Dictionary) -> PlayerProfile:
	var profile := PlayerProfile.new()
	profile.id = int(data.get("id", 0))
	profile.display_name = str(data.get("name", ""))
	profile.gender = int(data.get("gender", Gender.MALE)) as Gender
	profile.level = clampi(int(data.get("level", 1)), 1, MAX_LEVEL)
	profile.current_exp = 0 if profile.level >= MAX_LEVEL else int(data.get("exp", 0))
	profile.title = str(data.get("title", ""))
	profile.fuyuan = int(data.get("fuyuan", 0))
	profile.prestige = int(data.get("prestige", 0))
	profile.songjin_points = int(data.get("songjin_points", 0))
	if data.get("songjin_week") is Dictionary:
		for k in data["songjin_week"]:
			profile.songjin_week[str(k)] = int(data["songjin_week"][k])
	if data.get("farm_meat") is Dictionary:
		for k in data["farm_meat"]:
			profile.farm_meat[str(k)] = int(data["farm_meat"][k])
	profile.pk_points = maxi(0, int(data.get("pk_points", 0)))
	var qi: Variant = data.get("quick_items", [])
	for i in mini(profile.quick_items.size(), (qi as Array).size() if qi is Array else 0):
		profile.quick_items[i] = str(qi[i])
	profile.world_rank = str(data.get("world_rank", ""))
	profile.sect_id = str(data.get("sect_id", ""))
	profile.sect_name = str(data.get("sect_name", profile.sect_name))
	profile.element = int(data.get("element", -1))
	var ta: Variant = data.get("test_attribs", {})
	if ta is Dictionary:
		for k in ta:
			profile.test_attribs[str(k)] = int(ta[k])
	if profile.has_sect():
		profile.element = int(profile.get_element())
	elif profile.sect_id != "" and not SectRegistry.load_all().is_empty():   ## phái không còn tồn tại -> về Vô Môn Phái, giữ hệ
		## (danh sách phái rỗng = không nạp được dữ liệu phái: KHÔNG xoá, tránh mất phái đã lưu)
		profile.sect_id = ""
		profile.sect_name = NO_SECT_NAME
	profile.camp = int(data.get("camp", -1))
	if profile.camp == Camp.Type.BEGIN and profile.has_sect():
		profile.camp = -1
	## Đồ Sát không đổi phe: bản cũ lỡ ghi phe "Sát thủ" vào hồ sơ (S_CAMP của chính mình) -> tên đỏ mãi.
	## Nạp lại thì về phe theo môn phái / bang.
	if profile.camp == Camp.Type.FREE:
		profile.camp = -1
	profile.server_seen = int(data.get("server_seen", 0))
	profile.starter_kit = int(data.get("starter_kit", 0))
	profile.uy_thac_seen = int(data.get("uy_thac_seen", 0))
	profile.uy_thac_report = (data.get("uy_thac_report") as Dictionary).duplicate() if data.get("uy_thac_report") is Dictionary else {}
	if data.get("uy_thac_bank") is Dictionary:
		for k in data["uy_thac_bank"]:
			if int(data["uy_thac_bank"][k]) > 0:
				profile.uy_thac_bank[str(k)] = int(data["uy_thac_bank"][k])
	if data.get("event_counters") is Dictionary:
		for k in data["event_counters"]:
			profile.event_counters[str(k)] = int(data["event_counters"][k])
	profile.show_mask = bool(data.get("show_mask", true))
	profile.riding = bool(data.get("riding", true))   ## bản lưu cũ chưa có khoá này: như trước (có ngựa = cưỡi)
	profile.custom_avatar = str(data.get("custom_avatar", ""))
	if profile.custom_avatar.strip_edges() == "" and profile.display_name != "":
		profile.custom_avatar = CustomAvatarHelper.get_avatar_base64_cache(profile.display_name)
	for item_data in data.get("inventory", []):
		profile.inventory.append(ItemInstance.from_dict(item_data))
	profile._layout_inventory()
	var saved_equipment: Dictionary = data.get("equipment", {})
	for part in saved_equipment:
		profile.equipment[int(part)] = ItemInstance.from_dict(saved_equipment[part])
	profile.strength = int(data.get("strength", profile.strength))
	profile.dexterity = int(data.get("dexterity", profile.dexterity))
	profile.vitality = int(data.get("vitality", profile.vitality))
	profile.energy = int(data.get("energy", profile.energy))
	profile.potential_points = int(data.get("potential_points", 0))
	profile.skill_points = int(data.get("skill_points", 0))
	var saved_skill_levels: Dictionary = data.get("skill_levels", {})
	for skill_id in saved_skill_levels.keys():
		profile.skill_levels[str(skill_id)] = int(saved_skill_levels[skill_id])
	var saved_skill_exp: Variant = data.get("skill_exp", {})
	if saved_skill_exp is Dictionary:
		for skill_id in (saved_skill_exp as Dictionary).keys():
			profile.skill_exp[str(skill_id)] = maxi(int(saved_skill_exp[skill_id]), 0)
	profile.thu_thanh_level = int(data.get("thu_thanh_level", 10))
	profile.thu_thanh_exp = int(data.get("thu_thanh_exp", 0))
	var saved_tt_levels: Dictionary = data.get("thu_thanh_skill_levels", {})
	for skill_id in saved_tt_levels.keys():
		profile.thu_thanh_skill_levels[str(skill_id)] = int(saved_tt_levels[skill_id])
	profile.thu_thanh_skill_points = int(data.get("thu_thanh_skill_points", 10))
	var saved_tt_selected: Array = data.get("thu_thanh_selected_skills", [])
	profile.thu_thanh_selected_skills.clear()
	for s_id in saved_tt_selected:
		profile.thu_thanh_selected_skills.append(str(s_id))
	profile.gold = int(data.get("gold", 0))
	profile.xu = int(data.get("xu", 0))
	profile.jade = int(data.get("jade", 0))
	profile.stamina = int(data.get("stamina", profile.max_stamina))
	profile.max_stamina = int(data.get("max_stamina", profile.max_stamina))
	profile.stages_cleared = int(data.get("stages_cleared", 0))
	profile.stage_stars = data.get("stage_stars", {}).duplicate()
	profile.luyen_stars = (data.get("luyen_stars", {}) as Dictionary).duplicate()
	if data.has("intro_completed"):
		profile.intro_completed = bool(data.get("intro_completed", false))
	else:
		var has_progress := profile.stages_cleared > 0 or profile.level > 10 or not profile.skill_levels.is_empty()
		profile.intro_completed = has_progress
	profile.herb_garden_level = int(data.get("herb_garden_level", 1))
	profile.pending_quest_count = int(data.get("pending_quest_count", 0))
	var saved_slots: Array = data.get("gem_slots", [])
	for i in mini(saved_slots.size(), profile.gem_slots.size()):
		profile.gem_slots[i] = str(saved_slots[i])
	var saved_hotbar: Array = data.get("hotbar_skill_ids", [])
	for i in mini(saved_hotbar.size(), HOTBAR_SLOT_COUNT):
		profile.hotbar_skill_ids[i] = str(saved_hotbar[i])
	var saved_loop: Array = data.get("loop_skill_ids", [])
	for i in mini(saved_loop.size(), LOOP_SLOT_COUNT):
		profile.loop_skill_ids[i] = str(saved_loop[i])
	profile.main_skill_id = str(data.get("main_skill_id", ""))
	profile.hotbar_page = clampi(int(data.get("hotbar_page", 0)), 0, HOTBAR_PAGES - 1)
	## Bố cục nút skill giờ là cài đặt của máy (SkillSlotPrefs). File hồ sơ cũ còn "skill_layout" / "skill_slots" thì chuyển
	## sang máy 1 lần (chỉ ở client có màn hình — server headless không giữ cài đặt giao diện), không đọc vào hồ sơ nữa.
	if (data.has("skill_layout") or data.has("skill_slots")) and DisplayServer.get_name() != "headless":
		SkillSlotPrefs.import_legacy(data.get("skill_layout"), data.get("skill_slots"))
	profile.active_aura_id = str(data.get("active_aura_id", ""))
	profile.gm_aura_state = int(data.get("gm_aura_state", 0))
	profile.storage_extra = clampi(int(data.get("storage_extra", 0)), 0, 5)
	profile.storage.bag_count = 1 + profile.storage_extra
	profile.storage.load_array(data.get("storage", []))
	profile.storage_gold = maxi(0, int(data.get("storage_gold", 0)))
	profile.security_hash = str(data.get("security_hash", ""))
	profile.security_locked = bool(data.get("security_locked", false)) and profile.security_hash != ""
	profile.lead_level = clampi(int(data.get("lead_level", 0)), 0, 100)
	profile.lead_exp = maxi(0, int(data.get("lead_exp", 0)))
	var saved_guild: Variant = data.get("guild", {})
	profile.guild = saved_guild.duplicate(true) if saved_guild is Dictionary else {}
	profile.stall_title = str(data.get("stall_title", ""))
	var saved_market: Variant = data.get("market", [])
	profile.market = (saved_market as Array).duplicate(true) if saved_market is Array else []
	profile.guild_join_after = int(data.get("guild_join_after", 0))
	profile.friends = _name_list(data.get("friends", []), 100)
	profile.blacklist = _name_list(data.get("blacklist", []), MAX_BLACKLIST)
	profile.pk_value = clampi(int(data.get("pk_value", 0)), 0, 10)
	var grants: Variant = data.get("admin_grants", [])
	profile.admin_grants = (grants as Array).duplicate(true) if grants is Array else []
	profile._migrate_vltk_start_values()
	profile._clamp_skill_levels()
	var saved_settings: Dictionary = data.get("skill_settings", {})
	for key in profile.skill_settings:
		profile.skill_settings[key] = bool(saved_settings.get(key, false))
	var auto_data: Dictionary = data.get("auto", {})
	profile.auto_mode = clampi(int(auto_data.get("mode", 0)), 0, 1)
	var presets: Array = auto_data.get("presets", [])
	for i in mini(presets.size(), profile.auto_presets.size()):
		if presets[i] is Dictionary:
			AutoSettings.from_dict(presets[i], profile.auto_presets[i])
	profile.auto_log = (auto_data.get("log", []) as Array).filter(func(e: Variant) -> bool: return e is Dictionary)
	var saved_da_tau: Variant = data.get("da_tau", {})
	profile.da_tau = saved_da_tau.duplicate(true) if saved_da_tau is Dictionary else {}
	var saved_states: Variant = data.get("active_states", [])
	if saved_states is Array:
		for st in saved_states:
			if st is Dictionary and str(st.get("source_id", "")) != "" and float(st.get("time", 0.0)) > 0.0:
				profile.active_states.append(st.duplicate(true))
	return profile
