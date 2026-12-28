extends PkBot
class_name OfflineBot
## BOT "NHƯ NGƯỜI THẬT" cho 2 màn Offline: PUBG (OfflinePubgMatch) và Hỗn Chiến (PkBrawlMatch, cờ hon_chien).
## Kế thừa PkBot (hồ sơ nhân vật thật, CombatantStats, SectSkillController, HitResolver, PotionEffect) — chỉ thay bộ não:
##   - KHÔNG BAO GIỜ HẾT NỘI LỰC: mỗi khung hình đầy mana lại.
##   - Máu phải BƠM THUỐC như người chơi: số bình có hạn (potions_left), có hồi bình, có độ trễ phản xạ; hết thuốc thì bỏ chạy.
##   - Chọn mục tiêu: địch gần, máu thấp, kẻ vừa đánh mình được ưu tiên; không đổi mục tiêu liên tục.
##   - Đánh theo môn phái: buff bản thân khi hết, bùa (nguyền) thỉnh thoảng, đòn chính + các đòn đánh khác của phái.
##   - Giữ khoảng cách: phái đánh xa thả diều (lùi khi bị áp sát), cận chiến áp sát; khi chờ hồi chiêu thì chạy ngang né đạn,
##     bị trúng đòn thì có lúc bước tránh.
##   - PUBG (pubg_rules): chạy vào vòng bo (bo sắp co thì vào trước vòng kế tiếp), không đứng ngoài bo; rảnh thì nhặt đồ
##     tốt hơn đồ đang mặc + nhặt thuốc, đánh quái lấy đồ; không thì đi tuần trong bo — không đứng im, không đi lung tung.
##   - BAY (khinh công, như phím Nhảy của người chơi — Player.start_jump): áp sát địch đang chạy, thoát thân khi rút lui,
##     bật né khi bị dồn đòn, bay tắt vào bo. Đang bay = miễn sát thương (luật nhảy của game này). Có hồi giữa 2 lần bay.
##   - COMBO: địch chưa bị khống chế -> ra chiêu khống chế (choáng / làm chậm / đóng băng) để giữ chân, rồi dồn chiêu sát thương
##     mạnh nhất khi địch đang bị giữ. Bùa (nguyền) lên địch khi địch chưa dính, buff bản thân khi hết.
##   - RÚT LUI BƠM MÁU: máu dưới RETREAT_HP -> bay/chạy ra xa địch, vừa chạy vừa bơm; hồi lên RETURN_HP thì quay lại đánh.
##     Bị dồn vào góc thì đánh trả; hết thuốc mà xung quanh vắng thì ngồi thiền hồi máu.
##   - BẮN ĐÓN ĐẦU: chiêu đạn bay thẳng / nổ tại chỗ ngắm vào chỗ địch SẮP tới (vận tốc chạy x thời gian đạn bay), chuẩn theo độ khó.
##   - NGŨ HÀNH: ưu tiên địch thuộc hệ mình khắc (ElementTypes.BEATS), tránh lao vào kẻ khắc mình (tính vào cân lợi thế).
##   - ĐỌC ĐỘNG TÁC: địch vừa vung tay / thi triển nhắm mình -> né ngay, không chờ đạn bay ra; vùng nổ chờ dưới chân -> né trước khi nổ.
##   - CHAT: câu theo tình huống + tính cách qua OfflineBotChat (khung chat cục bộ, không lên mạng).
## Thiết kế của game này (VLTK gốc không có bot).

enum Goal { IDLE, FIGHT, ZONE, FLEE, LOOT, FARM, ROAM, WATCH }   ## FLEE = rút lui bơm máu; WATCH = đứng ngoài chờ 2 kẻ khác đánh nhau
enum Difficulty { EASY, NORMAL, HARD }
enum Style { AGGRESSIVE, CAREFUL, KITER, OPPORTUNIST }
const STYLE_NAMES := ["Hiếu chiến", "Cẩn thận", "Thả diều", "Cơ hội"]

## Độ khó (người chơi chọn ở thẻ tab Ải): phản xạ / né đạn / ra combo / sai sót.
##   react: giây trễ trước khi bấm thuốc; dodge: xác suất nhận ra đạn đang bay tới mình; combo: xác suất mở bằng khống chế;
##   mistake: xác suất 1 lượt nghĩ "khựng" (chậm 1 nhịp như người); think: giây nghĩ chậm thêm; jump: hệ số xác suất bay.
const DIFFICULTY_PARAMS := [
	{"react": Vector2(0.5, 0.9), "dodge": 0.25, "combo": 0.4, "mistake": 0.15, "think": 0.12, "jump": 0.5,
		"lead_chance": 0.3, "lead_acc": 0.5, "aim_err": 40.0, "read": 0.2},
	{"react": Vector2(0.25, 0.5), "dodge": 0.55, "combo": 0.7, "mistake": 0.06, "think": 0.04, "jump": 1.0,
		"lead_chance": 0.7, "lead_acc": 0.85, "aim_err": 20.0, "read": 0.5},
	{"react": Vector2(0.12, 0.25), "dodge": 0.85, "combo": 0.9, "mistake": 0.02, "think": 0.0, "jump": 1.3,
		"lead_chance": 0.95, "lead_acc": 1.0, "aim_err": 6.0, "read": 0.8},
]
## Tính cách (ngẫu nhiên mỗi bot): ngưỡng bơm / rút lui / quay lại, tầm lao vào, ngưỡng lợi thế dám đánh,
## ưu tiên địch máu thấp, có chờ "ngư ông đắc lợi" không, chịu bị vây đến mức máu nào.
const STYLE_PARAMS := [
	{"fight_pot": 0.5, "retreat": 0.25, "return": 0.65, "engage": 1.25, "risk": 0.55, "low_bias": 220.0, "third_party": false, "kite": 0.45, "mob_hp": 0.45},
	{"fight_pot": 0.7, "retreat": 0.45, "return": 0.85, "engage": 0.85, "risk": 1.0, "low_bias": 220.0, "third_party": true, "kite": 0.45, "mob_hp": 0.8},
	{"fight_pot": 0.6, "retreat": 0.35, "return": 0.75, "engage": 1.0, "risk": 0.85, "low_bias": 220.0, "third_party": false, "kite": 0.75, "mob_hp": 0.6},
	{"fight_pot": 0.6, "retreat": 0.4, "return": 0.75, "engage": 1.1, "risk": 0.95, "low_bias": 650.0, "third_party": true, "kite": 0.45, "mob_hp": 0.65},
]

const FIGHT_POTION_HP := 0.6       ## đang đánh nhau: dưới mức này thì bơm
const IDLE_POTION_HP := 0.8        ## rảnh (không có địch gần): bơm cho đầy trước trận sau
const RETREAT_HP := 0.35           ## máu tụt dưới mức này -> rút lui ra xa để bơm máu
const RETURN_HP := 0.75            ## đang rút lui: hồi lên mức này thì quay lại đánh tiếp
const RETREAT_DIST := 420.0        ## rút ra cách địch chừng này px
const CORNERED_PX := 110.0         ## đang rút mà địch bám sát chừng này px (đã chạy > 2,5 giây) -> đánh trả
const SIT_SAFE_PX := 480.0         ## hết thuốc: địch xa hơn chừng này thì ngồi thiền hồi máu
## Bay = nhảy VLTK gốc: 12 đơn vị / frame, 18 frame / giây, tối đa 40 frame (480 px); độ cao h = (v0*t - 5t²)/8.
const JUMP_SPEED := 12.0 * 18.0
const JUMP_MAX_FRAMES := 40
const JUMP_GRAVITY := 10.0
const JUMP_CD := Vector2(2.5, 4.5) ## nghỉ giữa 2 lần bay (giây, ngẫu nhiên) — người thật không bay liên tục
const COMBO_SEC := 2.5             ## sau chiêu khống chế: chừng này giây ưu tiên dồn chiêu sát thương
const ENGAGE_PX := 650.0           ## địch trong chừng này px thì vào đánh
const LOOT_PX := 900.0             ## tìm đồ rơi trong chừng này px
const GRAB_PX := 160.0             ## đồ tốt sát chân: nhặt cả khi đang đánh nhau...
const GRAB_SAFE_PX := 300.0        ## ...nếu địch còn cách xa hơn chừng này
const PICK_REACH := GroundDrop.REACH + 25.0   ## = tầm tự nhặt khi người chơi đi ngang
const LOOT_GIVEUP_SEC := 6.0       ## đi nhặt quá chừng này giây không tới (kẹt vật cản) -> bỏ món đó
const FARM_PX := 750.0             ## PUBG: đánh quái trong chừng này px để lấy đồ
const RETARGET_SEC := 1.2          ## giữ mục tiêu tối thiểu chừng này giây (trừ khi bị kẻ khác đánh)
const MAX_POTIONS := 50

