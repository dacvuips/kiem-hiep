class_name SongjinExchange
extends RefCounted
## ĐỔI THƯỞNG ĐIỂM TỐNG KIM — Quân Nhu Quan ở điểm báo danh Tống Kim (gốc script/global/khuvuc_dacbiet/dangky_tongkim/npc/
## song_shop.lua + songjin_shophead.lua, bản 15 phái). Điểm = PlayerProfile.songjin_points (gốc task 747).
##   - Đổi kinh nghiệm (exp_exchange/paymark): 1 điểm = 100 EXP (AddOwnExp(mark*100)), từ cấp 40, mỗi tuần đổi tối đa
##     EXP_WEEK_LIMIT điểm (expchange_limit, task 1017; gốc 700.000 — trùng sinh 800.000/1.000.000, game chưa có trùng sinh).
##   - Mua đạo cụ bằng điểm (Sale(98, 4) — buysell.txt dòng 99, cột "积分" của goods.txt).
##   - Đổi An Bang / Định Quốc: gốc bán Đồ phổ Hoàng Kim bằng điểm (goldenitem_menu Sale(103, 4)); game đổi thẳng ra món
##     hoàng kim, cùng giá điểm.
##   - Đúc Nhạc Vương Kiếm (yuewang_sure): 100 Nhạc Vương Hồn Thạch + 30 KNB -> Nhạc Vương Kiếm. (Bản gốc kiểm KNB bị ngược
##     điều kiện; ở đây kiểm đúng: thiếu KNB thì không đúc.)
##   - Chiến trường vô song mãnh tướng (wushuangmengjiang): bảng điểm Tống Kim theo tuần; top 3 TUẦN TRƯỚC nhận 400/300/200
##     triệu EXP, mỗi tuần 1 lần (get_TTTCAward, bit task 2762 = số tuần).
## Mọi thao tác chạy trên hồ sơ của GAME SERVER (gói C_SONGJIN) — game chỉ gửi yêu cầu. Bộ đếm tuần nằm trong
## PlayerProfile.songjin_week, chỉ server ghi (ProfileGuard / guardClientSave giữ bản server).

const MIN_LEVEL := 40
const EXP_PER_POINT := 100
const EXP_WEEK_LIMIT := 700000
const EXP_CHOICES := [500, 1000, 2000, 5000]   ## + "tất cả điểm" (9999 ở bản gốc)

const STONE_ID := "4_507_1"     ## Nhạc Vương Hồn Thạch
const SWORD_ID := "4_195_1"     ## Nhạc Vương Kiếm
const SWORD_STONES := 100       ## YUEWANGHUN_STONECOUNT
const SWORD_JADE := 30          ## 30 KNB

## Sale(98): goods 687, 2092, 2110, 2111, 2112 -> [mã vật phẩm, điểm].
const SHOP := [
	["4_507_1", 1000],    ## Nhạc Vương Hồn Thạch
	["6_0_2", 500],       ## Gia Bào hoàn — 5 phút tốc độ di chuyển +20%
	["6_0_3", 1000],      ## Đại Lực hoàn — 5 phút công kích vật lý +100
	["6_1_2378", 1000],   ## Tứ Hải Tiêu Diêu Đơn — 1 giờ ủy thác x2,5 (UyThac)
	["6_1_2397", 2000],   ## Ngũ Châu Lăng Không Đơn — 1 giờ ủy thác x3,33 (UyThac)
]
const MAX_BUY := 50

## Sale(103): Đồ phổ Hoàng Kim 6_1_383..391 -> món hoàng kim cùng tên (gold_equipment.json), điểm theo goods.txt.
const GOLD := [
	["Định Quốc Thanh sa Trường sam", 20000],
	["Định Quốc Ô Sa Phát Quán", 50000],
	["Định Quốc Xích Quyên Nhuyễn Ngoa", 20000],
	["Định Quốc Tử Đằng Hộ Uyển", 20000],
	["Định Quốc Ngân Tàm Yêu Đái", 20000],
	["An Bang Băng Tinh Thạch Hạng Liên", 50000],
	["An Bang Cúc hoa Thạch chỉ hoàn", 20000],
	["An Bang Điền Hoàng thạch ngọc bội", 20000],
	["An Bang Kê Huyết Thạch Giới Chỉ", 20000],
]

const TOP_EXP := [400000000, 300000000, 200000000]   ## hạng 1..3 tuần trước
const TOP_SHOW := 10

## Số thứ tự tuần (bắt đầu thứ Hai 00:00 giờ Việt Nam UTC+7). Server tài khoản (account/rankings.go) tính y hệt.
static func week_of(unix: int) -> int:
	return floori(float(unix + 7 * 3600 + 3 * 86400) / 604800.0)

