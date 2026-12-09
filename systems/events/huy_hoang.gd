extends RefCounted
class_name HuyHoang
## SỰ KIỆN QUẢ HUY HOÀNG theo gốc (script/event/great_night + s3relay great_seed*.lua). Luật dùng chung cho offline
## (máy chơi tự tính) và online (FieldServer + GameServer tính). Map + toạ độ: data/events/huy_hoang.json.
##   - Mỗi ngày 2 đợt 12:00 và 20:00 (giờ Việt Nam), mỗi đợt 30 phút = 3 lượt: 5 phút BÚP rồi 5 phút QUẢ.
##     Quả chưa ai hái còn nguyên tới lượt sau; hết đợt thì dọn.
##   - Quả thường: đúng bậc cấp mới hái được, bấm lần 1, chờ 10 giây, bấm lần 2. Quả Hoàng Kim: cấp 120+, thu thập 8 giây.
##   - Ăn: Huy Hoàng 5 quả/ngày (chung cả loại Bách / Thiên / Vạn Niên), Hoàng Kim 2 quả/ngày. Đếm ở event_counters.
##   - Uống Trân Lộ (cấp 120): lần hái quả thường kế tiếp trong ngày ra quả Niên cùng bậc thay quả thường.

const DATA_PATH := "res://data/events/huy_hoang.json"
const HOURS := [12, 20]
const SESSION := 1800
const CYCLE := 600
const GROW := 300
const TZ := 7 * 3600
const PICK_WAIT := 10.0        ## quả thường: giây giữa 2 lần bấm (npc_great_fruit.lua)
const GOLD_PICK_TIME := 8.0    ## progressconfig.txt id 2
const REACH := 192.0
const EXPIRE_DAYS := 7         ## ITEM_SetExpiredTime 10080 phút
const EAT_LIMIT := 5
const GOLD_LIMIT := 2

enum { NONE, BUD, FRUIT }

## misc_id quả -> {exp, bậc cấp đòi (0 = chỉ cần 120), gold}
const FRUITS := {
	"6_1_904": {"exp": 500_000, "tier": 1}, "6_1_905": {"exp": 2_000_000, "tier": 2}, "6_1_906": {"exp": 5_000_000, "tier": 3},
	"6_1_2269": {"exp": 15_000_000, "tier": 0}, "6_1_2270": {"exp": 23_000_000, "tier": 0}, "6_1_2271": {"exp": 30_000_000, "tier": 0},
	"6_1_907": {"exp": 50_000_000, "tier": 0, "gold": true},
}
const DEWS := {"6_1_2266": 0, "6_1_2267": 1, "6_1_2268": 2}
const NIEN := ["6_1_2269", "6_1_2270", "6_1_2271"]
const TIER_NAMES := {1: "Sơ Cấp (dưới 90)", 2: "Trung Cấp (90 – 119)", 3: "Cao Cấp (120+)", 4: "Quả Hoàng Kim (120+)"}

static var _maps: Array = []

## Giờ của sự kiện. Biến HUY_HOANG_SHIFT (giây) chỉ để thử trên máy dev: lệch giờ cho đợt mở ngay.
static func time() -> float:
	return Time.get_unix_time_from_system() + OS.get_environment("HUY_HOANG_SHIFT").to_float()

static func maps() -> Array:
	if _maps.is_empty() and FileAccess.file_exists(DATA_PATH):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
		if d is Dictionary:
			_maps = d.get("maps", [])
	return _maps

static func map_info(map_id: int) -> Dictionary:
	for m in maps():
		if int(m["id"]) == map_id:
			return m
	return {}

## Mục map để vào (GameManager.field_map / FieldServer).
static func map_entry(map_id: int) -> Dictionary:
	var m := map_info(map_id)
	if m.is_empty():
		return {}
	var cat := MapCatalog.get_by_id(map_id)
	## Thả cạnh vườn quả: tâm mặc định của map có thể nằm ngoài tường hang / khác vùng đi lại với cây.
	return {"id": map_id, "name": str(m["name"]), "dir": str(m["dir"]), "arena_center": m["points"][0],
		"level": int(cat.get("level", [0, 40, 90, 120, 120][int(m["tier"])])), "huy_hoang": true, "no_monsters": true}   ## map hái quả không có quái

# ---------------------------------------------------------------- lịch

static func day_key(now: int) -> String:
	var d := Time.get_date_dict_from_unix_time(now + TZ)
	return "%04d%02d%02d" % [d.year, d.month, d.day]

