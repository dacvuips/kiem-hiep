extends RefCounted
class_name AuctionBook
## ĐẤU GIÁ — sổ phiên + Hòm Nhận của cả máy chủ thế giới (CHỈ ONLINE; kế hoạch: docs/plans/dau-gia.md).
## Luật thuần, dữ liệu Dictionary (lưu / gửi mạng nguyên dạng). AuctionServer gọi các hàm tính `Change` (KHÔNG đổi gì), rồi
## apply() vào RAM -> ghi DB 1 transaction -> lỗi thì revert(). Nhờ vậy đồ / tiền luôn nằm đúng 1 chỗ.
##
## Phiên: {id, sid, aid, seller, item (ItemInstance.to_dict), name, cur, start, buyout, top, top_sid, top_aid, top_name,
##         bids: [{sid, name, amt, at}], n_bids, at, until, ext, state, note, ended_at, final, winner}
## Hòm Nhận: {id, sid, kind ("item" | "money"), item?, cur?, amount?, reason, auction_id, at}

const CUR_GOLD := 0
const CUR_JADE := 1
const MAX_PRICE := [2_000_000_000, 10_000_000]
const MIN_START := [10_000, 1]                 ## khởi điểm tối thiểu: 1 vạn lượng / 1 KNB
const FEE_PERCENT := 1                          ## phí rao (không hoàn)
const FEE_MIN := [10_000, 1]
const TAX_PERCENT := 5                          ## thuế khi bán được
const STEP_PERCENT := 5                         ## bước giá tối thiểu
const BUYOUT_MIN_X10 := 15                      ## mua đứt >= khởi điểm x 1,5
const DURATIONS_H := [6, 12, 24, 48]
const MAX_RUNNING := 5                          ## phiên đang chạy / người rao
const MAX_LEADING := 20                         ## phiên đang dẫn / người trả
const INBOX_MAX := 30                           ## Hòm đầy: chặn rao / trả giá mới (đồ / tiền về Hòm vẫn luôn được thêm)
const EXT_WINDOW := 300                         ## trả trong 5 phút cuối -> gia hạn
const EXT_ADD := 300
const EXT_MAX := 6                              ## đã chốt: dừng hẳn sau 6 lần
const NO_CANCEL_WINDOW := 300                   ## còn < 5 phút: không huỷ
const BAN_EXTRA := 1800                         ## người dẫn bị khoá tài khoản: phiên về khởi điểm + 30 phút
const KEEP_ENDED := 30 * 86400                  ## phiên đã kết thúc giữ 30 ngày (lịch sử + gợi ý giá) rồi xoá
const LOST_VISIBLE := 86400                     ## "Thua" ẩn khỏi Tôi Đang Trả sau 24 giờ
const NEW_DEVICE_LIMIT := [50_000_000, 500]     ## thiết bị mới < 24h: không rao giá > 5000 vạn / 500 KNB, không rao Hoàng Kim / tím
const BIDS_KEPT := 30
const PAGE_SIZE := 30
const NOTE_MAX := 100

const ON := "on"
const PAUSED := "paused"
const SOLD := "sold"
const UNSOLD := "unsold"
const CANCELLED := "cancelled"

const SORTS := ["soon", "new", "low", "high", "bids"]

var auctions: Dictionary = {}   ## id -> phiên
var inbox: Dictionary = {}      ## id mục -> mục Hòm Nhận
var _items: Dictionary = {}     ## id phiên -> ItemInstance (đọc 1 lần, cho bộ lọc / hiển thị)

## Người thao tác: {sid (character_id), aid (account_id), name, trusted (thiết bị quen)}.

## Kết quả tính toán 1 thao tác — chưa đổi gì cho tới apply().
class Change:
	var err := ""
	var msg := ""
	var actor_sid := 0
	var cur := 0
	var money_delta := 0                ## tiền của người thao tác (theo `cur`)
	var gold_delta := 0
	var jade_delta := 0
	var item_out: ItemInstance = null   ## món rời túi người thao tác (rao)
	var items_in: Array = []            ## món vào túi người thao tác (nhận / huỷ phiên) — đã có ô (room_x/y/bag)
	var before: Dictionary = {}         ## id phiên -> bản trước ({} = phiên mới)
	var after: Dictionary = {}          ## id phiên -> bản sau
	var deleted: Array = []             ## id phiên xoá khỏi sổ (hết hạn giữ lịch sử)
	var inbox_add: Array = []
	var inbox_del: Array = []
	var ledger: Array = []
	var events: Array = []              ## [{sid, text, op, id}] báo người liên quan đang online

	func fail(text: String) -> Change:
		err = text
		return self

	func touches_actor() -> bool:
		return actor_sid > 0 and (money_delta != 0 or item_out != null or not items_in.is_empty())