## Nhóm chứa MỌI đấu thủ (người chơi + bot) — bot chọn địch trong nhóm này.
var fighter_group: StringName = &"brawl_fighters"
## Bật luật PUBG: vòng bo + nhặt đồ + đánh quái.
var pubg_rules := false
## Tầm nhìn tìm địch (px). PUBG nhỏ hơn (map rộng, không thấy hết), Hỗn Chiến thấy cả map.
var sight_px := INF
## Tâm khu vực đi tuần khi rảnh (Hỗn Chiến: giữa đấu trường).
var roam_center := Vector2.ZERO
var roam_radius := 450.0
## Thống kê cho test / bảng kết quả.
var stats := {"potions": 0, "loot": 0, "kills_monster": 0, "zone_moves": 0, "dodges": 0, "casts": 0,
	"jumps": 0, "retreats": 0, "returns": 0, "control_casts": 0, "combo_hits": 0, "curses": 0, "buffs": 0, "sits": 0,
	"missile_dodges": 0, "avoids": 0, "watch": 0, "mobbed": 0, "mistakes": 0,
	"lead_shots": 0, "picks": 0, "pick_counter": 0, "pick_countered": 0, "precast_dodges": 0}

## Độ khó / tính cách — đặt trước khi add_child (style = -1: chọn ngẫu nhiên).
var difficulty: int = Difficulty.NORMAL
var style: int = -1
var _p := {}                         ## thông số đã gộp độ khó + tính cách

var goal: int = Goal.IDLE
var _goal_pos := Vector2.INF
var _goal_drop: GroundDrop = null
var _target_since := 0.0
var _attacks: Array[SkillDefinition] = []
var _range_cache := -1.0
var _backoff_time := 0.0
var _backoff_dir := Vector2.ZERO
var _roam_until := 0.0
var _last_health := 0.0
var _time := 0.0
var _loot_since := 0.0
var _skip_drops := {}               ## instance id -> true: món đã bỏ vì không tới được
## Bộ chiêu đã phân loại: skill -> {"avg": sát thương trung bình, "control": giữ chân được (choáng/chậm/băng)}.
var _kit := {}
var _control: Array[SkillDefinition] = []    ## chiêu khống chế, mạnh trước
var _by_damage: Array[SkillDefinition] = []  ## mọi đòn, sát thương cao trước
var _combo_until := 0.0
## Bay
var jumping := false
var _jump_time := 0.0
var _jump_frames := 0
var _jump_dir := Vector2.ZERO
var _jump_cd := 0.0
var _jump_safe := Vector2.ZERO
var _jump_unmounted := false
## Rút lui / ngồi thiền
var _retreat_since := 0.0
var _cornered_until := 0.0
var sitting := false
var _sit_time := 0.0
var _stuck_t := 0.0
var _hit_by := {}                   ## instance id -> {"n": node, "t": giây} — ai vừa đánh mình (đếm bị vây)
var _watch_since := 0.0
var _missile_seen := {}             ## instance id viên đạn -> đã xét (mỗi viên chỉ "phản xạ" 1 lần)
var _aim_pt: Node2D = null          ## điểm ngắm đón đầu (cast_point dùng lại, không tạo mới mỗi đòn)
var _tvel := Vector2.ZERO           ## vận tốc ước lượng của mục tiêu (px/giây, toạ độ chân)
var _tvel_node: Node2D = null
var _tvel_pos := Vector2.ZERO
var _tvel_time := 0.0
var _cast_seen := {}                ## instance id địch -> đang trong động tác ra chiêu ở lượt nghĩ trước
var lead_enabled := true            ## test: tắt đón đầu để so tỉ lệ trúng
var spare_player_until := 0.0       ## người chơi xin tha: tạm không chủ động đánh người chơi (OfflineBotChat)
var challenge_until := 0.0          ## đã nhận lời thách đấu của người chơi: ưu tiên đánh người chơi tới lúc này
var display_name := ""

func _ready() -> void:
	super()
	potions_left = mini(potions_left, MAX_POTIONS)
	_collect_attacks()
	_classify_kit()
	_apply_personality()
	_jump_cd = randf_range(0.5, 2.0)
	display_name = profile.display_name if profile != null else name

## Nói qua OfflineBotChat của trận (không có thì im).
func _chat(kind: String, chance: float = 1.0, vars: Dictionary = {}) -> void:
	var c := OfflineBotChat.current
	if c != null and is_instance_valid(c):
		c.event(self, kind, chance, vars)

## Ghi lại ai vừa trúng đòn của mình (để biết mình hạ ai — người chơi không có last_attacker).
var last_hit_node: Node = null
var last_hit_time := -10.0
func on_hit_target(t: Node, skill_info: Dictionary = {}) -> void:
	super(t, skill_info)
	last_hit_node = t
	last_hit_time = _time

func _die() -> void:
	var killer := last_attacker
	super()
	_chat("die", 0.6)
	if killer != null and is_instance_valid(killer) and killer is OfflineBot:
		(killer as OfflineBot)._chat("kill", 0.6, {"v": display_name})

func _exit_tree() -> void:
	if _aim_pt != null and is_instance_valid(_aim_pt):
		_aim_pt.queue_free()
	_aim_pt = null
	_last_health = health
	_think = randf_range(0.0, THINK_SEC)   ## các bot không nghĩ cùng 1 khung hình

## Mọi đòn đánh dùng được của phái (đòn chính đứng đầu) — để ra chiêu xen kẽ như người chơi có nhiều phím.
func _collect_attacks() -> void:
	_attacks.clear()
	if _main_skill != null:
		_attacks.append(_main_skill)
	var sect := SectRegistry.get_by_id(profile.sect_id)
	if sect == null:
		return
	for s in sect.skills:
		if s == _main_skill or not PkBotProfile.is_attack_skill(s):
			continue
		var lv := profile.get_skill_level(s.id)
		if lv <= 0 or not VltkSkillRunner.supports(s, lv) or not skill_controller.is_skill_usable(s):
			continue
		if s.req_level >= 60:   ## chỉ đòn cấp cao (người chơi không bấm đòn cấp 10 ở cấp 200)
			_attacks.append(s)

## Phân loại đòn như người chơi nhìn bảng chiêu: chiêu nào giữ chân được (choáng / băng làm chậm), chiêu nào đau nhất.
## Tính 1 lần (SectSkillController._resolve_stats như bot server BotCombat.roll_skill_hit).
## Gộp thông số độ khó + tính cách. Phái đánh xa hay chọn thả diều, cận chiến hay hiếu chiến (vẫn có ngẫu nhiên).
func _apply_personality() -> void:
	if style < 0:
		var w: Array[float] = [1.0, 1.0, 1.0, 1.0]
		if _is_ranged():
			w[Style.KITER] = 1.6
		else:
			w[Style.AGGRESSIVE] = 2.0
			w[Style.KITER] = 0.3
		var r: float = randf() * (w[0] + w[1] + w[2] + w[3])
		style = 0
		while style < 3 and r > w[style]:
			r -= w[style]
			style += 1
	difficulty = clampi(difficulty, 0, 2)
	_p = (DIFFICULTY_PARAMS[difficulty] as Dictionary).merged(STYLE_PARAMS[style])

func style_name() -> String:
	return STYLE_NAMES[style] if style >= 0 else ""

func _classify_kit() -> void:
	_kit.clear()
	_control.clear()
	_by_damage.clear()
	var prev := GameManager.local_profile
	GameManager.local_profile = profile   ## _resolve_stats có chỗ đọc hồ sơ qua GameManager
	for s in _attacks:
		var st: ResolvedSkillStats = skill_controller._resolve_stats(s, self)
		var lo := st.damage_min if st.damage_min >= 0.0 else st.damage
		var hi := st.damage_max if st.damage_max >= 0.0 else st.damage
		var mods := st.make_hit_mods(null, s.is_physical())
		var avg := (lo + hi) * 0.5
		for v in mods.extra_damages.values():
			avg += (float((v as Vector2i).x) + float((v as Vector2i).y)) * 0.5
		var ctl := mods.stun_chance_p > 0 or mods.freeze_frames > 0
		_kit[s] = {"avg": avg, "control": ctl}
		_by_damage.append(s)
		if ctl:
			_control.append(s)
	GameManager.local_profile = prev
	var by_avg := func(a: SkillDefinition, b: SkillDefinition) -> bool: return float(_kit[a].avg) > float(_kit[b].avg)
	_by_damage.sort_custom(by_avg)
	_control.sort_custom(by_avg)

