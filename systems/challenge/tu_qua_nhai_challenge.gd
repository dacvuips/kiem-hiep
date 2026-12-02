extends Node
class_name TuQuaNhaiChallenge

## ẢI TƯ QUÁ NHAI THẠCH QUẬT (Map 985 — 特殊用地\bianjingdigong)
## Chuẩn theo bản gốc VLTK:
## 1. Vào thẳng map không cần mảnh bản đồ hay lệ phí.
## 2. Vùng An Toàn (Tô Phóng) nằm tại tọa độ 218/212 (Vector2(55936, 54400)).
## 3. Thời gian nhận lợi ích mỗi ngày: 2 giờ (7200 giây).
## 4. Thời gian xử lý ngoài vùng an toàn: 10 phút (600 giây).
##    - Rời Vùng An Toàn: đồng hồ 10:00 bắt đầu đếm ngược.
##    - Quay lại Vùng An Toàn (218/212): đồng hồ quay lại 10:00.
##    - Thu thập Phòng Phong Thảo ngoài Thạch Quật: giảm 30 giây thời gian xử lý.
##    - Đếm ngược về 00:00: mảnh đang xử lý chuyển thành Đã Kiểm Định!
##    - Tử vong hoặc rời map trước khi xử lý xong: mảnh đang xử lý bị mất.
## 5. Quái chuẩn bản gốc: Linh Điệp (1915), Kiêu Điệp (1916), Mê Điệp (1917),
##    Linh Điệp Tinh Anh (1918), Kiêu Điệp Tinh Anh (1919), Mê Điệp Tinh Anh (1920),
##    Đăng Điệp (1921) — tất cả đều tung kỹ năng môn phái của người chơi.

signal finished(success: bool)

const MAP_ID := 985
const MAP_DIR := "res://world/maps/map_985"
const MAP_NAME := "Tư Quá Nhai Thạch Quật"
const RECORD_PATH := "user://tu_qua_nhai.json"
const HUB_SCENE := "res://ui/character_hub/CharacterHub.tscn"

const DAILY_BENEFIT_SEC := 7200.0   ## 2 giờ mỗi ngày
const PROCESS_TIME_SEC := 600.0     ## 10 phút xử lý ngoài vùng an toàn
const HERB_REDUCE_SEC := 30.0       ## Mỗi lần thu thập Phòng Phong Thảo giảm 30s
const HERB_CHANNEL_SEC := 10.0      ## Thời gian nhặt Phòng Phong Thảo (10 giây)
const HERB_RESPAWN_SEC := 35.0
const HERB_PICKUP_RADIUS := 80.0
const RESPAWN_INTERVAL := 5.0
const BOSS_RESPAWN_INTERVAL := 45.0
const TARGET_MONSTER_COUNT := 36

## Vùng an toàn tại tọa độ VLTK 218/212: (218.5 * 256, 212.5 * 256)
const SAFE_CENTER := Vector2(55936.0, 54400.0)
const SAFE_RADIUS := 360.0

## Quái thường bản gốc Tư Quá Nhai + bộ skill 9x các phái của người chơi
const MONSTER_TPLS: Array[int] = [1915, 1916, 1917]  ## Linh Điệp, Kiêu Điệp, Mê Điệp
const NORMAL_PLAYER_SKILLS: Array[int] = [321, 302, 339, 342, 353, 355, 328, 336, 337, 357, 359, 362, 365, 372, 375]

## Quái Tinh Anh bản gốc + skill 9x các phái của người chơi
const ELITE_TPLS: Array[int] = [1918, 1919, 1920]  ## Linh Điệp Tinh Anh, Kiêu Điệp Tinh Anh, Mê Điệp Tinh Anh
const ELITE_SKILL_MAP: Dictionary = {
	1918: [362, 365, 375],  ## Thiên Ngoại Lưu Tinh / Thiên Địa Vô Cực / Lôi Động Cửu Thiên
	1919: [357, 359, 321],  ## Phi Long Tại Thiên / Thiên Hạ Vô Cẩu / Vô Tướng Trảm
	1920: [336, 337, 355],  ## Băng Tung Vô Ảnh / Băng Tâm Tiên Tử / Huyền Âm Trảm
}

## Boss / Cao thủ bản gốc: Đăng Điệp (1921) dùng Tam Nga Tề Tuyết (328 - Nga Mi 9x)
const BOSS_TPL := 1921
const BOSS_PLAYER_SKILL := 328