static func new_id(now: int) -> String:
	return "a%x%s" % [now, ItemInstance.new_uid()]

static func price_text(price: int, cur: int) -> String:
	return MarketBook.price_text(price, cur)

static func cur_name(cur: int) -> String:
	return "KNB" if cur == CUR_JADE else "lượng"

# ================================================================== tính tiền

static func fee_of(start: int, cur: int) -> int:
	return maxi(int(FEE_MIN[cur]), ceili(start * FEE_PERCENT / 100.0))

static func tax_of(price: int) -> int:
	return ceili(price * TAX_PERCENT / 100.0)

static func min_buyout(start: int) -> int:
	return ceili(start * BUYOUT_MIN_X10 / 10.0)

## Giá tối thiểu cho lượt trả kế tiếp: lượt đầu = khởi điểm, sau đó giá hiện tại + max(5%, 1).
static func min_bid(a: Dictionary) -> int:
	var top := int(a.get("top", 0))
	if top <= 0:
		return int(a.get("start", 0))
	return mini(top + maxi(1, ceili(top * STEP_PERCENT / 100.0)), int(MAX_PRICE[int(a.get("cur", 0))]))

static func money_of(p: PlayerProfile, cur: int) -> int:
	return p.jade if cur == CUR_JADE else p.gold

static func money_cap(cur: int) -> int:
	return PlayerProfile.MAX_JADE if cur == CUR_JADE else PlayerProfile.MAX_GOLD

static func is_live(a: Dictionary, now: int) -> bool:
	return str(a.get("state", "")) == ON and int(a.get("until", 0)) > now

static func is_ended(a: Dictionary) -> bool:
	return str(a.get("state", "")) in [SOLD, UNSOLD, CANCELLED]

## Đồ Hoàng Kim / tím (giới hạn thiết bị mới).
static func is_rare(item: ItemInstance) -> bool:
	return item != null and (item.is_gold() or item.is_purple())

## Lý do món KHÔNG đấu giá được ("" = được). Món đang mặc không nằm trong hành trang nên không bao giờ tới đây.
static func item_block_reason(item: ItemInstance, hours: int, now: int) -> String:
	if item == null:
		return "Món đồ không có trong hành trang."
	if not item.can_trade() or item.lock_state == ItemInstance.LOCK_CHARACTER:
		return "Món này không thể đấu giá (đang khoá / khoá giao dịch / gắn nhân vật)."
	if item.trade_price > 0:
		return "Món đang được đặt giá bày bán quầy — gỡ giá trước."
	if MarketBook.category_of(item) == "quest":
		return "Đồ nhiệm vụ không thể đấu giá."
	if item.expire_at > 0 and item.expire_at < now + hours * 3600 + 7 * 86400:
		return "Món có hạn dùng, không thể đấu giá."
	return ""

func item_of(id: String) -> ItemInstance:
	if not _items.has(id):
		var a: Dictionary = auctions.get(id, {})
		_items[id] = ItemInstance.from_dict(a.get("item", {})) if a.get("item") is Dictionary else null
	return _items[id]

func running_of(sid: int) -> int:
	var n := 0
	for a in auctions.values():
		if int(a["sid"]) == sid and str(a["state"]) in [ON, PAUSED]:
			n += 1
	return n

func leading_of(sid: int) -> int:
	var n := 0
	for a in auctions.values():
		if int(a.get("top_sid", 0)) == sid and str(a["state"]) == ON:
			n += 1
	return n

func inbox_of(sid: int) -> Array:
	var out := []
	for e in inbox.values():
		if int(e["sid"]) == sid:
			out.append(e)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["at"]) < int(b["at"]))
	return out

func inbox_count(sid: int) -> int:
	var n := 0
	for e in inbox.values():
		if int(e["sid"]) == sid:
			n += 1
	return n

# ================================================================== thao tác người chơi

