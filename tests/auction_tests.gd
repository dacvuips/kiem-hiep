extends Node
## Kiểm thử luật ĐẤU GIÁ (AuctionBook) — không cần server. Chạy:
##   godot --headless --path . res://tests/auction_tests.tscn      (đặt KIEMHIEP_NO_SAVE=1)
## In "PASS/FAIL" từng ca, cuối cùng "RESULT x/y", thoát mã 1 nếu có ca hỏng.

var _pass := 0
var _fail := 0
var _now := 1_800_000_000

func check(name: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS ", name)
	else:
		_fail += 1
		print("FAIL ", name, "  ", detail)

func profile(gold := 100_000_000) -> PlayerProfile:
	var p := PlayerProfile.new()
	p.set_sect(SectRegistry.get_by_element(ElementTypes.ElementType.MOC)[0])
	p.level = 60
	p.gold = gold
	return p

func actor(sid: int, aid: int, trusted := true) -> Dictionary:
	return {"sid": sid, "aid": aid, "name": "NV%d" % sid, "trusted": trusted}

func item_for(p: PlayerProfile) -> ItemInstance:
	var it := ItemGenerator.random_equipment(p.level)
	it.gold_index = -1
	it.quality = 0
	p.add_item(it)
	return it

func _ready() -> void:
	test_money_math()
	test_list()
	test_bid_and_refund()
	test_extension()
	test_buyout()
	test_cancel()
	test_close()
	test_claim_full_bag()
	test_claim_money_cap()
	test_revert()
	test_new_device()
	test_ban_void()
	test_security_lock()
	print("RESULT ", _pass, "/", _pass + _fail)
	get_tree().quit(1 if _fail > 0 else 0)

## Rao 1 phiên chuẩn: người rao sid 1 (tài khoản 10), khởi điểm 1.000.000 lượng, mua đứt 3.000.000, 12 giờ.
func _listed(book: AuctionBook, seller: PlayerProfile, buyout := 3_000_000) -> Dictionary:
	var it := item_for(seller)
	var ch := book.plan_list(seller, actor(1, 10), it.uid, 1_000_000, buyout, AuctionBook.CUR_GOLD, 12, "đao tốt", _now)
	book.apply(ch, seller)
	return ch.after.values()[0]

func test_money_math() -> void:
	check("phí rao 1% (tối thiểu 1 vạn)", AuctionBook.fee_of(1_000_000, 0) == 10_000 and AuctionBook.fee_of(10_000, 0) == 10_000)
	check("phí rao KNB tối thiểu 1", AuctionBook.fee_of(5, 1) == 1)
	check("thuế 5% làm tròn lên", AuctionBook.tax_of(820) == 41)
	var a := {"start": 1000, "top": 0, "cur": 0}
	check("lượt đầu = khởi điểm", AuctionBook.min_bid(a) == 1000)
	a["top"] = 1000
	check("bước giá 5%", AuctionBook.min_bid(a) == 1050)
	a["top"] = 10
	check("bước giá tối thiểu 1", AuctionBook.min_bid(a) == 11)
	check("mua đứt >= khởi điểm x 1,5", AuctionBook.min_buyout(1001) == 1502)

func test_list() -> void:
	var book := AuctionBook.new()
	var p := profile()
	var it := item_for(p)
	var gold0 := p.gold
	var ch := book.plan_list(p, actor(1, 10), it.uid, 1_000_000, 0, 0, 12, "", _now)
	check("rao: hợp lệ", ch.err == "", ch.err)
	book.apply(ch, p)
	check("rao: món rời túi", not p.inventory.has(it))
	check("rao: trừ phí", p.gold == gold0 - 10_000)
	check("rao: phiên đang chạy 12 giờ", book.running_of(1) == 1 and int(ch.after.values()[0].until) == _now + 12 * 3600)
	var bad := book.plan_list(p, actor(1, 10), "khong-co", 1_000_000, 0, 0, 12, "", _now)
	check("rao: món không có trong túi", bad.err != "")
	var it2 := item_for(p)
	check("rao: thời gian lạ bị từ chối", book.plan_list(p, actor(1, 10), it2.uid, 1_000_000, 0, 0, 7, "", _now).err != "")
	check("rao: mua đứt < 1,5 x bị từ chối", book.plan_list(p, actor(1, 10), it2.uid, 1_000_000, 1_200_000, 0, 12, "", _now).err != "")
	check("rao: khởi điểm < 1 vạn bị từ chối", book.plan_list(p, actor(1, 10), it2.uid, 9_999, 0, 0, 12, "", _now).err != "")
	it2.lock_trade = true
	check("rao: đồ khoá giao dịch bị từ chối", book.plan_list(p, actor(1, 10), it2.uid, 1_000_000, 0, 0, 12, "", _now).err != "")
	it2.lock_trade = false
	it2.expire_at = _now + 86400
	check("rao: đồ có hạn dùng ngắn bị từ chối", book.plan_list(p, actor(1, 10), it2.uid, 1_000_000, 0, 0, 12, "", _now).err != "")
	it2.expire_at = 0
	p.gold = 5_000
	check("rao: không đủ phí trong túi (không lấy rương)", book.plan_list(p, actor(1, 10), it2.uid, 1_000_000, 0, 0, 12, "", _now).err != "")
	p.gold = 100_000_000
	for i in 4:
		book.apply(book.plan_list(p, actor(1, 10), item_for(p).uid, 1_000_000, 0, 0, 12, "", _now), p)
	check("rao: đủ 5 phiên thì chặn", book.plan_list(p, actor(1, 10), it2.uid, 1_000_000, 0, 0, 12, "", _now).err.contains("5 phiên"))

func test_bid_and_refund() -> void:
	var book := AuctionBook.new()
	var a := _listed(book, profile())
	var id := str(a.id)
	var b1 := profile(5_000_000)
	var b2 := profile(5_000_000)
	check("trả: phiên của mình bị chặn", book.plan_bid(profile(), actor(1, 10), id, 1_000_000, _now).err != "")
	check("trả: nhân vật cùng tài khoản bị chặn", book.plan_bid(b1, actor(5, 10), id, 1_000_000, _now).err != "")
	check("trả: dưới khởi điểm bị chặn", book.plan_bid(b1, actor(2, 20), id, 999_999, _now).err.contains("tối thiểu"))
	var c1 := book.plan_bid(b1, actor(2, 20), id, 1_200_000, _now)
	check("trả: lượt đầu hợp lệ", c1.err == "", c1.err)
	book.apply(c1, b1)
	check("trả: tiền bị giữ (rời túi)", b1.gold == 3_800_000)
	check("trả: người dẫn = sid 2", int(book.auctions[id].top_sid) == 2)
	check("trả: đang dẫn thì không trả tiếp", book.plan_bid(b1, actor(2, 20), id, 1_400_000, _now).err != "")
	check("trả: bước 5% (1.259.999 bị chặn)", book.plan_bid(b2, actor(3, 30), id, 1_259_999, _now).err != "")
	var c2 := book.plan_bid(b2, actor(3, 30), id, 1_260_000, _now)
	check("trả: vượt hợp lệ", c2.err == "", c2.err)
	book.apply(c2, b2)
	var refund := book.inbox_of(2)
	check("bị vượt: hoàn đúng 1 lần vào Hòm", refund.size() == 1 and int(refund[0].amount) == 1_200_000)
	check("bị vượt: có thông báo cho người bị vượt", c2.events.any(func(e: Dictionary) -> bool: return int(e.sid) == 2 and str(e.op) == "outbid"))
	check("bị vượt: túi người bị vượt KHÔNG tự cộng (chỉ Hòm)", b1.gold == 3_800_000)
	var poor := profile(100)
	check("trả: không đủ tiền bị chặn", book.plan_bid(poor, actor(4, 40), id, 1_400_000, _now).err != "")
	check("trả: số âm / quá trần bị chặn", book.plan_bid(b1, actor(2, 20), id, -5, _now).err != "")
	check("lời rao chốt sau lượt trả", book.plan_note(actor(1, 10), id, "đổi", _now).err != "")

func test_extension() -> void:
	var book := AuctionBook.new()
	var a := _listed(book, profile(), 0)
	var id := str(a.id)
	var until0 := int(a.until)
	var t := until0 - 100
	var c := book.plan_bid(profile(), actor(2, 20), id, 1_000_000, t)
	book.apply(c, null)
	check("gia hạn: trả trong 5' cuối cộng 5'", int(book.auctions[id].until) == until0 + 300 and int(book.auctions[id].ext) == 1)
	var amt := 1_000_000
	for i in range(2, 9):
		amt = AuctionBook.min_bid(book.auctions[id])
		var tt := int(book.auctions[id].until) - 10
		book.apply(book.plan_bid(profile(), actor(10 + i, 100 + i), id, amt, tt), null)
	check("gia hạn: dừng hẳn sau 6 lần", int(book.auctions[id].ext) == 6, str(book.auctions[id].ext))
	var book2 := AuctionBook.new()
	var a2 := _listed(book2, profile(), 0)
	var c2 := book2.plan_bid(profile(), actor(2, 20), str(a2.id), 1_000_000, int(a2.until) - 3600)
	book2.apply(c2, null)
	check("gia hạn: trả ngoài 5' cuối không cộng", int(book2.auctions[str(a2.id)].until) == int(a2.until))

func test_buyout() -> void:
	var book := AuctionBook.new()
	var a := _listed(book, profile())
	var id := str(a.id)
	var b1 := profile(10_000_000)
	book.apply(book.plan_bid(b1, actor(2, 20), id, 1_000_000, _now), b1)
	var b2 := profile(10_000_000)
	var c := book.plan_bid(b2, actor(3, 30), id, 9_000_000, _now)
	check("mua đứt: trả >= giá mua đứt", c.err == "", c.err)
	book.apply(c, b2)
	check("mua đứt: chỉ trừ đúng giá mua đứt", b2.gold == 7_000_000)
	check("mua đứt: phiên đóng ngay (đã bán)", str(book.auctions[id].state) == AuctionBook.SOLD)
	check("mua đứt: người dẫn cũ được hoàn", book.inbox_of(2).size() == 1)
	var won := book.inbox_of(3)
	check("mua đứt: đồ vào Hòm người mua", won.size() == 1 and str(won[0].kind) == "item")
	var paid := book.inbox_of(1)
	check("mua đứt: người rao nhận 95%", paid.size() == 1 and int(paid[0].amount) == 3_000_000 - 150_000)

func test_cancel() -> void:
	var book := AuctionBook.new()
	var seller := profile()
	var a := _listed(book, seller)
	var id := str(a.id)
	check("huỷ: người khác không huỷ được", book.plan_cancel(profile(), actor(2, 20), id, _now).err != "")
	check("huỷ: còn < 5 phút bị chặn", book.plan_cancel(seller, actor(1, 10), id, int(a.until) - 100).err != "")
	var n0 := seller.inventory.size()
	var c := book.plan_cancel(seller, actor(1, 10), id, _now)
	check("huỷ: chưa ai trả thì được", c.err == "", c.err)
	book.apply(c, seller)
	check("huỷ: món về túi", seller.inventory.size() == n0 + 1 and str(book.auctions[id].state) == AuctionBook.CANCELLED)
	var a2 := _listed(book, seller)
	book.apply(book.plan_bid(profile(), actor(2, 20), str(a2.id), 1_000_000, _now), null)
	check("huỷ: có người trả thì không huỷ", book.plan_cancel(seller, actor(1, 10), str(a2.id), _now).err != "")

func test_close() -> void:
	var book := AuctionBook.new()
	var a := _listed(book, profile(), 0)
	var id := str(a.id)
	book.apply(book.plan_bid(profile(), actor(2, 20), id, 1_000_000, _now), null)
	check("đóng: chưa tới giờ thì chưa đóng", book.plan_due(_now, {}).is_empty())
	var due := book.plan_due(int(a.until), {})
	check("đóng: tới giờ thì đóng", due.size() == 1)
	book.apply(due[0], null)
	check("đóng: đã bán", str(book.auctions[id].state) == AuctionBook.SOLD)
	check("đóng: người thắng có đồ trong Hòm", book.inbox_of(2).size() == 1)
	check("đóng: người rao nhận tiền - 5%", int(book.inbox_of(1)[0].amount) == 950_000)
	var b2 := AuctionBook.new()
	var a2 := _listed(b2, profile(), 0)
	var d2 := b2.plan_due(int(a2.until), {})
	b2.apply(d2[0], null)
	check("đóng: không ai trả -> đồ về Hòm người rao", str(b2.auctions[str(a2.id)].state) == AuctionBook.UNSOLD and b2.inbox_of(1).size() == 1)
	check("đóng: phiên đang khoá thì bỏ qua", book.plan_due(int(a.until) + 10, {id: true}).is_empty())
	var d3 := b2.plan_due(int(a2.until) + AuctionBook.KEEP_ENDED + 10, {})
	check("đóng: phiên cũ quá 30 ngày thì xoá", d3.size() == 1 and (d3[0] as AuctionBook.Change).deleted.has(str(a2.id)))

func test_claim_full_bag() -> void:
	var book := AuctionBook.new()
	var p := profile()
	var big := item_for(profile())
	book.inbox["x1"] = {"id": "x1", "sid": 7, "kind": "item", "item": big.to_dict(), "reason": "thử", "auction_id": "a", "at": _now}
	## lấp kín túi bằng bản sao đúng cỡ món cần nhận -> món đó chắc chắn không còn chỗ
	var guard := 0
	while guard < 20000:
		var m := ItemInstance.from_dict(big.to_dict())
		m.uid = ItemInstance.new_uid()
		if not p.add_item(m):
			break
		guard += 1
	var n0 := p.inventory.size()
	var c := book.plan_claim(p, actor(7, 70), "x1", _now)
	check("Hòm: túi đầy thì không nhận được", c.err.contains("không đủ chỗ"), str([c.err, n0, guard, big.get_size(), p.find_free_spot_any(big.get_size())]))
	check("Hòm: món vẫn nằm trong Hòm", book.inbox.has("x1") and p.inventory.size() == n0)
	p.inventory.clear()
	var c2 := book.plan_claim(p, actor(7, 70), "x1", _now)
	check("Hòm: dọn túi rồi nhận được", c2.err == "", c2.err)
	book.apply(c2, p)
	check("Hòm: món vào túi, rời Hòm", p.inventory.size() == 1 and not book.inbox.has("x1"))
	check("Hòm: người khác không nhận hộ được", book.plan_claim(p, actor(8, 80), "x1", _now).err != "")

func test_claim_money_cap() -> void:
	var book := AuctionBook.new()
	var p := profile(PlayerProfile.MAX_GOLD - 100)
	book.inbox["m1"] = {"id": "m1", "sid": 7, "kind": "money", "cur": 0, "amount": 1000, "reason": "", "auction_id": "a", "at": _now}
	var c := book.plan_claim(p, actor(7, 70), "", _now)
	check("Hòm tiền: nhận phần vừa túi", c.err == "" and c.gold_delta == 100, c.err)
	book.apply(c, p)
	check("Hòm tiền: túi chạm trần", p.gold == PlayerProfile.MAX_GOLD)
	var rest := book.inbox_of(7)
	check("Hòm tiền: phần dư ở lại Hòm", rest.size() == 1 and int(rest[0].amount) == 900)
	check("Hòm tiền: túi đầy thì báo", book.plan_claim(p, actor(7, 70), "", _now).err != "")
	var d := AuctionBook.deltas(c)
	check("đối chiếu tiền: gold_delta gửi server = 100", d.x == 100 and d.y == 0)

func test_revert() -> void:
	var book := AuctionBook.new()
	var p := profile()
	var it := item_for(p)
	var gold0 := p.gold
	var ch := book.plan_list(p, actor(1, 10), it.uid, 1_000_000, 0, 0, 12, "", _now)
	book.apply(ch, p)
	book.revert(ch, p)
	check("hoàn tác rao: món về túi, tiền về, phiên mất", p.inventory.has(it) and p.gold == gold0 and book.auctions.is_empty())
	var a := _listed(book, profile())
	var b := profile(5_000_000)
	var c := book.plan_bid(b, actor(2, 20), str(a.id), 1_000_000, _now)
	book.apply(c, b)
	var b3 := profile(5_000_000)
	var c3 := book.plan_bid(b3, actor(3, 30), str(a.id), 2_000_000, _now)
	book.apply(c3, b3)
	book.revert(c3, b3)
	check("hoàn tác trả giá: người dẫn cũ trở lại, không có tiền hoàn", int(book.auctions[str(a.id)].top_sid) == 2 and book.inbox_of(2).is_empty())
	check("hoàn tác trả giá: tiền người trả về", b3.gold == 5_000_000)

func test_new_device() -> void:
	var book := AuctionBook.new()
	var p := profile()
	var it := item_for(p)
	check("thiết bị mới: giá > 5000 vạn bị chặn",
		book.plan_list(p, actor(1, 10, false), it.uid, 60_000_000, 0, 0, 12, "", _now).err.contains("24 giờ"))
	check("thiết bị mới: giá thường vẫn rao được", book.plan_list(p, actor(1, 10, false), it.uid, 1_000_000, 0, 0, 12, "", _now).err == "")
	it.quality = ItemInstance.QUALITY_PURPLE
	check("thiết bị mới: đồ tím bị chặn", book.plan_list(p, actor(1, 10, false), it.uid, 1_000_000, 0, 0, 12, "", _now).err != "")
	check("thiết bị quen: đồ tím rao được", book.plan_list(p, actor(1, 10, true), it.uid, 1_000_000, 0, 0, 12, "", _now).err == "")

func test_ban_void() -> void:
	var book := AuctionBook.new()
	var a := _listed(book, profile(), 0)
	var id := str(a.id)
	book.apply(book.plan_bid(profile(), actor(2, 20), id, 1_000_000, _now), null)
	book.apply(book.plan_bid(profile(), actor(3, 30), id, 1_500_000, _now), null)
	var chs := book.plan_void_account(30, _now, {})
	check("khoá tài khoản: có thay đổi cho phiên đang dẫn", chs.size() == 1)
	book.apply(chs[0], null)
	var b: Dictionary = book.auctions[id]
	check("khoá tài khoản: phiên về khởi điểm, không người dẫn", int(b.top) == 0 and int(b.top_sid) == 0 and int(b.n_bids) == 0)
	check("khoá tài khoản: cộng 30 phút", int(b.until) == int(a.until) + AuctionBook.BAN_EXTRA)
	check("khoá tài khoản: tiền người bị khoá vào Hòm của họ", book.inbox_of(3).size() == 1 and int(book.inbox_of(3)[0].amount) == 1_500_000)

func test_security_lock() -> void:
	var book := AuctionBook.new()
	var p := profile()
	var it := item_for(p)
	p.security_hash = "x"
	p.security_locked = true
	check("khoá bảo vệ: chặn rao", book.plan_list(p, actor(1, 10), it.uid, 1_000_000, 0, 0, 12, "", _now).err != "")
	book.inbox["m"] = {"id": "m", "sid": 1, "kind": "money", "cur": 0, "amount": 5, "reason": "", "auction_id": "", "at": _now}
	check("khoá bảo vệ: chặn rút từ Hòm", book.plan_claim(p, actor(1, 10), "m", _now).err != "")
