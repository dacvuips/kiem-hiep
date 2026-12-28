extends RefCounted
class_name VltkCastContext
## Ngữ cảnh 1 lần thi triển chiêu VLTK — đi theo mọi đạn/skill con sinh ra từ lần thi triển đó (KMissleMagicAttribsData
## gốc: các đạn cùng 1 lần ra chiêu dùng chung 1 bộ thuộc tính sát thương).
##
## Chỉ giữ tham chiếu node + số liệu đã tính sẵn — không chứa logic riêng của skill (dùng chung được cho mọi người
## chơi / quái, sẵn cho online: server chỉ cần dựng lại context từ skill id + cấp + người thi triển).

var launcher: Node2D = null
## Nơi thả đạn/hiệu ứng (cùng cha với người thi triển để y-sort chung).
var world: Node = null
var stats: ResolvedSkillStats = null
var attacker_stats: CombatantStats = null
## Nhóm node bị đạn va chạm/gây sát thương (quái: "enemies").
var target_group: StringName = &"enemies"
var star_level: int = 1
## Hệ số khuếch đại sát thương bộc nổ (khi bị kích nổ bởi kỹ năng như Thần Quang Toàn Nhiễu)
var detonate_mult: float = 1.0
## Phân loại ngữ cảnh thi triển: hào quang, hỗ trợ/buff, bùa chú, auto-attack proc
var is_aura: bool = false
var is_support: bool = false
var is_curse: bool = false
var is_auto_attack: bool = false
## ONLINE PvP — máy người bị đánh tự tính trúng (NetProto C_CAST/S_CAST kèm gói đòn):
## máy người đánh: true = gói đòn đã gửi kèm C_CAST -> đòn trúng người chơi khác mang cờ victim_side (server bỏ nếu đích là người thật).
var pvp_armed: bool = false
## máy người bị đánh (chiêu vẽ lại, stats = null): gói đòn server gửi kèm S_CAST + nhân vật của mình. Đạn vẽ lại chạm
## `pvp_victim` thì trừ máu ngay — khớp đúng lúc nhìn thấy đạn trúng.
var pvp_hit: Dictionary = {}
var pvp_victim: Node2D = null

## Cache mảng mục tiêu theo từng physics frame (Zero-Allocation GC):
## Tránh gọi get_nodes_in_group() hàng nghìn lần mỗi giây khi có nhiều đạn bay cùng lúc.
static var _cached_frame: int = -1
static var _cached_group: StringName = &""
static var _cached_list: Array[Node] = []

func is_valid() -> bool:
	return launcher != null and is_instance_valid(launcher) and launcher.is_inside_tree()

func launcher_logic() -> Vector2:
	return VltkMath.logic_of(launcher)

func targets() -> Array[Node]:
	if launcher == null or not launcher.is_inside_tree():
		return []
	var f := Engine.get_physics_frames()
	if _cached_frame == f and _cached_group == target_group:
		return _cached_list
	_cached_frame = f
	_cached_group = target_group
	if target_group == &"foes_of_caster":
		var list: Array[Node] = []
		list.append_array(launcher.get_tree().get_nodes_in_group(&"player"))
		for n in launcher.get_tree().get_nodes_in_group(&"enemies"):
			if not n is RemotePlayer:
				list.append(n)
		var sync := NetWorldSync.current
		if sync != null and is_instance_valid(sync):
			for r: RemotePlayer in sync.remotes():
				if is_instance_valid(r) and not r.pk_enemy:
					list.append(r)
		_cached_list = list
	elif target_group == &"moba_all":
		var list: Array[Node] = []
		list.append_array(launcher.get_tree().get_nodes_in_group(&"enemies"))
		list.append_array(launcher.get_tree().get_nodes_in_group(&"player"))
		_cached_list = list
	elif target_group == &"players_and_allies":
		var list: Array[Node] = []
		list.append_array(launcher.get_tree().get_nodes_in_group(&"player"))
		list.append_array(launcher.get_tree().get_nodes_in_group(&"allies"))
		_cached_list = list
	else:
		_cached_list = launcher.get_tree().get_nodes_in_group(target_group)
	return _cached_list

## Mục tiêu có thể nằm trong ±`cells` ô quanh `center` (toạ độ logic), GIỮ ĐÚNG THỨ TỰ của targets(). Chỉ là lọc thô để khỏi
## xét cả trăm quái cho từng viên đạn: chỉ mục dựng 1 lần / khung vật lý, nới thêm GRID_PAD ô vì quái còn nhích trong khung
## -> người gọi vẫn phải tự kiểm tra ô chính xác. Ít mục tiêu thì trả nguyên danh sách.
const GRID_MIN_TARGETS := 12
const GRID_SHIFT := 3      ## 1 ô chỉ mục = 8 ô logic
const GRID_PAD := 2
static var _grid_list: Array[Node] = []
static var _grid_frame: int = -1
static var _grid: Dictionary = {}   ## Vector2i -> Array (chỉ số trong danh sách)

func targets_near(center: Vector2, cells: int) -> Array[Node]:
	var list := targets()
	if list.size() < GRID_MIN_TARGETS:
		return list
	if _grid_frame != _cached_frame or not is_same(_grid_list, list):
		_grid_frame = _cached_frame
		_grid_list = list
		_grid = {}
		for i in list.size():
			var t: Variant = list[i]
			if not is_instance_valid(t) or not t is Node2D:
				continue
			var cell := VltkMath.cell_of(VltkMath.logic_of(t))
			var key := Vector2i(cell.x >> GRID_SHIFT, cell.y >> GRID_SHIFT)
			if _grid.has(key):
				(_grid[key] as Array).append(i)
			else:
				_grid[key] = [i]
	var cc := VltkMath.cell_of(center)
	var r := cells + GRID_PAD
	var idx: Array = []
	for gx in range((cc.x - r) >> GRID_SHIFT, ((cc.x + r) >> GRID_SHIFT) + 1):
		for gy in range((cc.y - r) >> GRID_SHIFT, ((cc.y + r) >> GRID_SHIFT) + 1):
			var bucket: Variant = _grid.get(Vector2i(gx, gy))
			if bucket != null:
				idx.append_array(bucket)
	idx.sort()
	var out: Array[Node] = []
	for i: int in idx:
		if is_instance_valid(list[i]):
			out.append(list[i])
	return out