## Rao đấu giá món `uid` trong hành trang.
func plan_list(p: PlayerProfile, actor: Dictionary, uid: String, start: int, buyout: int, cur: int, hours: int, note: String,
		now: int) -> Change:
	var ch := Change.new()
	ch.actor_sid = int(actor["sid"])
	var blocked := SecurityLock.check(p, SecurityLock.A_AUCTION_LIST)
	if blocked != "":
		return ch.fail(blocked)
	if p.stall_open:
		return ch.fail("Đang bày bán quầy — hãy dọn quầy trước.")
	if cur != CUR_GOLD and cur != CUR_JADE:
		return ch.fail("Loại tiền không hợp lệ.")
	if not DURATIONS_H.has(hours):
		return ch.fail("Thời gian phiên không hợp lệ.")
	if start < int(MIN_START[cur]) or start > int(MAX_PRICE[cur]):
		return ch.fail("Giá khởi điểm phải từ %s." % price_text(int(MIN_START[cur]), cur))
	if buyout != 0 and (buyout < min_buyout(start) or buyout > int(MAX_PRICE[cur])):
		return ch.fail("Giá mua đứt phải từ %s (khởi điểm x 1,5)." % price_text(min_buyout(start), cur))
	if running_of(ch.actor_sid) >= MAX_RUNNING:
		return ch.fail("Đang rao đủ %d phiên — chờ phiên kết thúc hoặc huỷ bớt." % MAX_RUNNING)
	if inbox_count(ch.actor_sid) >= INBOX_MAX:
		return ch.fail("Hòm Nhận đầy, hãy nhận đồ trước khi rao.")
	var item: ItemInstance = null
	for it in p.inventory:
		if it.uid == uid:
			item = it
			break
	var why := item_block_reason(item, hours, now)
	if why != "":
		return ch.fail(why)
	if not bool(actor.get("trusted", true)) and (is_rare(item) or start > int(NEW_DEVICE_LIMIT[cur]) or buyout > int(NEW_DEVICE_LIMIT[cur])):
		return ch.fail("Thiết bị mới đăng nhập chưa đủ 24 giờ: chưa rao được đồ Hoàng Kim / tím hoặc giá trên %s." %
			price_text(int(NEW_DEVICE_LIMIT[cur]), cur))
	var fee := fee_of(start, cur)
	if money_of(p, cur) < fee:
		return ch.fail("Không đủ %s tiền phí rao (chỉ dùng tiền trong túi)." % price_text(fee, cur))
	var d := item.to_dict()
	d["rx"] = -1
	d["ry"] = -1
	d["price"] = 0
	var a := {
		"id": new_id(now), "sid": ch.actor_sid, "aid": int(actor.get("aid", 0)), "seller": str(actor.get("name", "")),
		"item": d, "name": str(item.get_base().get("name", "?")), "cur": cur, "start": start, "buyout": buyout,
		"top": 0, "top_sid": 0, "top_aid": 0, "top_name": "", "bids": [], "n_bids": 0,
		"at": now, "until": now + hours * 3600, "ext": 0, "state": ON, "note": MarketBook.clean_note(note).left(NOTE_MAX),
	}
	ch.cur = cur
	ch.money_delta = -fee
	ch.item_out = item
	ch.before[a.id] = {}
	ch.after[a.id] = a
	ch.ledger.append(_led(a, ch.actor_sid, "fee", cur, fee))
	ch.ledger.append(_led(a, ch.actor_sid, "item_in", cur, 0, item.uid))
	ch.msg = "Đã rao đấu giá %s (phí %s)." % [a.name, price_text(fee, cur)]
	return ch

## Sửa lời rao — chỉ khi chưa có lượt trả.
func plan_note(actor: Dictionary, id: String, note: String, now: int) -> Change:
	var ch := Change.new()
	var a: Dictionary = auctions.get(id, {})
	if a.is_empty() or int(a["sid"]) != int(actor["sid"]):
		return ch.fail("Không tìm thấy phiên của bạn.")
	if not is_live(a, now):
		return ch.fail("Phiên đã kết thúc.")
	if int(a.get("n_bids", 0)) > 0:
		return ch.fail("Đã có người trả giá — lời rao đã chốt.")
	var b := a.duplicate(true)
	b["note"] = MarketBook.clean_note(note).left(NOTE_MAX)
	ch.before[id] = a
	ch.after[id] = b
	ch.msg = "Đã sửa lời rao."
	return ch

