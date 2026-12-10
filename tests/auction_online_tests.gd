extends "res://tests/net_tests.gd"
## Kiểm thử ĐẤU GIÁ online thật: server tài khoản (Docker, SHOP_SANDBOX=true) + game server thế giới thử (server/test.sh bật ở 7917).
## 3 người chơi ở Hub (người rao + 2 người trả giá), KNB nạp qua cửa hàng giả lập. Kiểm tra cả số KNB ĐÃ LƯU trong DB sau mỗi bước.
##   GAME_ENET_PORT=7917 godot --headless --path . res://tests/auction_online_tests.tscn

func run() -> void:
	await test_auction_online()

func _ar(b: BotClient, from: int, op: String, timeout := 6.0) -> Dictionary:
	await wait_until(func() -> bool:
		for i in range(from, b.auction_msgs.size()):
			if b.auction_msgs[i].get("op") == op:
				return true
		return false, timeout)
	for i in range(from, b.auction_msgs.size()):
		if b.auction_msgs[i].get("op") == op:
			return b.auction_msgs[i]
	return {}

## Gửi 1 thao tác và chờ "done".
func _do(b: BotClient, op: String, args: Dictionary, req_id := "") -> Dictionary:
	await get_tree().create_timer(0.3).timeout
	var n := b.auction_msgs.size()
	b.auction(op, args, req_id if req_id != "" else "%s%d" % [op, randi()])
	return await _ar(b, n, "done")

func _mine(b: BotClient) -> Dictionary:
	await get_tree().create_timer(0.3).timeout
	var n := b.auction_msgs.size()
	b.auction("mine")
	return await _ar(b, n, "mine")

## Nạp KNB cho nhân vật (offline — vào game là nhận).
func _give_jade(info: Array, xu: int) -> void:
	var paid := await _buy_xu(info[0], 10000)
	var tr := await http("POST", "/v1/shop/transfer", {"character_id": info[1], "xu": xu}, info[0])
	if str(paid.get("order", {}).get("status", "")) != "paid" or tr.has("code"):
		print("  nạp KNB lỗi: ", paid, " ", tr)

func _hub(info: Array) -> BotClient:
	var b := BotClient.new()
	b.start(HOST, PORT, info[0], info[1], true)
	_bots.append(b)
	return b

func _jade(b: BotClient) -> int:
	return int(b.profile.get("jade", 0))

## KNB đã lưu trong DB khớp hồ sơ server gửi xuống (lưu ngay, không chờ vòng lưu chậm).
func _db_matches(info: Array, b: BotClient) -> bool:
	for i in 10:
		if await _jade_of(info[0], info[1]) == _jade(b):
			return true
		await get_tree().create_timer(0.3).timeout
	return false