## 44 tọa độ trên đường đi nối liền từ Vùng An Toàn 218/212 (BFS đúng công thức ob[cx*32+cy]>>4 == 0 của VltkMap, vùng trống 5x5)
const MONSTER_COORDS: Array[Vector2] = [
	Vector2(56368.0, 54824.0), Vector2(56528.0, 54248.0), Vector2(55280.0, 54824.0), Vector2(56784.0, 53912.0),
	Vector2(56720.0, 55064.0), Vector2(55088.0, 55208.0), Vector2(57168.0, 53736.0), Vector2(54672.0, 55304.0),
	Vector2(55088.0, 55848.0), Vector2(57584.0, 53672.0), Vector2(57488.0, 55400.0), Vector2(54256.0, 55384.0),
	Vector2(57904.0, 55336.0), Vector2(58000.0, 53544.0), Vector2(54928.0, 56504.0), Vector2(53936.0, 55672.0),
	Vector2(55312.0, 56696.0), Vector2(57936.0, 55768.0), Vector2(58416.0, 54520.0), Vector2(55696.0, 56888.0),
	Vector2(58416.0, 55144.0), Vector2(56112.0, 57000.0), Vector2(58448.0, 53576.0), Vector2(54544.0, 56680.0),
	Vector2(54960.0, 56936.0), Vector2(54160.0, 56504.0), Vector2(53520.0, 55736.0), Vector2(55344.0, 57128.0),
	Vector2(56496.0, 57208.0), Vector2(55792.0, 57304.0), Vector2(58832.0, 55000.0), Vector2(58864.0, 53656.0),
	Vector2(58416.0, 56216.0), Vector2(53744.0, 56568.0), Vector2(54896.0, 57352.0), Vector2(56880.0, 57400.0),
	Vector2(53136.0, 55912.0), Vector2(55280.0, 57544.0), Vector2(59184.0, 54744.0), Vector2(57520.0, 57304.0),
	Vector2(54448.0, 57384.0), Vector2(59248.0, 53848.0), Vector2(56624.0, 57768.0), Vector2(53360.0, 56744.0),
]

const BOSS_COORDS: Array[Vector2] = [
	Vector2(57232.0, 57640.0),
	Vector2(54832.0, 57768.0),
	Vector2(54000.0, 57384.0),
	Vector2(57968.0, 57320.0),
]

const HERB_COORDS: Array[Vector2] = [
	Vector2(52752.0, 56088.0), Vector2(59248.0, 55896.0), Vector2(58960.0, 56504.0), Vector2(59600.0, 54808.0),
	Vector2(54416.0, 57880.0), Vector2(53552.0, 57384.0), Vector2(55152.0, 58184.0), Vector2(53168.0, 57128.0),
	Vector2(58576.0, 57256.0), Vector2(57936.0, 57752.0), Vector2(54000.0, 57816.0), Vector2(59888.0, 54264.0),
	Vector2(52496.0, 56424.0), Vector2(55536.0, 58376.0),
]

var benefit_left: float = DAILY_BENEFIT_SEC
var process_left: float = PROCESS_TIME_SEC
var in_safe_zone: bool = true
var running: bool = false
var done: bool = false

## Mảnh đang xử lý (ngoài vùng an toàn, mất nếu chết hoặc rời map trước khi xử lý xong)
var pending_than_bi: int = 0
var pending_tu_qua: int = 0
var pending_shxt: int = 0

## Mảnh đã kiểm định (an toàn, giữ được và giao nộp tại Tô Phóng)
var verified_than_bi: int = 0
var verified_tu_qua: int = 0
var verified_shxt: int = 0

var total_kills: int = 0
var total_herbs: int = 0
var total_submitted: int = 0

var _respawn_timer: float = 0.0
var _boss_respawn_timer: float = 0.0
var _save_timer: float = 0.0
var _alive_monsters: Array[VltkMonster] = []
var _alive_bosses: Array[VltkMonster] = []
var _herbs: Array[Dictionary] = []  ## {pos: Vector2, node: Node2D, active: bool, respawn: float}
var _channel_herb: Dictionary = {}
var _channel_timer: float = 0.0
var _player: Node2D = null
var _safe_ring: Node2D = null

## HUD
var _hud: CanvasLayer = null
var _toggle_btn: Button = null
var _panel: PanelContainer = null
var _channel_box: PanelContainer = null
var _channel_bar: ProgressBar = null
var _channel_lbl: Label = null
var _benefit_lbl: Label = null
var _process_lbl: Label = null
var _zone_lbl: Label = null
var _pending_lbl: Label = null
var _verified_lbl: Label = null
var _submit_btn: Button = null

# ---------------------------------------------------------------- Dữ liệu & Kiểm tra vào map

static func map_entry() -> Dictionary:
	return {
		"id": MAP_ID,
		"name": MAP_NAME,
		"dir": MAP_DIR,
		"level": 90,
		"tu_qua_nhai": true,
		"arena_center": SAFE_CENTER,
	}

static func _records() -> Dictionary:
	if not FileAccess.file_exists(RECORD_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(RECORD_PATH))
	return parsed if parsed is Dictionary else {}