## Đợt đang chạy của map: {start, cycle, bud, left (giây tới lần đổi búp/quả), end} — {} nếu ngoài giờ.
static func session(map_id: int, now: int) -> Dictionary:
	var day_start := now - posmod(now + TZ, 86400)
	for h in map_info(map_id).get("hours", HOURS):
		var start: int = day_start + int(h) * 3600
		var e := now - start
		if e >= 0 and e < SESSION:
			var in_cycle := e % CYCLE
			return {"start": start, "end": start + SESSION, "cycle": e / CYCLE, "bud": in_cycle < GROW,
				"left": (GROW - in_cycle) if in_cycle < GROW else (CYCLE - in_cycle)}
	return {}

## Giờ (unix) bắt đầu đợt kế tiếp của map.
static func next_start(map_id: int, now: int) -> int:
	var day_start := now - posmod(now + TZ, 86400)
	for day in 2:
		for h in map_info(map_id).get("hours", HOURS):
			var t: int = day_start + day * 86400 + int(h) * 3600
			if t > now:
				return t
	return day_start + 2 * 86400

static func clock(sec: int) -> String:
	sec = maxi(sec, 0)
	if sec >= 3600:
		return "%d:%02d:%02d" % [sec / 3600, sec / 60 % 60, sec % 60]
	return "%02d:%02d" % [sec / 60, sec % 60]

## Chữ trạng thái của 1 map: "Đang diễn ra · ..." / "Bắt đầu sau ...".
static func status_text(map_id: int, now: int) -> String:
	var s := session(map_id, now)
	if s.is_empty():
		return "Bắt đầu sau %s" % clock(next_start(map_id, now) - now)
	if s.bud:
		return "Đang diễn ra · quả chín sau %s" % clock(s.left)
	return "Đang diễn ra · QUẢ ĐÃ CHÍN" if int(s.cycle) == 2 else "Đang diễn ra · QUẢ CHÍN · gieo tiếp %s" % clock(s.left)

## Trạng thái điểm mọc số `i`. `picked` = {i: [giờ bắt đầu đợt, lượt đã bị hái]}.
static func point_state(map_id: int, i: int, picked: Dictionary, now: int) -> int:
	var s := session(map_id, now)
	if s.is_empty():
		return NONE
	var gone: Array = picked.get(i, [0, -1])
	var taken: int = int(gone[1]) if int(gone[0]) == int(s.start) else -1
	var ripe: int = int(s.cycle) - 1 if s.bud else int(s.cycle)   ## lượt mới nhất đã ra quả
	if ripe >= 0 and taken < ripe:
		return FRUIT
	return BUD if s.bud else NONE

# ---------------------------------------------------------------- hái

static func level_tier(level: int) -> int:
	return 1 if level < 90 else (2 if level < 120 else 3)

static func pick_block(profile: PlayerProfile, map_id: int) -> String:
	if profile == null:
		return "Không có nhân vật."
	if profile.sect_id == "":
		return "Bạn chưa gia nhập môn phái, không thể hái quả."
	var tier := int(map_info(map_id).get("tier", 0))
	if tier == 4:
		return "" if profile.level >= 120 else "Phải từ cấp 120 trở lên mới hái được Quả Hoàng Kim."
	if level_tier(profile.level) != tier:
		return "Quả ở đây thuộc bậc %s, không hợp cấp của bạn." % TIER_NAMES.get(tier, "?")
	return ""