## Huỷ phiên — chỉ khi chưa ai trả và còn >= 5 phút. Món về túi (vừa chỗ) hoặc Hòm Nhận. Phí rao không hoàn.
func plan_cancel(p: PlayerProfile, actor: Dictionary, id: String, now: int) -> Change:
	var ch := Change.new()
	ch.actor_sid = int(actor["sid"])
	var a: Dictionary = auctions.get(id, {})
	if a.is_empty() or int(a["sid"]) != ch.actor_sid:
		return ch.fail("Không tìm thấy phiên của bạn.")
	if not is_live(a, now):
		return ch.fail("Phiên đã kết thúc.")
	if int(a.get("n_bids", 0)) > 0:
		return ch.fail("Đã có người trả giá, không thể huỷ.")
	if int(a["until"]) - now < NO_CANCEL_WINDOW:
		return ch.fail("Phiên còn dưới 5 phút, không thể huỷ.")
	var b := a.duplicate(true)
	b["state"] = CANCELLED
	b["ended_at"] = now
	ch.before[id] = a
	ch.after[id] = b
	var item := ItemInstance.from_dict(a["item"])
	if _try_place(p, [item]).size() == 1:
		ch.items_in.append(item)
		ch.msg = "Đã huỷ phiên — %s đã về hành trang." % a.name
	else:
		ch.inbox_add.append(_inbox_item(ch.actor_sid, a, now, "Huỷ phiên %s" % a.name))
		ch.msg = "Đã huỷ phiên — hành trang đầy nên %s nằm trong Hòm Nhận." % a.name
	ch.ledger.append(_led(a, ch.actor_sid, "item_back", int(a.cur), 0, str(a.item.get("uid", ""))))
	return ch

## Trả giá. amount >= giá mua đứt -> Mua Đứt (chỉ trừ đúng giá mua đứt).
func plan_bid(p: PlayerProfile, actor: Dictionary, id: String, amount: int, now: int) -> Change:
	var ch := Change.new()
	ch.actor_sid = int(actor["sid"])
	var blocked := SecurityLock.check(p, SecurityLock.A_AUCTION_BID)
	if blocked != "":
		return ch.fail(blocked)
	var a: Dictionary = auctions.get(id, {})
	if a.is_empty() or not is_live(a, now):
		return ch.fail("Phiên đã kết thúc.")
	var cur := int(a["cur"])
	if int(a["sid"]) == ch.actor_sid or (int(actor.get("aid", 0)) > 0 and int(a.get("aid", 0)) == int(actor.get("aid", 0))):
		return ch.fail("Không thể trả giá phiên của mình (hoặc của nhân vật cùng tài khoản).")
	if int(a.get("top_sid", 0)) == ch.actor_sid:
		return ch.fail("Bạn đang dẫn giá rồi.")
	if leading_of(ch.actor_sid) >= MAX_LEADING:
		return ch.fail("Bạn đang dẫn giá %d phiên — chờ bớt rồi trả tiếp." % MAX_LEADING)
	if inbox_count(ch.actor_sid) >= INBOX_MAX:
		return ch.fail("Hòm Nhận đầy, hãy nhận đồ trước khi trả giá.")
	if amount <= 0 or amount > int(MAX_PRICE[cur]):
		return ch.fail("Số tiền không hợp lệ.")
	var buyout := int(a.get("buyout", 0))
	var is_buyout := buyout > 0 and amount >= buyout
	if is_buyout:
		amount = buyout
	elif amount < min_bid(a):
		return ch.fail("Giá đã đổi — tối thiểu bây giờ là %s." % price_text(min_bid(a), cur))
	if money_of(p, cur) < amount:
		return ch.fail("Không đủ %s trong túi." % price_text(amount, cur))
	var b := a.duplicate(true)
	ch.cur = cur
	ch.money_delta = -amount
	ch.ledger.append(_led(a, ch.actor_sid, "hold", cur, amount))
	_refund_leader(ch, a, now, "Hoàn tiền (bị trả vượt) — %s" % a.name)
	b["top"] = amount
	b["top_sid"] = ch.actor_sid
	b["top_aid"] = int(actor.get("aid", 0))
	b["top_name"] = str(actor.get("name", ""))
	b["n_bids"] = int(a.get("n_bids", 0)) + 1
	var bids: Array = b.get("bids", [])
	bids.append({"sid": ch.actor_sid, "name": str(actor.get("name", "")), "amt": amount, "at": now})
	if bids.size() > BIDS_KEPT:
		bids = bids.slice(bids.size() - BIDS_KEPT)
	b["bids"] = bids
	ch.before[id] = a
	if is_buyout:
		_close_sold(ch, b, now, true)
		ch.msg = "Mua đứt %s với %s!" % [a.name, price_text(amount, cur)]
	else:
		if int(b["until"]) - now <= EXT_WINDOW and int(b.get("ext", 0)) < EXT_MAX:
			b["until"] = int(b["until"]) + EXT_ADD
			b["ext"] = int(b.get("ext", 0)) + 1
			ch.msg = "Đã trả %s — phiên được gia hạn 5 phút." % price_text(amount, cur)
		else:
			ch.msg = "Đã trả %s cho %s. Tiền đang được giữ." % [price_text(amount, cur), a.name]
		ch.after[id] = b
		if int(b["sid"]) > 0:
			ch.events.append({"sid": int(b["sid"]), "op": "bid", "id": id,
				"text": "%s trả %s cho %s." % [b.top_name, price_text(amount, cur), a.name]})
	return ch