static func _save_records(rec: Dictionary) -> void:
	var f := FileAccess.open(RECORD_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(rec, "\t"))

static func _key(profile: PlayerProfile) -> String:
	return profile.display_name if profile and profile.display_name != "" else "local"

static func _today() -> String:
	return Time.get_date_string_from_system()

static func benefit_remaining(profile: PlayerProfile) -> int:
	var r: Dictionary = _records().get(_key(profile), {})
	var daily: Dictionary = r.get("daily", {})
	if str(daily.get("date", "")) != _today():
		return int(DAILY_BENEFIT_SEC)
	return maxi(0, int(daily.get("benefit_left", int(DAILY_BENEFIT_SEC))))

static func total_fragments_submitted(profile: PlayerProfile) -> int:
	var r: Dictionary = _records().get(_key(profile), {})
	return int(r.get("submitted", 0))

static func get_fragments(profile: PlayerProfile) -> Dictionary:
	var r: Dictionary = _records().get(_key(profile), {})
	var f: Dictionary = r.get("fragments", {})
	return {
		"pending_than_bi": int(f.get("pending_than_bi", 0)),
		"pending_tu_qua": int(f.get("pending_tu_qua", 0)),
		"pending_shxt": int(f.get("pending_shxt", 0)),
		"verified_than_bi": int(f.get("verified_than_bi", 0)),
		"verified_tu_qua": int(f.get("verified_tu_qua", 0)),
		"verified_shxt": int(f.get("verified_shxt", 0)),
	}

static func save_fragments(profile: PlayerProfile, frags: Dictionary) -> void:
	var rec := _records()
	var k := _key(profile)
	var mine: Dictionary = rec.get(k, {})
	mine["fragments"] = {
		"pending_than_bi": maxi(0, int(frags.get("pending_than_bi", 0))),
		"pending_tu_qua": maxi(0, int(frags.get("pending_tu_qua", 0))),
		"pending_shxt": maxi(0, int(frags.get("pending_shxt", 0))),
		"verified_than_bi": maxi(0, int(frags.get("verified_than_bi", 0))),
		"verified_tu_qua": maxi(0, int(frags.get("verified_tu_qua", 0))),
		"verified_shxt": maxi(0, int(frags.get("verified_shxt", 0))),
	}
	rec[k] = mine
	_save_records(rec)

static func submit_verified_fragments(profile: PlayerProfile) -> Dictionary:
	var f := get_fragments(profile)
	var v_tb := int(f["verified_than_bi"])
	var v_tq := int(f["verified_tu_qua"])
	var v_shxt := int(f["verified_shxt"])
	var total_ver := v_tb + v_tq + v_shxt
	if total_ver <= 0:
		return {"ok": false, "count": 0, "exp": 0, "gold": 0, "fuyuan": 0}
	var exp_gain := v_tb * 12000 + v_tq * 30000 + v_shxt * 120000
	var gold_gain := v_tb * 1500 + v_tq * 4000 + v_shxt * 20000
	var fuyuan_gain := v_tq * 2 + v_shxt * 10
	if profile != null:
		profile.add_exp(exp_gain)
		profile.gold += gold_gain
		profile.fuyuan += fuyuan_gain
		_save_daily_state(profile, benefit_remaining(profile), total_ver)
		SaveManager.save_profile(profile)
		SaveManager.flush_online()
	f["verified_than_bi"] = 0
	f["verified_tu_qua"] = 0
	f["verified_shxt"] = 0
	save_fragments(profile, f)
	return {"ok": true, "count": total_ver, "exp": exp_gain, "gold": gold_gain, "fuyuan": fuyuan_gain}

static func _save_daily_state(profile: PlayerProfile, sec_left: int, add_submitted: int = 0) -> void:
	var rec := _records()
	var k := _key(profile)
	var mine: Dictionary = rec.get(k, {})
	mine["daily"] = {
		"date": _today(),
		"benefit_left": clampi(sec_left, 0, int(DAILY_BENEFIT_SEC)),
	}
	if add_submitted > 0:
		mine["submitted"] = int(mine.get("submitted", 0)) + add_submitted
	rec[k] = mine
	_save_records(rec)

## Vào thẳng map không cần mảnh bản đồ hay lệ phí
static func check_entry(profile: PlayerProfile) -> String:
	if profile == null:
		return "Chưa có nhân vật."
	return ""

static func format_hms(sec: int) -> String:
	var s := maxi(0, sec)
	@warning_ignore("integer_division")
	var h := s / 3600
	@warning_ignore("integer_division")
	var m := (s % 3600) / 60
	var rem := s % 60
	return "%02d:%02d:%02d" % [h, m, rem]

