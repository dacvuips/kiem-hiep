extends CharacterBody2D
class_name VltkMonster
## QUÁI VLTK GỐC chạy theo dữ liệu Npcs.txt + hình ảnh/skill nhập bởi tools/import_vltk_monsters.py:
##   - đi / đứng / bị đánh / chết với hình đúng từng động tác, 8 hướng, thời lượng theo số frame gốc (18 nhịp/giây);
##   - AI theo KNpcAI::ProcessAIType01 gốc (tuần tra, giữ vùng hoạt động, chọn skill 1-4 theo xác suất, đuổi tới tầm đánh);
##   - đánh bằng đúng skill 1-4 của quái (đạn/vùng nổ qua bộ máy chiêu VltkSkillCaster, nhắm vào người chơi).
## Dùng chung giao diện "quái" của game (nhóm "enemies", take_damage_from, StatusEffectController, combat_stats, camp) nên
## mọi skill của người chơi đánh được và tính trúng/né/kháng/độc/choáng như quái thường.
## Máu / sát thương / phòng thủ / chính xác theo cấp lấy từ công thức gốc VLTK (MonsterData.stat_at_level); quái nào
## chưa có dữ liệu gốc thì dùng chỉ số thử nghiệm suy từ cấp.

signal died(monster: VltkMonster)

const DamageNumberScene := preload("res://effects/damage_number.tscn")
const HealthBarScene := preload("res://ui/HealthBar.tscn")
const StatusControllerScript := preload("res://systems/effects/status_effect_controller.gd")

enum State { IDLE, WALK, ATTACK, HURT, DEAD }

const FPS := 18.0
## Đạn bắn ở 60% động tác (ATTACKACTION_EFFECT_PERCENT gốc) — giống VltkSkillRunner.
const ATTACK_FIRE_PERCENT := 0.6
## Cooldown đòn đánh xa mở màn: 4 giây (72 frame ở 18 FPS)
const RANGED_COOLDOWN_SECONDS := 4.0
const RANGED_COOLDOWN_FRAMES := RANGED_COOLDOWN_SECONDS * FPS
## Cooldown đòn đánh thường / cận chiến: 2 giây (36 frame ở 18 FPS)
const MELEE_COOLDOWN_SECONDS := 2.0
const MELEE_COOLDOWN_FRAMES := MELEE_COOLDOWN_SECONDS * FPS
const DEFAULT_ATTACK_RADIUS := 75.0
const CORPSE_STAY := 1.0
const CORPSE_FADE := 0.6

## VLTK gốc (NormalSync): gom sát thương theo chu kỳ (~0.2s) rồi mới hiển thị 1 số duy nhất,
## tránh spam số đè nhau khi trúng skill nhiều tia / hiệu ứng đa tầng.
const DAMAGE_BATCH_INTERVAL := 0.2
var _accumulated_damage: float = 0.0
var _damage_batch_timer: float = 0.0
## Đòn ĐẦU (lần đầu, hoặc sau FIRST_HIT_GAP bước không bị đánh) phải hiện số ngay, đòn sau mới gộp.
const FIRST_HIT_GAP := 60
const FIRST_RETRY := 0.03        ## giây: chưa có chỗ cho đòn đầu thì thử lại liên tục
var _last_hit_tick := -FIRST_HIT_GAP
var _first_hit := false

var monster_id: int = 0
var data: Dictionary = {}
var level: int = 1
## BOSS XANH (script server Revive: ~2% mỗi lần quái sinh): tên xanh dương, kháng 75% mọi loại, sát thương x3 (cấp 50+, thấp hơn thì x2),
## nhanh hơn, rớt 5 lần (DropTable.roll_blue_boss). Đặt TRƯỚC khi add_child.
var blue_boss: bool = false
## BOSS HOÀNG KIM (10 Đại Boss Hoàng Kim môn phái): tên vàng óng, hào quang, chỉ số cực cao, rơi bảo vật & trang bị hoàng kim.
var gold_boss: bool = false
## TIỂU HOÀNG KIM (Diệu Như, Liễu Thanh Thanh, Trương Tông Chính): bảo vật, bí kíp, thủy tinh.
var small_gold_boss: bool = false
## BOSS SÁT THỦ (Nhiếp Thí Trần truy nã): thưởng trang bị danh dự.
var killer_boss: bool = false
## CHẾ ĐỘ SURVIVOR VƯỢT ẢI (Đợt quái & Boss khổng lồ)
var is_survivor_monster: bool = false
var is_survivor_boss: bool = false
var scale_factor: float = 1.0:
	set(v):
		scale_factor = v
		if _sprite != null:
			_apply_scale_factor()
## Độ khó ĐỊA NGỤC (1-5 sao, 0 = map thường): máu, sát thương và tỉ lệ rơi đồ nhân số sao (DropTable.roll_hell). Đặt TRƯỚC khi add_child.
var hell_stars: int = 0
## false = quái đứng yên (tắt AI) — để xem hình hoặc để người chơi tập đánh.
var ai_enabled: bool = true
var camp: int = Camp.Type.ANIMAL
var combat_stats: CombatantStats
var health: float = 1.0
var max_health: float = 1.0
var drop_multiplier: int = 1
var disable_drops: bool = false
var exp_multiplier: float = 1.0
var damage_multiplier: float = 1.0
var damage_range_override: Vector2 = Vector2.ZERO
var status_controller: StatusEffectController
## Phe trong Chiến Trường / MOBA Tống Kim LOL ("song", "jin" hoặc "")
var battle_side: String = "":
	set(v):
		if battle_side == v:
			return
		if is_inside_tree() and battle_side != "":
			remove_from_group("side_" + battle_side)
		battle_side = v
		_update_side_color()
		if is_inside_tree() and battle_side != "":
			add_to_group("side_" + battle_side)

var last_attacker_side: String = ""
## Quái hiền (MonsterData.is_passive, cấp ≤ 10): chỉ đuổi đánh người chơi sau khi bị người chơi đánh.
var _provoked := false
var _name_plate: NamePlate = null

func _update_side_color() -> void:
	if _name_plate:
		if battle_side == "song":
			_name_plate.set_side_color(Color(0.25, 0.75, 1.0))
		elif battle_side == "jin":
			_name_plate.set_side_color(Color(1.0, 0.35, 0.35))
		else:
			_name_plate.set_side_color(Color.TRANSPARENT)
var target: Node2D = null

## MOBA Tống Kim LOL: lính hành quân 3 đường & tướng soái
var is_lane_creep: bool = false
var lane_waypoints: Array[Vector2] = []
var lane_waypoint_idx: int = 0
var moba_damage_multiplier: float = 1.0
var is_moba_general: bool = false
var _foe_search_timer: float = 0.0
var is_honor_defense_creep: bool = false

var _build: CombatantBuild
var _sprite: MonsterSprite
var _health_bar: Node2D
var _state: State = State.IDLE
var _action: String = "stand"
var _state_frames: float = 0.0   ## game frame đã trôi trong trạng thái này
var _state_len: float = 1.0      ## độ dài (game frame) của 1 vòng động tác
var _dir64: int = 0
var _origin_logic: Vector2 = Vector2.ZERO
var _cur_active: float = 0.0
var _walk_dest: Vector2 = Vector2.ZERO
var _next_ai_time: float = 0.0
var _game_time: float = 0.0
var _skill_ready: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]  ## ô 4 = đánh thường ảo (MonsterSkillAi.BASIC_SLOT)
## Mục tiêu đã bị quái ra chiêu (mở màn xong) — đổi mục tiêu thì mở màn lại bằng chiêu xa.
var _opened_target: Node2D = null
var _active_slot: int = 0
var _fired: bool = false
var _death_time: float = 0.0
var _max_radius: float = -1.0
var _last_walk_pos: Vector2 = Vector2.ZERO
var _stuck_time: float = 0.0
var _avoid_timer: float = 0.0
var _avoid_dir: Vector2 = Vector2.ZERO
var _replan_cooldown: float = 0.0
var _ghost_timer: float = 0.0
var allow_ghost_unstuck: bool = true
var force_ranged_skills: bool = false
var _nav_path: PackedVector2Array = PackedVector2Array()
var _nav_goal: Vector2 = Vector2.ZERO

## ONLINE: quái do game server điều khiển (net_eid != 0). Không chạy AI / không tự trừ máu: vị trí + động tác lấy từ
## server (nội suy), sát thương mình gây được báo lên server, chiêu của quái chỉ ra khi server báo (S_MATTACK).
var net_eid: int = 0
## > 0: máu cố định (bỏ qua máu theo cấp của bảng quái) — quái ải Thách Thức Thời Gian dùng máu gốc của script ải.
var hp_override: int = 0
var _net_buffer: Array = []       ## [{t, pos, dir, action, hp, flags}] theo giờ server
var _net_real_attack := false     ## đòn đang ra nhắm vào chính mình -> gây sát thương thật
var _last_predicted_dmg_ms: int = 0 ## thời điểm gần nhất client gây sát thương (chống rubberband máu)
const NET_HP_RESYNC_MS := 800        ## không đánh quá lâu chừng này -> thanh máu lấy lại theo server
const NET_INTERP_DELAY_MS := 140.0

## Tạo quái `monster_id` (STT Npcs.txt) cấp `lvl` tại `world_pos`. null nếu không có dữ liệu.
## `series_override` 0-4 (Kim..Thổ) = ép hệ ngũ hành của quái này (dùng để thử tương khắc); -1 = theo bảng quái gốc.
static func spawn(parent: Node, id: int, lvl: int, world_pos: Vector2, with_ai: bool = true, series_override: int = -1) -> VltkMonster:
	var m := MonsterData.monster(id)
	if m.is_empty() or parent == null:
		return null
	var node := VltkMonster.new()
	node.monster_id = id
	node.data = m
	if series_override >= 0 and series_override <= 4:
		node.data = m.duplicate()   ## không ghi đè vào bảng quái dùng chung
		node.data["series"] = series_override
	node.level = maxi(1, lvl)
	node.ai_enabled = with_ai
	node.position = world_pos
	parent.add_child(node)
	return node

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	add_to_group("enemies")
	collision_layer = 4
	collision_mask = 32
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 10.0
	shape.shape = circle
	add_child(shape)

	_sprite = MonsterSprite.new()
	add_child(_sprite)
	GameSettings.mark_monster_body(_sprite)   ## Cài đặt "Tắt ảnh quái": ẩn hình, giữ tên + máu
	_sprite.set_resource(str(data.get("res", "")))

	status_controller = StatusControllerScript.new()
	status_controller.name = "StatusEffectController"
	add_child(status_controller)
	status_controller.stats_changed.connect(refresh_combat_stats)
	status_controller.state_applied.connect(_on_state_applied)

	_health_bar = HealthBarScene.instantiate()
	add_child(_health_bar)
	_health_bar.position = Vector2(0, -_sprite.get_height() - 10.0)   ## thanh máu cao 40px, gốc ở GIỮA -> đặt x = 0 cho căn giữa quái
	if not gold_boss and data.get("is_boss", false):
		var bt := str(data.get("boss_type", ""))
		if bt == "gold":
			gold_boss = true
		elif bt == "small_gold":
			small_gold_boss = true
		elif bt == "killer":
			killer_boss = true

	_name_plate = NamePlate.new()
	add_child(_name_plate)
	_name_plate.setup(str(data.get("name", "")).strip_edges(), clampi(int(data.get("series", 0)), 0, 4) as ElementTypes.ElementType, blue_boss, gold_boss or small_gold_boss)
	_name_plate.place_above(_health_bar)
	_update_side_color()
	if scale_factor != 1.0:
		_apply_scale_factor()
	elif gold_boss:
		_sprite.scale = Vector2(1.25, 1.25)
	elif small_gold_boss:
		_sprite.scale = Vector2(1.15, 1.15)

	_origin_logic = VltkMath.to_logic(global_position)
	_cur_active = float(data.get("active", 700))
	_dir64 = randi() % VltkMath.MAX_DIR
	_apply_level_script()
	_build_stats()
	if battle_side != "":
		add_to_group("side_" + battle_side)
	_enter(State.IDLE, "stand")
	## Vẽ ngay tư thế đứng: quái online (net_eid) chỉ đổi tư thế khi có gói trạng thái từ server, quái offline chờ
	## _physics_process -> không vẽ sẵn thì vài khung đầu (online có khi cả giây) quái không có hình.
	_sprite.set_pose(_action, _dir64, 0.0)

