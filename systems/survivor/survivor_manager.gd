class_name SurvivorManager
extends RefCounted
## BỘ ĐIỀU HÀNH CHẾ ĐỘ OFFLINE – VƯỢT ẢI LUYỆN CÔNG (SURVIVOR ACTION)
##
## Quản lý toàn bộ cơ chế đặc tả theo GDD:
## - Nhóm tối đa 6 kỹ năng môn phái xuất hiện trong lượt chơi (Mục 5.2)
## - Cơ chế nâng cấp kỹ năng theo sao từ 1⭐ đến 5⭐ (Mục 5.3)
## - Công thức nhân số lượng chiêu thức phóng ra theo sao: N = N_gốc * Sao (Mục 5.4)
## - Đánh giá thành tích 3 sao theo Thời gian, Điểm số, Số quái hạ gục (Mục 4)
##
## Tách biệt hoàn toàn khỏi chế độ Online MMORPG.

const MAX_SURVIVOR_SKILLS := 15
const MAX_SKILL_STARS := 5
## Tầm (logic VLTK) từ mức này trở lên là chiêu đánh xa. Chiêu cận chiến / bẫy / quét quanh người đều dưới 200,
## chiêu bắn đạn từ 240 trở lên.
const RANGED_MIN_RADIUS := 200.0

## Dữ liệu lượt chơi hiện tại
static var current_sect_id: String = ""
static var pool_skills: Array[SkillDefinition] = []
static var active_skills: Dictionary = {} # skill_id (String) -> star_level (int 1..5)
static var enemies_killed: int = 0
static var current_score: int = 0

## Signal thông báo cập nhật
static var skills_updated: Callable

## Khởi tạo toàn bộ kỹ năng tấn công gây dame từ 1x đến 15x cho môn phái, lọc đúng theo vũ khí đang trang bị
static func init_pool(sect_id: String, weapon_class: int = -1) -> void:
	current_sect_id = sect_id
	pool_skills.clear()
	active_skills.clear()
	enemies_killed = 0
	current_score = 0
	SurvivorPerks.reset()
	
	var sect_def := SectRegistry.get_by_id(sect_id)
	if sect_def == null:
		push_warning("SurvivorManager: Không tìm thấy môn phái %s" % sect_id)
		return

	var matching_skills: Array[SkillDefinition] = []
	for sk in sect_def.skills:
		if sk == null or sk.is_hidden or sk.is_basic_attack:
			continue

		# 1. ẨN TẤT CẢ SKILL HỖ TRỢ, CHỈ GIỮ LẠI CÁC SKILL ĐÁNH GÂY DAME
		if not is_damage_attack(sk):
			continue

		# 2. LỌC ĐÚNG VŨ KHÍ NHÂN VẬT ĐANG CẦM (ví dụ Cái Bang không cầm bổng thì tuyệt đối không ra skill bổng)
		# sk.weapon_limit: -2 là không hạn chế; nếu != -2 thì bắt buộc phải đúng weapon_class
		if sk.weapon_limit != -2 and sk.weapon_limit != weapon_class:
			continue

		matching_skills.append(sk)

	## Luyện / Tinh anh offline (survivor_mode): vũ khí đang cầm có chiêu đánh xa thì CHỈ đưa chiêu đánh xa + chiêu bay nhảy;
	## không có (VD Thiên Vương Bang) mới đánh gần bằng chiêu hợp vũ khí.
	if GameManager.field_map.get("survivor_mode", false):
		var ranged := matching_skills.filter(is_ranged_attack)
		if not ranged.is_empty():
			matching_skills.assign(matching_skills.filter(func(sk): return is_ranged_attack(sk) or is_dash_attack(sk)))

	# Hiển thị hết toàn bộ các skill đánh từ 1x đến 15x tương thích với vũ khí đang cầm
	pool_skills = matching_skills

	# Đồng bộ sang PlayerStats
	var pool_ids: Array[String] = []
	for s in pool_skills:
		pool_ids.append(s.id)
	PlayerStats.survivor_pool = pool_ids
	PlayerStats.survivor_sect_id = sect_id
	
	print("SurvivorManager: Đã nạp %d kỹ năng đánh môn phái [%s] (vũ khí %d) vào danh sách Vượt Ải" % [pool_skills.size(), sect_id, weapon_class])