func is_control_skill(s: SkillDefinition) -> bool:
	return _kit.has(s) and bool(_kit[s].control)

## Đối tượng đang bị giữ chân (choáng / chậm / băng / hỗn loạn) -> lúc dồn sát thương.
static func is_held(n: Node) -> bool:
	if n == null or not is_instance_valid(n):
		return false
	var sc = n.get("status_controller")
	if sc == null:
		return false
	return bool(sc.is_stunned) or bool(sc.is_confused) or float(sc.move_speed_multiplier) < 0.95

# ---------------------------------------------------------------- vòng lặp

func _physics_process(delta: float) -> void:
	if _dead:
		return
	_time += delta
	mana = max_mana                      ## bot không bao giờ hết nội lực
	skill_controller.tick(delta)
	skill_controller.tick_aura(self, delta)
	velocity = Vector2.ZERO
	_hurt_left = maxf(0.0, _hurt_left - delta)
	_jump_cd -= delta
	if jumping:
		_tick_potion(delta)   ## đang bay vẫn bấm thuốc được (bay thoát thân rồi bơm)
		_tick_jump(delta)
		return
	if not active or status_controller.is_stunned or _hurt_left > 0.0:
		_stand_up()
		_move(delta)
		return
	if sitting:
		_tick_sit(delta)
	if status_controller.is_confused:
		velocity = status_controller.confused_direction(delta) * _speed() * StatusEffectController.CONFUSE_WALK_RATIO
		_move(delta)
		return
	_tick_potion(delta)
	_think -= delta
	if _think <= 0.0:
		_think = THINK_SEC + float(_p.think) + randf_range(0.0, 0.08)
		_brain()
	if sitting:
		mana = max_mana
		return
	_steer(delta)
	var want := velocity
	var before := global_position
	_move(delta)
	_check_stuck(want, before, delta)
	mana = max_mana   ## chiêu vừa ra trong lượt nghĩ này cũng không làm vơi nội lực

## Đi theo chân (điểm chạm đất) như Player — PkBot._move kiểm vật cản ở tâm người nên hay kẹt sát tường.
func _move(delta: float) -> void:
	if velocity != Vector2.ZERO:
		avatar.face(velocity.normalized())
		if not _casting and avatar.action != "run":
			avatar.play("run")
	elif not _casting and avatar.action == "run":
		avatar.play("stand")
	velocity = VltkWorld.slide_velocity(get_ground_position(), velocity, delta)
	move_and_slide()

## Muốn chạy mà gần như không nhúc nhích quá 1 giây (kẹt vật cản) -> bay qua về phía đích, không thì né sang bên và tìm đường lại.
func _check_stuck(want: Vector2, before: Vector2, delta: float) -> void:
	if want.length() < 1.0 or delta <= 0.0:
		_stuck_t = 0.0
		return
	if global_position.distance_to(before) < want.length() * delta * 0.25:
		_stuck_t += delta
	else:
		_stuck_t = maxf(0.0, _stuck_t - delta)
	if _stuck_t < 1.0:
		return
	_stuck_t = 0.0
	stats["unstuck"] = int(stats.get("unstuck", 0)) + 1
	var feet := get_ground_position()
	var aim: Vector2 = _path[0] if not _path.is_empty() else (_goal_pos if _goal_pos != Vector2.INF else feet + want.normalized() * 200.0)
	var dir := (aim - feet).normalized() if aim.distance_to(feet) > 1.0 else want.normalized()
	if not try_jump(feet + dir * 240.0, true):
		_strafe_dir = dir.orthogonal() * (1.0 if randf() < 0.5 else -1.0)
		_strafe_time = randf_range(0.4, 0.8)
	_path.clear()
	_replan = 0.0

# ---------------------------------------------------------------- bay (khinh công)

## Bay về phía `to_feet` (điểm chân) — tối đa 40 frame = 480 px như nhảy của người chơi. false = chưa bay được.
func try_jump(to_feet: Vector2, force := false) -> bool:
	if jumping or _dead or not active or _casting or _hurt_left > 0.0 or status_controller.is_stunned or status_controller.is_confused:
		return false
	if not force and _jump_cd > 0.0:
		return false
	var feet := get_ground_position()
	var diff := to_feet - feet
	if diff.length() < 60.0:
		return false
	_stand_up()
	_jump_dir = diff.normalized()
	_jump_frames = clampi(int(round(minf(diff.length(), JUMP_MAX_FRAMES * 12.0) / 12.0)), 6, JUMP_MAX_FRAMES)
	_jump_time = 0.0
	_jump_safe = global_position
	jumping = true
	_jump_cd = randf_range(JUMP_CD.x, JUMP_CD.y)
	_strafe_time = 0.0
	_backoff_time = 0.0
	_path.clear()
	stats["jumps"] += 1
	## Trên ngựa không có động tác nhảy (KNpc gốc): xuống ngựa khi bay, chạm đất lên lại.
	_jump_unmounted = avatar.is_riding()
	if _jump_unmounted:
		avatar.set_appearance(avatar.helm_res, avatar.armor_res, avatar.weapon_res, -1, avatar.mantle_res)
	avatar.face(_jump_dir)
	avatar.play("jump", _jump_frames / 18.0)
	return true

func _tick_jump(delta: float) -> void:
	_jump_time += delta
	var t := _jump_time * 18.0
	if t >= _jump_frames:
		_end_jump()
		return
	var v0 := JUMP_GRAVITY * (_jump_frames - 1) / 2.0
	avatar.set_height(maxf((v0 * t - JUMP_GRAVITY * t * t / 2.0) / 8.0, 0.0))
	var w := VltkWorld.current
	if w == null or not w._blocked_at(get_ground_position(), false):
		_jump_safe = global_position
	velocity = VltkWorld.slide_velocity(get_ground_position(), _jump_dir * JUMP_SPEED, delta, true)
	move_and_slide()
	if get_slide_collision_count() > 0 or velocity == Vector2.ZERO:
		_end_jump()   ## đụng vật cản: hạ xuống tại chỗ

func _end_jump() -> void:
	jumping = false
	avatar.set_height(0.0)
	var w := VltkWorld.current
	if w != null and w._blocked_at(get_ground_position(), false) and _jump_safe != Vector2.ZERO:
		global_position = _jump_safe   ## rơi vào nước / vật cản: về điểm an toàn cuối như người chơi
	if _jump_unmounted:
		_jump_unmounted = false
		_apply_look()
	avatar.play("stand")
	_path.clear()
	_replan = 0.0

## Ngồi thiền (như phím Ngồi): mỗi 10 frame hồi 0,3% sinh lực; bị đánh / có việc thì đứng dậy.
func _sit_down() -> void:
	if sitting:
		return
	sitting = true
	_sit_time = 0.0
	stats["sits"] += 1
	avatar.play("sit")

func _stand_up() -> void:
	if not sitting:
		return
	sitting = false
	avatar.play("stand")

func _tick_sit(delta: float) -> void:
	_sit_time += delta
	while _sit_time >= 10.0 / 18.0:
		_sit_time -= 10.0 / 18.0
		heal(maxf(1.0, floorf(max_health * 3.0 / 1000.0)))

func _speed() -> float:
	var p := 0.0
	if combat_stats != null:
		p = float(combat_stats.move_speed_p)
	return SPEED * (1.0 + p / 100.0) * status_controller.move_speed_multiplier

# ---------------------------------------------------------------- quyết định (5-6 lần / giây như người bấm)