static func format_ms(sec: int) -> String:
	var s := maxi(0, sec)
	@warning_ignore("integer_division")
	return "%02d:%02d" % [s / 60, s % 60]

# ---------------------------------------------------------------- Vòng đời trong map

func _ready() -> void:
	var profile := GameManager.local_profile
	benefit_left = float(benefit_remaining(profile))
	_load_fragments()
	process_left = PROCESS_TIME_SEC
	in_safe_zone = true
	running = true

	_player = _find_player()
	if _player != null:
		_player.global_position = SAFE_CENTER
		if _player.has_signal("died") and not _player.died.is_connected(_on_player_died):
			_player.died.connect(_on_player_died)

	_build_safe_zone_visual()
	_spawn_herbs()
	_build_hud()
	_spawn_monsters(TARGET_MONSTER_COUNT)
	_spawn_bosses()

	_say("Chào mừng đại hiệp đến với Tư Quá Nhai Thạch Quật! Vùng An Toàn tại tọa độ 218/212 (Tô Phóng).")
	if benefit_left <= 0.0:
		_say("Hôm nay đại hiệp đã hết 2 giờ nhận lợi ích, nhưng vẫn có thể vào thám hiểm thạch quật.")
	else:
		_say("Rời Vùng An Toàn đồng hồ xử lý 10:00 bắt đầu. Thu thập Phòng Phong Thảo giúp giảm 30 giây thời gian xử lý!")
	_refresh_hud()

func _process(delta: float) -> void:
	if not running or done:
		return

	if _player == null or not is_instance_valid(_player):
		_player = _find_player()

	var now_safe := true
	if _player != null:
		now_safe = _player.global_position.distance_to(SAFE_CENTER) <= SAFE_RADIUS

	if now_safe != in_safe_zone:
		in_safe_zone = now_safe
		if in_safe_zone:
			process_left = PROCESS_TIME_SEC
			_say("Đã trở về Vùng An Toàn (218/212 · Tô Phóng) — Thời gian xử lý quay lại 10:00!")
		else:
			_say("Đã rời Vùng An Toàn vào Thạch Quật — Bắt đầu đếm ngược xử lý 10:00!")

	if in_safe_zone:
		process_left = PROCESS_TIME_SEC
	else:
		process_left -= delta
		if process_left <= 0.0:
			_complete_processing()

	if benefit_left > 0.0:
		benefit_left = maxf(0.0, benefit_left - delta)

	_tick_herbs(delta)

	_save_timer += delta
	if _save_timer >= 10.0:
		_save_timer = 0.0
		_save_daily_state(GameManager.local_profile, int(benefit_left))

	_respawn_timer += delta
	if _respawn_timer >= RESPAWN_INTERVAL:
		_respawn_timer = 0.0
		_clean_alive()
		var missing := TARGET_MONSTER_COUNT - _alive_monsters.size()
		if missing > 0:
			_spawn_monsters(mini(missing, 6))

	_boss_respawn_timer += delta
	if _boss_respawn_timer >= BOSS_RESPAWN_INTERVAL:
		_boss_respawn_timer = 0.0
		_clean_alive()
		if _alive_bosses.size() < BOSS_COORDS.size():
			_spawn_bosses()

	_refresh_hud()

## Hoàn tất xử lý 10 phút: chuyển mảnh đang xử lý thành Đã Kiểm Định
func _complete_processing() -> void:
	process_left = PROCESS_TIME_SEC
	var moved := pending_than_bi + pending_tu_qua + pending_shxt
	if moved > 0:
		verified_than_bi += pending_than_bi
		verified_tu_qua += pending_tu_qua
		verified_shxt += pending_shxt
		pending_than_bi = 0
		pending_tu_qua = 0
		pending_shxt = 0
		_save_fragments()
		_say("Xử lý hoàn tất! %d mảnh đã được kiểm định an toàn — có thể mang về Vùng An Toàn giao nộp!" % moved)
	else:
		_say("Hoàn tất chu kỳ 10 phút xử lý tại Thạch Quật.")

func _on_player_died() -> void:
	if done:
		return
	var lost := pending_than_bi + pending_tu_qua + pending_shxt
	pending_than_bi = 0
	pending_tu_qua = 0
	pending_shxt = 0
	_save_fragments()
	_cancel_herb_channel(false)
	process_left = PROCESS_TIME_SEC
	in_safe_zone = true
	if _player != null and is_instance_valid(_player):
		_player.global_position = SAFE_CENTER
		if _player.has_method("revive_full"):
			_player.revive_full()
	if lost > 0:
		_say("Đại hiệp bị trọng thương và được đưa về Vùng An Toàn (218/212)! %d mảnh đang xử lý đã tan biến." % lost)
	else:
		_say("Đại hiệp được đưa về Vùng An Toàn (218/212). Thời gian xử lý quay lại 10:00.")