func _apply_scale_factor() -> void:
	if _sprite == null or scale_factor == 1.0:
		return
	_sprite.scale = Vector2(scale_factor, scale_factor)
	var h := _sprite.get_height() * scale_factor
	if _health_bar != null:
		_health_bar.position = Vector2(0, -h - 15.0)
	if _name_plate != null:
		_name_plate.position = Vector2(0, -h - 45.0)
	for child in get_children():
		if child is CollisionShape2D and child.shape is CircleShape2D:
			(child.shape as CircleShape2D).radius = clampf(10.0 * (scale_factor * 0.4), 10.0, 50.0)

## SCRIPT CẤP GỐC (npclevelscript qua MonsterData.level_table): engine gốc gọi lúc sinh quái với HỆ + CẤP của điểm sinh ->
## chiêu Skill1-4 + cấp chiêu Level1-4 (VD animal.lua: cận chiến ngũ hành 419..423 theo hệ), tham số AI; chỉ số (máu, chính xác,
## phòng thủ, sát thương) đọc ở MonsterData.stat_at_level, kháng + sát thương cơ bản ở _apply_vltk_stats. Quái không có script giữ
## dữ liệu Npcs.txt như cũ.
var _level_table: Dictionary = {}

func _apply_level_script() -> void:
	data = MonsterData.apply_level_script(data, monster_id, level)   ## cùng hàm với quái game server (ServerMonster)
	_level_table = data.get("level_table", {})
	_max_radius = -1.0

## Kháng (%) + sát thương cơ bản của script cấp -> CombatantStats (cùng trường như người chơi): *DamageBase = ngoại công,
## *MagicBase = nội công (cộng vào chiêu ngoại / nội công tương ứng ở _make_hit_stats).
const LEVEL_RESISTS := {"PhysicsResist": CombatFormulas.DamageType.PHYSICS, "ColdResist": CombatFormulas.DamageType.COLD,
	"FireResist": CombatFormulas.DamageType.FIRE, "LightResist": CombatFormulas.DamageType.LIGHT,
	"PoisonResist": CombatFormulas.DamageType.POISON}
## Thứ tự mảng data["resist_max"] (cột *ResistMax của Npcs.txt, tools/import_vltk_monsters.py).
const RESIST_MAX_ORDER := ["FireResist", "ColdResist", "LightResist", "PoisonResist", "PhysicsResist"]
const LEVEL_ELEMENT_BASES := {"Poison": CombatFormulas.DamageType.POISON, "Cold": CombatFormulas.DamageType.COLD,
	"Fire": CombatFormulas.DamageType.FIRE, "Lighting": CombatFormulas.DamageType.LIGHT}

func _apply_level_combat(stats: CombatantStats) -> void:
	if _level_table.is_empty():
		return
	var caps: Array = data.get("resist_max", [])
	for field in LEVEL_RESISTS:
		var type: int = LEVEL_RESISTS[field]
		var at := RESIST_MAX_ORDER.find(field)
		var cap := int(caps[at]) if at >= 0 and at < caps.size() and int(caps[at]) > 0 else 75
		stats.resist_percent[type] = mini(MonsterData.level_value(_level_table, field, level), cap)
		stats.resist_percent_cap[type] = cap
	stats.add_physics_damage = maxi(0, MonsterData.level_value(_level_table, "PhysicalDamageBase", level))
	stats.add_physics_magic = maxi(0, MonsterData.level_value(_level_table, "PhysicalMagicBase", level))
	for name in LEVEL_ELEMENT_BASES:
		var type: int = LEVEL_ELEMENT_BASES[name]
		var outer := MonsterData.level_value(_level_table, name + "DamageBase", level)
		var inner := MonsterData.level_value(_level_table, name + "MagicBase", level)
		if outer > 0:
			stats.outer_element_damage[type] = Vector2i(outer, outer)
		if inner > 0:
			stats.inner_element_damage[type] = Vector2i(inner, inner)

## Chỉ số thử nghiệm theo cấp: máu theo Vitality, trúng/né theo Dexterity, ngũ hành theo Series gốc.
func _build_stats() -> void:
	_build = CombatantBuild.new()
	_build.level = level
	_build.element = clampi(int(data.get("series", 0)), 0, 4) as ElementTypes.ElementType
	_build.camp = camp
	var life_k := float(data.get("life_param", 100)) / 100.0
	_build.vitality = int((20 + level * 6) * life_k)
	_build.dexterity = 10 + level * 3
	_build.strength = 10 + level * 3
	_build.energy = 10
	combat_stats = CombatantStats.build(_build)
	_apply_vltk_stats(combat_stats)
	max_health = maxf(1.0, float(combat_stats.max_hp))
	health = max_health
	if _health_bar != null:
		_health_bar.set_max_health(max_health)

## Ghi đè máu / chính xác / phòng thủ bằng số gốc theo cấp (máu thử nghiệm theo Vitality bị thay).
func _apply_vltk_stats(stats: CombatantStats) -> void:
	var life := MonsterData.stat_at_level(data, "life", level)
	if life >= 0:
		stats.max_hp = maxi(1, life)
	if hp_override > 0:
		stats.max_hp = hp_override
	stats.max_hp *= _hell_mult()
	var ar := MonsterData.stat_at_level(data, "attack_rating", level)
	if ar >= 0:
		stats.attack_rating = ar
	var def := MonsterData.stat_at_level(data, "defense", level)
	if def >= 0:
		stats.defense = def
	_apply_level_combat(stats)
	if gold_boss:
		if hp_override <= 0:
			var base_hp := int(data.get("life", 18000000))
			stats.max_hp = maxi(stats.max_hp, base_hp)
		stats.attack_rating = maxi(stats.attack_rating, int(data.get("attack_rating", 6000)))
		stats.defense = maxi(stats.defense, int(data.get("defense", 8000)))
		for type in [CombatFormulas.DamageType.PHYSICS, CombatFormulas.DamageType.COLD, CombatFormulas.DamageType.FIRE, CombatFormulas.DamageType.LIGHT, CombatFormulas.DamageType.POISON]:
			stats.resist_percent[type] = maxi(int(stats.resist_percent.get(type, 0)), 85)
			stats.resist_percent_cap[type] = maxi(int(stats.resist_percent_cap.get(type, 0)), 85)
	elif small_gold_boss:
		if hp_override <= 0:
			var base_hp := int(data.get("life", 15000000))
			stats.max_hp = maxi(stats.max_hp, base_hp)
		stats.attack_rating = maxi(stats.attack_rating, int(data.get("attack_rating", 5500)))
		stats.defense = maxi(stats.defense, int(data.get("defense", 7000)))
		for type in [CombatFormulas.DamageType.PHYSICS, CombatFormulas.DamageType.COLD, CombatFormulas.DamageType.FIRE, CombatFormulas.DamageType.LIGHT, CombatFormulas.DamageType.POISON]:
			stats.resist_percent[type] = maxi(int(stats.resist_percent.get(type, 0)), 80)
			stats.resist_percent_cap[type] = maxi(int(stats.resist_percent_cap.get(type, 0)), 80)
	elif blue_boss:
		for type in [CombatFormulas.DamageType.PHYSICS, CombatFormulas.DamageType.COLD, CombatFormulas.DamageType.FIRE, CombatFormulas.DamageType.LIGHT, CombatFormulas.DamageType.POISON]:
			stats.resist_percent[type] = 75
			stats.resist_percent_cap[type] = maxi(int(stats.resist_percent_cap.get(type, 0)), 75)

## Dựng lại chỉ số khi dính/hết buff-bùa (giữ nguyên % máu) — như Enemy.refresh_combat_stats.
func refresh_combat_stats() -> void:
	if _build == null:
		return
	var ratio := health / max_health if max_health > 0.0 else 1.0
	combat_stats = CombatantStats.build(_build, status_controller.get_state_attrib_sources())
	_apply_vltk_stats(combat_stats)
	max_health = maxf(1.0, float(combat_stats.max_hp))
	health = max_health * ratio
	if _health_bar != null:
		_health_bar.set_max_health(max_health)
	_health_bar.set_health(health)

func get_ground_position() -> Vector2:
	return global_position

## Chiều cao thân (để bấm chọn mục tiêu).
func get_body_height() -> float:
	return _sprite.get_height() if _sprite != null else 60.0

func is_dead() -> bool:
	return _state == State.DEAD

## Quái đang giao chiến với `node` (nhắm vào nó và nó trong tầm nhìn — như _ai_think khoá địch). Auto dùng để tự vệ.
func is_engaging(node: Node2D) -> bool:
	if node != null and node.is_in_group("player") and PlayerStealth.local_hidden():
		return false
	var base_vis := float(data.get("vision", 400))
	var max_vis: float = base_vis
	return node != null and target == node and not is_dead() and max_vis > 0.0 \
		and VltkMath.to_logic(global_position).distance_to(VltkMath.logic_of(node)) <= max_vis

# ---------------------------------------------------------------- trạng thái / hoạt ảnh

func _enter(state: State, action: String) -> void:
	var action_changed := (_action != action or _state != state)
	_state = state
	_action = action
	if action_changed:
		_steer_wait = 0
		_steer_frames = 0.0
		_steer_phased = false
		_state_frames = 0.0
		_state_len = float(MonsterData.action_frames(data, action))
		_play_action_sound(action)
	if state == State.WALK:
		_last_walk_pos = global_position
	else:
		_stuck_time = 0.0
		_avoid_timer = 0.0
		_ghost_timer = 0.0

## KNpcRes::PlaySound — phát tiếng của động tác khi động tác bắt đầu (bảng npc动作声音表: quái → động tác → wav).
func _play_action_sound(action: String) -> void:
	var stream := VltkSound.npc(str(data.get("res", "")), action)
	if stream != null:
		SfxManager.play(stream, global_position)

func _progress(loop: bool) -> float:
	if loop:
		return fmod(_state_frames, _state_len) / _state_len
	return clampf(_state_frames / _state_len, 0.0, 1.0)

func _process(delta: float) -> void:
	if net_eid != 0:
		_process_net(delta)

## Băng sát: nhịp hành động (động tác, ra đòn, nghĩ) chậm 1/2 — StatusEffectController.action_time_scale (bước đi đã chậm
## riêng qua move_speed_multiplier trong _tick_walk nên _tick_walk vẫn nhận `frames` đủ).
func _action_scale() -> float:
	return status_controller.action_time_scale() if status_controller != null else 1.0