func _brain() -> void:
	var feet := get_ground_position()
	var hp := health / max_health
	var foe := _pick_foe(feet)
	var foe_dist := INF if foe == null else feet.distance_to(VltkMath.ground_of(foe))

	_track_target_velocity()
	## 0. Đọc động tác ra chiêu của địch (né trước khi đạn bay ra) + né đạn đang bay tới.
	if _read_casts() or _dodge_missiles():
		return

	## 1. Vòng bo: đứng ngoài (hoặc sắp ngoài) bo -> chạy vào; trên đường gặp địch trong tầm thì vẫn ra đòn.
	if pubg_rules:
		var z := _zone_goal(feet)
		if z != Vector2.INF:
			if goal != Goal.ZONE:
				stats["zone_moves"] += 1
			goal = Goal.ZONE
			_set_goal_pos(z)
			## còn xa bo: bay tắt cho nhanh (đường thẳng thông thì mới bay — không đâm vào vật cản)
			if feet.distance_to(z) > 350.0 and randf() < 0.5 and _path.size() <= 1:
				try_jump(feet + (z - feet).normalized() * minf(feet.distance_to(z), JUMP_MAX_FRAMES * 12.0))
			if foe != null and hp > float(_p.retreat):
				target = foe
				if _logic_dist() <= _attack_range():
					_attack_once()
			return

	## 2. Máu tụt -> rút lui ra xa, vừa chạy vừa bơm; hồi đủ thì quay lại đánh.
	if _retreat_brain(feet, hp, foe, foe_dist):
		return

	## 2b. PUBG: đồ tốt nằm sát chân mà địch chưa áp sát -> tranh thủ nhặt (người thật vừa đánh vừa nhặt).
	if pubg_rules and (foe == null or foe_dist > GRAB_SAFE_PX):
		var near_drop := _best_drop(feet, GRAB_PX)
		if near_drop != null:
			_start_loot(near_drop)
			_set_goal_pos(near_drop.global_position)
			return

	## 3. Địch gần / vừa đánh mình -> đánh. PUBG đầu trận (bo chưa co lần nào): chỉ đánh địch thật sát, còn lại lo nhặt đồ.
	var engage := ENGAGE_PX * float(_p.engage) * (0.7 if _early_pubg() else 1.0)
	if foe != null and (foe_dist <= engage or foe == last_attacker):
		if _hold_back(feet, foe, foe_dist):
			return
		_set_target(foe)
		goal = Goal.FIGHT
		_fight()
		return

	## 4. PUBG rảnh: nhặt đồ tốt hơn / thuốc.
	if pubg_rules:
		var d := _best_drop(feet)
		if d != null:
			_start_loot(d)
			_set_goal_pos(d.global_position)
			return
		## 5. Đánh quái gần để quái rơi đồ.
		var m := _nearest_monster(feet)
		if m != null:
			_set_target(m)
			goal = Goal.FARM
			_fight()
			return

	## 6. Thấy địch ở xa -> đi tìm đánh (PUBG đầu trận thì thôi, đi tuần nhặt đồ).
	if foe != null and not _early_pubg() and not _hold_back(feet, foe, foe_dist):
		_set_target(foe)
		goal = Goal.FIGHT
		_fight()
		return

	## 7. Đi tuần (không đứng im).
	_roam(feet)

## Rút lui bơm máu. true = lượt nghĩ này đã lo xong (đang rút / đang ngồi thiền / đánh trả khi bị dồn góc).
func _retreat_brain(feet: Vector2, hp: float, foe: Node2D, foe_dist: float) -> bool:
	var threat := foe != null and foe_dist < ENGAGE_PX * 1.3
	var mobbed := _attackers_on_me() >= 2 and hp < float(_p.mob_hp)   ## bị 2+ kẻ cùng đánh: rút sớm, đừng chờ tới máu đỏ
	var no_pots := potions_left <= 0 and not PotionEffect.of(self).is_active()
	var safe := foe == null or foe_dist > SIT_SAFE_PX
	## Hết thuốc, máu chưa đủ, xung quanh vắng -> ngồi thiền (đang ngồi thì ngồi tới khi đủ máu hoặc có địch tới gần).
	if no_pots and safe and (hp < float(_p.retreat) or (sitting and hp < float(_p["return"]))):
		goal = Goal.IDLE
		_sit_down()
		return true
	if goal != Goal.FLEE:
		if (hp >= float(_p.retreat) and not mobbed) or not threat:
			_stand_up()
			return false
		## bắt đầu rút
		if mobbed and hp >= float(_p.retreat):
			stats["mobbed"] += 1
		goal = Goal.FLEE
		_retreat_since = _time
		stats["retreats"] += 1
		_chat("retreat", 0.5)
		_retreat_point(feet, foe, true)
		if foe_dist < 300.0:
			try_jump(_goal_pos)   ## bay thoát khỏi tầm đánh ngay
		return true
	## đang rút: đủ máu thì quay lại
	if (hp >= float(_p["return"]) and _attackers_on_me() <= 1) or (potions_left <= 0 and not PotionEffect.of(self).is_active() and not sitting and hp >= float(_p.retreat) + 0.1):
		goal = Goal.IDLE
		_stand_up()
		stats["returns"] += 1
		return false
	## bị bám sát lâu, chạy không thoát -> đánh trả (vừa đánh vừa bơm)
	if threat and foe_dist < CORNERED_PX and _time - _retreat_since > 2.5:
		_cornered_until = _time + 1.5
	if threat and _time < _cornered_until:
		_stand_up()
		_set_target(foe)
		_attack_once()
		return true
	_stand_up()
	if foe != null and foe_dist < 220.0:
		## địch đuổi sát: thả chiêu giữ chân rồi chạy / bay tiếp
		if not is_held(foe) and _control.size() > 0 and randf() < 0.5:
			_set_target(foe)
			if _logic_dist() <= _attack_range() * 1.05:
				for s in _control:
					if skill_controller.try_cast_loop(s, self, foe):
						stats["control_casts"] += 1
						stats["casts"] += 1
						return true
		_retreat_point(feet, foe, false)
		try_jump(_goal_pos)
		return true
	## địch còn đuổi tới gần -> chạy tiếp; đã xa -> đứng bơm cho đầy (đích = INF thì _steer đứng yên)
	if foe != null and foe_dist < RETREAT_DIST * 0.75 and (_goal_pos == Vector2.INF or feet.distance_to(_goal_pos) < 40.0 \
			or _goal_pos.distance_to(VltkMath.ground_of(foe)) < RETREAT_DIST * 0.5):
		_retreat_point(feet, foe, false)
	return true

## Điểm rút lui: ngược hướng địch (lệch ngẫu nhiên), trong bo nếu là PUBG.
func _retreat_point(feet: Vector2, foe: Node2D, force: bool) -> void:
	var away := Vector2.RIGHT.rotated(randf() * TAU)
	if foe != null and is_instance_valid(foe):
		var d := feet - VltkMath.ground_of(foe)
		if d.length() > 1.0:
			away = d.normalized()
	away = away.rotated(randf_range(-0.7, 0.7))
	var p := _clamp_to_safe(feet + away * RETREAT_DIST)
	if not pubg_rules and roam_center != Vector2.ZERO and p.distance_to(roam_center) > roam_radius * 1.8:
		## đấu trường Hỗn Chiến: không chạy ra ngoài sân — vòng sang bên
		p = roam_center + (p - roam_center).normalized() * roam_radius * 1.8
	_set_goal_pos(p, force)

# ---------------------------------------------------------------- cân lợi thế / bị vây / ngư ông đắc lợi

## Số kẻ đang đánh mình: vừa trúng đòn của nó trong 3 giây, hoặc bot đang nhắm mình ở gần.
func _attackers_on_me() -> int:
	var feet := get_ground_position()
	var seen := {}
	for k in _hit_by.keys():
		var e: Dictionary = _hit_by[k]
		var n = e.n
		if _time - float(e.t) > 3.0 or n == null or not is_instance_valid(n) or not _alive(n):
			_hit_by.erase(k)
			continue
		if n is Node2D and feet.distance_to(VltkMath.ground_of(n)) < 900.0:
			seen[k] = true
	for n in get_tree().get_nodes_in_group(fighter_group):
		if n == self or not (n is PkBot) or not is_instance_valid(n) or not _alive(n):
			continue
		if (n as PkBot).target == self and feet.distance_to(VltkMath.ground_of(n)) < 700.0:
			seen[n.get_instance_id()] = true
	return seen.size()

## Máu "thực" = máu hiện có + 3 bình thuốc dự trữ (mỗi bình tính nửa vì bơm cần thời gian).
static func effective_hp(n: Node) -> float:
	var h := float(n.get("health")) if n.get("health") != null else 0.0
	if n is PkBot:
		var b := n as PkBot
		if b._potion_item != null and b.potions_left > 0:
			h += float(mini(b.potions_left, 3)) * heal_total(b._potion_item.misc_id) * 0.5
	return h