## Nhận 1 mục (id) hoặc tất cả ("" ) trong Hòm Nhận vào túi: đồ phải vừa ô, tiền không vượt trần (phần dư ở lại Hòm).
func plan_claim(p: PlayerProfile, actor: Dictionary, entry_id: String, now: int) -> Change:
	var ch := Change.new()
	ch.actor_sid = int(actor["sid"])
	var blocked := SecurityLock.check(p, SecurityLock.A_AUCTION_CLAIM)
	if blocked != "":
		return ch.fail(blocked)
	if p.stall_open:
		return ch.fail("Đang bày bán quầy — dọn quầy rồi nhận.")
	var list := []
	if entry_id == "":
		list = inbox_of(ch.actor_sid)
	else:
		var e: Dictionary = inbox.get(entry_id, {})
		if e.is_empty() or int(e["sid"]) != ch.actor_sid:
			return ch.fail("Mục này đã được nhận rồi.")
		list = [e]
	if list.is_empty():
		return ch.fail("Hòm Nhận trống.")
	var gold := 0
	var jade := 0
	var got := 0
	var left := 0
	var reasons := []
	var items := []
	var item_entries := []
	for e in list:
		if str(e["kind"]) == "item":
			items.append(ItemInstance.from_dict(e["item"]))
			item_entries.append(e)
	var placed := _try_place(p, items)
	for i in items.size():
		if placed.has(items[i]):
			ch.items_in.append(items[i])
			ch.inbox_del.append(item_entries[i])
			ch.ledger.append(_led_e(item_entries[i], "claim_item", 0, 0, (items[i] as ItemInstance).uid))
			got += 1
		else:
			left += 1
			var sz: Vector2i = (items[i] as ItemInstance).get_size()
			reasons.append("Hành trang không đủ chỗ (cần ô %dx%d)." % [sz.x, sz.y])
	for e in list:
		if str(e["kind"]) != "money":
			continue
		var cur := int(e["cur"])
		var amount := int(e["amount"])
		var have := money_of(p, cur) + (jade if cur == CUR_JADE else gold)
		var take := mini(amount, maxi(0, money_cap(cur) - have))
		if take <= 0:
			left += 1
			reasons.append("Túi đầy %s." % ("KNB" if cur == CUR_JADE else "tiền"))
			continue
		ch.inbox_del.append(e)
		ch.ledger.append(_led_e(e, "claim_money", cur, take))
		if take < amount:
			var rest: Dictionary = e.duplicate(true)
			rest["id"] = new_id(now)
			rest["amount"] = amount - take
			ch.inbox_add.append(rest)
			left += 1
			reasons.append("Túi đầy tiền, còn %s trong Hòm Nhận." % price_text(amount - take, cur))
		if cur == CUR_JADE:
			jade += take
		else:
			gold += take
		got += 1
	ch.gold_delta = gold
	ch.jade_delta = jade
	if got == 0:
		return ch.fail(reasons[0] if not reasons.is_empty() else "Không nhận được.")
	ch.msg = ("Đã nhận %d mục." % got) if left == 0 else ("Đã nhận %d mục, còn %d mục: %s" % [got, left, reasons[0]])
	return ch

# ================================================================== server tự làm

