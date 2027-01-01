extends RefCounted
## Trù Thần đổi thịt chăn nuôi lấy EXP + Lượng + Rương Bách Thú. Dùng chung cho máy chơi offline, giao diện và game server.
## Online: số thịt nằm ở PlayerProfile.farm_meat, CHỈ game server ghi (ProfileGuard.merge / guardClientSave giữ bản server).
## farm_meat = {id thịt: số miếng, "_q": hạn mức nhập còn lại, "_t": giờ Unix tính hạn mức,
##   "_d": ngày đang đếm EXP, "_x": EXP đã nhận trong ngày đó}.
## Chuồng trại vẫn chạy trên máy nên server không thấy con thú: nó chỉ nhận đúng loại thịt, tối đa 5 miếng / con, và khoá bằng hạn mức.

const CHEST_ID := "ruong_bach_thu_son_trang"
const MAX_PER_ANIMAL := 5      ## thú cấp 5
const QUOTA_MAX := 240         ## cả đàn 48 con cấp 5 thu cùng lúc
const QUOTA_PER_SEC := 1       ## nuôi lại 1 con cấp 5 cần ~10 thao tác -> tay người không vượt nổi 1 miếng / giây

## EXP nhân vật tối đa mỗi ngày (giờ Việt Nam) từ đổi thịt + mở Rương Bách Thú cộng lại. Lửa trại không tính.
const EXP_PER_DAY := 3000000
const TZ := 7 * 3600

## exp, gold: mỗi miếng thịt. chest: tỉ lệ mỗi miếng ra 1 Rương Bách Thú.
const RECIPES := [
	{
		"id": "produce_pork",
		"name": "Thịt Heo Sạch",
		"icon": "zhurou.png",
		"source_desc": "Thu hoạch từ Heo Trắng (Khu Vật Nuôi)",
		"exp": 5000,
		"gold": 200,
		"farm_exp": 30,
		"chest": 0.10
	},
	{
		"id": "produce_wild_pork",
		"name": "Thịt Heo Rừng",
		"icon": "zhurou.png",
		"source_desc": "Thu hoạch từ Heo Rừng (Khu Vật Nuôi)",
		"exp": 6000,
		"gold": 250,
		"farm_exp": 40,
		"chest": 0.12
	},
	{
		"id": "produce_buffalo_meat",
		"name": "Thịt Trâu Tươi",
		"icon": "zhurou.png",
		"source_desc": "Thu hoạch từ Trâu Cày (Khu Vật Nuôi)",
		"exp": 7500,
		"gold": 300,
		"farm_exp": 50,
		"chest": 0.15
	},
	{
		"id": "produce_deer_meat",
		"name": "Thịt Hươu Tươi",
		"icon": "zhurou.png",
		"source_desc": "Thu hoạch từ Hươu Sao (Khu Vật Nuôi)",
		"exp": 10000,
		"gold": 400,
		"farm_exp": 70,
		"chest": 0.20
	}
]

## Loài thú -> thịt của nó (thú có sẵn lẫn thú mua ở cửa hàng).
const ANIMAL_MEAT := {"pig": "produce_pork", "boar": "produce_wild_pork", "buffalo": "produce_buffalo_meat", "deer": "produce_deer_meat"}

## Bản cũ ghi thịt của thú mua là "prod_<loài>" -> mã đúng; mã khác giữ nguyên.
static func fix_id(id: String) -> String:
	return str(ANIMAL_MEAT.get(id.trim_prefix("prod_"), id)) if id.begins_with("prod_") else id

static func recipe(id: String) -> Dictionary:
	for r in RECIPES:
		if r["id"] == id:
			return r
	return {}

static func count_of(profile: PlayerProfile, id: String) -> int:
	return int(profile.farm_meat.get(id, 0)) if profile != null else 0