## Đánh có lợi không: máu thực của mình / (máu thực của địch + những kẻ khác đang đánh mình) >= ngưỡng gan của tính cách.
func _worth_fight(foe: Node2D) -> bool:
	var mh: float = float(foe.get("max_health")) if foe.get("max_health") != null else 0.0
	if mh > 0.0 and float(foe.get("health")) / mh < 0.35:
		return true   ## địch sắp chết: kết liễu
	var theirs := effective_hp(foe)
	var feet := get_ground_position()
	for k in _hit_by.keys():
		var n = _hit_by[k].n
		if n != foe and n != null and is_instance_valid(n) and _alive(n) and n is Node2D and _time - float(_hit_by[k].t) < 3.0 \
				and feet.distance_to(VltkMath.ground_of(n)) < 900.0:
			theirs += effective_hp(n)
	## mình khắc nó: đòn mình đau hơn, đòn nó nhẹ hơn (apply_five_elements_clash) -> gan hơn; nó khắc mình thì ngược lại
	var el := element_score(foe)
	var mult := 1.3 if el < 0.0 else (0.75 if el > 0.0 else 1.0)
	return effective_hp(self) * mult / maxf(1.0, theirs) >= float(_p.risk)

## Kẻ mà `foe` đang đấu (không phải mình) — 2 bên đang đánh nhau thì trả về đối thủ của nó.
func _duel_partner(foe: Node2D) -> Node2D:
	if not (foe is PkBot):
		return null
	var t: Node2D = (foe as PkBot).target
	if t == null or t == self or not is_instance_valid(t) or not _alive(t) or not _is_fighter(t):
		return null
	if VltkMath.ground_of(foe).distance_to(VltkMath.ground_of(t)) > 600.0:
		return null
	if t is PkBot and (t as PkBot).target != foe:
		return null
	return t

## Không lao vào (true = lượt nghĩ này đã lo xong). Kẻ đang đánh mình thì luôn đánh trả.
##  - tính cách cơ hội / cẩn thận: 2 kẻ khác đang đánh nhau, cả 2 còn khoẻ -> đứng ngoài tầm chờ (tối đa 12 giây), ai tụt máu thì lao vào kết liễu;
##  - trận bất lợi (bị vây / địch khoẻ hơn hẳn) -> giữ khoảng cách, không chủ động đánh.
func _hold_back(feet: Vector2, foe: Node2D, foe_dist: float) -> bool:
	if foe == last_attacker or _hit_by.has(foe.get_instance_id()) or not _is_fighter(foe) \
			or (_time < challenge_until and foe.is_in_group("player")):
		if goal == Goal.WATCH:
			goal = Goal.IDLE
		return false
	if bool(_p.third_party):
		var partner := _duel_partner(foe)
		if partner != null:
			var fh := float(foe.get("health")) / maxf(1.0, float(foe.get("max_health")))
			var ph := float(partner.get("health")) / maxf(1.0, float(partner.get("max_health")))
			if fh > 0.4 and ph > 0.4:
				if goal != Goal.WATCH:
					_watch_since = _time
					stats["watch"] += 1
				if _time - _watch_since < 12.0:
					goal = Goal.WATCH
					var away := (feet - VltkMath.ground_of(foe)).normalized()
					if away == Vector2.ZERO:
						away = Vector2.RIGHT
					if foe_dist < 420.0 or _goal_pos == Vector2.INF:
						_set_goal_pos(_clamp_to_safe(VltkMath.ground_of(foe) + away.rotated(randf_range(-0.4, 0.4)) * 480.0))
					return true
	if goal == Goal.WATCH:
		goal = Goal.IDLE
	if not _worth_fight(foe):
		stats["avoids"] += 1
		goal = Goal.ROAM
		_roam_until = _time + randf_range(1.5, 3.0)
		var away2 := (feet - VltkMath.ground_of(foe)).normalized()
		if away2 == Vector2.ZERO:
			away2 = Vector2.RIGHT.rotated(randf() * TAU)
		_set_goal_pos(_clamp_to_safe(feet + away2.rotated(randf_range(-0.8, 0.8)) * 300.0), foe_dist < 350.0)
		return true
	return false

# ---------------------------------------------------------------- né đạn (đọc chiêu)

## Đạn của kẻ khác đang bay tới mình (thẳng hàng, sắp tới trong 0,9 giây) hoặc đạn bám theo mình / vùng nổ dưới chân:
## né vuông góc đường đạn; đạn bám hoặc vùng rộng thì bay (đang bay miễn sát thương). Mỗi viên chỉ phản xạ 1 lần theo độ khó.
## Địch vừa BẮT ĐẦU động tác ra chiêu (vung tay / thi triển) và đang nhắm mình -> né ngay, trước khi đạn bay ra.
## Bot: PkBot._casting + target == mình. Người chơi: is_attacking / is_casting + đang chọn mình (hoặc quay mặt về phía mình).
## Mỗi lần ra chiêu chỉ xét 1 lần (sườn lên của động tác); nhận ra hay không theo độ khó.
func _read_casts() -> bool:
	if _casting or jumping or _strafe_time > 0.0:
		return false
	var feet := get_ground_position()
	for n in get_tree().get_nodes_in_group(fighter_group):
		if n == self or not (n is Node2D) or not is_instance_valid(n) or not _alive(n):
			continue
		var id := n.get_instance_id()
		var acting := false
		var aimed := false
		var npos := VltkMath.ground_of(n)
		var d := feet.distance_to(npos)
		if n is PkBot:
			acting = (n as PkBot)._casting
			aimed = (n as PkBot).target == self
		elif n.is_in_group("player"):
			acting = bool(n.get("is_attacking")) or bool(n.get("is_casting"))
			var sel = n.get("selected_target")
			var face: Vector2 = n.get("last_direction") if n.get("last_direction") != null else Vector2.ZERO
			aimed = sel == self or (face != Vector2.ZERO and d > 1.0 and face.normalized().dot((feet - npos).normalized()) > 0.85)
		var was: bool = _cast_seen.get(id, false)
		_cast_seen[id] = acting
		if not acting or was or not aimed or d > 650.0:
			continue
		if randf() >= float(_p.read):
			continue
		var away := (feet - npos).normalized() if d > 1.0 else Vector2.RIGHT
		var side := away.orthogonal() * (1.0 if randf() < 0.5 else -1.0)
		stats["precast_dodges"] += 1   ## sườn lên của động tác: đạn của lần ra chiêu này chưa sinh ra
		if d < 160.0:
			## cận chiến sắp chém: lùi chéo / bay ra
			if not try_jump(_clamp_to_safe(feet + (away + side * 0.6).normalized() * 230.0)):
				_backoff_dir = (away + side * 0.5).normalized()
				_backoff_time = randf_range(0.3, 0.5)
			return true
		if randf() < 0.3 * float(_p.jump) and try_jump(_clamp_to_safe(feet + side * 240.0)):
			return true
		_strafe_dir = side
		_strafe_time = randf_range(0.35, 0.6)
		return true
	return false

func _dodge_missiles() -> bool:
	if _casting or jumping or _strafe_time > 0.0 or VltkMissile.active_missiles.is_empty():
		return false
	var me := VltkMath.logic_of(self)
	for m in VltkMissile.active_missiles:
		if m == null or not is_instance_valid(m) or m.ctx == null:
			continue
		if m.status != VltkSkillData.Phase.FLY and m.status != VltkSkillData.Phase.WAIT:
			continue
		var src: Node2D = m.ctx.launcher
		if src == self or m.ctx.is_support:
			continue
		var rel: Vector2 = me - m.logic
		if rel.length() > 700.0:
			continue
		var width := (maxf(float(m.data.get("dmg_range", 0)), float(m.data.get("collide_range", 0))) * 0.5 + 1.0) * 32.0 + 16.0
		var dirv := Vector2(m.x_factor, m.y_factor) / 1024.0
		var homing: bool = m.follow_target == self and m._move_kind == VltkMissile.MoveKind.FOLLOW
		var threat := false
		var perp := Vector2.ZERO
		if m.status == VltkSkillData.Phase.WAIT and (dirv.length() >= 0.05 or rel.length() > width + 24.0):
			continue   ## đạn chưa bay: chỉ né vùng nổ đang chờ ngay dưới chân
		if dirv.length() < 0.05:
			## vùng nổ / khí trường đứng yên dưới chân
			if rel.length() < width + 24.0:
				threat = true
				perp = rel.normalized() if rel.length() > 1.0 else Vector2.RIGHT
		else:
			var dn := dirv.normalized()
			var along := rel.dot(dn)
			var speed := maxf(1.0, float(m._speed) * 18.0)
			if along > 0.0 and along / speed < 0.9:
				var lat := (rel - dn * along).length()
				if homing or lat < width:
					threat = true
					perp = dn.orthogonal()
					if rel.dot(perp) < 0.0:
						perp = -perp
		if not threat:
			continue
		var id := m.get_instance_id() * 31 + m.serial
		if _missile_seen.has(id):
			continue
		_missile_seen[id] = true
		if _missile_seen.size() > 64:
			_missile_seen.clear()
		if randf() >= float(_p.dodge):
			continue   ## không kịp nhìn thấy viên này
		var feet := get_ground_position()
		var wdir := VltkMath.to_world(perp).normalized()
		if (homing or width > 90.0) and try_jump(_clamp_to_safe(feet + wdir * 260.0), true):
			stats["missile_dodges"] += 1
			return true
		_strafe_dir = wdir
		_strafe_time = clampf(width / maxf(1.0, _speed()) + 0.1, 0.25, 0.7)
		stats["missile_dodges"] += 1
		stats["dodges"] += 1
		return true
	return false