## 1 lần bấm hái. `st` = trạng thái hái dở của người này (giữ giữa 2 lần bấm), `picked` = quả đã mất của map.
## Trả {ok: đã hái được, msg, wait: giây phải chờ, item: ItemInstance}.
static func try_pick(profile: PlayerProfile, map_id: int, i: int, pos: Vector2, st: Dictionary, picked: Dictionary, now: float) -> Dictionary:
	var info := map_info(map_id)
	var points: Array = info.get("points", [])
	if i < 0 or i >= points.size():
		return {"ok": false, "msg": ""}
	var block := pick_block(profile, map_id)
	if block != "":
		return {"ok": false, "msg": block}
	if pos.distance_to(Vector2(points[i][0], points[i][1])) > REACH:
		return {"ok": false, "msg": "Đứng gần quả hơn mới hái được."}
	if point_state(map_id, i, picked, int(now)) != FRUIT:
		return {"ok": false, "msg": "Quả vẫn chưa chín hoặc đã bị người khác hái."}
	var gold := int(info["tier"]) == 4
	var need := GOLD_PICK_TIME if gold else PICK_WAIT
	var same: bool = int(st.get("i", -1)) == i and int(st.get("map", 0)) == map_id
	if gold and same and pos.distance_to(st.get("pos", pos)) > 24.0:
		same = false   ## di chuyển giữa chừng = thu thập đứt đoạn
	if not same:
		st.clear()
		st.merge({"i": i, "map": map_id, "at": now, "pos": pos})
		return {"ok": false, "wait": need, "msg": "Đang thu thập..." if gold else "Bạn chọn quả này, 10 giây sau mới hái được."}
	var left: float = need - (now - float(st.at))
	if left > 0.25:
		return {"ok": false, "wait": left, "msg": "%d giây sau mới hái được quả." % ceili(left)}

	var dew := -1
	var id := "6_1_907"
	if not gold:
		id = "6_1_%d" % (903 + int(info["tier"]))
		for k in [2, 1, 0]:   ## Trân Lộ: xét từ bậc cao nhất (huihuangzhiguo_advance:GetGuoZiAvd)
			if counter(profile, "lu%d" % k, int(now)) > 0:
				dew = k
				id = NIEN[k]
				break
	var item := ItemGenerator.generate_misc(id)
	if item == null:
		return {"ok": false, "msg": "Thiếu dữ liệu vật phẩm."}
	item.set_expire_days(EXPIRE_DAYS, int(now))
	if id == "6_1_904":   ## SetItemBindState(-2)
		item.lock_trade = true
		item.lock_sell = true
		item.lock_drop = true
	if not profile.add_item_stacked(item):
		return {"ok": false, "msg": "Hành trang đã đầy."}
	if dew >= 0:
		_add_counter(profile, "lu%d" % dew, -1, int(now))
	var s := session(map_id, int(now))
	picked[i] = [int(s.start), int(s.cycle) - 1 if s.bud else int(s.cycle)]
	st.clear()
	return {"ok": true, "msg": "Bạn nhận được 1 %s." % item.get_display_name(), "item": item, "gold": gold}

# ---------------------------------------------------------------- ăn quả / uống Trân Lộ

static func is_usable(misc_id: String) -> bool:
	return FRUITS.has(misc_id) or DEWS.has(misc_id)

static func counter(profile: PlayerProfile, key: String, now: int) -> int:
	return int(profile.event_counters.get("hh:%s:%s" % [day_key(now), key], 0))

static func _add_counter(profile: PlayerProfile, key: String, n: int, now: int) -> void:
	var today := "hh:%s:" % day_key(now)
	for k in profile.event_counters.keys():   ## bỏ bộ đếm ngày cũ
		if str(k).begins_with("hh:") and not str(k).begins_with(today):
			profile.event_counters.erase(k)
	profile.event_counters[today + key] = counter(profile, key, now) + n

## Dùng 1 quả / 1 bình Trân Lộ trong túi. {ok, message}.
static func use(profile: PlayerProfile, uid: String, now := -1) -> Dictionary:
	if now < 0:
		now = int(time())
	var item: ItemInstance = null
	for it in profile.inventory:
		if it != null and it.uid == uid:
			item = it
	if item == null or not is_usable(item.misc_id):
		return {"ok": false, "message": "Vật phẩm không còn trong hành trang."}
	if item.is_expired(now):
		return {"ok": false, "message": "%s đã quá hạn sử dụng." % item.get_display_name()}
	var item_name := item.get_display_name()
	var msg := ""
	if DEWS.has(item.misc_id):
		if profile.level < 120:
			return {"ok": false, "message": "Cấp 120 trở lên mới dùng được."}
		_add_counter(profile, "lu%d" % int(DEWS[item.misc_id]), 1, now)
		msg = "Đã uống %s: lần hái quả Huy Hoàng kế tiếp hôm nay sẽ nhận quả Niên cùng bậc." % item_name
	else:
		var f: Dictionary = FRUITS[item.misc_id]
		var gold: bool = f.get("gold", false)
		var tier := int(f["tier"])
		if tier == 0 and profile.level < 120:
			return {"ok": false, "message": "Cấp 120 trở lên mới ăn được quả này."}
		if tier > 0 and level_tier(profile.level) != tier:
			return {"ok": false, "message": "Cấp của bạn chỉ ăn được quả Huy Hoàng bậc %s." % TIER_NAMES[level_tier(profile.level)]}
		var key := "gold" if gold else "eat"
		var limit := GOLD_LIMIT if gold else EAT_LIMIT
		if counter(profile, key, now) >= limit:
			return {"ok": false, "message": "Hôm nay bạn đã ăn đủ %d quả %s, ngày mai hãy dùng tiếp." % [limit, "Hoàng Kim" if gold else "Huy Hoàng"]}
		_add_counter(profile, key, 1, now)
		profile.add_exp(int(f["exp"]))
		msg = "Ăn %s: +%s kinh nghiệm (%d/%d hôm nay)." % [item_name, InventoryPopup.format_money(int(f["exp"])), counter(profile, key, now), limit]
	if item.count > 1:
		item.count -= 1
	else:
		profile.inventory.erase(item)
	return {"ok": true, "message": msg}