# ---------------------------------------------------------------- Phòng Phong Thảo (giảm thời gian xử lý)

func _spawn_herbs() -> void:
	var parent := VltkWorld.entity_parent()
	if parent == null:
		return
	_herbs.clear()
	for pos in HERB_COORDS:
		var node := _HerbVisual.new()
		node.position = pos
		parent.add_child(node)
		_herbs.append({"pos": pos, "node": node, "active": true, "respawn": 0.0})

func _tick_herbs(delta: float) -> void:
	for h in _herbs:
		if not h["active"]:
			h["respawn"] -= delta
			if h["respawn"] <= 0.0:
				h["active"] = true
				if is_instance_valid(h["node"]):
					(h["node"] as Node2D).visible = true

	if _player == null or not is_instance_valid(_player):
		_cancel_herb_channel(false)
		return

	if not _channel_herb.is_empty():
		if not bool(_channel_herb.get("active", false)) or _player.global_position.distance_to(_channel_herb["pos"]) > HERB_PICKUP_RADIUS + 20.0:
			_cancel_herb_channel(true)
			return
		_channel_timer += delta
		if _channel_timer >= HERB_CHANNEL_SEC:
			var done_h := _channel_herb
			_channel_herb = {}
			_channel_timer = 0.0
			_update_channel_hud()
			_collect_herb(done_h)
		else:
			_update_channel_hud()
		return

	for h in _herbs:
		if h["active"] and _player.global_position.distance_to(h["pos"]) <= HERB_PICKUP_RADIUS:
			_channel_herb = h
			_channel_timer = 0.0
			_say("Đang thu thập Phòng Phong Thảo (cần %d giây)..." % int(HERB_CHANNEL_SEC))
			_update_channel_hud()
			break

func _cancel_herb_channel(notify: bool) -> void:
	if _channel_herb.is_empty():
		return
	_channel_herb = {}
	_channel_timer = 0.0
	_update_channel_hud()
	if notify:
		_say("Đã di chuyển ra xa — hủy thu thập Phòng Phong Thảo.")

func _update_channel_hud() -> void:
	if _channel_box == null:
		return
	if _channel_herb.is_empty():
		_channel_box.visible = false
		return
	_channel_box.visible = true
	if _channel_bar != null:
		_channel_bar.max_value = HERB_CHANNEL_SEC
		_channel_bar.value = clampf(_channel_timer, 0.0, HERB_CHANNEL_SEC)
	if _channel_lbl != null:
		_channel_lbl.text = "Thu thập Phòng Phong Thảo... (%.1f / %.0fs)" % [_channel_timer, HERB_CHANNEL_SEC]

func _collect_herb(h: Dictionary) -> void:
	h["active"] = false
	h["respawn"] = HERB_RESPAWN_SEC
	if is_instance_valid(h["node"]):
		(h["node"] as Node2D).visible = false
	total_herbs += 1
	if not in_safe_zone:
		process_left = maxf(0.0, process_left - HERB_REDUCE_SEC)
		_say("Thu thập Phòng Phong Thảo... Thời gian xử lý còn %d giây" % int(ceilf(process_left)))
		if process_left <= 0.0:
			_complete_processing()
	else:
		_say("Thu thập Phòng Phong Thảo...")

# ---------------------------------------------------------------- Sinh quái & Cao thủ (dùng skill người chơi)

func _spawn_monsters(count: int) -> void:
	var parent := VltkWorld.entity_parent()
	if parent == null:
		return
	var avail: Array[Vector2] = []
	for pos in MONSTER_COORDS:
		var busy := false
		for m in _alive_monsters:
			if is_instance_valid(m) and m.position.distance_to(pos) < 100.0:
				busy = true
				break
		if not busy:
			avail.append(pos)
	avail.shuffle()

	var plv := maxi(90, GameManager.local_profile.level if GameManager.local_profile else 90)
	for i in mini(count, avail.size()):
		var is_elite := (i % 4 == 0)
		var tpl: int = ELITE_TPLS[randi() % ELITE_TPLS.size()] if is_elite else MONSTER_TPLS[randi() % MONSTER_TPLS.size()]
		var base := MonsterData.monster(tpl)
		if base.is_empty():
			continue
		var m := VltkMonster.new()
		m.monster_id = tpl
		m.data = base.duplicate(true)
		m.data["series"] = randi() % 5
		m.data["vision"] = 260 if is_elite else 220
		m.data["active"] = 360
		# Đảm bảo quái đánh ra kỹ năng 9x các phái của người chơi
		var p_skill: int = NORMAL_PLAYER_SKILLS[randi() % NORMAL_PLAYER_SKILLS.size()]
		if ELITE_SKILL_MAP.has(tpl):
			var pool: Array = ELITE_SKILL_MAP[tpl]
			p_skill = int(pool[randi() % pool.size()])
		m.data["skills"] = [[p_skill, 20], [p_skill, 20], [p_skill, 20], [p_skill, 20]]
		m.data["skill_levels_exact"] = true
		m.allow_ghost_unstuck = false
		m.force_ranged_skills = true
		m.disable_drops = true
		m.small_gold_boss = true
		m.scale_factor = 1.15 if is_elite else 1.0
		m.level = plv
		m.hp_override = (85000 + plv * 550) if is_elite else (45000 + plv * 350)
		m.position = avail[i]
		m.ai_enabled = true
		m.died.connect(_on_monster_killed.bind(false, is_elite))
		parent.add_child(m)
		_alive_monsters.append(m)