func _start_loot(d: GroundDrop) -> void:
	if goal != Goal.LOOT or _goal_drop != d:
		_loot_since = _time
	goal = Goal.LOOT
	_goal_drop = d

## PUBG giai đoạn đầu: bo chưa co lần nào và chưa bắt đầu co.
func _early_pubg() -> bool:
	return pubg_rules and PubgManager.is_active and PubgManager.zone_index == 0 and not PubgManager.zone_shrinking

func _set_goal_pos(p: Vector2, force := false) -> void:
	if force or _goal_pos == Vector2.INF or _goal_pos.distance_to(p) > 60.0:
		_goal_pos = p
		_path.clear()
		_replan = 0.0

func _set_target(t: Node2D) -> void:
	if t != target:
		target = t
		_target_since = _time
		_path.clear()
		_replan = 0.0

## Chọn địch: điểm = khoảng cách - ưu tiên máu thấp - ưu tiên kẻ đang đánh mình; giữ mục tiêu cũ một lúc (không đổi liên tục).
func _pick_foe(feet: Vector2) -> Node2D:
	if target != null and is_instance_valid(target) and _is_fighter(target) and _alive(target) and _time - _target_since < RETARGET_SEC \
			and feet.distance_to(VltkMath.ground_of(target)) <= sight_px:
		if last_attacker == null or last_attacker == target or not is_instance_valid(last_attacker):
			return target
	var best: Node2D = null
	var best_score := INF
	for n in get_tree().get_nodes_in_group(fighter_group):
		if n == self or not (n is Node2D) or not is_instance_valid(n) or not _alive(n):
			continue
		if n.is_in_group("player") and (PlayerStealth.local_hidden() or (_time < spare_player_until and n != last_attacker)):
			continue
		var d := feet.distance_to(VltkMath.ground_of(n))
		if d > sight_px:
			continue
		var score := d
		var mh: float = float(n.get("max_health")) if n.get("max_health") != null else 0.0
		if mh > 0.0:
			score -= (1.0 - float(n.get("health")) / mh) * float(_p.low_bias)
		if n == last_attacker:
			score -= 260.0
		var hit: Dictionary = _hit_by.get(n.get_instance_id(), {})
		if not hit.is_empty() and _time - float(hit.t) < 3.0:
			score -= 900.0   ## kẻ vừa đánh mình: quay sang đánh trả trước (người thật không bỏ mặc kẻ đang chém mình)
		if n == target:
			score -= 80.0
		score += element_score(n) * 170.0   ## hệ mình khắc nó: ưu tiên; nó khắc mình: tránh
		if _time < challenge_until and n.is_in_group("player"):
			score -= 1200.0   ## đã nhận lời thách đấu
		if score < best_score:
			best_score = score
			best = n
	if best != null and best != target:
		stats["picks"] += 1
		var es := element_score(best)
		if es < 0.0:
			stats["pick_counter"] += 1
		elif es > 0.0:
			stats["pick_countered"] += 1
	return best

## Ngũ hành (ElementTypes.BEATS, như CalcDamage gốc): -1 = mình khắc `n`, +1 = `n` khắc mình, 0 = không liên quan.
func element_score(n: Node) -> float:
	var cs = n.get("combat_stats")
	if cs == null or combat_stats == null:
		return 0.0
	var mine: int = int(combat_stats.element)
	var theirs: int = int(cs.element)
	if int(ElementTypes.BEATS.get(mine, -1)) == theirs:
		return -1.0
	if int(ElementTypes.BEATS.get(theirs, -1)) == mine:
		return 1.0
	return 0.0

func _is_fighter(n: Node) -> bool:
	return n.is_in_group(fighter_group)

func _alive(n: Node) -> bool:
	return not (n.has_method("is_dead") and n.is_dead())

# ---------------------------------------------------------------- đánh

## 1 lượt nghĩ khi đang đánh: buff -> bùa -> đòn; hồi chiêu thì né / giữ khoảng cách.
func _fight() -> void:
	if target == null or not is_instance_valid(target):
		return
	for s in _buffs:
		if not status_controller.has_state(s.id) and skill_controller.try_cast_loop(s, self, self):
			stats["buffs"] += 1
			return
	var dist := _logic_dist()
	var rng := _attack_range()
	if dist > rng:
		## Địch (người / bot) ngoài tầm: bay áp sát — nhất là khi nó đang chạy hoặc đang bị giữ chân / máu thấp.
		if goal == Goal.FIGHT and _is_fighter(target):
			var feet := get_ground_position()
			var tf := VltkMath.ground_of(target)
			var gd := feet.distance_to(tf)
			var want := gd - rng * 0.6
			var mh: float = float(target.get("max_health")) if target.get("max_health") != null else 0.0
			var low: bool = mh > 0.0 and float(target.get("health")) / mh < 0.4
			if want > 120.0 and want <= JUMP_MAX_FRAMES * 12.0 and (low or is_held(target) or randf() < 0.35 * float(_p.jump)):
				try_jump(feet + (tf - feet).normalized() * want)
		return   ## _steer áp sát
	if randf() < float(_p.mistake):
		stats["mistakes"] += 1
		return   ## khựng 1 nhịp như người (bấm chậm / nhìn nhầm)
	if _attack_once():
		return
	## Đang hồi chiêu: phái đánh xa bị áp sát thì lùi (thả diều) — có lúc bay lùi luôn; còn lại thỉnh thoảng chạy ngang né đạn.
	if _is_ranged() and dist < rng * 0.3 and randf() < 0.25 * float(_p.jump):
		var feet2 := get_ground_position()
		var back := (feet2 - VltkMath.ground_of(target)).normalized().rotated(randf_range(-0.6, 0.6))
		if try_jump(_clamp_to_safe(feet2 + back * rng * 0.6)):
			return
	if _is_ranged() and dist < rng * float(_p.kite) and randf() < 0.6:
		var away := (global_position - target.global_position).normalized()
		_backoff_dir = away.rotated(randf_range(-0.5, 0.5))
		_backoff_time = randf_range(0.35, 0.6)
	elif randf() < 0.3:
		_sidestep()

func _attack_once() -> bool:
	if target == null or not is_instance_valid(target):
		return false
	var vs_player := target is PkBot or target.is_in_group("player")
	var held := is_held(target)
	## 1. Bùa: địch chưa dính bùa thì yểm (người chơi yểm bùa mở màn rồi mới đánh).
	if vs_player:
		var tsc = target.get("status_controller")
		for s in _curses:
			var has: bool = tsc != null and tsc.has_state(s.id)
			if not has and randf() < 0.6 and _cast(s):
				stats["casts"] += 1
				stats["curses"] += 1
				return true
	## 2. Giữ chân: địch còn chạy nhảy tự do -> chiêu khống chế trước (choáng / băng làm chậm).
	if not held and not _control.is_empty() and _time >= _combo_until and randf() < float(_p.combo):
		for s in _control:
			if _in_range(s) and _cast(s):
				stats["casts"] += 1
				stats["control_casts"] += 1
				_combo_until = _time + COMBO_SEC
				return true
	## 3. Dồn sát thương: địch đang bị giữ (hoặc vừa khống chế) -> chiêu đau nhất trước; còn lại đòn chính là chủ,
	##    xen đòn khác của phái như người chơi đổi phím.
	var order: Array[SkillDefinition] = []
	if held or _time < _combo_until:
		order = _by_damage.duplicate()
	else:
		order = _attacks.duplicate()
		if order.size() > 1 and randf() < 0.3:
			order.push_front(order[randi_range(1, order.size() - 1)])
	for s in order:
		if not _in_range(s):
			continue
		if _cast(s):
			stats["casts"] += 1
			if held:
				stats["combo_hits"] += 1
			return true
	return false