func _physics_process(delta: float) -> void:
	var frames := delta * FPS
	_game_time += frames * _action_scale()
	if _replan_cooldown > 0.0:
		_replan_cooldown -= delta
	if _damage_batch_timer > 0.0:
		_damage_batch_timer -= delta
		if _damage_batch_timer <= 0.0:
			_flush_damage_number()
	if _state == State.DEAD:
		_tick_dead(delta, frames)
		return
	if net_eid != 0:
		return
	# Với lính lane MOBA: nếu mục tiêu hiện tại chạy xa quá 450px hoặc đã chết -> BỎ MỤC TIÊU ngay để không dí đuổi player
	if is_lane_creep and target != null and is_instance_valid(target):
		if global_position.distance_to(target.global_position) > 450.0 or (target.has_method("is_dead") and target.is_dead()):
			target = null

	if is_honor_defense_creep:
		_foe_search_timer -= delta
		var cur_is_support_boss: bool = (
			target != null
			and is_instance_valid(target)
			and not (target.has_method("is_dead") and target.is_dead())
			and (target.is_in_group("ally_boss") or target.is_in_group("support_boss") or target.get("is_ally_boss") == true or target.get("is_support_boss") == true)
		)

		if cur_is_support_boss:
			var vis_range := maxf(float(data.get("vision", 400)), 500.0)
			var keep_range := vis_range * 1.5
			var d_logic := VltkMath.to_logic(global_position).distance_to(VltkMath.logic_of(target))
			var d_world := global_position.distance_to(target.global_position)
			if minf(d_logic, d_world) > keep_range:
				target = null
				cur_is_support_boss = false

		if target == null or not is_instance_valid(target) or (target.has_method("is_dead") and target.is_dead()) or _foe_search_timer <= 0.0:
			_foe_search_timer = 0.25
			var support_boss := _find_nearest_support_boss()
			if support_boss != null:
				# Ưu tiên tuyệt đối nhắm boss hỗ trợ của người chơi khi nhìn thấy
				target = support_boss
			elif target == null or not is_instance_valid(target) or (target.has_method("is_dead") and target.is_dead()):
				var pillar := get_tree().get_first_node_in_group("honor_pillar") as Node2D
				target = pillar
	elif is_survivor_monster or is_survivor_boss:
		if PlayerStealth.local_hidden() and target != null and target.is_in_group("player"):
			target = null
		elif target == null or not is_instance_valid(target) or (target.has_method("is_dead") and target.is_dead()):
			var p_node := get_tree().get_first_node_in_group("player") as Node2D
			if p_node and is_instance_valid(p_node) and not (p_node.has_method("is_dead") and p_node.is_dead()) and not PlayerStealth.local_hidden():
				target = p_node
	elif target == null or not is_instance_valid(target) or (target.has_method("is_dead") and target.is_dead()) or (target.is_in_group("player") and (target.get("has_moved") == false or PlayerStealth.local_hidden())):
		target = null
		if battle_side != "":
			_foe_search_timer -= delta
			if _foe_search_timer <= 0.0:
				_foe_search_timer = 0.35
				var foe := "jin" if battle_side == "song" else "song"
				target = _find_nearest_foe(foe)
		else:
			if PlayerStealth.local_hidden():
				target = null
			else:
				var support_boss := _find_nearest_support_boss()
				if support_boss != null:
					target = support_boss
				else:
					var p_node := get_tree().get_first_node_in_group("player") as Node2D
					if p_node and is_instance_valid(p_node) and not (p_node.has_method("is_dead") and p_node.is_dead()) and int(data.get("ai_mode", 0)) > 0:
						if p_node.get("has_moved") == false:
							target = null
						elif MonsterData.is_passive(data, level) and not _provoked:
							target = null
						else:
							var vis_range: float = maxf(float(data.get("vision", 400)), 450.0)
							if VltkMath.to_logic(global_position).distance_to(VltkMath.logic_of(p_node)) <= vis_range:
								target = p_node
							else:
								target = null
					else:
						target = null
	elif is_lane_creep and battle_side != "":
		# Định kỳ quét lại xem có kẻ thù nào ở gần hơn không ("địch gần nhất là đánh")
		_foe_search_timer -= delta
		if _foe_search_timer <= 0.0:
			_foe_search_timer = 0.45
			var foe := "jin" if battle_side == "song" else "song"
			var nearer := _find_nearest_foe(foe)
			if nearer != null and nearer != target:
				var d_curr := global_position.distance_squared_to(target.global_position)
				var d_near := global_position.distance_squared_to(nearer.global_position)
				if d_near < d_curr * 0.6:
					target = nearer
	elif not is_lane_creep and battle_side == "":
		# Quái đang nhắm player nhưng có boss hỗ trợ trong tầm nhìn -> ưu tiên chuyển mục tiêu sang boss hỗ trợ
		_foe_search_timer -= delta
		if _foe_search_timer <= 0.0:
			_foe_search_timer = 0.35
			var is_targeting_boss: bool = false
			if target != null and is_instance_valid(target):
				is_targeting_boss = target.is_in_group("ally_boss") or target.is_in_group("support_boss") or target.get("is_support_boss") == true or target.get("is_ally_boss") == true
			if not is_targeting_boss:
				var support_boss := _find_nearest_support_boss()
				if support_boss != null:
					target = support_boss
	var frozen := GameManager.is_game_over or status_controller.is_stunned
	_state_frames += frames * _action_scale()
	velocity = Vector2.ZERO
	if not frozen and status_controller.is_confused and _state != State.HURT:
		_tick_confused(frames)
	elif not frozen:
		match _state:
			State.WALK:
				_steer(frames)
			State.ATTACK:
				_tick_attack()
			State.HURT:
				if _state_frames >= _state_len:
					_enter(State.IDLE, "stand")
		if ai_enabled and (_state == State.IDLE or _state == State.WALK):
			if _game_time >= _next_ai_time:
				_next_ai_time = _game_time + float(maxi(1, int(data.get("ai_max_time", 10))))
				_ai_think()
	if _ghost_timer > 0.0:
		_ghost_timer -= get_physics_process_delta_time()
	var ignore_obs: bool = _ghost_timer > 0.0
	velocity = VltkWorld.slide_velocity(global_position, velocity, get_physics_process_delta_time(), false, ignore_obs)
	move_and_slide()
	if is_moba_general:
		var here_logic := VltkMath.to_logic(global_position)
		if here_logic.distance_to(_origin_logic) > TongKimLolRules.GENERAL_CAMP_RADIUS:
			var clamped_logic := _origin_logic + (here_logic - _origin_logic).normalized() * TongKimLolRules.GENERAL_CAMP_RADIUS
			global_position = VltkMath.to_world(clamped_logic)
	var looping := _state == State.IDLE or _state == State.WALK
	_sprite.set_pose(_action, _dir64, _progress(looping))

## Tính tọa độ áp sát quanh mục tiêu (Vây bọc 360 độ):
## Thay vì tất cả quái vật dồn vào cùng 1 điểm tâm người chơi, mỗi quái tiếp cận theo vành đai xung quanh
## (bán kính 55 logic px), giúp các quái tự động tản ra bao vây các hướng (trước, sau, trái, phải).
func _target_approach_pos(target_node: Node2D) -> Vector2:
	if target_node == null or not is_instance_valid(target_node):
		return Vector2.ZERO
	var t_logic := VltkMath.logic_of(target_node)
	var here := VltkMath.to_logic(global_position)
	var diff := here - t_logic
	var desired_dist := 55.0
	if diff.length_squared() < 4.0:
		var angle := (int(get_instance_id()) % 8) * (PI * 0.25)
		return t_logic + Vector2(cos(angle), sin(angle)) * desired_dist
	return t_logic + diff.normalized() * desired_dist

## Hỗn loạn: bỏ mục tiêu, không nghĩ / không ra đòn, đi bộ theo hướng ngẫu nhiên (đổi mỗi 10 frame).
var _confused_heading := Vector2.ZERO

func _tick_confused(frames: float) -> void:
	target = null
	var heading := status_controller.confused_direction(get_physics_process_delta_time())
	if _state != State.WALK or heading != _confused_heading:
		_confused_heading = heading
		_walk_to(VltkMath.to_logic(global_position) + heading * 100.0)
	_tick_walk(frames)

## Quái đang dí mà còn XA tầm dừng (> FAR_MARGIN): tính lại lái đường / né / kẹt mỗi FAR_STEER_TICKS bước, giữa các lần đó đi
## tiếp theo vận tốc cũ (vẫn trượt vật cản + di chuyển từng bước nên không giật). Tới gần thì tính đủ mỗi bước như cũ.
const FAR_STEER_TICKS := 4
const FAR_MARGIN := 140.0      ## px logic ngoài tầm dừng
var _steer_wait := 0
var _steer_frames := 0.0       ## game frame dồn lại từ lần tính trước
var _steer_velocity := Vector2.ZERO
var _steer_phased := false

func _steer(frames: float) -> void:
	_steer_frames += frames
	if _steer_wait > 0 and target != null and is_instance_valid(target):
		_steer_wait -= 1
		velocity = _steer_velocity
		return
	var f := _steer_frames
	_steer_frames = 0.0
	_steer_wait = 0
	_tick_walk(f)
	_steer_velocity = velocity
	if _state == State.WALK and target != null and is_instance_valid(target) and not is_lane_creep and not is_moba_general:
		var stop := _walk_stop_radius()
		if VltkMath.to_logic(global_position).distance_squared_to(VltkMath.logic_of(target)) > (stop + FAR_MARGIN) * (stop + FAR_MARGIN):
			## Lần đầu sau khi bắt đầu đi: lệch nhịp theo từng con -> cả đợt quái sinh cùng lúc không dồn tính vào 1 bước.
			_steer_wait = FAR_STEER_TICKS - 1 if _steer_phased else int(get_instance_id()) % FAR_STEER_TICKS
			_steer_phased = true

## Cự ly dừng lại khi dí mục tiêu, theo chiêu đang chọn. Gọi mỗi bước lúc đi -> nhớ lại STOP_TTL giây.
const STOP_TTL := 15            ## bước vật lý (~0,25 giây)
var _stop_rad := 0.0
var _stop_slot := -1
var _stop_until := 0
func _walk_stop_radius() -> float:
	var now := Engine.get_physics_frames()
	if _stop_slot != _active_slot or now >= _stop_until:
		_stop_slot = _active_slot
		_stop_until = now + STOP_TTL
		var attack_rad := _skill_radius(_active_slot)
		var is_closing_in := (_active_slot == MonsterSkillAi.BASIC_SLOT) or (attack_rad <= MonsterSkillAi.MELEE_RADIUS)
		_stop_rad = 60.0 if is_closing_in else (attack_rad * 0.85)
	return _stop_rad