func _spawn_bosses() -> void:
	var parent := VltkWorld.entity_parent()
	if parent == null:
		return
	var plv := maxi(95, (GameManager.local_profile.level + 5) if GameManager.local_profile else 95)
	for i in BOSS_COORDS.size():
		var pos: Vector2 = BOSS_COORDS[i]
		var busy := false
		for b in _alive_bosses:
			if is_instance_valid(b) and b.position.distance_to(pos) < 180.0:
				busy = true
				break
		if busy:
			continue
		var base := MonsterData.monster(BOSS_TPL)
		if base.is_empty():
			continue
		var m := VltkMonster.new()
		m.monster_id = BOSS_TPL
		m.data = base.duplicate(true)
		m.data["series"] = 2  ## Hệ Thủy (Nga Mi - Tam Nga Tề Tuyết)
		m.data["vision"] = 280
		m.data["active"] = 400
		m.data["skills"] = [[BOSS_PLAYER_SKILL, 20], [BOSS_PLAYER_SKILL, 20], [BOSS_PLAYER_SKILL, 20], [BOSS_PLAYER_SKILL, 20]]
		m.data["skill_levels_exact"] = true
		m.allow_ghost_unstuck = false
		m.force_ranged_skills = true
		m.disable_drops = true
		m.gold_boss = true
		m.level = plv
		m.hp_override = 220000 + plv * 1200
		m.position = pos
		m.ai_enabled = true
		m.died.connect(_on_monster_killed.bind(true, true))
		parent.add_child(m)
		_alive_bosses.append(m)

func _on_monster_killed(victim: VltkMonster, is_boss: bool, is_elite: bool) -> void:
	total_kills += 1
	if is_boss:
		_alive_bosses.erase(victim)
	else:
		_alive_monsters.erase(victim)

	if benefit_left <= 0.0:
		return

	if is_boss:
		pending_than_bi += 5
		pending_tu_qua += 3
		pending_shxt += 1
		_say("Hạ gục Đăng Điệp! Nhận +5 Mảnh Thần Bí, +3 Mảnh Tư Quá Nhai, +1 Mảnh Sơn Hà Xã Tắc (đang xử lý).")
	elif is_elite:
		pending_than_bi += 2
		pending_tu_qua += 1
		if randf() < 0.25:
			pending_shxt += 1
	else:
		pending_than_bi += 1
		if randf() < 0.65:
			pending_tu_qua += 1
		if randf() < 0.10:
			pending_shxt += 1
	_save_fragments()

func _clean_alive() -> void:
	var cm: Array[VltkMonster] = []
	for m in _alive_monsters:
		if is_instance_valid(m) and not m.is_queued_for_deletion():
			cm.append(m)
	_alive_monsters = cm
	var cb: Array[VltkMonster] = []
	for b in _alive_bosses:
		if is_instance_valid(b) and not b.is_queued_for_deletion():
			cb.append(b)
	_alive_bosses = cb

# ---------------------------------------------------------------- Giao nộp mảnh đã kiểm định

func _load_fragments() -> void:
	var f := get_fragments(GameManager.local_profile)
	pending_than_bi = int(f["pending_than_bi"])
	pending_tu_qua = int(f["pending_tu_qua"])
	pending_shxt = int(f["pending_shxt"])
	verified_than_bi = int(f["verified_than_bi"])
	verified_tu_qua = int(f["verified_tu_qua"])
	verified_shxt = int(f["verified_shxt"])

func _save_fragments() -> void:
	save_fragments(GameManager.local_profile, {
		"pending_than_bi": pending_than_bi,
		"pending_tu_qua": pending_tu_qua,
		"pending_shxt": pending_shxt,
		"verified_than_bi": verified_than_bi,
		"verified_tu_qua": verified_tu_qua,
		"verified_shxt": verified_shxt,
	})