## Ra chiêu vào mục tiêu, chiêu đạn thì ngắm đón đầu.
func _cast(s: SkillDefinition) -> bool:
	var aim := _lead_point(s)
	if aim != null and skill_controller.try_cast_loop(s, self, aim):
		stats["lead_shots"] += 1
		return true
	return skill_controller.try_cast_loop(s, self, target)

## Vận tốc mục tiêu từ vị trí chân giữa 2 lượt nghĩ (làm mượt), dùng cho đón đầu.
func _track_target_velocity() -> void:
	if target == null or not is_instance_valid(target):
		_tvel_node = null
		_tvel = Vector2.ZERO
		return
	var pos := VltkMath.ground_of(target)
	if target != _tvel_node:
		_tvel_node = target
		_tvel = Vector2.ZERO
	else:
		var dt := _time - _tvel_time
		if dt > 0.02:
			var v := (pos - _tvel_pos) / dt
			if v.length() > 900.0:
				v = Vector2.ZERO   ## dịch chuyển tức thời (hồi sinh / dịch chuyển) không tính
			_tvel = _tvel.lerp(v, 0.6)
	_tvel_pos = pos
	_tvel_time = _time

## Điểm ngắm đón đầu cho chiêu `s` (null = ngắm thẳng vào mục tiêu): đạn bám mục tiêu / cận chiến / mục tiêu đứng yên thì thôi.
## Thời gian tới = động tác ra chiêu + quãng đạn bay / tốc độ đạn (Missles.txt). Độ khó quyết định có đón không và đón chuẩn tới đâu.
func _lead_point(s: SkillDefinition) -> Node2D:
	if not lead_enabled or target == null or not is_instance_valid(target) or not _is_fighter(target) or s.vltk_skill_id <= 0:
		return null
	if _tvel.length() < 25.0 or s.get_attack_radius_at_level(1) < 150.0:
		return null
	if randf() > float(_p.lead_chance):
		return null
	var md := VltkSkillData.missile_for(VltkSkillData.skill(s.vltk_skill_id, maxi(1, profile.get_skill_level(s.id))))
	if int(md.get("move_kind", 1)) == VltkMissile.MoveKind.FOLLOW:
		return null
	var dist := VltkMath.logic_of(self).distance_to(VltkMath.logic_of(target))
	var spd := float(md.get("speed", 0)) * 18.0
	var t := SectSkillController.action_seconds(s.is_physical(), combat_stats) * 0.5 + (dist / spd if spd > 1.0 else 0.25)
	t = minf(t, 1.6)
	var err := float(_p.aim_err)
	var pred := VltkMath.ground_of(target) + _tvel * t * float(_p.lead_acc) + Vector2(randf_range(-err, err), randf_range(-err, err) * 0.5)
	if _aim_pt == null or not is_instance_valid(_aim_pt):
		_aim_pt = Node2D.new()
		_aim_pt.name = "LeadAim"
		_aim_pt.set_meta("cast_point", true)
		get_parent().add_child(_aim_pt)
	_aim_pt.global_position = pred
	return _aim_pt

func _in_range(s: SkillDefinition) -> bool:
	var r := s.get_attack_radius_at_level(1)
	return r <= 0.0 or _logic_dist() <= r * 1.05

func _sidestep() -> void:
	if target == null or not is_instance_valid(target):
		return
	var to := (target.global_position - global_position).normalized()
	if to == Vector2.ZERO:
		to = Vector2.RIGHT
	_strafe_dir = Vector2(-to.y, to.x) * (1.0 if randf() < 0.5 else -1.0)
	_strafe_time = randf_range(0.25, 0.55)
	stats["dodges"] += 1

func _is_ranged() -> bool:
	return _attack_range() >= 250.0

func _attack_range() -> float:
	if _range_cache < 0.0:
		_range_cache = super()
	return _range_cache

## Bị trúng đòn: có lúc bước né (người thật thấy mất máu thì chạy chỗ khác).
func take_damage_from(attacker_stats: CombatantStats, min_damage: int, max_damage: int,
		damage_type: CombatFormulas.DamageType = CombatFormulas.DamageType.PHYSICS,
		attacker_element: ElementTypes.ElementType = ElementTypes.ElementType.KIM,
		mods: CombatFormulas.HitModifiers = null) -> void:
	if jumping:
		return   ## đang bay: miễn mọi sát thương (luật nhảy của game này, như Player)
	super(attacker_stats, min_damage, max_damage, damage_type, attacker_element, mods)
	if health < _last_health:
		_stand_up()
		if last_attacker != null and is_instance_valid(last_attacker) and last_attacker != self:
			_hit_by[last_attacker.get_instance_id()] = {"n": last_attacker, "t": _time}
		if (_last_health - health) > max_health * 0.15 and not _dead:
			_chat("hurt", 0.35)
		_on_hurt()
	_last_health = health

func take_status_damage(amount: float, effect_id: String, source_node: Node = null) -> void:
	if jumping:
		return
	super(amount, effect_id, source_node)
	if health < _last_health:
		_stand_up()
	_last_health = health

## Vừa mất máu: có lúc bước né; bị dồn đòn mất nhiều máu thì bay né ra chỗ khác.
func _on_hurt() -> void:
	if _dead or not active or _casting:
		return
	var src: Node2D = last_attacker as Node2D if last_attacker != null and is_instance_valid(last_attacker) else target
	if src == null or not is_instance_valid(src):
		return
	var hp := health / max_health
	if hp < 0.55 and randf() < 0.18 * float(_p.jump):
		var away := (get_ground_position() - VltkMath.ground_of(src)).normalized()
		if away == Vector2.ZERO:
			away = Vector2.RIGHT
		away = away.rotated(randf_range(-1.1, 1.1))
		if try_jump(_clamp_to_safe(get_ground_position() + away * randf_range(200.0, 320.0))):
			stats["dodges"] += 1
			return
	if _strafe_time <= 0.0 and randf() < 0.25:
		_sidestep()

# ---------------------------------------------------------------- di chuyển

func _steer(delta: float) -> void:
	if _casting:
		return
	var spd := _speed()
	if _strafe_time > 0.0:
		_strafe_time -= delta
		velocity = _strafe_dir * spd
		return
	if _backoff_time > 0.0:
		_backoff_time -= delta
		velocity = _backoff_dir * spd
		return
	match goal:
		Goal.FIGHT, Goal.FARM:
			if target == null or not is_instance_valid(target) or not _alive(target):
				goal = Goal.IDLE
				return
			if _logic_dist() > _attack_range() * 0.85:
				velocity = _chase_dir(delta) * spd
			else:
				_path.clear()
		Goal.ZONE, Goal.FLEE, Goal.ROAM, Goal.WATCH:
			if _goal_pos == Vector2.INF:
				return
			var feet := get_ground_position()
			if feet.distance_to(_goal_pos) <= 24.0:
				if goal == Goal.FLEE or goal == Goal.WATCH:
					_goal_pos = Vector2.INF   ## tới điểm rút: đứng bơm, lượt nghĩ sau chọn điểm mới nếu địch còn đuổi
					return
				if goal == Goal.ROAM:
					_roam_until = 0.0
				goal = Goal.IDLE
				return
			velocity = _dir_to(_goal_pos, delta) * spd
		Goal.LOOT:
			if _goal_drop == null or not is_instance_valid(_goal_drop) or _goal_drop.is_queued_for_deletion():
				goal = Goal.IDLE
				return
			var feet2 := get_ground_position()
			if feet2.distance_to(_goal_drop.global_position) <= PICK_REACH:
				_take_drop(_goal_drop)
				goal = Goal.IDLE
				return
			if _time - _loot_since > LOOT_GIVEUP_SEC:
				_skip_drops[_goal_drop.get_instance_id()] = true
				goal = Goal.IDLE
				return
			velocity = _dir_to(_goal_drop.global_position, delta) * spd

## Hướng đi tới `goal_feet` theo tìm đường của map (tìm lại mỗi REPLAN_SEC giây).
func _dir_to(goal_feet: Vector2, delta: float) -> Vector2:
	var feet := get_ground_position()
	_replan -= delta
	if _replan <= 0.0 or _path.is_empty():
		_replan = REPLAN_SEC
		_path = VltkWorld.find_path(feet, goal_feet)
	while not _path.is_empty() and feet.distance_to(_path[0]) <= WAYPOINT_RADIUS:
		_path.remove_at(0)
	var g: Vector2 = _path[0] if not _path.is_empty() else goal_feet
	return (g - feet).normalized()