func _tick_walk(frames: float) -> void:
	var here := VltkMath.to_logic(global_position)
	var to_dest := _walk_dest - here
	var speed_mult: float = status_controller.move_speed_multiplier if status_controller != null else 1.0
	var speed_val := float(data.get("run_speed", data.get("walk_speed", 7))) if (target != null and is_instance_valid(target)) else float(data.get("walk_speed", 6))
	var step := maxf(speed_val, 6.0) * frames * speed_mult
	var stop_rad := _walk_stop_radius()

	# Khi đang dí mục tiêu: liên tục cập nhật điểm áp sát vây bọc quanh mục tiêu
	if target != null and is_instance_valid(target) and not GameManager.is_game_over:
		var target_logic := VltkMath.logic_of(target)
		var approach_pos := _target_approach_pos(target)
		var approach_world := VltkMath.to_world(approach_pos)
		var dist_to_target := here.distance_to(target_logic)
		# Nếu đã vào cự ly tấn công cận chiến: dừng lại đứng tấn công hoặc chờ hồi chiêu
		if dist_to_target <= stop_rad:
			_enter(State.IDLE, "stand")
			_stuck_time = 0.0
			_avoid_timer = 0.0
			var d := VltkMath.dir_between(here, target_logic)
			if d >= 0:
				_dir64 = d
			return
		if _nav_goal.distance_to(approach_world) > 35.0:
			_walk_to(approach_pos)
			to_dest = _walk_dest - here

	# Khi đã tới gần nút đường dẫn A* hiện tại
	if to_dest.length() <= maxf(step, 16.0):
		if _nav_path.size() > 1:
			_nav_path.remove_at(0)
			_walk_dest = VltkMath.to_logic(_nav_path[0])
			to_dest = _walk_dest - here
		elif _nav_path.size() == 1:
			_nav_path.clear()
			if _nav_goal != Vector2.ZERO:
				_walk_dest = VltkMath.to_logic(_nav_goal)
				to_dest = _walk_dest - here
			else:
				if target != null and is_instance_valid(target) and not GameManager.is_game_over:
					var target_logic := VltkMath.logic_of(target)
					if here.distance_to(target_logic) > stop_rad:
						_walk_to(_target_approach_pos(target))
						to_dest = _walk_dest - here
					else:
						_enter(State.IDLE, "stand")
						_stuck_time = 0.0
						_avoid_timer = 0.0
						return
				else:
					_enter(State.IDLE, "stand")
					_stuck_time = 0.0
					_avoid_timer = 0.0
					return
		elif to_dest.length() <= maxf(step, 6.0):
			if target != null and is_instance_valid(target) and not GameManager.is_game_over:
				var target_logic := VltkMath.logic_of(target)
				if here.distance_to(target_logic) > stop_rad:
					_walk_to(_target_approach_pos(target))
					to_dest = _walk_dest - here
				else:
					_enter(State.IDLE, "stand")
					_stuck_time = 0.0
					_avoid_timer = 0.0
					return
			else:
				_enter(State.IDLE, "stand")
				_stuck_time = 0.0
				_avoid_timer = 0.0
				return

	# Phát hiện vướng vật cản (quái không di chuyển được dù đang trong trạng thái WALK)
	var delta := frames / float(FPS)
	var moved_dist := global_position.distance_to(_last_walk_pos)
	_last_walk_pos = global_position
	if moved_dist < 1.0 and step > 1.0:
		_stuck_time += delta
	else:
		_stuck_time = maxf(0.0, _stuck_time - delta * 2.0)

	# Tự động tìm lại đường A* mới từ vị trí hiện tại khi bị kẹt > 0.25s (kèm cooldown tránh spam A* mỗi frame)
	if _stuck_time >= 0.25 and _replan_cooldown <= 0.0 and _nav_goal != Vector2.ZERO:
		_replan_cooldown = 0.5
		var w := VltkWorld.current
		if w != null and w._nav != null:
			var replanned := VltkWorld.find_path(global_position, _nav_goal)
			if replanned.size() > 0:
				_nav_path = replanned
				_walk_dest = VltkMath.to_logic(_nav_path[0])
				to_dest = _walk_dest - here

	# Nếu bị kẹt góc hẹp > 0.8s: kích hoạt chế độ ghost 0.4s để trượt thoát khỏi mép vật cản
	if allow_ghost_unstuck and _stuck_time >= 0.8:
		_ghost_timer = 0.4

	# Bỏ qua waypoint nếu bị kẹt vật cản quá 1.5 giây (dành cho lính hành quân is_lane_creep)
	if is_lane_creep and _stuck_time >= 1.5 and not lane_waypoints.is_empty():
		if lane_waypoint_idx < lane_waypoints.size() - 1:
			lane_waypoint_idx += 1
			_nav_goal = lane_waypoints[lane_waypoint_idx]
			_nav_path.clear()
			_walk_dest = VltkMath.to_logic(_nav_goal)
		_stuck_time = 0.0
		_avoid_timer = 0.0

	var dir_norm := to_dest.normalized()
	var move_dir := dir_norm

	# Cơ chế lách vật cản góc hẹp / lách qua quái khác đứng chắn:
	if _avoid_timer > 0.0:
		_avoid_timer -= delta
		move_dir = _avoid_dir
	elif _stuck_time >= 0.15 and target != null:
		# Bị quái khác đứng chắn phía trước: tự động lách sang 2 bên (xoay 45-60 độ quanh mục tiêu)
		# để trượt vòng qua quái đồng minh và tiếp tục áp sát vào vị trí trống
		var flank_sign := 1.0 if (int(get_instance_id()) % 2 == 0) else -1.0
		var flank_candidates: Array[Vector2] = [
			dir_norm.rotated(flank_sign * PI * 0.25),
			dir_norm.rotated(-flank_sign * PI * 0.25),
			dir_norm.rotated(flank_sign * PI * 0.4),
			dir_norm.rotated(-flank_sign * PI * 0.4),
		]
		var w := VltkWorld.current
		var best_cand := Vector2.ZERO
		for cand in flank_candidates:
			if w != null:
				var test_pos := global_position + VltkMath.to_world(cand * 28.0)
				if not w._blocked_at(test_pos):
					best_cand = cand
					break
			else:
				best_cand = cand
				break
		if best_cand != Vector2.ZERO:
			_avoid_dir = best_cand
			_avoid_timer = 0.3
			move_dir = best_cand
	elif _stuck_time >= 0.25:
		var best_cand := Vector2.ZERO
		var candidates: Array[Vector2] = [
			dir_norm.rotated(PI * 0.17),
			dir_norm.rotated(-PI * 0.17),
			dir_norm.rotated(PI * 0.25),
			dir_norm.rotated(-PI * 0.25),
		]
		var w := VltkWorld.current
		for cand in candidates:
			if w != null:
				var test_pos := global_position + VltkMath.to_world(cand * 28.0)
				if not w._blocked_at(test_pos):
					best_cand = cand
					break
			else:
				best_cand = cand
				break
		if best_cand != Vector2.ZERO:
			_avoid_dir = best_cand
			_avoid_timer = 0.2
			move_dir = best_cand

	# Khi có mục tiêu và không trong nhịp né lách: đảm bảo move_dir luôn hướng tới mục tiêu
	if _avoid_timer <= 0.0 and target != null and is_instance_valid(target):
		var to_tgt := (VltkMath.logic_of(target) - here).normalized()
		if move_dir.dot(to_tgt) < 0.2:
			move_dir = to_tgt

	var dir := VltkMath.dir_between(Vector2.ZERO, move_dir)
	if dir >= 0:
		_dir64 = dir
	var speed_logic := move_dir * speed_val * (1.25 if blue_boss else 1.0) * FPS * speed_mult
	velocity = VltkMath.to_world(speed_logic)

func _walk_to(dest_logic: Vector2) -> void:
	if is_moba_general:
		var d := dest_logic.distance_to(_origin_logic)
		if d > TongKimLolRules.GENERAL_CAMP_RADIUS:
			dest_logic = _origin_logic + (dest_logic - _origin_logic).normalized() * TongKimLolRules.GENERAL_CAMP_RADIUS

	var dest_world := VltkMath.to_world(dest_logic)
	var w := VltkWorld.current
	var here := VltkMath.to_logic(global_position)
	# Với lính lane MOBA: các mốc waypoint đã đi theo lộ trình chuẩn né góc/vật cản, đi thẳng theo mốc không cần spam A*
	if not is_lane_creep and w != null and w._nav != null and global_position.distance_to(dest_world) > 40.0:
		if _nav_path.is_empty() or _nav_goal.distance_to(dest_world) > 40.0:
			_nav_goal = dest_world
			var path := VltkWorld.find_path(global_position, dest_world)
			if not path.is_empty():
				_nav_path = path
				# Loại bỏ các nút ở phía sau lưng hoặc quá gần điểm đứng để không bao giờ đi giật lùi
				while _nav_path.size() > 1:
					var p0_logic := VltkMath.to_logic(_nav_path[0])
					if (p0_logic - here).length() < 20.0 or (p0_logic - here).dot(dest_logic - here) <= 0.0:
						_nav_path.remove_at(0)
					else:
						break
				_walk_dest = VltkMath.to_logic(_nav_path[0])
			else:
				_nav_path = PackedVector2Array([dest_world])
				_walk_dest = dest_logic
	else:
		_nav_path.clear()
		_nav_goal = dest_world
		_walk_dest = dest_logic

	var d := VltkMath.dir_between(here, _walk_dest)
	if d >= 0:
		_dir64 = d

	if _state != State.WALK:
		_enter(State.WALK, "walk")

# ---------------------------------------------------------------- AI (KNpcAI::ProcessAIType01 gốc)

## Tham số AI: AI loại 1 dùng đúng AIParam1-9 của quái; loại khác (khác cách đọc tham số) dùng giá trị chung hợp lý.
func _ai_params() -> Array:
	if data.has("ai_params") and not (data["ai_params"] as Array).is_empty():
		return data["ai_params"]
	return [30, 25, 25, 25, 25, 25, 25, 0, 0]

func _skill_data(slot: int) -> Dictionary:
	var sk: Array = MonsterSkillAi.slot_skill(data["skills"], slot)
	if int(sk[0]) <= 0:
		return {}
	var lvl: int = int(sk[1])
	if gold_boss or small_gold_boss or is_in_group("bosses") or is_in_group("viem_de") or level >= 90:
		lvl = maxi(lvl, 20)
	return VltkSkillData.skill(int(sk[0]), lvl)

func _skill_radius(slot: int) -> float:
	var s := _skill_data(slot)
	var rad := float(s.get("attack_radius", DEFAULT_ATTACK_RADIUS)) if not s.is_empty() else DEFAULT_ATTACK_RADIUS
	var is_melee_skill := int(s.get("melee", 0)) == 1
	var anim_id := int(s.get("char_anim", 9))
	var is_melee_anim := anim_id in [9, 10]
	var has_missile := int(s.get("child", 0)) > 0 or int(s.get("by_missle", 0)) == 1
	# Chiêu cận chiến, hoặc động tác chém cận chiến (attack1/2), hoặc không có đạn bay: bắt buộc cự ly áp sát <= 75 logic px
	if is_melee_skill or (not force_ranged_skills and is_melee_anim) or not has_missile:
		rad = minf(rad, 75.0)
	return rad

## Tầm xa nhất trong các skill (AIParam[9] = bình phương tầm này, tính lúc nạp quái ở KNpc gốc).
func _max_skill_radius() -> float:
	if _max_radius < 0.0:
		_max_radius = 0.0
		for slot in 4:
			if int(data["skills"][slot][0]) > 0:
				_max_radius = maxf(_max_radius, _skill_radius(slot))
		if _max_radius <= 0.0:
			_max_radius = DEFAULT_ATTACK_RADIUS
	return _max_radius

func _has_melee_skill() -> bool:
	for r in _ai_radii():
		if r >= 0.0 and r <= MonsterSkillAi.MELEE_RADIUS:
			return true
	return false

## Tầm tấn công từng ô cho AI (-1 = ô trống / chiêu không đánh địch), kèm ô đánh thường ảo — xem MonsterSkillAi.
var _radii_cache: Array = []
var _radii_key: Array = []

func _ai_radii() -> Array:
	## Gọi mỗi frame lúc đi (_has_melee_skill) -> nhớ lại, chỉ tính lại khi bộ skill / cấp quái đổi.
	var key := [data["skills"], level]
	if not _radii_cache.is_empty() and _radii_key.size() == key.size() and is_same(_radii_key[0], key[0]) and _radii_key == key:
		return _radii_cache
	var radii: Array = []
	for i in 4:
		var s := _skill_data(i)
		radii.append(_skill_radius(i) if MonsterSkillAi.is_attack_skill(s) else -1.0)
	_radii_cache = MonsterSkillAi.with_basic(radii)
	_radii_key = key
	return _radii_cache

## Tìm mục tiêu phe địch gần nhất trong MOBA Tống Kim LOL
func _find_nearest_foe(foe_side: String) -> Node2D:
	var best_node: Node2D = null
	var best_dist := 1.0e9
	var my_pos := global_position
	var is_gb: bool = gold_boss and not is_moba_general
	var base_range := float(data.get("vision", 400))
	if base_range <= 0.0:
		base_range = 400.0
	var max_range: float = minf(base_range, 420.0) if is_lane_creep else base_range
	var max_dist_sq: float = max_range * max_range

	var tree := get_tree()
	if tree == null:
		return null

	var foe_group := "side_" + foe_side
	var foes := tree.get_nodes_in_group(foe_group)
	if foes.is_empty():
		foes = tree.get_nodes_in_group("enemies")

	# Nếu là Boss Hoàng Kim, ưu tiên tuyệt đối tìm Boss Hoàng Kim phe đối phương trước
	if is_gb:
		for node in foes:
			if node == self or not is_instance_valid(node) or not (node is Node2D):
				continue
			var m := node as VltkMonster
			if m != null:
				if m.is_dead():
					continue
				if m.battle_side == foe_side and m.gold_boss and not m.is_moba_general:
					var d := my_pos.distance_squared_to(m.global_position)
					if d <= max_dist_sq:
						return m
			elif "battle_side" in node and node.battle_side == foe_side:
				if "gold_boss" in node and node.gold_boss and not node.get("is_moba_general"):
					var d := my_pos.distance_squared_to(node.global_position)
					if d <= max_dist_sq:
						return node

	# 1. Quét quái / lính / Tướng phe đối địch trước
	for node in foes:
		if node == self or not is_instance_valid(node) or not (node is Node2D):
			continue
		var m := node as VltkMonster
		if m != null:
			if m.is_dead() or m.battle_side != foe_side:
				continue
			if is_moba_general and m.global_position.distance_to(VltkMath.to_world(_origin_logic)) > TongKimLolRules.GENERAL_CAMP_RADIUS + 80.0:
				continue
			var d := my_pos.distance_squared_to(m.global_position)
			if d < best_dist and d <= max_dist_sq:
				best_dist = d
				best_node = m
		elif "battle_side" in node and node.battle_side == foe_side:
			if node.has_method("is_dead") and node.is_dead():
				continue
			var d := my_pos.distance_squared_to(node.global_position)
			if d < best_dist and d <= max_dist_sq:
				best_dist = d
				best_node = node

	# 2. Quét người chơi (CHỈ CHỌN NẾU NGƯỜI CHƠI LÀ PHE ĐỊCH VÀ Ở GẦN HƠN CẢ QUÁI ĐỊCH - KHÔNG ƯU TIÊN DÍ PLAYER)
	var player := tree.get_first_node_in_group("player") as Node2D
	if player and is_instance_valid(player) and not (player.has_method("is_dead") and player.is_dead()):
		var p_side := "song"
		if TongKimLolState.current != null:
			p_side = TongKimLolState.current.team_side
		if p_side == foe_side:
			var allowed := true
			if is_moba_general:
				allowed = player.global_position.distance_to(VltkMath.to_world(_origin_logic)) <= TongKimLolRules.GENERAL_CAMP_RADIUS + 80.0
			if allowed:
				var d := my_pos.distance_squared_to(player.global_position)
				if d < best_dist and d <= max_dist_sq:
					best_dist = d
					best_node = player

	return best_node