## Sang tuần mới: dồn điểm tuần này sang "tuần trước", xoá bộ đếm đổi EXP.
## songjin_week = {w: tuần, p: điểm tuần đó, pw: tuần trước, pp: điểm tuần trước, ex: điểm đã đổi EXP trong tuần w, cl: tuần đã nhận thưởng top}.
static func roll(profile: PlayerProfile, unix: int) -> Dictionary:
	var now := week_of(unix)
	var s := profile.songjin_week
	var w := int(s.get("w", 0))
	if w != now:
		var p := int(s.get("p", 0))
		s["pw"] = now - 1
		s["pp"] = p if w == now - 1 else 0
		s["w"] = now
		s["p"] = 0
		s["ex"] = 0
	return s

## Điểm tích lũy vừa nhận ở chiến trường: cộng vào tổng + điểm tuần (bảng vô song mãnh tướng).
static func add_battle_points(profile: PlayerProfile, n: int, unix: int) -> void:
	if n <= 0:
		return
	profile.songjin_points += n
	var s := roll(profile, unix)
	s["p"] = int(s.get("p", 0)) + n

## Thông tin cho cửa sổ (bản trên máy cũng tính được — chỉ hiển thị).
static func info(profile: PlayerProfile, unix: int) -> Dictionary:
	var s := profile.songjin_week.duplicate()
	var now := week_of(unix)
	var w := int(s.get("w", 0))
	var week_points := int(s.get("p", 0)) if w == now else 0
	var last_points := int(s.get("pp", 0)) if w == now and int(s.get("pw", 0)) == now - 1 else (int(s.get("p", 0)) if w == now - 1 else 0)
	return {"points": profile.songjin_points, "week": week_points, "last_week": last_points,
		"exp_used": int(s.get("ex", 0)) if w == now else 0, "exp_limit": EXP_WEEK_LIMIT,
		"claimed": int(s.get("cl", 0)) == now - 1}

static func _check(profile: PlayerProfile) -> String:
	if profile == null:
		return "Không tìm thấy nhân vật."
	if profile.level < MIN_LEVEL:
		return "Quân Nhu Quan: Cấp %d trở lên mới được đổi điểm tích lũy." % MIN_LEVEL
	return SecurityLock.check(profile, SecurityLock.A_NPC_BUY)

static func _fail(msg: String) -> Dictionary:
	return {"ok": false, "message": msg}

## Đổi `points` điểm (<= 0: tất cả) lấy EXP.
static func exchange_exp(profile: PlayerProfile, points: int, unix: int) -> Dictionary:
	var err := _check(profile)
	if err != "":
		return _fail(err)
	if points <= 0:
		points = profile.songjin_points
	if points <= 0:
		return _fail("Quân Nhu Quan: Không có điểm tích lũy mà muốn đổi điểm kinh nghiệm, đúng là chuyện hoang đường.")
	if points > profile.songjin_points:
		return _fail("Quân Nhu Quan: Điểm tích lũy của bạn không đủ.")
	if profile.level >= PlayerProfile.MAX_LEVEL:
		return _fail("Đã đạt cấp tối đa, không nhận thêm kinh nghiệm.")
	var s := roll(profile, unix)
	var used := int(s.get("ex", 0))
	if used + points > EXP_WEEK_LIMIT:
		return _fail("Quân Nhu Quan: Đừng tham lam như vậy, trong một tuần không thể đổi quá %s điểm tích lũy (tuần này còn %s)." % [
			_num(EXP_WEEK_LIMIT), _num(maxi(0, EXP_WEEK_LIMIT - used))])
	s["ex"] = used + points
	profile.songjin_points -= points
	var exp := points * EXP_PER_POINT
	profile.add_exp(exp)
	return {"ok": true, "message": "Bạn đã tốn %s điểm tích lũy, đổi lấy %s điểm kinh nghiệm." % [_num(points), _num(exp)]}

static func shop_price(mid: String) -> int:
	for row in SHOP:
		if row[0] == mid:
			return int(row[1])
	return 0

## Mua `n` món `mid` của cửa hàng điểm.
static func buy(profile: PlayerProfile, mid: String, n: int) -> Dictionary:
	var err := _check(profile)
	if err != "":
		return _fail(err)
	var price := shop_price(mid)
	if price <= 0:
		return _fail("Món này không đổi được bằng điểm tích lũy.")
	n = clampi(n, 1, MAX_BUY)
	if profile.songjin_points < price * n:
		return _fail("Điểm tích lũy không đủ (cần %s điểm)." % _num(price * n))
	var bought := 0
	var name := ""
	for i in n:
		var item := ItemGenerator.generate_misc(mid)
		if item == null:
			break
		name = item.get_display_name()
		if not profile.add_item(item):
			break
		bought += 1
	if bought == 0:
		return _fail("Hành trang đã đầy.")
	profile.songjin_points -= price * bought
	return {"ok": true, "message": "Đã đổi %d %s (%s điểm tích lũy)%s." % [bought, name, _num(price * bought),
		"" if bought == n else " — hành trang đã đầy"]}