## Vào Vượt Ải / Luyện offline phải CẦM VŨ KHÍ (chưa hỏng): danh sách chiêu lọc theo vũ khí đang cầm, tay không thì phái
## chỉ còn vài chiêu (hoặc không còn) — bắt người chơi trang bị vũ khí trước. "" = được vào.
static func weapon_required_reason(profile: PlayerProfile) -> String:
	if profile == null:
		return ""
	var weapon: ItemInstance = profile.equipment.get(Equipment.Part.WEAPON)
	if weapon == null:
		return "⚠️ Hãy trang bị vũ khí trước khi vào Vượt Ải / Luyện — chiêu thức được chọn theo vũ khí đang cầm!"
	if ItemDurability.is_broken(weapon):
		return "⚠️ Vũ khí đã hỏng (độ bền 0) — sửa hoặc thay vũ khí khác trước khi vào Vượt Ải / Luyện!"
	return ""

## Bản đồ này có đi qua màn chọn chiêu Vượt Ải / Luyện offline không (Vượt Ải theo ải hoặc map Luyện survivor_mode).
static func entry_needs_weapon(map_entry: Dictionary) -> bool:
	if not GameModeManager.is_offline():
		return false
	return bool(map_entry.get("survivor_mode", false)) or (map_entry.has("stage") and map_entry["stage"] is StageData)

## ---------- Tiến trình Luyện offline: mỗi nhóm cấp (1x, 2x...) vượt lần lượt map 1 -> map 2 -> map 3 ...

## Thứ tự map trong nhóm cấp (1-based: map 1 = 1, map 2 = 2...) — theo MapCatalog.in_tier. 1 nếu không tìm thấy.
static func luyen_map_index(m: Dictionary) -> int:
	var mid := int(m.get("id", -1))
	var tier_maps := MapCatalog.in_tier(MapCatalog.tier_of_level(int(m.get("level", 10))))
	for i in tier_maps.size():
		if int(tier_maps[i].get("id", -1)) == mid:
			return i + 1
	return 1

## Hệ số máu quái theo thứ tự map trong nhóm cấp: map 1 x1, map 2 x2, map 3 x3...
static func luyen_hp_mult(m: Dictionary) -> int:
	return maxi(1, luyen_map_index(m))

## Thưởng khi qua 1 map Luyện / Tinh anh (hạ boss cuối đợt 3): {"gold", "exp"}. Luyện offline bạc x10; kinh nghiệm x10 nữa
## (StageRewards.offline_exp_mult). Dùng chung cho trận (cộng thật) và thẻ map (hiển thị trước).
## map_index: thứ tự map trong nhóm cấp — map càng sau EXP tăng dần (luyen_exp_step).
static func luyen_rewards(tier: int, offline_luyen: bool = true, map_index: int = 1) -> Dictionary:
	tier = maxi(1, tier)
	var mult := 10 if offline_luyen else 1
	var base_exp := 10000 * tier * mult * StageRewards.offline_exp_mult()
	return {"gold": 5000 * tier * mult, "exp": int(round(base_exp * luyen_exp_step(map_index)))}

## Hệ số EXP theo thứ tự map trong nhóm cấp: map 1 x1, map 2 x1.2, map 3 x1.4, map 4 x1.6, map 5 x1.8...
static func luyen_exp_step(map_index: int) -> float:
	return 1.0 + float(maxi(1, map_index) - 1) * 0.2

## Map Luyện liền TRƯỚC (bỏ qua map chưa xuất — không chơi được nên không bắt phải qua); {} = map đầu nhóm.
static func luyen_prev_map(m: Dictionary) -> Dictionary:
	var mid := int(m.get("id", -1))
	var prev := {}
	for t in MapCatalog.in_tier(MapCatalog.tier_of_level(int(m.get("level", 10)))):
		if int(t.get("id", -1)) == mid:
			return prev
		if MapCatalog.is_playable(t):
			prev = t
	return {}

## Đã mở map này chưa: map đầu nhóm luôn mở; map sau mở khi đã hạ boss cuối map liền trước. Map đã qua vẫn vào lại được
## (đánh lấy thêm sao). Online (phòng train chung) không áp dụng.
static func luyen_unlocked(profile: PlayerProfile, m: Dictionary) -> bool:
	if not GameModeManager.is_offline():
		return true
	var prev := luyen_prev_map(m)
	if prev.is_empty():
		return true
	return profile != null and profile.get_luyen_stars(int(prev.get("id", -1))) > 0