## Tìm boss đồng minh hỗ trợ người chơi gần nhất trong tầm nhìn
func _find_nearest_support_boss(custom_vision: float = -1.0) -> Node2D:
	var tree := get_tree()
	if tree == null:
		return null
	var vis_range: float = custom_vision if custom_vision > 0.0 else maxf(float(data.get("vision", 400)), 500.0)
	var my_logic := VltkMath.to_logic(global_position)
	var my_world := global_position

	var best_boss: Node2D = null
	var min_dist := 1.0e9

	var candidates: Array[Node] = []
	candidates.append_array(tree.get_nodes_in_group("ally_boss"))
	candidates.append_array(tree.get_nodes_in_group("support_boss"))
	for al in tree.get_nodes_in_group("allies"):
		if (al.is_in_group("ally_boss") or al.is_in_group("support_boss") or al.get("is_ally_boss") == true or al.get("is_support_boss") == true) and not candidates.has(al):
			candidates.append(al)

	for node in candidates:
		if node == self or not is_instance_valid(node) or not (node is Node2D):
			continue
		var boss := node as Node2D
		if boss.has_method("is_dead") and boss.is_dead():
			continue
		var d_logic := my_logic.distance_to(VltkMath.logic_of(boss))
		var d_world := my_world.distance_to(boss.global_position)
		var d := minf(d_logic, d_world)
		if d <= vis_range and d < min_dist:
			min_dist = d
			best_boss = boss

	return best_boss

func _ai_think() -> void:
	var mode := int(data.get("ai_mode", 0))
	if mode <= 0:
		return  ## AIMode 0/trống: NPC đứng yên
	var p := _ai_params()
	var here := VltkMath.to_logic(global_position)
	## KeepActiveRange: lính thường ra khỏi vùng hoạt động thì quay về chỗ sinh ra.
	## Lính lane MOBA & Boss Hoàng Kim không bị leash về chỗ sinh mà hành quân theo đường.
	## Tướng Soái MOBA không bao giờ được ra khỏi doanh trại GENERAL_CAMP_RADIUS.
	if is_moba_general:
		var camp_dist := here.distance_to(_origin_logic)
		if camp_dist > TongKimLolRules.GENERAL_CAMP_RADIUS:
			target = null
			_walk_to(_origin_logic)
			return
	elif not is_lane_creep and not is_honor_defense_creep and not gold_boss and not is_survivor_monster and not is_survivor_boss:
		var base_active := float(data.get("active", 700))
		var active := base_active * 2.0 if target != null else base_active
		var from_origin := here.distance_to(_origin_logic)
		if active < from_origin:
			_cur_active = base_active * 0.5
		if _cur_active < from_origin:
			target = null
			_provoked = false
			_walk_to(_origin_logic)
			return
		_cur_active = base_active
	else:
		_origin_logic = here
	## Khoá kẻ địch trong tầm nhìn.
	var enemy: Node2D = null
	if target != null and is_instance_valid(target) and not GameManager.is_game_over and not (target.has_method("is_dead") and target.is_dead()):
		if target.is_in_group("player") and (target.get("has_moved") == false or PlayerStealth.local_hidden()):
			target = null
			enemy = null
			_provoked = false
		elif is_moba_general:
			var t_from_camp := VltkMath.logic_of(target).distance_to(_origin_logic)
			if t_from_camp <= TongKimLolRules.GENERAL_CAMP_RADIUS + 80.0:
				enemy = target
			else:
				target = null
		elif is_lane_creep:
			# Với lính lane MOBA: nếu mục tiêu chạy cách xa > 450px -> thả mục tiêu ngay để không dí player
			if global_position.distance_to(target.global_position) <= 450.0:
				enemy = target
			else:
				target = null
		elif is_honor_defense_creep or is_survivor_monster or is_survivor_boss:
			enemy = target
		else:
			# Tầm duy trì mục tiêu có độ trễ (hysteresis), không ngắt ngay ở mép tầm đánh gây giật lùi
			var vis_range := float(data.get("vision", 400))
			var keep_range := vis_range * 1.6 if vis_range < 400.0 else maxf(vis_range * 1.6, 750.0)
			if here.distance_to(VltkMath.logic_of(target)) <= keep_range:
				enemy = target
			else:
				target = null
				_provoked = false
	if enemy == null:
		_opened_target = null
		if is_lane_creep and not lane_waypoints.is_empty():
			_march_lane(here)
			return
		if int(p[0]) > 0 and randi() % 100 < int(p[0]):
			_patrol()
		return
	if _opened_target != null and _opened_target != enemy:
		_opened_target = null
	var dist := here.distance_to(VltkMath.logic_of(enemy))
	var vis_range: float = float(data.get("vision", 400))

	if dist > _max_skill_radius():
		if is_moba_general:
			var enemy_from_camp := VltkMath.logic_of(enemy).distance_to(_origin_logic)
			if enemy_from_camp > TongKimLolRules.GENERAL_CAMP_RADIUS + 80.0:
				target = null
				_walk_to(_origin_logic)
				return
			_walk_to(VltkMath.logic_of(enemy))
			return
		# Đang ngoài tầm skill: quái PHẢI DÍ theo kẻ địch
		_walk_to(_target_approach_pos(enemy))
		return
	## Trong tầm: chọn chiêu gần / xa theo MonsterSkillAi (mở màn đánh xa, rồi áp sát đánh thường; mục tiêu chạy xa
	## mà còn trong tầm chiêu xa thì đánh xa). Trong mỗi nhóm vẫn bốc theo xác suất AIParam2-5.
	var radii := _ai_radii()
	var ready: Array = []
	for i in MonsterSkillAi.SLOT_COUNT:
		ready.append(_game_time >= _skill_ready[i])
	var slot := MonsterSkillAi.pick(dist, radii, ready, p.slice(1, 5), false if force_ranged_skills else (_opened_target == enemy), vis_range)
	if slot == MonsterSkillAi.APPROACH:
		if _has_melee_skill():
			_active_slot = MonsterSkillAi.BASIC_SLOT
		_walk_to(_target_approach_pos(enemy))
		return
	if slot == MonsterSkillAi.WAIT:
		## Chiêu gần đang hồi: đứng quay mặt về mục tiêu chờ.
		var d := VltkMath.dir_between(here, VltkMath.logic_of(enemy))
		if d >= 0:
			_dir64 = d
		if _state != State.IDLE:
			_enter(State.IDLE, "stand")
		return
	_active_slot = slot
	_follow_attack(enemy)

## Lính hành quân theo đường (lane march) cho đến khi gặp địch hoặc tới đích
func _march_lane(here: Vector2) -> void:
	while lane_waypoint_idx < lane_waypoints.size():
		var wp_world: Vector2 = lane_waypoints[lane_waypoint_idx]
		var wp_logic := VltkMath.to_logic(wp_world)
		if here.distance_to(wp_logic) <= 120.0:
			lane_waypoint_idx += 1
			_nav_path.clear()
		else:
			_walk_to(wp_logic)
			return
	# Khi đã đi hết waypoint, tìm Tướng đối phương làm mục tiêu tối hậu
	if battle_side != "":
		var foe := "jin" if battle_side == "song" else "song"
		var final_foe := _find_nearest_foe(foe)
		if final_foe != null:
			target = final_foe

## CommonAction: 80% về/đứng ở chỗ sinh ra, 20% đi tới điểm ngẫu nhiên trong nửa vùng hoạt động.
func _patrol() -> void:
	var off := Vector2.ZERO
	if randi() % 100 >= 80:
		var half := maxi(1, int(_cur_active * 0.5))
		off = Vector2(randi_range(-half, half), randi_range(-half, half))
	_walk_to(_origin_logic + off)

## FollowAttack: đủ gần thì ra chiêu, không thì đi tới.
func _follow_attack(enemy: Node2D) -> void:
	var here := VltkMath.to_logic(global_position)
	var there := VltkMath.logic_of(enemy)
	if here.distance_to(there) <= _skill_radius(_active_slot):
		_begin_attack(_active_slot)
	else:
		_walk_to(there)

# ---------------------------------------------------------------- tấn công

func _begin_attack(slot: int) -> void:
	if target != null and is_instance_valid(target):
		var target_dist := VltkMath.to_logic(global_position).distance_to(VltkMath.logic_of(target))
		var max_dist := _skill_radius(slot)
		if target_dist > max_dist:
			# Chuẩn VLTK gốc (KNpc::DoSkill case -1): mục tiêu ngoài tầm ra chiêu -> tiếp tục chạy áp sát mục tiêu, tuyệt đối không vung đòn từ xa
			_walk_to(VltkMath.logic_of(target))
			return
	var s := _skill_data(slot)
	var action := "attack1"
	match int(s.get("char_anim", 9)):
		10: action = "attack2"
		11, 14: action = "magic"
	if target != null and is_instance_valid(target):
		var d := VltkMath.dir_between(VltkMath.to_logic(global_position), VltkMath.logic_of(target))
		if d >= 0:
			_dir64 = d
	_enter(State.ATTACK, action)
	_fired = false
	_opened_target = target
	## KSkillList::SetNextCastTime gốc khoá hồi chiêu THEO MÃ SKILL, không theo ô: quái đặt cùng 1 skill vào nhiều ô
	## (VD Boss Thứu Thần 4 ô đều Đoạn Hồn Thích, hồi 36 frame) không được ra liền 4 lần bỏ qua TimePerCast.
	## Đòn đánh xa cooldown 8 giây; đòn đánh thường cận chiến cooldown 2 giây.
	var is_ranged := _skill_radius(slot) > MonsterSkillAi.MELEE_RADIUS
	var atk_cd := RANGED_COOLDOWN_FRAMES if is_ranged else MELEE_COOLDOWN_FRAMES
	var ready_at := _game_time + float(maxi(int(s.get("time_per_cast", 0)), int(_state_len))) + atk_cd
	var skill_id := int(MonsterSkillAi.slot_skill(data["skills"], slot)[0])
	var global_cooldown_at := _game_time + float(_state_len) + MELEE_COOLDOWN_FRAMES
	for i in MonsterSkillAi.SLOT_COUNT:
		if int(MonsterSkillAi.slot_skill(data["skills"], i)[0]) == skill_id:
			_skill_ready[i] = ready_at
		else:
			_skill_ready[i] = maxf(_skill_ready[i], global_cooldown_at)
	if not s.is_empty():
		VltkSkillRunner.play_precast(self, s)

func _tick_attack() -> void:
	if not _fired and _state_frames >= _state_len * ATTACK_FIRE_PERCENT:
		_fired = true
		_fire_skill()
	if _state_frames >= _state_len:
		_enter(State.IDLE, "stand")
		# Quái có thiên hướng tiến lại gần Player trong lúc đánh nếu còn ở xa
		if target != null and is_instance_valid(target):
			if _has_melee_skill():
				_active_slot = MonsterSkillAi.BASIC_SLOT
			var t_dist := VltkMath.to_logic(global_position).distance_to(VltkMath.logic_of(target))
			if t_dist > 60.0:
				_walk_to(_target_approach_pos(target))