## Đóng các phiên tới giờ (mỗi giây) + xoá phiên đã kết thúc quá KEEP_ENDED. Mỗi phiên 1 Change riêng (ghi DB riêng).
func plan_due(now: int, skip: Dictionary) -> Array:
	var out := []
	for id in auctions:
		if skip.has(id):
			continue
		var a: Dictionary = auctions[id]
		if str(a["state"]) == ON and int(a["until"]) <= now:
			var ch := Change.new()
			ch.before[id] = a
			var b := a.duplicate(true)
			if int(a.get("top_sid", 0)) > 0:
				_close_sold(ch, b, now, false)
			else:
				b["state"] = UNSOLD
				b["ended_at"] = now
				ch.after[id] = b
				ch.inbox_add.append(_inbox_item(int(a["sid"]), a, now, "Không có người trả giá: %s" % a.name))
				ch.ledger.append(_led(a, int(a["sid"]), "item_back", int(a["cur"]), 0, str(a.item.get("uid", ""))))
				ch.events.append({"sid": int(a["sid"]), "op": "unsold", "id": id,
					"text": "%s không có người trả giá — món đã vào Hòm Nhận (có thể Rao lại)." % a.name})
			out.append(ch)
		elif is_ended(a) and now - int(a.get("ended_at", now)) > KEEP_ENDED:
			var ch2 := Change.new()
			ch2.before[id] = a
			ch2.deleted.append(id)
			out.append(ch2)
	return out

## Người đang dẫn bị khoá tài khoản (9.4 đã chốt): lượt của họ huỷ, tiền về Hòm của họ, phiên về khởi điểm + 30 phút.
func plan_void_account(aid: int, now: int, skip: Dictionary) -> Array:
	var out := []
	if aid <= 0:
		return out
	for id in auctions:
		var a: Dictionary = auctions[id]
		if skip.has(id) or str(a["state"]) != ON or int(a.get("top_aid", 0)) != aid:
			continue
		var ch := Change.new()
		ch.before[id] = a
		_refund_leader(ch, a, now, "Hoàn tiền (lượt trả bị huỷ) — %s" % a.name)
		var b := a.duplicate(true)
		b["top"] = 0
		b["top_sid"] = 0
		b["top_aid"] = 0
		b["top_name"] = ""
		b["bids"] = []
		b["n_bids"] = 0
		b["until"] = maxi(int(a["until"]), now) + BAN_EXTRA
		ch.after[id] = b
		for bid in a.get("bids", []):
			if int(bid.get("sid", 0)) != int(a.get("top_sid", 0)):
				ch.events.append({"sid": int(bid["sid"]), "op": "reset", "id": id,
					"text": "Phiên %s đã về giá khởi điểm (lượt dẫn bị huỷ) — còn thêm 30 phút." % a.name})
		out.append(ch)
	return out

# ================================================================== áp / hoàn tác

func apply(ch: Change, p: PlayerProfile) -> void:
	for id in ch.after:
		auctions[id] = ch.after[id]
		_items.erase(id)
	for id in ch.deleted:
		auctions.erase(id)
		_items.erase(id)
	for e in ch.inbox_del:
		inbox.erase(str(e["id"]))
	for e in ch.inbox_add:
		inbox[str(e["id"])] = e
	if p == null:
		return
	_add_money(p, ch.cur, ch.money_delta)
	p.gold += ch.gold_delta
	p.jade += ch.jade_delta
	if ch.item_out != null:
		p.inventory.erase(ch.item_out)
	for it in ch.items_in:
		p.inventory.append(it)

func revert(ch: Change, p: PlayerProfile) -> void:
	for id in ch.before:
		if (ch.before[id] as Dictionary).is_empty():
			auctions.erase(id)
		else:
			auctions[id] = ch.before[id]
		_items.erase(id)
	for e in ch.inbox_add:
		inbox.erase(str(e["id"]))
	for e in ch.inbox_del:
		inbox[str(e["id"])] = e
	if p == null:
		return
	_add_money(p, ch.cur, -ch.money_delta)
	p.gold -= ch.gold_delta
	p.jade -= ch.jade_delta
	if ch.item_out != null and not p.inventory.has(ch.item_out):
		p.inventory.append(ch.item_out)
	for it in ch.items_in:
		p.inventory.erase(it)

## Tổng thay đổi tiền của người thao tác theo từng loại (gửi server tài khoản để đối chiếu với số đang lưu).
static func deltas(ch: Change) -> Vector2i:
	var g := ch.gold_delta + (ch.money_delta if ch.cur == CUR_GOLD else 0)
	var j := ch.jade_delta + (ch.money_delta if ch.cur == CUR_JADE else 0)
	return Vector2i(g, j)