## Skill môn phái được đưa vào lựa chọn Vượt Ải / Luyện: chủ động, gây sát thương thật lên kẻ địch.
## Loại hào quang, buff bản thân và bùa chú trạng thái (is_state_skill) — VD Hỏa Liên Phần Hoa (Thiên Nhẫn) có
## target_enemy = true nhưng chỉ mang meleedamagereturn_p, đánh trúng quái không mất máu.
static func is_damage_attack(sk: SkillDefinition) -> bool:
	if sk == null or sk.is_aura or sk.category != SkillDefinition.SkillCategory.ACTIVE:
		return false
	if SectSkillController.is_self_buff(sk) or sk.is_state_skill():
		return false
	return sk.target_enemy or sk.is_main_attack or sk.base_damage > 0.0 or not sk.damage_types.is_empty()

## Chiêu BAY NHẢY: nhân vật lao / lướt tới mục tiêu rồi đánh (Đoạn Hồn Thích, Khốn Hổ Vân Tiếu, Táp Đạp Lưu Tinh...).
static func is_dash_attack(sk: SkillDefinition) -> bool:
	if sk == null or sk.vltk_skill_id <= 0:
		return false
	var d := VltkSkillData.skill(sk.vltk_skill_id, 1)
	return VltkSkillRunner.is_melee_supported(d) and int(d.get("form", 0)) in [VltkSkillRunner.MELEE_RUN_ATTACK, VltkSkillRunner.MELEE_MOVE_WITH_BLUR]

## Chiêu đánh xa: không phải đòn lao tới / đánh liên tiếp cận chiến và tầm đủ xa.
static func is_ranged_attack(sk: SkillDefinition) -> bool:
	if sk.vltk_skill_id > 0 and VltkSkillRunner.is_melee_supported(VltkSkillData.skill(sk.vltk_skill_id, 1)):
		return false
	return sk.get_attack_radius_at_level(1) >= RANGED_MIN_RADIUS

## Lấy cấp sao hiện tại của kỹ năng (0 nếu chưa học)
static func get_skill_star(skill_id: String) -> int:
	if not GameModeManager.is_offline() or (GameManager.game_mode != GameManager.GameMode.STAGE and not GameManager.field_map.get("survivor_mode", false)):
		return 1
	return int(active_skills.get(skill_id, 0))

## Học kỹ năng mới (1 sao) hoặc nâng thêm 1 sao (tối đa 5 sao)
static func add_or_upgrade_skill(skill_id: String) -> int:
	var cur: int = int(active_skills.get(skill_id, 0))
	if cur >= MAX_SKILL_STARS:
		return cur
	if cur == 0 and active_skills.size() >= MAX_SURVIVOR_SKILLS:
		return 0 # Đã đạt trần số lượng kỹ năng
	
	var next_star := cur + 1
	active_skills[skill_id] = next_star
	
	# Đồng bộ sang PlayerStats để tương thích ngược
	PlayerStats.survivor_skills[skill_id] = next_star
	PlayerStats.survivor_skills_changed.emit(PlayerStats.survivor_skills)
	
	if skills_updated.is_valid():
		skills_updated.call()
	return next_star

## Kiểm tra kỹ năng đã đạt trần 5 sao chưa
static func is_skill_maxed(skill_id: String) -> bool:
	return int(active_skills.get(skill_id, 0)) >= MAX_SKILL_STARS

## Tính số chiêu thức phóng thêm theo công thức GDD: N_tổng = N_gốc * Sao
static func get_extra_projectiles(skill_id: String, base_num: int = 1) -> int:
	var star := get_skill_star(skill_id)
	if star <= 1:
		return 0
	return base_num * (star - 1)

## Ghi nhận tiêu diệt quái và cộng điểm
static func add_kill(score_gain: int = 10) -> void:
	enemies_killed += 1
	current_score += score_gain
	PlayerStats.enemies_killed = enemies_killed
	PlayerStats.current_score = current_score

## Reset toàn bộ trạng thái Survivor khi kết thúc trận hoặc chuyển chế độ
static func reset() -> void:
	current_sect_id = ""
	pool_skills.clear()
	active_skills.clear()
	enemies_killed = 0
	current_score = 0
	SurvivorPerks.reset()