func _roam(feet: Vector2) -> void:
	if goal == Goal.ROAM and _goal_pos != Vector2.INF and _time < _roam_until:
		return
	goal = Goal.ROAM
	_roam_until = _time + randf_range(4.0, 8.0)
	var c := roam_center
	var r := roam_radius
	if pubg_rules:
		c = PubgManager.zone_next_center if PubgManager.zone_next_radius > 0.0 else PubgManager.zone_center
		r = maxf(40.0, (PubgManager.zone_next_radius if PubgManager.zone_next_radius > 0.0 else PubgManager.zone_radius) * 0.6)
	elif c == Vector2.ZERO:
		c = feet
	var p := c + Vector2.RIGHT.rotated(randf() * TAU) * sqrt(randf()) * r
	_set_goal_pos(_clamp_to_safe(p), true)

# ---------------------------------------------------------------- vòng bo

## Điểm cần tới để ở trong bo (Vector2.INF = đang an toàn). Bo đang co hoặc còn < 45 giây nữa co -> nhắm vòng kế tiếp.
static func zone_goal_for(feet: Vector2) -> Vector2:
	var c := PubgManager.zone_center
	var r := PubgManager.zone_radius
	if PubgManager.zone_index < PubgManager.ZONE_COUNT and (PubgManager.zone_shrinking or PubgManager.zone_timer < 45.0):
		c = PubgManager.zone_next_center
		r = PubgManager.zone_next_radius
	var margin := clampf(r * 0.15, 0.0, 220.0)
	var box := PubgManager.fixed_outer_boundary
	var in_box := not box.has_area() or box.grow(-40.0).has_point(feet)
	if in_box and feet.distance_to(c) <= r - margin:
		return Vector2.INF
	var off := feet - c
	var p := c + (off.normalized() * r * 0.45 if off.length() > 1.0 else Vector2.ZERO)
	if box.has_area():
		var inner := box.grow(-120.0)
		p = Vector2(clampf(p.x, inner.position.x, inner.end.x), clampf(p.y, inner.position.y, inner.end.y))
	return p

func _zone_goal(feet: Vector2) -> Vector2:
	if not PubgManager.is_active:
		return Vector2.INF
	return zone_goal_for(feet)

## Giữ điểm đích trong bo (PUBG) — chạy trốn / đi tuần không được ra ngoài bo.
func _clamp_to_safe(p: Vector2) -> Vector2:
	if not pubg_rules or not PubgManager.is_active:
		return p
	var c := PubgManager.zone_center
	var r := maxf(0.0, PubgManager.zone_radius * 0.85)
	if p.distance_to(c) > r:
		p = c + (p - c).normalized() * r
	return p

# ---------------------------------------------------------------- bơm máu (như người chơi: có hạn, có hồi bình, có phản xạ)

func _tick_potion(delta: float) -> void:
	_potion_ready -= delta
	if _potion_delay > 0.0:
		_potion_delay -= delta
		if _potion_delay <= 0.0:
			_potion_delay = -1.0
			if potions_left > 0 and _potion_item != null and PotionEffect.drink(self, _potion_item):
				potions_left -= 1
				stats["potions"] += 1
				_potion_ready = POTION_COOLDOWN
		return
	if _potion_item == null or potions_left <= 0 or _potion_ready > 0.0:
		return
	var limit: float = float(_p["return"]) if goal == Goal.FLEE else (float(_p.fight_pot) if (goal == Goal.FIGHT or goal == Goal.ZONE or goal == Goal.WATCH) else IDLE_POTION_HP)
	if health > max_health * limit:
		return
	if PotionEffect.of(self).is_active():
		return
	_potion_delay = randf_range(float(_p.react.x), float(_p.react.y))

# ---------------------------------------------------------------- nhặt đồ (PUBG)

## Đồ rơi đáng nhặt gần nhất (đồ tốt hơn đồ đang mặc, hoặc thuốc khi còn ít) — trong bo.
func _best_drop(feet: Vector2, max_px: float = LOOT_PX) -> GroundDrop:
	var best: GroundDrop = null
	var best_d := max_px
	for n in get_tree().get_nodes_in_group(GroundDrop.GROUP):
		var g := n as GroundDrop
		if g == null or not is_instance_valid(g) or g.is_queued_for_deletion() or g.item == null or g.net_id != 0 \
				or _skip_drops.has(g.get_instance_id()):
			continue
		var d := feet.distance_to(g.global_position)
		if d >= best_d:
			continue
		if PubgManager.is_active and not PubgManager.zone_contains(g.global_position):
			continue
		if _drop_wanted(g.item):
			best = g
			best_d = d
	return best

func _drop_wanted(it: ItemInstance) -> bool:
	if it.is_misc():
		return potions_left < MAX_POTIONS - 5 and heal_total(it.misc_id) > 0.0
	return _equip_part_for(it) >= 0

## Ô sẽ mặc món này nếu nó tốt hơn đồ đang mặc ở ô đó và đủ yêu cầu (-1 = không đáng mặc).
func _equip_part_for(it: ItemInstance) -> int:
	var parts: Array = Equipment.DETAIL_TO_PARTS.get(it.get_detail(), [])
	if parts.is_empty() or ItemDurability.is_broken(it):
		return -1
	if it.is_weapon() and not _weapon_ok(it):
		return -1
	var want := -1
	var worst := INF
	for part in parts:
		var cur: ItemInstance = profile.equipment.get(part)
		var cur_score := -1.0 if cur == null else item_score(cur)
		if cur_score < worst:
			worst = cur_score
			want = part
	if want < 0 or item_score(it) <= worst:
		return -1
	var ctx := Equipment.get_requirement_context(profile, want)
	if not Equipment.get_unmet_requirements(it, profile, ctx).is_empty():
		return -1
	return want

## Vũ khí hợp đòn chính (EqtLimit) — không thì mất chiêu.
func _weapon_ok(it: ItemInstance) -> bool:
	var limit := _main_skill.weapon_limit if _main_skill != null else -2
	if limit == -2:
		return true
	return Equipment.get_weapon_class({Equipment.Part.WEAPON: it}) == limit

## Điểm 1 món để so: Hoàng Kim > tím > xanh > trắng, rồi cấp đồ, rồi số dòng.
static func item_score(it: ItemInstance) -> float:
	var q := 0
	if it.is_gold():
		q = 3
	elif it.is_purple():
		q = 2
	elif not it.magic.is_empty():
		q = 1
	return float(q) * 1000.0 + float(it.get_level()) * 10.0 + float(it.magic.size())

## Tổng lượng máu 1 bình hồi (0 = không phải thuốc máu).
static func heal_total(misc_id: String) -> float:
	var m := ItemDatabase.get_misc(misc_id)
	var total := 0.0
	for e in m.get("effects", []):
		if str(e[0]) == "lifepotion_v":
			total += float(e[1]) * float(e[2]) / float(PotionEffect.UPDATE_FRAMES)
	return total

func _take_drop(g: GroundDrop) -> void:
	var it := g.item
	if it == null:
		return
	if it.is_misc():
		if heal_total(it.misc_id) <= 0.0:
			return
		potions_left = mini(MAX_POTIONS, potions_left + maxi(1, it.count))
		if _potion_item == null:
			_potion_item = it
	else:
		var part := _equip_part_for(it)
		if part < 0:
			return
		profile.equipment[part] = it
		_refresh_stats()
		_apply_look()
		_range_cache = -1.0
	stats["loot"] += 1
	g.queue_free()

func _nearest_monster(feet: Vector2) -> Node2D:
	var best: Node2D = null
	var best_d := FARM_PX
	for n in get_tree().get_nodes_in_group(&"enemies"):
		if not (n is VltkMonster) or not is_instance_valid(n) or not _alive(n):
			continue
		var d := feet.distance_to(VltkMath.ground_of(n))
		if d < best_d and (not PubgManager.is_active or PubgManager.zone_contains(VltkMath.ground_of(n))):
			best_d = d
			best = n
	return best

## Đồ trên người rơi xuống đất khi chết (PUBG: người khác nhặt lại được).
func death_loot() -> Array:
	var out: Array = []
	for part in profile.equipment.keys():
		var it: ItemInstance = profile.equipment[part]
		if it != null and randf() < 0.6:
			out.append({"type": "item", "item": it})
	if potions_left > 0 and _potion_item != null:
		var pot := ItemGenerator.generate_misc(_potion_item.misc_id, 0, 0, 1)
		if pot != null:
			pot.count = mini(potions_left, 10)
			out.append({"type": "item", "item": pot})
	return out