func _fire_skill() -> void:
	if target == null or not is_instance_valid(target) or GameManager.is_game_over:
		return
	if target.is_in_group("player") and target.get("has_moved") == false:
		target = null
		return
	## Online, đòn nhắm người khác: chỉ vẽ hiệu ứng (đạn bay không gây sát thương), không đánh cận chiến.
	var visual_only := net_eid != 0 and not _net_real_attack
	var sk: Array = MonsterSkillAi.slot_skill(data["skills"], _active_slot)
	var skill_id := int(sk[0])
	var skill_level := int(sk[1])
	if gold_boss or small_gold_boss or is_in_group("bosses") or is_in_group("viem_de") or level >= 90:
		skill_level = maxi(skill_level, 20)
	var s := VltkSkillData.skill(skill_id, skill_level)
	if s.is_empty():
		return

	var is_melee := int(s.get("melee", 0)) == 1
	var is_missile := not is_melee and int(s.get("style", 0)) == VltkSkillCaster.STYLE_MISSILES
	var child_id := int(s.get("child", 0))
	var has_child_missile := not is_melee and child_id > 0 and VltkSkillData.has_skill(child_id)

	# 1. Chiêu bắn đạn (style = 0, ví dụ: Thiên Hạ Vô Cẩu, Phi Long Tại Thiên, Lôi Động Cửu Thiên, Phong Sương Toái Ảnh, Nhân Kiếm Hợp Nhất...)
	if is_missile:
		var p_node := get_tree().get_first_node_in_group("player") as Node2D if get_tree() else null
		# Nếu lính tầm xa ở xa ngoài màn hình người chơi (> 1200px): áp sát thương thẳng, không tạo missile node tốn tài nguyên
		if is_lane_creep and p_node != null and global_position.distance_to(p_node.global_position) > 1200.0:
			if target != null and is_instance_valid(target) and target.has_method("take_damage_from"):
				var hit_stats := _make_hit_stats(skill_id, skill_level)
				var mods := hit_stats.make_hit_mods(self, true)
				mods.do_hurt_p = int(s.get("do_hurt", CombatFormulas.DEFAULT_SKILL_DO_HURT))
				target.take_damage_from(combat_stats, int(hit_stats.damage_min), int(hit_stats.damage_max), hit_stats.main_damage_type, hit_stats.element, mods)
			return

		var ctx := VltkCastContext.new()
		ctx.launcher = self
		ctx.world = get_parent()
		ctx.stats = null if visual_only else _make_hit_stats(skill_id, skill_level)
		ctx.attacker_stats = combat_stats
		if battle_side != "":
			ctx.target_group = &"moba_all"
		else:
			ctx.target_group = &"players_and_allies"
		VltkSkillCaster.cast(ctx, skill_id, skill_level, VltkMath.logic_of(target), target)
		return

	# 2. Chiêu có đạn con đi kèm
	if has_child_missile:
		var ctx := VltkCastContext.new()
		ctx.launcher = self
		ctx.world = get_parent()
		ctx.stats = null if visual_only else _make_hit_stats(child_id, skill_level)
		ctx.attacker_stats = combat_stats
		if battle_side != "":
			ctx.target_group = &"moba_all"
		else:
			ctx.target_group = &"players_and_allies"
		VltkSkillCaster.cast(ctx, child_id, skill_level, VltkMath.logic_of(target), target)

	if visual_only:
		return
	## Skill cận chiến (melee = 1) hoặc kiểu 1/2/3: đánh thẳng nếu người chơi còn trong tầm.
	var radius := float(s.get("attack_radius", DEFAULT_ATTACK_RADIUS)) if not s.is_empty() else DEFAULT_ATTACK_RADIUS
	if is_melee:
		radius = minf(radius, 75.0)
	if VltkMath.to_logic(global_position).distance_to(VltkMath.logic_of(target)) <= radius * 1.5:
		## Đòn cận chiến: tính đúng công thức KNpc::AppendSkillEffect qua _make_hit_stats (bao gồm sát thương Min/Max,
		## nguyên tố ngoại công/nội công, làm chậm, choáng, chí mạng và tương khắc ngũ hành).
		var hit_stats := _make_hit_stats(skill_id, skill_level)
		var dmg_min := int(hit_stats.damage_min)
		var dmg_max := int(hit_stats.damage_max)
		var mods := hit_stats.make_hit_mods(self, true)
		mods.use_attack_rating = int(s.get("use_ar", 1)) != 0
		mods.do_hurt_p = int(s.get("do_hurt", 100))
		if target.has_method("take_damage_from"):
			target.take_damage_from(combat_stats, dmg_min, dmg_max, hit_stats.main_damage_type, hit_stats.element, mods)

## Sát thương cơ bản [nhỏ nhất, lớn nhất] theo cấp (công thức gốc); quái chưa có dữ liệu -> chỉ số thử nghiệm.
func _damage_range() -> Vector2:
	if damage_range_override != Vector2.ZERO:
		return damage_range_override
	# Quái / Lính trong MOBA Tống Kim LOL (Bộ binh & Cung binh):
	# Sử dụng công thức dame hợp lý theo cấp để lính đánh nhau vừa phải (~150 dame), không bị one-shot lính hay người chơi
	if is_lane_creep or monster_id == TongKimLolRules.CREEP_MELEE_TPL or monster_id == TongKimLolRules.CREEP_RANGED_TPL:
		var creep_dmg := 35.0 + float(level) * 2.3
		var add_phys_creep: int = combat_stats.add_physics_damage if combat_stats else 0
		return Vector2(creep_dmg + add_phys_creep, creep_dmg + add_phys_creep)

	var lo := MonsterData.stat_at_level(data, "min_damage", level)
	var hi := MonsterData.stat_at_level(data, "max_damage", level)
	var add_phys: int = combat_stats.add_physics_damage if combat_stats else 0
	if lo > 0 or hi > 0:
		return Vector2(lo + add_phys, maxf(lo, hi) + add_phys)
	var d := _test_damage()
	if is_moba_general:
		d = maxf(d, 300.0)
	return Vector2(d + add_phys, d + add_phys)

func _hell_mult() -> int:
	return maxi(1, hell_stars)

func _boss_damage_mult() -> float:
	return (3.0 if DropTable.tier_of(level) >= 5 else 2.0) if blue_boss else 1.0

func _base_damage() -> float:
	var r := _damage_range()
	return (r.x + r.y) * 0.5 * _boss_damage_mult()

func _test_damage() -> float:
	var k := (float(data.get("min_damage_param", 100)) + float(data.get("max_damage_param", 100))) / 200.0
	return (8.0 + level * 3.0) * k

## Đòn của skill quái THEO HỆ: chuẩn công thức KNpc::AppendSkillEffect gốc VLTK 1:
## - Lực tay gốc = [MinDamage + PhysicalDamageBase, MaxDamage + PhysicalDamageBase]
## - Ngoại công (physical = 1): Lực tay * (100 + physicsenhance_p) / 100 + physicsdamage_v
## - Nội công (physical = 0): physicsdamage_v + PhysicalMagicBase
## - Thuộc tính nguyên tố (colddamage_v, firedamage_v, lightingdamage_v, poisondamage_v) + *DamageBase / *MagicBase
## - Hiệu ứng trúng đòn: stun_p (choáng), deadlystrike_p (chí mạng), seriesdamage_p (ngũ hành)
func _make_hit_stats(skill_id: int, skill_level: int) -> ResolvedSkillStats:
	var stats := ResolvedSkillStats.new()
	if gold_boss or small_gold_boss:
		skill_level = maxi(skill_level, 20)
	## Có script cấp: cấp chiêu đúng như script trả (Level1-4); không có: cấp gốc + cấp quái / 5 (số gốc cấp 1 quá nhỏ).
	var lv := skill_level if (data.get("skill_levels_exact", false) or gold_boss or small_gold_boss) else clampi(skill_level + level / 5, 1, 30)
	var skill := VltkSkillData.skill(skill_id, skill_level)
	var series := int(skill.get("series", -1))
	stats.element = (series if series >= 0 and series <= 4 else (int(_build.element) if _build else 0)) as ElementTypes.ElementType
	stats.main_damage_type = CombatFormulas.DamageType.PHYSICS

	var elements := {}
	var cold := VltkSkillData.hit_attrib(skill_id, "colddamage_v", lv)
	var fire := VltkSkillData.hit_attrib(skill_id, "firedamage_v", lv)
	var light := VltkSkillData.hit_attrib(skill_id, "lightingdamage_v", lv)
	var poison := VltkSkillData.hit_attrib(skill_id, "poisondamage_v", lv)
	if not cold.is_empty():
		elements[CombatFormulas.DamageType.COLD] = _element_range(cold)
		stats.freeze_frames = int(cold[1])
	if not fire.is_empty():
		elements[CombatFormulas.DamageType.FIRE] = _element_range(fire)
	if not light.is_empty():
		elements[CombatFormulas.DamageType.LIGHT] = _element_range(light)
	if not poison.is_empty():
		var poison_damage := int(poison[0])
		elements[CombatFormulas.DamageType.POISON] = Vector2i(poison_damage, poison_damage)
		stats.poison_time_frames = int(poison[1])
		stats.poison_interval_frames = maxi(1, int(poison[2]))
	var stun := VltkSkillData.hit_attrib(skill_id, "stun_p", lv)
	if not stun.is_empty():
		stats.stun_chance_p = int(stun[0])
		stats.stun_frames = int(stun[1])
	var deadly := VltkSkillData.hit_attrib(skill_id, "deadlystrike_p", lv)
	if not deadly.is_empty():
		stats.crit_chance = clampf(float(deadly[0]) / 100.0, 0.0, 1.0)
	var series_p := VltkSkillData.hit_attrib(skill_id, "seriesdamage_p", lv)
	if not series_p.is_empty():
		stats.five_elements_damage_p = int(series_p[0])
	var ignore_def := VltkSkillData.hit_attrib(skill_id, "ignoredefense_p", lv)
	if not ignore_def.is_empty():
		stats.ignore_defense_percent = int(ignore_def[0])

	var is_physical := int(skill.get("physical", 1)) == 1
	var r := _damage_range()
	var lo := r.x
	var hi := r.y

	var enhance := VltkSkillData.hit_attrib(skill_id, "physicsenhance_p", lv)
	var flat := VltkSkillData.hit_attrib(skill_id, "physicsdamage_v", lv)
	var has_physics := false

	if is_physical:
		if not enhance.is_empty():
			lo = lo * (100.0 + float(enhance[0])) / 100.0
			hi = hi * (100.0 + float(enhance[0])) / 100.0
			has_physics = true
		if not flat.is_empty():
			var f_min := float(flat[0])
			var f_max := float(flat[2] if flat.size() > 2 else flat[0])
			lo += f_min
			hi += f_max
			has_physics = true
		if not has_physics:
			if elements.is_empty():
				has_physics = true  # đòn vật lý thường không khai báo thuộc tính
			else:
				lo = 0.0
				hi = 0.0
	else:
		# Chiêu nội công (không dùng lực tay nhân physicsenhance_p)
		if not flat.is_empty():
			lo = float(flat[0])
			hi = float(flat[2] if flat.size() > 2 else flat[0])
			var add_magic: float = float(combat_stats.add_physics_magic) if combat_stats else 0.0
			lo += add_magic
			hi += add_magic
			has_physics = true
		else:
			# Chiêu nội công không có physicsdamage_v:
			# Với quái / NPC, lực tay cơ bản r.x / r.y luôn được sử dụng làm sát thương nền,
			# đảm bảo quái đánh xa (như Cung Binh dùng skill 165) và Tướng Soái có sát thương vật lý đầy đủ ngang bộ binh
			lo = r.x
			hi = r.y
			has_physics = true

	## Sát thương cơ bản của script cấp: chiêu ngoại công cộng *DamageBase, nội công cộng *MagicBase (đúng KNpc::AppendSkillEffect).
	var extra: Dictionary = (combat_stats.outer_element_damage if is_physical else combat_stats.inner_element_damage) if combat_stats != null else {}
	for t in extra:
		elements[t] = elements.get(t, Vector2i.ZERO) + extra[t]

	var boss_mult := _boss_damage_mult()
	if is_moba_general:
		boss_mult = maxf(boss_mult, 8.0)
	var hell_mult := float(_hell_mult())
	var total_mult := boss_mult * hell_mult * moba_damage_multiplier * damage_multiplier

	if has_physics and (lo > 0.0 or hi > 0.0):
		lo *= total_mult
		hi *= total_mult
		stats.damage_min = lo
		stats.damage_max = hi
		stats.damage = (lo + hi) * 0.5
	else:
		stats.damage_min = 0.0
		stats.damage_max = 0.0
		stats.damage = 0.0

	if total_mult != 1.0:
		for t in elements:
			var elem_range: Vector2i = elements[t]
			elements[t] = Vector2i(int(elem_range.x * total_mult), int(elem_range.y * total_mult))

	stats.extra_damage_ranges = elements
	return stats