static func gold_index(i: int) -> int:
	if i < 0 or i >= GOLD.size():
		return -1
	return ItemDatabase.find_gold_by_name(str(GOLD[i][0]))

## Đổi món An Bang / Định Quốc thứ `i` trong GOLD.
static func exchange_gold(profile: PlayerProfile, i: int) -> Dictionary:
	var err := _check(profile)
	if err != "":
		return _fail(err)
	var idx := gold_index(i)
	if idx < 0:
		return _fail("Không có món này.")
	var cost := int(GOLD[i][1])
	if profile.songjin_points < cost:
		return _fail("Điểm tích lũy không đủ (cần %s điểm)." % _num(cost))
	var item := ItemGenerator.generate_gold_random(idx)
	if item == null:
		return _fail("Không có món này.")
	if not profile.add_item(item):
		return _fail("Hành trang đã đầy.")
	profile.songjin_points -= cost
	return {"ok": true, "message": "Đã đổi %s (%s điểm tích lũy)." % [item.get_display_name(), _num(cost)]}

## Số món `mid` trong hành trang (cộng các chồng).
static func count_misc(profile: PlayerProfile, mid: String) -> int:
	var n := 0
	for item in profile.inventory:
		if item != null and item.is_misc() and item.misc_id == mid:
			n += maxi(1, item.count)
	return n

static func _take_misc(profile: PlayerProfile, mid: String, n: int) -> void:
	var i := profile.inventory.size() - 1
	while i >= 0 and n > 0:
		var item: ItemInstance = profile.inventory[i]
		if item != null and item.is_misc() and item.misc_id == mid:
			var have := maxi(1, item.count)
			if have > n:
				item.count = have - n
				n = 0
			else:
				n -= have
				profile.inventory.remove_at(i)
		i -= 1

## Đúc Nhạc Vương Kiếm.
static func forge_sword(profile: PlayerProfile) -> Dictionary:
	var err := _check(profile)
	if err != "":
		return _fail(err)
	if count_misc(profile, STONE_ID) < SWORD_STONES:
		return _fail("Quân Nhu Quan: Ngươi không có đủ %d Nhạc Vương Hồn Thạch, hãy kiểm tra lại đi! Thanh Nhạc Vương Kiếm không phải người nào cũng có được đâu." % SWORD_STONES)
	if profile.jade < SWORD_JADE:
		return _fail("Quân Nhu Quan: Ngươi không có %d KNB, hãy kiểm tra lại đi!" % SWORD_JADE)
	var sword := ItemGenerator.generate_misc(SWORD_ID)
	if sword == null:
		return _fail("Không đúc được.")
	_take_misc(profile, STONE_ID, SWORD_STONES)
	if not profile.add_item(sword):
		## Hết chỗ (thanh kiếm 2x3): trả lại hồn thạch, không trừ gì.
		for left in [50, 50]:
			var st := ItemGenerator.generate_misc(STONE_ID)
			st.count = left
			profile.add_item(st)
		return _fail("Quân Nhu Quan: Nhạc Vương Kiếm chiếm 6 ô (2 x 3) trong hành trang — hãy xếp gọn hành trang đã.")
	profile.jade -= SWORD_JADE
	return {"ok": true, "message": "Quân Nhu Quan: Thanh Nhạc Vương Kiếm này rất quý báu, ngươi phải biết tận dụng tốt đấy!"}

## Nhận thưởng vô song mãnh tướng: `rank` = hạng tuần trước (1..3, server tài khoản trả), mỗi tuần 1 lần.
static func claim_top(profile: PlayerProfile, rank: int, unix: int) -> Dictionary:
	if profile == null:
		return _fail("Không tìm thấy nhân vật.")
	if rank < 1 or rank > TOP_EXP.size():
		return _fail("Chỉ có mãnh tướng đạt điểm cao nhất (top %d) tuần trước mới được nhận phần thưởng! Muốn nhận phần thưởng thì hãy nỗ lực giết địch!" % TOP_EXP.size())
	var s := roll(profile, unix)
	var last := week_of(unix) - 1
	if int(s.get("cl", 0)) == last:
		return _fail("Chẳng phải Đại hiệp đã nhận thưởng rồi sao?")
	s["cl"] = last
	var exp := int(TOP_EXP[rank - 1])
	profile.add_exp(exp)
	return {"ok": true, "message": "Phần thưởng vô song mãnh tướng hạng %d: %s điểm kinh nghiệm." % [rank, _num(exp)]}

static func _num(n: int) -> String:
	return UyThac.format_money(n)