## Server nhập thịt vừa thu hoạch. "" = được, khác = lý do.
static func deposit(profile: PlayerProfile, id: String, n: int, now: int) -> String:
	if recipe(id).is_empty() or n < 1 or n > MAX_PER_ANIMAL:
		return "Loại thịt này không đổi được."
	var m := profile.farm_meat
	var quota := QUOTA_MAX
	if m.has("_t"):
		quota = mini(QUOTA_MAX, int(m.get("_q", 0)) + maxi(0, now - int(m["_t"])) * QUOTA_PER_SEC)
	if quota < n:
		return "Thu hoạch quá nhanh, máy chủ chưa nhận thêm thịt."
	m["_q"] = quota - n
	m["_t"] = now
	m[id] = int(m.get(id, 0)) + n
	return ""

## Số EXP hôm nay còn nhận được.
static func exp_left(profile: PlayerProfile, now: int) -> int:
	if int(profile.farm_meat.get("_d", 0)) != (now + TZ) / 86400:
		return EXP_PER_DAY
	return maxi(0, EXP_PER_DAY - int(profile.farm_meat.get("_x", 0)))

## Trừ `want` EXP vào giới hạn ngày, trả số EXP thật sự được nhận (chưa cộng vào nhân vật).
static func take_exp(profile: PlayerProfile, want: int, now: int) -> int:
	var left := exp_left(profile, now)
	var got := clampi(want, 0, left)
	profile.farm_meat["_d"] = (now + TZ) / 86400
	profile.farm_meat["_x"] = EXP_PER_DAY - left + got
	return got

static func exp_text(got: int, want: int) -> String:
	return "+ %s EXP" % _fmt(got) + (" (đã đạt giới hạn %s EXP hôm nay)" % _fmt(EXP_PER_DAY) if got < want else "")

static func roll_chests(r: Dictionary, n: int) -> int:
	var got := 0
	for i in n:
		if randf() < float(r["chest"]):
			got += 1
	return got

## Server trừ thịt + trao lượng + rương. Trả {"error"} hoặc {"error": "", "exp", "text"} — EXP do GameServer cộng (báo lên cấp).
static func exchange(profile: PlayerProfile, id: String, n: int, now: int) -> Dictionary:
	if recipe(id).is_empty() or n < 1 or count_of(profile, id) < n:
		return {"error": "Không đủ thịt để đổi."}
	var out := reward(profile, id, n, now)
	if out["error"] == "":
		profile.farm_meat[id] = count_of(profile, id) - n
		if profile.farm_meat[id] <= 0:
			profile.farm_meat.erase(id)
	return out

## Thưởng cho n miếng (chưa trừ thịt, chưa cộng EXP). Dùng chung cho server và máy chơi offline.
static func reward(profile: PlayerProfile, id: String, n: int, now: int) -> Dictionary:
	var r := recipe(id)
	var chests := roll_chests(r, n)
	## Thử trên bản sao: thiếu chỗ thì không đổi gì (không mất thịt, không nhận nửa chừng).
	## Luôn đòi chỗ cho ít nhất 1 rương: túi đầy mà vẫn cho đổi thì chỉ những lần KHÔNG ra rương mới lọt.
	if not _give_chests(PlayerProfile.from_dict(profile.to_dict()), maxi(1, chests)):
		return {"error": "Hành trang không đủ chỗ chứa Rương Bách Thú."}
	if chests > 0:
		_give_chests(profile, chests)
	var want := int(r["exp"]) * n
	var got := take_exp(profile, want, now)
	profile.gold = mini(PlayerProfile.MAX_GOLD, profile.gold + int(r["gold"]) * n)
	var lines: Array[String] = [exp_text(got, want), "+ %s Lượng" % _fmt(int(r["gold"]) * n)]
	lines.append("+ %dx [Rương Bách Thú Sơn Trang]" % chests if chests > 0 else "Lần này chưa ra Rương Bách Thú")
	return {"error": "", "exp": got, "text": "\n".join(lines)}

static func _give_chests(profile: PlayerProfile, n: int) -> bool:
	var item := ItemGenerator.generate_misc(CHEST_ID, 0, 0, n)
	return item != null and profile.add_item_stacked(item)

static func _fmt(v: int) -> String:
	var s := str(v)
	for i in range(s.length() - 3, 0, -3):
		s = s.insert(i, ".")
	return s