## colddamage_v/firedamage_v/lightingdamage_v: giá trị 1 = sát thương nhỏ nhất, giá trị 3 = lớn nhất (thiếu thì bằng nhỏ nhất).
static func _element_range(v: Array) -> Vector2i:
	var low := int(v[0])
	var high := int(v[2]) if v.size() > 2 and int(v[2]) >= low else low
	return Vector2i(low, high)

# ---------------------------------------------------------------- nhận đòn / chết

## Nhận 1 đòn qua đúng pipeline HitResolver (như Enemy.take_damage_from).
func take_damage_from(attacker_stats: CombatantStats, min_damage: int, max_damage: int,
		damage_type: CombatFormulas.DamageType = CombatFormulas.DamageType.PHYSICS,
		attacker_element: ElementTypes.ElementType = ElementTypes.ElementType.KIM,
		mods: CombatFormulas.HitModifiers = null) -> void:
	if _state == State.DEAD:
		return
	if battle_side != "":
		# Chặn quái/tướng cùng phe đánh nhau
		if mods != null and mods.attacker_node != null and "battle_side" in mods.attacker_node:
			if str(mods.attacker_node.battle_side) == battle_side:
				return
		var player := get_tree().get_first_node_in_group("player") as Node2D
		if player != null and "combat_stats" in player and attacker_stats == player.combat_stats:
			if TongKimLolState.current != null and TongKimLolState.current.team_side == battle_side:
				return
	if mods != null and mods.attacker_node != null:
		if "battle_side" in mods.attacker_node and str(mods.attacker_node.get("battle_side")) != "":
			last_attacker_side = str(mods.attacker_node.get("battle_side"))
		elif mods.attacker_node.is_in_group("player"):
			if "battle_side" in mods.attacker_node and str(mods.attacker_node.get("battle_side")) != "":
				last_attacker_side = str(mods.attacker_node.get("battle_side"))
			elif TongKimLolState.current != null:
				last_attacker_side = TongKimLolState.current.team_side

		if mods.attacker_node.is_in_group("player"):
			_provoke(mods.attacker_node as Node2D)

		# Bị boss đồng minh hỗ trợ đánh: chuyển mục tiêu sang đánh boss hỗ trợ ngay lập tức
		if is_instance_valid(mods.attacker_node) and not (mods.attacker_node.has_method("is_dead") and mods.attacker_node.is_dead()):
			if mods.attacker_node.is_in_group("ally_boss") or mods.attacker_node.is_in_group("support_boss") or mods.attacker_node.get("is_ally_boss") == true or mods.attacker_node.get("is_support_boss") == true:
				target = mods.attacker_node as Node2D

	elif attacker_stats != null:
		var hitter := get_tree().get_first_node_in_group("player") as Node2D
		if hitter != null and "combat_stats" in hitter and attacker_stats == hitter.combat_stats:
			_provoke(hitter)

	var atk_stats := attacker_stats if attacker_stats != null else CombatantStats.new()
	var was_frozen := status_controller != null and status_controller.has_effect("freeze")
	var final_damage := HitResolver.receive(self, combat_stats, int(health), atk_stats,
			min_damage, max_damage, damage_type, attacker_element, mods)
	if net_eid != 0 and not was_frozen and status_controller != null and status_controller.has_effect("freeze"):
		_net_send_freeze()
	if final_damage == HitResolver.MISSED:
		var is_monster_atk := (mods != null and mods.attacker_node != null and (CombatFormulas.is_monster(mods.attacker_node) or mods.attacker_node.is_in_group("enemies")))
		if not is_monster_atk:
			_spawn_number(0.0, true)
		return
	SkillPractice.on_monster_hit_by(mods, attacker_stats, get_tree())   ## luyện skill 90/120/150 (đòn trúng)
	if final_damage == 0:
		return  ## đòn chỉ mang trạng thái (bùa)
	# Tăng sát thương khi lính đánh lính trong MOBA để dọn dẹp đợt lính gọn gàng (10-15s), ngăn tích tụ gây lag
	if is_lane_creep and mods != null and mods.attacker_node is VltkMonster and (mods.attacker_node as VltkMonster).is_lane_creep:
		final_damage = int(float(final_damage) * 2.8)
	## DoHurt của skill: % khựng khi trúng (KNpc::ReceiveDamage gốc: g_RandPercent(nDoHurtP) -> DoHurt()).
	var staggers := CombatFormulas.roll_hurt(mods, attacker_stats, combat_stats)
	if net_eid != 0:
		_net_damage(float(final_damage), staggers)
		return
	_apply_damage(float(final_damage), staggers)

## Quái hiền bị người chơi đánh: nhớ lại và quay sang đánh người đó.
func _provoke(hitter: Node2D) -> void:
	if hitter == null or battle_side != "" or not MonsterData.is_passive(data, level):
		return
	if hitter.is_in_group("player") and PlayerStealth.local_hidden():
		return
	_provoked = true
	if target == null or not is_instance_valid(target):
		target = hitter

func take_damage(amount: float, attacker_node: Node = null) -> void:
	if _state != State.DEAD:
		if attacker_node != null and is_instance_valid(attacker_node) and not (attacker_node.has_method("is_dead") and attacker_node.is_dead()):
			if attacker_node.is_in_group("ally_boss") or attacker_node.is_in_group("support_boss") or attacker_node.get("is_ally_boss") == true or attacker_node.get("is_support_boss") == true:
				target = attacker_node as Node2D
			elif attacker_node.is_in_group("player"):
				_provoke(attacker_node as Node2D)
		if net_eid != 0:
			_net_damage(amount, true)
			return
		_apply_damage(amount, true)

func take_status_damage(amount: float, effect_id: String, source_node: Node = null) -> void:
	if source_node != null and is_instance_valid(source_node):
		if "battle_side" in source_node and str(source_node.get("battle_side")) != "":
			last_attacker_side = str(source_node.get("battle_side"))
		elif source_node.is_in_group("player"):
			if "battle_side" in source_node and str(source_node.get("battle_side")) != "":
				last_attacker_side = str(source_node.get("battle_side"))
			elif TongKimLolState.current != null:
				last_attacker_side = TongKimLolState.current.team_side
	if _state != State.DEAD:
		if net_eid != 0:
			_net_damage(amount, false, effect_id == "poison")
			return
		_apply_damage(amount, false)

func heal(amount: float) -> void:
	health = minf(max_health, health + amount)
	_health_bar.set_health(health)

func _apply_damage(amount: float, staggers: bool) -> void:
	health -= amount
	_health_bar.set_health(health)
	_accumulate_damage(amount)
	if health <= 0.0:
		die()
		return
	if _state == State.ATTACK:
		_fired = true
		var recover := int(data.get("hit_recover", 0))
		var hurt_frames := float(MonsterData.action_frames(data, "hurt")) * float(maxi(1, 100 - recover)) / 100.0
		_enter(State.HURT, "hurt")
		_state_len = maxf(1.0, hurt_frames)
		return
	## KNpc::DoHurt: bị đánh -> diễn động tác bị thương, rút ngắn theo HitRecover; HitRecover >= 100 thì không khựng.
	if staggers and _state != State.HURT:
		var recover := int(data.get("hit_recover", 0))
		if recover < 100:
			var hurt_frames := float(MonsterData.action_frames(data, "hurt")) * float(100 - recover) / 100.0
			_enter(State.HURT, "hurt")
			_state_len = maxf(1.0, hurt_frames)

func die() -> void:
	if _state == State.DEAD:
		return
	_flush_damage_number()
	remove_from_group("enemies")  ## xác không còn là mục tiêu của skill
	if battle_side != "":
		remove_from_group("side_" + battle_side)
	set_deferred("collision_layer", 0)
	_health_bar.visible = false
	velocity = Vector2.ZERO
	z_index = -1
	_enter(State.DEAD, "die")
	_death_time = 0.0
	if net_eid == 0 and PlayerStats.explosion_on_kill_chance > 0.0 and randf() < PlayerStats.explosion_on_kill_chance:
		_trigger_kill_explosion()
	if net_eid != 0:
		return   ## online: thưởng do server báo (S_KILL -> grant_rewards)
	grant_rewards()
	died.emit(self)

func _trigger_kill_explosion() -> void:
	var pos := global_position
	VfxManager.play("hit_explosion", pos)
	var tree := get_tree()
	if tree == null:
		return
	var enemies := tree.get_nodes_in_group("enemies")
	var base_dmg := 60.0 * PlayerStats.damage_multiplier
	for e in enemies:
		if e != null and is_instance_valid(e) and e != self and e is Node2D:
			if pos.distance_to(e.global_position) <= PlayerStats.explosion_radius:
				if e.has_method("take_damage"):
					e.take_damage(base_dmg * PlayerStats.explosion_damage_ratio)

## Rớt đồ theo bảng script server gốc (DropTable) + kinh nghiệm (KillRewards, chia theo tổ đội).
## Online: chỉ gọi khi server báo mình được thưởng; `with_drops` = mình là người hạ đòn cuối.
func grant_rewards(with_drops := true) -> void:
	if _state != State.DEAD:
		die()
	if with_drops and net_eid == 0 and not disable_drops and not GameManager.field_map.get("tu_qua_nhai", false):   ## online: đồ rơi do server tung (S_DROPS); Tư Quá Nhai không rớt tiền/vật phẩm
		var luck := 0
		var loop := Engine.get_main_loop()
		var player_node: Node = (loop as SceneTree).get_first_node_in_group("player") if loop is SceneTree else null
		if player_node != null and "combat_stats" in player_node and player_node.combat_stats != null:
			luck = player_node.combat_stats.lucky_v
		var roll_count: int = maxi(1, drop_multiplier)
		for _drop_idx in range(roll_count):
			var drops: Array
			if GameManager.field_map.get("pubg", false) or GameManager.field_map.get("is_pubg", false):
				# Chế độ PUBG: Quái có tỉ lệ rớt đồ Hoàng Kim Môn Phái 90%
				if randf() <= 0.90:
					var gold_item := DropTable.roll_sect_gold_item()
					if gold_item != null:
						drops.append({"type": "item", "item": gold_item})
				if randf() <= 0.50:
					var pot := DropTable.roll_pharmacy_item()
					if pot != null:
						drops.append({"type": "item", "item": pot})
				if randf() <= 0.20:
					var horse := DropTable.roll_horse()
					if horse != null:
						drops.append({"type": "item", "item": horse})
			elif gold_boss:
				drops = DropTable.roll_gold_boss(level, int(_build.element))
				if _drop_idx == 0:
					ChatBox.push_system("[color=#ffd700][Võ Lâm Minh Chủ][/color] Hào kiệt đã kích sát thành công [Hoàng Kim] %s!" % str(data.get("name", "Boss")))
			elif small_gold_boss:
				drops = DropTable.roll_small_gold_boss(level, int(_build.element))
				if _drop_idx == 0:
					ChatBox.push_system("[color=#ffff00][Tiểu Hoàng Kim][/color] Hào kiệt đã kích sát thành công [Tiểu Hoàng Kim] %s!" % str(data.get("name", "Boss")))
			elif killer_boss:
				drops = DropTable.roll_killer_boss(level, int(_build.element))
				if _drop_idx == 0:
					ChatBox.push_system("[color=#ff9900][Nhiếp Thí Trần][/color] Hào kiệt đã hoàn thành tiêu diệt [Sát Thủ] %s!" % str(data.get("name", "Boss")))
			elif hell_stars > 0:
				drops = DropTable.roll_hell(level, int(_build.element), hell_stars, blue_boss)
			else:
				drops = DropTable.roll_blue_boss(level, int(_build.element), luck) if blue_boss else DropTable.roll(level, int(_build.element), luck)
			if not drops.is_empty():
				GroundDrop.spawn_drops(get_parent(), position, drops)
	if is_survivor_monster or is_survivor_boss or GameManager.field_map.get("survivor_mode", false):
		SurvivorDropManager.spawn_gem_for_enemy(self)
		SurvivorManager.add_kill(200 if (is_survivor_boss or gold_boss) else 10)
	if net_eid != 0:
		return   ## online: kinh nghiệm do game server tính và báo (S_PROGRESS)
	KillRewards.on_monster_killed(self)