## KMissle::ProcessDamage -> ReceiveDamage: mỗi lần trúng roll chí mạng riêng.
func deal_damage(target: Node, skill: Dictionary = {}) -> void:
	if stats == null:
		if not pvp_hit.is_empty() and target == pvp_victim and is_instance_valid(target):
			_apply_pvp(target, skill)
		return
	if not is_instance_valid(target):
		return
	var has_damage := false
	var mult := maxf(1.0, detonate_mult)
	if target.has_method("take_damage_from"):
		var low := _damage_low(mult)
		var high := _damage_high(mult)
		if low > 0 or high > 0:
			has_damage = true
		## KNpc::ReceiveDamage gốc gọi CalcDamage riêng từng loại (vật lý/băng/hỏa/lôi/độc): loại nào nMin + nMax > 0 cũng
		## là đòn có sát thương (kích AttackSkill — skill 180). VD Hình Tiêu Cốt Lập chỉ có độc sát.
		if not has_damage and not stats.is_state_only:
			for r in stats.extra_damage_ranges.values():
				if r is Vector2i and (r as Vector2i).x + (r as Vector2i).y > 0:
					has_damage = true
					break
		var attacker := attacker_stats if attacker_stats else CombatantStats.new()
		var damage_type: CombatFormulas.DamageType = stats.main_damage_type if stats.main_damage_type >= 0 \
				else CombatFormulas.DamageType.PHYSICS
		var mods := stats.make_hit_mods(launcher)
		## IsUseAR / DoHurt của skill (Skills.txt). Skill không có dữ liệu (đòn tự dựng) giữ mặc định: tính trúng/trượt, luôn khựng.
		mods.use_attack_rating = int(skill.get("use_ar", 1)) != 0
		mods.do_hurt_p = int(skill.get("do_hurt", 100))
		if pvp_armed and mult <= 1.0 and target is RemotePlayer:
			mods.victim_side = true
		target.take_damage_from(attacker, low, maxi(low, high), damage_type, stats.element, mods)
	elif target.has_method("take_damage"):
		var amount: float = stats.damage * mult
		if amount > 0.0:
			has_damage = true
		if CombatFormulas.is_monster_hit(launcher, target):
			amount = CombatFormulas.scale_monster_damage(amount)
		target.take_damage(amount)

	if launcher != null and is_instance_valid(launcher) and launcher.has_method("on_hit_target"):
		var info: Dictionary = skill.duplicate() if skill is Dictionary else {}
		if is_aura or bool(info.get("is_aura", false)):
			info["is_aura"] = true
		if is_support or bool(info.get("is_support", false)):
			info["is_support"] = true
		if is_curse or bool(info.get("is_curse", false)):
			info["is_curse"] = true
		if is_auto_attack or bool(info.get("is_auto_attack", false)):
			info["is_auto_attack"] = true
		info["has_damage"] = has_damage
		launcher.on_hit_target(target, info)

func _damage_low(mult: float) -> int:
	return int((stats.damage_min if stats.damage_min >= 0.0 else stats.damage) * mult)

func _damage_high(mult: float) -> int:
	return int((stats.damage_max if stats.damage_max >= 0.0 else stats.damage) * mult)

## Máy người đánh: gói đòn của lần thi triển này (cùng tham số deal_damage đưa vào take_damage_from) để gửi kèm C_CAST.
## Chí mạng không roll ở đây — gửi tỷ lệ ("crit") để máy người bị đánh roll riêng từng lần đạn chạm.
func pvp_payload() -> PackedByteArray:
	if stats == null:
		return PackedByteArray()
	var low := _damage_low(1.0)
	var mods := stats.make_hit_mods(launcher)
	mods.is_deadly_strike = false
	var damage_type: CombatFormulas.DamageType = stats.main_damage_type if stats.main_damage_type >= 0 			else CombatFormulas.DamageType.PHYSICS
	var raw := PvpHit.encode(attacker_stats if attacker_stats else CombatantStats.new(), low, maxi(low, _damage_high(1.0)),
			damage_type, stats.element, mods)
	var d: Dictionary = bytes_to_var(raw)
	d["crit"] = stats.crit_chance
	return var_to_bytes(d)

## Máy người bị đánh: đạn vẽ lại chạm nhân vật mình -> áp gói đòn (IsUseAR / DoHurt theo skill của viên đạn này).
func _apply_pvp(target: Node, skill: Dictionary) -> void:
	var d := pvp_hit.duplicate(true)
	var m: Dictionary = d["mods"]
	m["use_attack_rating"] = int(skill.get("use_ar", 1)) != 0
	m["do_hurt_p"] = int(skill.get("do_hurt", 100))
	PvpHit.apply(target, d, launcher)
	report_attacker(target, launcher)

static func report_attacker(victim: Node, attacker: Node) -> void:
	if attacker is RemotePlayer and is_instance_valid(victim):
		CrowdLod.note_attacker(attacker)
		NetClient.report_pvp_from((attacker as RemotePlayer).eid, victim.has_method("is_dead") and victim.is_dead())