func _on_submit_verified() -> void:
	if not in_safe_zone:
		_say("Phải trở về Vùng An Toàn (218/212 · Tô Phóng) mới có thể giao nộp mảnh đã kiểm định!")
		return
	_save_fragments()
	var res := submit_verified_fragments(GameManager.local_profile)
	if not res.get("ok", false):
		_say("Chưa có mảnh đã kiểm định nào để giao nộp! Hãy xử lý mảnh ngoài Thạch Quật đủ 10 phút (hoặc thu thập Phòng Phong Thảo).")
		return
	total_submitted += int(res.get("count", 0))
	verified_than_bi = 0
	verified_tu_qua = 0
	verified_shxt = 0
	_say("Tô Phóng: \"Đúng là thứ chúng tôi đang tìm, sẽ trả giá cao để mua!\" (+%d EXP, +%d lượng, +%d Phúc duyên)" % [
		int(res.get("exp", 0)), int(res.get("gold", 0)), int(res.get("fuyuan", 0))
	])
	_refresh_hud()

func _on_return_safe_zone() -> void:
	if _player != null and is_instance_valid(_player):
		_player.global_position = SAFE_CENTER
	in_safe_zone = true
	process_left = PROCESS_TIME_SEC
	_say("Đã quay về Vùng An Toàn (218/212 · Tô Phóng) — Thời gian xử lý đặt lại 10:00.")
	_refresh_hud()

func _on_leave_map() -> void:
	if done:
		return
	done = true
	running = false
	_save_fragments()
	_save_daily_state(GameManager.local_profile, int(benefit_left))
	finished.emit(true)
	GameManager.field_map = {}
	get_tree().change_scene_to_file(HUB_SCENE)

# ---------------------------------------------------------------- Vùng an toàn, Cỏ & HUD

func _build_safe_zone_visual() -> void:
	var parent := VltkWorld.entity_parent()
	if parent == null:
		return
	var ring := _SafeZoneVisual.new()
	ring.radius = SAFE_RADIUS
	ring.position = SAFE_CENTER
	ring.z_index = -1
	parent.add_child(ring)
	_safe_ring = ring

func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.layer = 5
	add_child(_hud)

	_toggle_btn = Button.new()
	_toggle_btn.text = "⚔️ Tư Quá Nhai [10:00]"
	_toggle_btn.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toggle_btn.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toggle_btn.offset_top = 68
	_toggle_btn.offset_bottom = 98
	_toggle_btn.custom_minimum_size = Vector2(210, 30)
	_toggle_btn.add_theme_font_size_override("font_size", 13)
	_toggle_btn.add_theme_color_override("font_color", Color(1.0, 0.88, 0.4))
	var btn_style := StyleBoxFlat.new()
	btn_style.bg_color = Color(0.08, 0.09, 0.12, 0.88)
	btn_style.border_color = Color(0.75, 0.62, 0.32, 0.9)
	btn_style.set_border_width_all(1)
	btn_style.set_corner_radius_all(6)
	_toggle_btn.add_theme_stylebox_override("normal", btn_style)
	_toggle_btn.pressed.connect(func() -> void:
		if _panel != null:
			_panel.visible = not _panel.visible
	)
	_hud.add_child(_toggle_btn)

	_panel = PanelContainer.new()
	_panel.visible = false
	_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.offset_top = 104
	_panel.custom_minimum_size = Vector2(390, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.09, 0.12, 0.90)
	style.border_color = Color(0.75, 0.62, 0.32, 0.9)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(10)
	_panel.add_theme_stylebox_override("panel", style)
	_hud.add_child(_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	_panel.add_child(box)

	var title := Label.new()
	title.text = "⚔️ Tư Quá Nhai Thạch Quật"
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	box.add_child(title)

	_zone_lbl = Label.new()
	_zone_lbl.add_theme_font_size_override("font_size", 13)
	box.add_child(_zone_lbl)

	_benefit_lbl = Label.new()
	_benefit_lbl.add_theme_font_size_override("font_size", 13)
	box.add_child(_benefit_lbl)

	_process_lbl = Label.new()
	_process_lbl.add_theme_font_size_override("font_size", 14)
	box.add_child(_process_lbl)

	_pending_lbl = Label.new()
	_pending_lbl.add_theme_font_size_override("font_size", 13)
	_pending_lbl.add_theme_color_override("font_color", Color(1.0, 0.78, 0.45))
	box.add_child(_pending_lbl)

	_verified_lbl = Label.new()
	_verified_lbl.add_theme_font_size_override("font_size", 13)
	_verified_lbl.add_theme_color_override("font_color", Color(0.45, 1.0, 0.55))
	box.add_child(_verified_lbl)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 6)
	box.add_child(btn_row)

	_submit_btn = Button.new()
	_submit_btn.text = "Giao nộp mảnh"
	_submit_btn.pressed.connect(_on_submit_verified)
	btn_row.add_child(_submit_btn)

	var safe_btn := Button.new()
	safe_btn.text = "Về 218/212"
	safe_btn.pressed.connect(_on_return_safe_zone)
	btn_row.add_child(safe_btn)

	var leave_btn := Button.new()
	leave_btn.text = "Rời Map"
	leave_btn.pressed.connect(_on_leave_map)
	btn_row.add_child(leave_btn)

	_channel_box = PanelContainer.new()
	_channel_box.visible = false
	_channel_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_channel_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_channel_box.offset_top = -170
	_channel_box.offset_bottom = -114
	_channel_box.custom_minimum_size = Vector2(300, 52)
	_channel_box.add_theme_stylebox_override("panel", style)
	_hud.add_child(_channel_box)

	var cbox := VBoxContainer.new()
	cbox.add_theme_constant_override("separation", 4)
	_channel_box.add_child(cbox)

	_channel_lbl = Label.new()
	_channel_lbl.text = "Thu thập Phòng Phong Thảo... (0.0 / 10s)"
	_channel_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_channel_lbl.add_theme_font_size_override("font_size", 13)
	_channel_lbl.add_theme_color_override("font_color", Color(0.92, 0.72, 1.0))
	cbox.add_child(_channel_lbl)

	_channel_bar = ProgressBar.new()
	_channel_bar.custom_minimum_size = Vector2(276, 14)
	_channel_bar.max_value = HERB_CHANNEL_SEC
	_channel_bar.value = 0.0
	_channel_bar.show_percentage = false
	cbox.add_child(_channel_bar)