# ---------------------------------------------------------------- online (quái của game server)

## Bản tin vị trí / động tác từ server.
## Tiền tố nguồn của bùa nhận từ server — không báo ngược lên lại.
const NET_STATE_PREFIX := "net_state:"

## ONLINE: mình vừa áp bùa có hình lên quái -> báo server để người khác đang thấy quái này cũng vẽ hình bùa.
func _on_state_applied(source_id: String, seconds: float, meta: Dictionary) -> void:
	if net_eid == 0 or source_id.begins_with(NET_STATE_PREFIX):
		return
	var sid := int(meta.get("state_id", 0))
	if sid > 0 and not VltkSkillData.state(sid).is_empty():
		NetClient.send_monster_state(net_eid, sid, seconds)

## ONLINE: đòn của MÌNH vừa làm quái bị Băng sát -> báo server (mã trạng thái riêng NetProto.MSTATE_FREEZE qua C_MSTATE):
## server làm quái chậm thật (ServerMonster) + gửi người xung quanh để họ cũng thấy quái nhuộm vàng.
func _net_send_freeze() -> void:
	var eff := status_controller.get_effect("freeze")
	if eff != null and eff.time_remaining > 0.0:
		NetClient.send_monster_state(net_eid, NetProto.MSTATE_FREEZE, eff.time_remaining)

## ONLINE: hình bùa người khác áp lên quái (S_MSTATE). Chỉ để VẼ — không thuộc tính, không ảnh hưởng chỉ số.
func net_apply_states(states: Array) -> void:
	if status_controller == null or _state == State.DEAD:
		return
	for e in states:
		var sid := int(e[0])
		var sec := float(e[1])
		if sid == NetProto.MSTATE_FREEZE:
			## Băng sát người khác gây: nhuộm vàng (vị trí quái do server — đã chậm sẵn ở server).
			if sec > 0.0 and not status_controller.has_effect("freeze"):
				status_controller.apply_effect(StatusEffect.new("freeze", sec, 0.0, 1.0, StatusEffectController.VLTK_FREEZE_SLOW))
			continue
		if sid > 0 and sec > 0.0:
			status_controller.apply_state(NET_STATE_PREFIX + str(sid), {}, sec, {"state_id": sid, "is_debuff": true})

## measure = false: mẫu dựng lúc xuất hiện (giờ = hiện tại - độ trễ vẽ) — không đưa vào đo độ muộn (sẽ tự đẩy độ trễ lên mãi).
func net_push_state(server_ms: float, st: Dictionary, measure: bool = true) -> void:
	if measure:
		NetClient.note_sample(NetClient.Interp.MONSTER, server_ms)
	var item := st.duplicate()
	item["t"] = server_ms
	## Máu theo mẫu MỚI NHẤT (người khác đánh là thấy tụt ngay, không chờ lượt vẽ trễ); chỉ hạ, không tăng (đã trừ trước).
	if _state != State.DEAD and st.has("hp"):
		var server_hp := max_health * float(st.hp) / 100.0
		if server_hp < health:
			health = server_hp
			_health_bar.set_health(health)
	## Đứng yên rồi mới đi: chèn mốc "vẫn ở chỗ cũ" ngay trước mẫu mới (bắt đầu bước đúng nhịp, không trượt quãng nghỉ).
	if not _net_buffer.is_empty():
		var last: Dictionary = _net_buffer[-1]
		if server_ms - float(last.t) > NetProto.SNAPSHOT_MS * 2.5:
			var hold := last.duplicate()
			hold["t"] = server_ms - NetProto.SNAPSHOT_MS
			_net_buffer.append(hold)
	_net_buffer.append(item)
	if _net_buffer.size() > 20:
		_net_buffer.pop_front()

## Server báo quái ra chiêu `slot` vào `target_node`. real = target là chính mình (tính sát thương thật).
func net_attack(slot: int, target_node: Node2D, dir64: int, real: bool) -> void:
	if _state == State.DEAD or slot < 0 or slot >= MonsterSkillAi.SLOT_COUNT:
		return
	target = target_node
	_dir64 = dir64
	_active_slot = slot
	_net_real_attack = real
	_begin_attack(slot)

func _net_damage(amount: float, staggers: bool, poison := false) -> void:
	_accumulate_damage(amount)
	_last_predicted_dmg_ms = Time.get_ticks_msec()
	## Trừ trước trên thanh máu theo cơ chế Client Prediction (VLTK gốc): không có delay
	## KHÔNG tự cho chết khi máu dự đoán về 0: chờ server báo FLAG_DEAD (~1 nhịp mạng). Server có thể bỏ / giảm đòn (giới hạn đòn/giây,
	## max_hit, xa quá) -> quái vẫn sống; nếu máy này đã xoá xác thì server tưởng mình còn thấy, không gửi lại -> "người kia thấy, mình không".
	health = maxf(0.0, health - amount)
	_health_bar.set_health(health)
	if _state == State.ATTACK:
		_fired = true
		_enter(State.HURT, "hurt")
	elif staggers and _state != State.DEAD:
		_enter(State.HURT, "hurt")
	NetClient.send_damage(net_eid, amount, staggers, poison)

var _net_last_vel: Vector2 = Vector2.ZERO

func _process_net(delta: float) -> void:
	if _state == State.DEAD:
		return
	var frames := delta * FPS
	_state_frames += frames * _action_scale()
	if _state == State.ATTACK:
		_tick_attack()   ## diễn hết đòn đang ra (bắn ở 60%) rồi mới theo động tác server
		_sprite.set_pose(_action, _dir64, _progress(false))
	if _net_buffer.is_empty():
		if _action == "walk" and _net_last_vel.length_squared() > 1.0:
			global_position += _net_last_vel * delta
			_net_last_vel = _net_last_vel.lerp(Vector2.ZERO, delta * 8.0)
		return

	var delay := NetClient.interp_delay_ms(NetClient.Interp.MONSTER)
	var render_t := NetClient.server_now_ms() - delay
	while _net_buffer.size() >= 2 and float(_net_buffer[1].t) <= render_t:
		_net_buffer.pop_front()
	var a: Dictionary = _net_buffer[0]
	var feet: Vector2 = a.pos
	if _net_buffer.size() >= 2:
		var b: Dictionary = _net_buffer[1]
		var span := float(b.t) - float(a.t)
		var k := clampf((render_t - float(a.t)) / span, 0.0, 1.0) if span > 0.0 else 1.0
		feet = (a.pos as Vector2).lerp(b.pos, k)
		if span > 0.0:
			_net_last_vel = (b.pos as Vector2 - a.pos as Vector2) / (span / 1000.0)
		if (a.pos as Vector2).distance_to(b.pos) > 600.0:
			feet = b.pos if k > 0.5 else a.pos
			_net_last_vel = Vector2.ZERO
	else:
		## Khi chưa nhận được gói mới: dead-reckoning ngoại suy theo vận tốc cũ trong tối đa 150ms
		var overshoot := (render_t - float(a.t)) / 1000.0
		var walking := NetProto.monster_action_name(int(a.action)) == "walk"   ## dừng rồi thì không trượt quá
		if walking and overshoot > 0.0 and _net_last_vel.length_squared() > 1.0:
			feet = (a.pos as Vector2) + _net_last_vel * clampf(overshoot, 0.0, NetProto.SNAPSHOT_MS / 1000.0)
			_net_last_vel = _net_last_vel.lerp(Vector2.ZERO, delta * 4.0)

	global_position = feet

	var server_hp := max_health * float(a.hp) / 100.0
	## Vừa đánh: giữ máu dự đoán (chỉ hạ). Quá NET_HP_RESYNC_MS không đánh: theo máu server (dự đoán sai thì thanh máu hồi lại đúng).
	if Time.get_ticks_msec() - _last_predicted_dmg_ms > NET_HP_RESYNC_MS:
		health = server_hp
	else:
		health = minf(health, server_hp)
	_health_bar.set_health(health)
	if (int(a.flags) & NetProto.FLAG_DEAD) != 0 or int(a.hp) == 0:
		die()
		return
	if _state != State.ATTACK:
		var act := NetProto.monster_action_name(int(a.action))
		if act != _action:
			_enter(State.WALK if act == "walk" else (State.HURT if act == "hurt" else State.IDLE), act)
		if _net_last_vel.length_squared() > 10.0:
			var d := VltkMath.dir_between(Vector2.ZERO, VltkMath.to_logic(_net_last_vel))
			if d >= 0:
				_dir64 = d
		else:
			_dir64 = int(a.dir) * 8
	if _state != State.ATTACK:
		var looping := _state == State.IDLE or _state == State.WALK
		_sprite.set_pose(_action, _dir64, _progress(looping))

func _tick_dead(delta: float, frames: float) -> void:
	_state_frames += frames
	_sprite.set_pose("die", _dir64, _progress(false))
	if _state_frames < _state_len:
		return
	_death_time += delta
	if _death_time > CORPSE_STAY:
		modulate.a = clampf(1.0 - (_death_time - CORPSE_STAY) / CORPSE_FADE, 0.0, 1.0)
	if _death_time >= CORPSE_STAY + CORPSE_FADE:
		queue_free()

func _accumulate_damage(amount: float) -> void:
	if amount <= 0.0:
		return
	var tick := Engine.get_physics_frames()
	if tick - _last_hit_tick >= FIRST_HIT_GAP:
		_first_hit = true
	_last_hit_tick = tick
	## Đòn đầu hiện số NGAY (trúng là thấy); đòn tới dồn trong DAMAGE_BATCH_INTERVAL thì gộp 1 số cho đỡ rối.
	if _damage_batch_timer <= 0.0:
		_damage_batch_timer = DAMAGE_BATCH_INTERVAL
		if not _spawn_number(amount, false):
			_damage_batch_timer = FIRST_RETRY if _first_hit else DAMAGE_BATCH_INTERVAL
			_accumulated_damage += amount   ## đã đủ số trên màn hình: cộng dồn, có chỗ thì hiện số tổng
		return
	_accumulated_damage += amount

func _flush_damage_number() -> void:
	if _accumulated_damage > 0.0:
		if _spawn_number(_accumulated_damage, false):
			_accumulated_damage = 0.0
		_damage_batch_timer = FIRST_RETRY if _first_hit else DAMAGE_BATCH_INTERVAL   ## vẫn đang dồn đòn: giữ nhịp gộp
	else:
		_damage_batch_timer = 0.0

const DamageNumber := preload("res://effects/damage_number.gd")
const NUMBER_FAR := 400.0        ## px: quái xa người chơi hơn mức này nhường chỗ cho quái gần
const NUMBER_FAR_SLOTS := 20     ## quái xa chỉ được dùng tới chừng này trong DamageNumber.MAX_ON_MONSTERS chỗ

## false = đã đủ số trên màn hình, chưa hiện được.
func _spawn_number(amount: float, miss: bool) -> bool:
	# Tối ưu hiệu năng: không tạo node chữ sát thương nổi cho các trận đánh quái ở xa ngoài tầm nhìn người chơi
	var player := get_tree().get_first_node_in_group("player") as Node2D if get_tree() else null
	var dist := global_position.distance_to(player.global_position) if player != null else 0.0
	if dist > 1200.0:
		return true
	## Boss và quái vừa chết (số tổng cuối) được ưu tiên như quái gần.
	var low: bool = not _first_hit and dist > NUMBER_FAR and _state != State.DEAD and not bool(data.get("boss", false))
	if not DamageNumber.take_slot(NUMBER_FAR_SLOTS if low else DamageNumber.MAX_ON_MONSTERS, _first_hit and not miss):
		return false
	if not miss:
		_first_hit = false
	var at := global_position + Vector2(randf_range(-12.0, 12.0), -_sprite.get_height() * 0.6 + randf_range(-6.0, 6.0))
	ObjectPool.acquire_deferred(DamageNumberScene, get_parent(), at, func(number):
		number.use_slot()
		if miss:
			number.set_miss()
		else:
			number.set_damage(amount))
	return true