# ================================================================== xem

## Bản gửi người chơi: bỏ mã tài khoản, kèm giá tối thiểu kế tiếp.
static func public_view(a: Dictionary) -> Dictionary:
	var v := a.duplicate(true)
	v.erase("aid")
	v.erase("top_aid")
	v["min_next"] = min_bid(a)
	return v

## Sàn: phiên đang chạy khớp bộ lọc (MarketBook.matches) + lọc nhanh + sắp xếp, cắt trang.
## quick: {buyout: có mua đứt, soon: còn < 1 giờ, nobid: chưa ai trả}
func query(filter: Dictionary, sort: String, quick: Dictionary, now: int, page := 0) -> Dictionary:
	var out := []
	for id in auctions:
		var a: Dictionary = auctions[id]
		if not is_live(a, now):
			continue
		if bool(quick.get("buyout", false)) and int(a.get("buyout", 0)) <= 0:
			continue
		if bool(quick.get("soon", false)) and int(a["until"]) - now > 3600:
			continue
		if bool(quick.get("nobid", false)) and int(a.get("n_bids", 0)) > 0:
			continue
		if not MarketBook.matches(item_of(id), {"cur": int(a["cur"])}, filter):
			continue
		out.append(a)
	match sort:
		"new":
			out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x["at"]) > int(y["at"]))
		"low":
			out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return _cur_price(x) < _cur_price(y))
		"high":
			out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return _cur_price(x) > _cur_price(y))
		"bids":
			out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x.get("n_bids", 0)) > int(y.get("n_bids", 0)))
		_:
			out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x["until"]) < int(y["until"]))
	var pages := maxi(1, ceili(out.size() / float(PAGE_SIZE)))
	page = clampi(page, 0, pages - 1)
	return {"items": out.slice(page * PAGE_SIZE, (page + 1) * PAGE_SIZE).map(public_view), "page": page, "pages": pages,
		"total": out.size()}

static func _cur_price(a: Dictionary) -> int:
	return int(a.get("top", 0)) if int(a.get("top", 0)) > 0 else int(a.get("start", 0))

## Của tôi: phiên mình rao (đang chạy + đã kết thúc trong 7 ngày), phiên mình từng trả (thua ẩn sau 24h), Hòm Nhận.
func mine(sid: int, now: int) -> Dictionary:
	var selling := []
	var bidding := []
	for a in auctions.values():
		var ended := is_ended(a)
		if int(a["sid"]) == sid and (not ended or now - int(a.get("ended_at", now)) <= 7 * 86400):
			selling.append(public_view(a))
		if int(a["sid"]) == sid:
			continue
		var took_part := false
		for b in a.get("bids", []):
			if int(b.get("sid", 0)) == sid:
				took_part = true
				break
		if not took_part:
			continue
		var won := str(a["state"]) == SOLD and int(a.get("top_sid", 0)) == sid
		if ended and not won and now - int(a.get("ended_at", now)) > LOST_VISIBLE:
			continue
		var v := public_view(a)
		if not ended:
			v["my"] = "lead" if int(a.get("top_sid", 0)) == sid else "outbid"
		else:
			v["my"] = "won" if won else "lost"
		bidding.append(v)
	selling.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x["at"]) > int(y["at"]))
	bidding.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x["until"]) < int(y["until"]))
	return {"selling": selling, "bidding": bidding, "inbox": inbox_of(sid), "running": running_of(sid),
		"inbox_max": INBOX_MAX, "max_running": MAX_RUNNING}

## Gợi ý giá: giá chốt các phiên đã BÁN của món cùng loại trong KEEP_ENDED ngày (cùng loại tiền).
func price_hint(item: ItemInstance, cur: int) -> Dictionary:
	var key := hint_key(item)
	var lo := 0
	var hi := 0
	var n := 0
	for id in auctions:
		var a: Dictionary = auctions[id]
		if str(a["state"]) != SOLD or int(a["cur"]) != cur or hint_key(item_of(id)) != key:
			continue
		var f := int(a.get("final", 0))
		lo = f if n == 0 else mini(lo, f)
		hi = maxi(hi, f)
		n += 1
	return {"n": n, "lo": lo, "hi": hi, "cur": cur}

static func hint_key(item: ItemInstance) -> String:
	if item == null:
		return ""
	if item.is_gold():
		return "g%d" % item.gold_index
	return "%s|%d|%d" % [str(item.get_base().get("name", "")), item.get_level(), item.quality]