func test_auction_online() -> void:
	var cfg := await http("GET", "/v1/shop/config", {})
	if not bool(cfg.get("sandbox", false)):
		check("Đấu giá online: account server bật SHOP_SANDBOX=true", false, cfg)
		return
	var si := await make_player("as")
	var ai := await make_player("aa")
	var bi := await make_player("ab")
	var wi := await make_player("aw")
	for info in [si, ai, bi]:
		await _give_jade(info, 100)
	var s := _hub(si)
	var a := _hub(ai)
	var b := _hub(bi)
	var w := bot(wi[0], wi[1])   ## người đang ở map (không phải Hub)
	var ok := await wait_until(func() -> bool: return s.in_world and a.in_world and b.in_world and w.in_world \
		and _jade(s) > 0 and _jade(a) > 0 and _jade(b) > 0, 40.0)   ## server thử mới bật: nạp bản đồ chặn các lệnh HTTP đầu (quà KNB tới trễ)
	check("Đấu giá: 3 người vào Hub, đã có KNB", ok, [s.error_message, s.in_world, a.in_world, b.in_world, w.in_world, _jade(s), _jade(a), _jade(b),
		s.notices])
	if not ok:
		return
	var loaded := false
	for i in 30:
		var m := await _mine(s)
		if str(m.get("op", "")) == "mine":
			loaded = true
			break
		await get_tree().create_timer(1.0).timeout
	check("Đấu giá: sổ đấu giá đã nạp trên server", loaded)
	if not loaded:
		return
	var uid := ""
	var uid2 := ""
	for it in s.profile.get("inventory", []):
		if int(it.get("lock", 0)) == 0 and (int(it.get("bind", 0)) & 1) == 0 and int(it.get("gold", -1)) < 0 and int(it.get("q", 0)) == 0:
			if uid == "":
				uid = str(it.get("uid", ""))
			elif uid2 == "":
				uid2 = str(it.get("uid", ""))
	check("Đấu giá: người rao có món rao được", uid != "")
	if uid == "":
		return
	## Ngoài Hub thì không thao tác được
	var r0 := await _do(w, "bid", {"id": "x", "amount": 5})
	check("Đấu giá: ở map (không phải Hub) bị chặn", not bool(r0.get("ok", true)) and str(r0.get("msg", "")).contains("Trang chính"), r0)
	## Rao: khởi điểm 10 KNB, mua đứt 40, 6 giờ. Phí 1 KNB.
	var s_jade0 := _jade(s)
	var r1 := await _do(s, "sell", {"uid": uid, "start": 10, "buyout": 40, "cur": 1, "hours": 6, "note": "thử đấu giá"})
	check("Rao: thành công", bool(r1.get("ok", false)), r1)
	await wait_until(func() -> bool: return _jade(s) == s_jade0 - 1, 3.0)
	check("Rao: trừ 1 KNB phí", _jade(s) == s_jade0 - 1, [_jade(s), s_jade0])
	check("Rao: món rời hành trang", not (s.profile.get("inventory", []) as Array).any(func(it: Dictionary) -> bool: return str(it.get("uid", "")) == uid))
	check("Rao: KNB đã lưu DB ngay", await _db_matches(si, s))
	## Như game: rao xong hỏi lại "mine" NGAY (không chờ) -> server không được chặn "quá nhanh", phiên mới phải có trong danh sách
	var r1b := await _do(s, "note", {"id": "khong-co", "note": "x"})
	var n_now := s.auction_msgs.size()
	s.auction("mine")
	var m_now := await _ar(s, n_now, "mine", 3.0)
	check("Rao: hỏi lại danh sách ngay sau thao tác không bị chặn", str(m_now.get("op", "")) == "mine", [r1b, s.auction_msgs.slice(n_now)])
	check("Rao: phiên vừa rao có trong Tôi Rao Bán", (m_now.get("selling", []) as Array).any(func(x: Dictionary) -> bool: \
		return str(x.get("item", {}).get("uid", "")) == uid), m_now.get("selling", []))
	## Thiết bị mới (tài khoản vừa tạo): giá > 500 KNB bị chặn
	if uid2 != "":
		var r2 := await _do(s, "sell", {"uid": uid2, "start": 600, "buyout": 0, "cur": 1, "hours": 6, "note": ""})
		check("Rao: thiết bị mới < 24h không rao giá > 500 KNB", not bool(r2.get("ok", true)) and str(r2.get("msg", "")).contains("24 giờ"), r2)
	## Gửi hồ sơ cũ (còn món) lên: server không được trả món lại
	var stale: Dictionary = s.profile.duplicate(true)
	var fake: Dictionary = {"uid": uid, "base": 0, "rx": 0, "ry": 0, "rb": 0}
	(stale["inventory"] as Array).append(fake)
	s.send_profile(stale)
	await get_tree().create_timer(1.0).timeout
	check("Chống nhân bản: hồ sơ cũ gửi lên không lấy lại được món đang đấu giá",
		not (s.profile.get("inventory", []) as Array).any(func(it: Dictionary) -> bool: return str(it.get("uid", "")) == uid))
	## Sàn: người khác thấy phiên
	await get_tree().create_timer(0.3).timeout
	var n := a.auction_msgs.size()
	a.auction("list", {"filter": {}, "sort": "new", "quick": {}, "page": 0})
	var lst := await _ar(a, n, "list")
	var found := (lst.get("items", []) as Array).filter(func(x: Dictionary) -> bool: return str(x.get("item", {}).get("uid", "")) == uid)
	check("Sàn: người khác thấy phiên vừa rao", found.size() == 1, lst.get("total"))
	if found.is_empty():
		return
	var id := str(found[0].get("id", ""))
	check("Sàn: không lộ mã tài khoản", not (found[0] as Dictionary).has("aid"))
	## Người rao tự trả giá: chặn
	var r3 := await _do(s, "bid", {"id": id, "amount": 10})
	check("Trả giá: người rao không tự trả được", not bool(r3.get("ok", true)), r3)
	## A trả 10
	var a_jade0 := _jade(a)
	var r4 := await _do(a, "bid", {"id": id, "amount": 10})
	check("Trả giá: A trả khởi điểm 10", bool(r4.get("ok", false)), r4)
	await wait_until(func() -> bool: return _jade(a) == a_jade0 - 10, 3.0)
	check("Trả giá: tiền A bị giữ (−10 KNB)", _jade(a) == a_jade0 - 10, [_jade(a), a_jade0])
	check("Trả giá: KNB của A đã lưu DB ngay", await _db_matches(ai, a))
	var r5 := await _do(a, "bid", {"id": id, "amount": 20})
	check("Trả giá: đang dẫn thì không trả tiếp", not bool(r5.get("ok", true)), r5)
	## B trả dưới bước giá rồi trả đúng
	var b_jade0 := _jade(b)
	var r6 := await _do(b, "bid", {"id": id, "amount": 10})
	check("Trả giá: dưới giá tối thiểu bị chặn, không trừ tiền", not bool(r6.get("ok", true)) and _jade(b) == b_jade0, r6)
	var na := a.auction_msgs.size()
	var r7 := await _do(b, "bid", {"id": id, "amount": 11}, "dup-req-1")
	check("Trả giá: B trả 11 (bước +1)", bool(r7.get("ok", false)), r7)
	## Gửi lại đúng req_id: server trả kết quả cũ, không trừ lần 2
	var r7b := await _do(b, "bid", {"id": id, "amount": 11}, "dup-req-1")
	await get_tree().create_timer(0.5).timeout
	check("req_id lặp: không làm lần 2 (B chỉ bị giữ 11)", bool(r7b.get("ok", false)) and _jade(b) == b_jade0 - 11, [r7b, _jade(b), b_jade0])
	var ev := await _ar(a, na, "event")
	check("Bị vượt: A nhận thông báo, Hòm có 1 mục", str(ev.get("kind", "")) == "outbid" and int(ev.get("inbox", 0)) == 1, ev)
	check("Bị vượt: KNB của A không tự cộng vào túi (nằm ở Hòm)", _jade(a) == a_jade0 - 10)
	## A nhận tiền hoàn từ Hòm
	var r8 := await _do(a, "claim", {"id": ""})
	check("Hòm: A nhận lại 10 KNB", bool(r8.get("ok", false)), r8)
	await wait_until(func() -> bool: return _jade(a) == a_jade0, 3.0)
	check("Hòm: KNB A về đúng số ban đầu và đã lưu DB", _jade(a) == a_jade0 and await _db_matches(ai, a), [_jade(a), a_jade0])
	var r9 := await _do(a, "claim", {"id": ""})
	check("Hòm: nhận lần 2 không có gì (không cộng 2 lần)", not bool(r9.get("ok", true)) and _jade(a) == a_jade0, r9)
	## Người rao không huỷ được khi đã có người trả
	var r10 := await _do(s, "cancel", {"id": id})
	check("Huỷ: đã có người trả thì không huỷ", not bool(r10.get("ok", true)), r10)
	## A mua đứt 40
	await get_tree().create_timer(2.1).timeout
	var r11 := await _do(a, "bid", {"id": id, "amount": 40})
	check("Mua đứt: A mua đứt 40 KNB", bool(r11.get("ok", false)), r11)
	await wait_until(func() -> bool: return _jade(a) == a_jade0 - 40, 3.0)
	check("Mua đứt: A bị trừ đúng 40", _jade(a) == a_jade0 - 40, _jade(a))
	var mb := await _mine(b)
	check("Mua đứt: B (dẫn cũ) được hoàn vào Hòm", (mb.get("inbox", []) as Array).any(func(e: Dictionary) -> bool: return int(e.get("amount", 0)) == 11), mb.get("inbox"))
	## A nhận món, người rao nhận 40 − 5% (làm tròn lên 2) = 38
	var r12 := await _do(a, "claim", {"id": ""})
	check("Hòm: A nhận món thắng", bool(r12.get("ok", false)), r12)
	await wait_until(func() -> bool: return (a.profile.get("inventory", []) as Array).any(func(it: Dictionary) -> bool: return str(it.get("uid", "")) == uid), 3.0)
	check("Hòm: món về túi A, giữ nguyên mã món", (a.profile.get("inventory", []) as Array).any(func(it: Dictionary) -> bool: return str(it.get("uid", "")) == uid))
	var s_before := _jade(s)
	var r13 := await _do(s, "claim", {"id": ""})
	check("Hòm: người rao nhận tiền bán", bool(r13.get("ok", false)), r13)
	await wait_until(func() -> bool: return _jade(s) == s_before + 38, 3.0)
	check("Hòm: người rao nhận 38 KNB (40 − thuế 5%) và đã lưu DB", _jade(s) == s_before + 38 and await _db_matches(si, s), [_jade(s), s_before])
	var r14 := await _do(b, "claim", {"id": ""})
	await wait_until(func() -> bool: return _jade(b) == b_jade0, 3.0)
	check("Hòm: B nhận lại 11 KNB", bool(r14.get("ok", false)) and _jade(b) == b_jade0, [r14, _jade(b), b_jade0])
	## Xoá nhân vật còn phiên / Hòm: chặn (rao 1 phiên mới rồi thử xoá)
	if uid2 != "":
		var r15 := await _do(s, "sell", {"uid": uid2, "start": 5, "buyout": 0, "cur": 1, "hours": 6, "note": ""})
		if bool(r15.get("ok", false)):
			var me := await http("GET", "/v1/account/me", {}, si[0])
			var del := await http_delete("/v1/characters/%d" % si[1], {"email": str(me.get("email", "")), "password": "matkhau1"}, si[0])
			check("Xoá nhân vật: còn phiên đấu giá thì bị chặn", str(del.get("code", "")) == "character_in_auction", del)
	for x in [s, a, b, w]:
		x.close()

func http_delete(path: String, body: Dictionary, token: String) -> Dictionary:
	var h := HTTPRequest.new()
	add_child(h)
	h.request(API + path, ["Content-Type: application/json", "Authorization: Bearer " + token], HTTPClient.METHOD_DELETE, JSON.stringify(body))
	var res: Array = await h.request_completed
	h.queue_free()
	var d: Variant = JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())
	return d if d is Dictionary else {}