func _refresh_hud() -> void:
	if _hud == null:
		return
	if in_safe_zone:
		_zone_lbl.text = "Khu vực: Vùng An Toàn (218/212 · Tô Phóng)"
		_zone_lbl.add_theme_color_override("font_color", Color(0.4, 1.0, 0.55))
	else:
		_zone_lbl.text = "Khu vực: Trong Thạch Quật (Chướng Khí)"
		_zone_lbl.add_theme_color_override("font_color", Color(1.0, 0.55, 0.35))

	_benefit_lbl.text = "Thời gian nhận lợi ích: [%s]" % format_hms(int(benefit_left))
	var ms := format_ms(int(ceilf(process_left)))
	if _toggle_btn != null:
		_toggle_btn.text = "⚔️ Tư Quá Nhai [%s] (%s)" % [ms, "An Toàn" if in_safe_zone else "Thạch Quật"]
	_process_lbl.text = "Thời gian xử lý: [%s] (Phòng Phong Thảo: %d)" % [ms, total_herbs]
	_process_lbl.add_theme_color_override("font_color",
			Color(0.45, 1.0, 0.65) if (not in_safe_zone and process_left <= 60.0) else Color(1.0, 0.92, 0.45))

	_pending_lbl.text = "Đang xử lý: Thần Bí %d · Tư Quá Nhai %d · SHXT %d" % [pending_than_bi, pending_tu_qua, pending_shxt]
	_verified_lbl.text = "Đã kiểm định: Thần Bí %d · Tư Quá Nhai %d · SHXT %d (Đã nộp: %d)" % [verified_than_bi, verified_tu_qua, verified_shxt, total_submitted]
	if _submit_btn != null:
		_submit_btn.disabled = not in_safe_zone or (verified_than_bi + verified_tu_qua + verified_shxt) <= 0

func _find_player() -> Node2D:
	var tree := get_tree()
	if tree == null:
		return null
	var players := tree.get_nodes_in_group("player")
	if not players.is_empty() and players[0] is Node2D:
		return players[0] as Node2D
	return null

func _say(msg: String) -> void:
	ChatBox.push_system("[color=#ffcc66][Tư Quá Nhai][/color] " + msg)

class _SafeZoneVisual extends Node2D:
	var radius: float = 360.0

	func _draw() -> void:
		draw_circle(Vector2.ZERO, radius, Color(0.2, 0.85, 0.65, 0.08))
		draw_arc(Vector2.ZERO, radius, 0.0, TAU, 64, Color(0.35, 1.0, 0.75, 0.75), 3.0)

class _HerbVisual extends Node2D:
	const HERB_TEX_PATH := "res://assets/items/ground/phong_phong_thao.png"

	func _ready() -> void:
		var spr := Sprite2D.new()
		if ResourceLoader.exists(HERB_TEX_PATH):
			spr.texture = load(HERB_TEX_PATH)
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		spr.position = Vector2(0, -10)
		add_child(spr)

		var lbl := Label.new()
		lbl.text = "Phòng Phong Thảo"
		lbl.position = Vector2(-58, -46)
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.add_theme_color_override("font_color", Color(0.95, 0.95, 0.95))
		lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
		lbl.add_theme_constant_override("outline_size", 2)
		add_child(lbl)