# ================================================================== nội bộ

## Người đang dẫn (nếu có) được hoàn tiền vào Hòm Nhận.
func _refund_leader(ch: Change, a: Dictionary, now: int, reason: String) -> void:
	var leader := int(a.get("top_sid", 0))
	if leader <= 0:
		return
	var cur := int(a["cur"])
	var amount := int(a["top"])
	ch.inbox_add.append({"id": new_id(now), "sid": leader, "kind": "money", "cur": cur, "amount": amount,
		"reason": reason, "auction_id": str(a["id"]), "at": now})
	ch.ledger.append(_led(a, leader, "refund", cur, amount))
	ch.events.append({"sid": leader, "op": "outbid", "id": str(a["id"]),
		"text": "Bạn bị trả vượt ở %s — %s đã hoàn vào Hòm Nhận." % [a.name, price_text(amount, cur)]})

## Chốt bán cho người đang dẫn trong `b` (đã cập nhật giá): đồ -> Hòm người thắng, tiền - thuế -> Hòm người rao.
func _close_sold(ch: Change, b: Dictionary, now: int, buyout: bool) -> void:
	var cur := int(b["cur"])
	var price := int(b["top"])
	var tax := tax_of(price)
	var winner := int(b["top_sid"])
	b["state"] = SOLD
	b["ended_at"] = now
	b["final"] = price
	b["winner"] = str(b.get("top_name", ""))
	ch.after[str(b["id"])] = b
	ch.inbox_add.append(_inbox_item(winner, b, now, ("Mua đứt: %s" if buyout else "Thắng đấu giá: %s") % b.name))
	ch.inbox_add.append({"id": new_id(now), "sid": int(b["sid"]), "kind": "money", "cur": cur, "amount": price - tax,
		"reason": "Tiền bán %s (%s, thuế %d%%)" % [b.name, price_text(price, cur), TAX_PERCENT], "auction_id": str(b["id"]), "at": now})
	ch.ledger.append(_led(b, int(b["sid"]), "tax", cur, tax))
	ch.ledger.append(_led(b, int(b["sid"]), "pay_seller", cur, price - tax))
	ch.ledger.append(_led(b, winner, "deliver_item", cur, price, str(b.item.get("uid", ""))))
	ch.events.append({"sid": int(b["sid"]), "op": "sold", "id": str(b["id"]),
		"text": "%s đã %s cho %s giá %s, thực nhận %s (thuế %d%%) — xem Hòm Nhận." % [b.name, "bị mua đứt" if buyout else "bán",
			b.winner, price_text(price, cur), price_text(price - tax, cur), TAX_PERCENT]})
	if not buyout:
		ch.events.append({"sid": winner, "op": "won", "id": str(b["id"]),
			"text": "Chúc mừng! Bạn đấu giá thành công %s với %s — món đã vào Hòm Nhận." % [b.name, price_text(price, cur)]})

static func _inbox_item(sid: int, a: Dictionary, now: int, reason: String) -> Dictionary:
	return {"id": new_id(now), "sid": sid, "kind": "item", "item": (a["item"] as Dictionary).duplicate(true), "reason": reason,
		"auction_id": str(a["id"]), "at": now}

static func _led(a: Dictionary, sid: int, kind: String, cur: int, amount: int, uid := "") -> Dictionary:
	return {"auction_id": str(a.get("id", "")), "character_id": sid, "kind": kind, "cur": cur, "amount": amount, "item_uid": uid}

static func _led_e(e: Dictionary, kind: String, cur: int, amount: int, uid := "") -> Dictionary:
	return {"auction_id": str(e.get("auction_id", "")), "character_id": int(e["sid"]), "kind": kind, "cur": cur, "amount": amount,
		"item_uid": uid, "detail": {"inbox_id": str(e["id"])}}

static func _add_money(p: PlayerProfile, cur: int, delta: int) -> void:
	if delta == 0:
		return
	if cur == CUR_JADE:
		p.jade += delta
	else:
		p.gold += delta

## Thử xếp các món vào hành trang; trả các món xếp được (đã có room_x/y/bag) rồi GỠ RA lại — apply() mới thật sự đặt vào.
static func _try_place(p: PlayerProfile, items: Array) -> Array:
	var placed := []
	for it in items:
		if p.add_item(it):
			placed.append(it)
	for it in placed:
		p.inventory.erase(it)
	return placed
