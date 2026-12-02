extends RefCounted
class_name AuctionServer
## ĐẤU GIÁ trên game server THẾ GIỚI (chỉ online, chỉ thao tác từ Hub nhân vật). Luật: AuctionBook. Kế hoạch: docs/plans/dau-gia.md.
##
## Mỗi thao tác đổi tiền / đồ:
##   1. flush_save: hồ sơ trong RAM phải đã lưu (DB == RAM) — để server tài khoản đối chiếu "tiền đang lưu + khoản đổi".
##   2. Tính Change (AuctionBook.plan_*), khoá phiên / mục Hòm liên quan + khoá lưu hồ sơ (lock_save), apply vào RAM,
##      gửi bản chuẩn xuống game (min_ack: bản cũ game gửi lên bị bỏ — không "lấy lại" đồ / tiền vừa rời túi).
##   3. auction_commit: 1 transaction ghi hồ sơ (theo version, đối chiếu tiền) + phiên + Hòm + sổ cái.
##   4. Lỗi -> revert RAM + gửi lại bản chuẩn. Chỉ báo "thành công" SAU khi DB đã ghi.
## Tiền / đồ cho người KHÁC (hoàn tiền, tiền bán, đồ thắng) luôn vào Hòm Nhận (bảng riêng) — không bao giờ ghi thẳng hồ sơ người đó.

const MIN_OP_GAP := 0.15
const WINDOW_SECONDS := 10.0
const WINDOW_MAX_OPS := 30           ## quá 30 thao tác / 10 giây -> khoá đấu giá 60 giây
const SPAM_BLOCK_SECONDS := 60.0
const BID_GAP := 2.0                 ## mỗi người 1 lượt trả / 2 giây / phiên
const REQ_CACHE_SECONDS := 60.0
const RETRY_SECONDS := 5.0           ## đóng phiên ghi DB lỗi: thử lại sau
const MIN_LEFT_AFTER_RESTART := 600  ## bật lại server: phiên còn chạy có ít nhất 10 phút để người chơi kịp vào trả
const LOAD_RETRY_SECONDS := 5.0

var gs: GameServer
var book := AuctionBook.new()
var _loaded := false
var _clock := 0.0
var _busy: Dictionary = {}           ## character_id -> true (đang có thao tác chạy)
var _last_op: Dictionary = {}        ## character_id -> giây
var _window: Dictionary = {}         ## character_id -> [mốc đầu cửa sổ, số thao tác]
var _blocked: Dictionary = {}        ## character_id -> giây hết khoá spam
var _bid_at: Dictionary = {}         ## "sid:id" -> giây lượt trả trước
var _req: Dictionary = {}            ## "sid:req_id" -> {at, reply} (null reply = đang chạy)
var _locked_auctions: Dictionary = {}
var _locked_inbox: Dictionary = {}
var _retry_at: Dictionary = {}       ## id phiên -> giây được thử đóng lại

func _init(server: GameServer) -> void:
	gs = server

func load_all() -> void:
	var r: Dictionary = await gs.account.load_auction()
	while not r.ok:
		push_warning("Không nạp được đấu giá: %s — thử lại sau %ds" % [r.get("message", ""), int(LOAD_RETRY_SECONDS)])
		await gs.get_tree().create_timer(LOAD_RETRY_SECONDS).timeout
		r = await gs.account.load_auction()
	var t := _unix()
	for d in r.get("auctions", []):
		if d is Dictionary and (d as Dictionary).has("id"):
			var a: Dictionary = d
			if str(a.get("state", "")) == AuctionBook.ON and int(a.get("until", 0)) < t + MIN_LEFT_AFTER_RESTART:
				a["until"] = t + MIN_LEFT_AFTER_RESTART   ## cộng bù thời gian server tắt (ghi DB ở lần đổi kế tiếp)
			book.auctions[str(a["id"])] = a
	for row in r.get("inbox", []):
		if row is Dictionary and row.get("data") is Dictionary:
			var e: Dictionary = row.data
			e["id"] = str(row.get("id", e.get("id", "")))
			e["sid"] = int(row.get("character_id", e.get("sid", 0)))
			book.inbox[str(e["id"])] = e
	_loaded = true
	print("Đấu giá: %d phiên, %d mục Hòm Nhận" % [book.auctions.size(), book.inbox.size()])

func tick(dt: float) -> void:
	if not _loaded:
		return
	_clock += dt
	if _clock < 1.0:
		return
	_clock = 0.0
	var t := _unix()
	var now_s := gs.now()
	var skip := _locked_auctions.duplicate()
	for id in _retry_at:
		if float(_retry_at[id]) > now_s:
			skip[id] = true
	for ch in book.plan_due(t, skip):
		_run_server_change(ch)
	for k in _req.keys():
		if now_s - float(_req[k].at) > REQ_CACHE_SECONDS:
			_req.erase(k)

func on_join(c) -> void:
	if not _loaded or c.character_id <= 0:
		return
	var n := book.inbox_count(c.character_id)
	if n > 0:
		gs.notice(c, "Hòm Nhận Đấu Giá có %d mục chờ nhận (Chợ → Đấu Giá → Hòm Nhận)." % n)
		_reply(c, {"op": "event", "kind": "inbox", "inbox": n})

func on_leave(c) -> void:
	if c:
		_last_op.erase(c.character_id)
		_window.erase(c.character_id)

## Người đang dẫn bị khoá tài khoản (đã chốt): lượt bị huỷ, tiền về Hòm, phiên về khởi điểm + 30 phút.
func on_account_banned(account_id: int) -> void:
	if not _loaded:
		return
	for ch in book.plan_void_account(account_id, _unix(), _locked_auctions):
		_run_server_change(ch)

# ================================================================== gói từ game

func on_auction(c, b: StreamPeerBuffer) -> void:
	var parsed: Variant = JSON.parse_string(NetProto.get_str(b, 4096))
	var a: Dictionary = parsed if parsed is Dictionary else {}
	var op := str(a.get("op", ""))
	var req_id := str(a.get("req_id", "")).left(40)
	var sid: int = c.character_id
	if not _loaded:
		_done(c, op, req_id, "Đấu giá đang khởi động, thử lại sau.")
		return
	if sid <= 0 or c.profile == null:
		_done(c, op, req_id, "Nhân vật không hợp lệ.")
		return
	var now_s := gs.now()
	if now_s < float(_blocked.get(sid, 0.0)):
		_done(c, op, req_id, "Thao tác đấu giá quá nhiều — tạm khoá 1 phút.")
		return
	## Giãn cách chỉ áp cho thao tác đổi tiền / đồ. Lệnh chỉ đọc (list / mine / hint) game gửi NGAY sau "done" để tải lại
	## danh sách — chặn chúng thì rao xong không thấy phiên (ghi DB nhanh < MIN_OP_GAP). Vẫn tính vào cửa sổ chống spam bên dưới.
	var read_only := op in ["list", "mine", "hint"]
	if not read_only:
		if now_s - float(_last_op.get(sid, -10.0)) < MIN_OP_GAP:
			_done(c, op, req_id, "Thao tác quá nhanh, xin chờ giây lát.")
			return
		_last_op[sid] = now_s
	var w: Array = _window.get(sid, [now_s, 0])
	if now_s - float(w[0]) > WINDOW_SECONDS:
		w = [now_s, 0]
	w[1] = int(w[1]) + 1
	_window[sid] = w
	if int(w[1]) > WINDOW_MAX_OPS:
		_blocked[sid] = now_s + SPAM_BLOCK_SECONDS
		_done(c, op, req_id, "Thao tác đấu giá quá nhiều — tạm khoá 1 phút.")
		return
	var t := _unix()
	match op:
		"list":
			var f: Variant = a.get("filter", {})
			var q: Variant = a.get("quick", {})
			var res := book.query(f if f is Dictionary else {}, str(a.get("sort", "soon")), q if q is Dictionary else {}, t,
				int(a.get("page", 0)))
			res["op"] = "list"
			res["now"] = t
			_reply(c, res)
		"mine":
			var m := book.mine(sid, t)
			m["op"] = "mine"
			m["now"] = t
			m["hub"] = bool(c.hub)
			_reply(c, m)
		"hint":
			var item: ItemInstance = null
			for it in c.profile.inventory:
				if it.uid == str(a.get("uid", "")):
					item = it
					break
			var h := book.price_hint(item, clampi(int(a.get("cur", 0)), 0, 1))
			h["op"] = "hint"
			h["uid"] = str(a.get("uid", ""))
			_reply(c, h)
		"sell", "note", "cancel", "bid", "claim":
			_mutate(c, op, a, req_id)
		_:
			_done(c, op, req_id, "Thao tác không hợp lệ.")

## Thao tác đổi tiền / đồ / phiên của người chơi `c`.
func _mutate(c, op: String, a: Dictionary, req_id: String) -> void:
	var sid: int = c.character_id
	var key := "%d:%s" % [sid, req_id]
	if req_id != "" and _req.has(key):
		var cached = _req[key].reply
		if cached is Dictionary:
			_reply(c, cached)   ## gửi lại (mạng lag / bấm 2 lần): đúng kết quả cũ, không làm lần hai
		return
	if not c.hub:
		_done(c, op, req_id, "Hãy về Trang chính để giao dịch đấu giá.")
		return
	var why := _busy_reason(c)
	if why != "":
		_done(c, op, req_id, why)
		return
	if _busy.get(sid, false):
		_done(c, op, req_id, "Đang xử lý thao tác trước, xin chờ giây lát.")
		return
	if op == "bid":
		var bk := "%d:%s" % [sid, str(a.get("id", ""))]
		if gs.now() - float(_bid_at.get(bk, -10.0)) < BID_GAP:
			_done(c, op, req_id, "Mỗi phiên chỉ trả 1 lượt / 2 giây.")
			return
	_busy[sid] = true
	if req_id != "":
		_req[key] = {"at": gs.now(), "reply": null}
	var reply := await _mutate_locked(c, op, a, req_id)
	_busy.erase(sid)
	if req_id != "":
		_req[key] = {"at": gs.now(), "reply": reply}
	_reply(c, reply)   ## (kết nối đã đứt thì gs.send tự bỏ qua)

func _mutate_locked(c, op: String, a: Dictionary, req_id: String) -> Dictionary:
	var sid: int = c.character_id
	if not await gs.flush_save(c):
		return _done_dict(op, req_id, "Đang lưu nhân vật, thử lại sau giây lát.")
	## --- từ đây tới lock_save: KHÔNG có await (1 luồng = nguyên khối) ---
	if c.saving or c.dirty or c.character_id != sid or c.profile == null:
		return _done_dict(op, req_id, "Đang lưu nhân vật, thử lại sau giây lát.")
	var why := _busy_reason(c)
	if why != "":
		return _done_dict(op, req_id, why)
	var t := _unix()
	var actor := {"sid": sid, "aid": int(c.account_id), "name": c.profile.display_name, "trusted": bool(c.trusted_device)}
	var p: PlayerProfile = c.profile
	var ch: AuctionBook.Change
	match op:
		"sell":
			ch = book.plan_list(p, actor, str(a.get("uid", "")), _int(a, "start"), _int(a, "buyout"), _int(a, "cur"), _int(a, "hours"),
				str(a.get("note", "")), t)
		"note":
			ch = book.plan_note(actor, str(a.get("id", "")), str(a.get("note", "")), t)
		"cancel":
			ch = book.plan_cancel(p, actor, str(a.get("id", "")), t)
		"bid":
			ch = book.plan_bid(p, actor, str(a.get("id", "")), _int(a, "amount"), t)
		"claim":
			ch = book.plan_claim(p, actor, str(a.get("id", "")), t)
	if ch == null:
		return _done_dict(op, req_id, "Thao tác không hợp lệ.")
	if ch.err != "":
		return _done_dict(op, req_id, ch.err)
	if not _try_lock(ch):
		return _done_dict(op, req_id, "Phiên đang được xử lý, thử lại sau giây lát.")
	if op == "bid":
		_bid_at["%d:%s" % [sid, str(a.get("id", ""))]] = gs.now()
	var d := AuctionBook.deltas(ch)
	var touches := d.x != 0 or d.y != 0 or ch.item_out != null or not ch.items_in.is_empty()
	if touches:
		gs.lock_save(c)
	book.apply(ch, p)
	if touches:
		c.data = p.to_dict()
		gs.send_profile(c)   ## min_ack mới: bản game gửi lên trước khi nhận bản này bị bỏ
	var body := _payload(ch, req_id)
	if touches:
		body["chars"] = [{"id": sid, "version": c.char_version, "data": c.data, "gold_delta": d.x, "jade_delta": d.y}]
	var r: Dictionary = await gs.account.auction_commit(body)
	_unlock(ch)
	if not r.ok:
		book.revert(ch, p)
		if touches:
			c.data = p.to_dict()
			gs.unlock_save(c, sid, 0)
			if c.handoff:
				gs.kick_reload(c.handoff, "Dữ liệu nhân vật vừa đổi — hãy vào lại game.")
			gs.send_profile(c)
		var code := str(r.get("code", ""))
		if code == "auction_money":
			push_warning("Đấu giá money_check: nhân vật %d thao tác %s bị huỷ (tiền không khớp DB)" % [sid, op])
		return _done_dict(op, req_id, _err_text(code, str(r.get("message", ""))))
	if touches:
		var versions: Dictionary = r.get("versions", {})
		gs.unlock_save(c, sid, int(versions.get(str(sid), 0)))
	_send_events(ch)
	var res := _done_dict(op, req_id, "", ch.msg)
	res["inbox"] = book.inbox_count(sid)
	return res

## Thay đổi do server tự làm (đóng phiên, huỷ lượt của người bị khoá): không đụng hồ sơ ai, chỉ phiên + Hòm + sổ cái.
func _run_server_change(ch: AuctionBook.Change) -> void:
	if not _try_lock(ch):
		return
	book.apply(ch, null)
	var r: Dictionary = await gs.account.auction_commit(_payload(ch, ""))
	_unlock(ch)
	if not r.ok:
		book.revert(ch, null)
		for id in ch.before:
			_retry_at[id] = gs.now() + RETRY_SECONDS
		push_warning("Đấu giá: ghi thay đổi tự động lỗi: %s" % r.get("message", ""))
		return
	for id in ch.before:
		_retry_at.erase(id)
	_send_events(ch)

func _payload(ch: AuctionBook.Change, req_id: String) -> Dictionary:
	var rows := []
	for id in ch.after:
		var a: Dictionary = ch.after[id]
		var live := str(a.get("state", "")) == AuctionBook.ON
		rows.append({"id": id, "seller_id": int(a["sid"]), "leader_id": int(a.get("top_sid", 0)) if live else 0,
			"state": str(a["state"]), "data": a})
	var add := []
	for e in ch.inbox_add:
		add.append({"id": str(e["id"]), "character_id": int(e["sid"]), "data": e})
	var del := []
	for e in ch.inbox_del:
		del.append({"id": str(e["id"]), "character_id": int(e["sid"])})
	return {"req_id": req_id, "chars": [], "auctions": rows, "auctions_delete": ch.deleted, "inbox_add": add, "inbox_delete": del,
		"ledger": ch.ledger}

func _try_lock(ch: AuctionBook.Change) -> bool:
	for id in ch.before:
		if _locked_auctions.has(id):
			return false
	for e in ch.inbox_del:
		if _locked_inbox.has(str(e["id"])):
			return false
	for id in ch.before:
		_locked_auctions[id] = true
	for e in ch.inbox_del:
		_locked_inbox[str(e["id"])] = true
	return true

func _unlock(ch: AuctionBook.Change) -> void:
	for id in ch.before:
		_locked_auctions.erase(id)
	for e in ch.inbox_del:
		_locked_inbox.erase(str(e["id"]))

func _send_events(ch: AuctionBook.Change) -> void:
	for ev in ch.events:
		var conn = gs.conn_of_character(int(ev.get("sid", 0)))
		if conn == null:
			continue
		gs.notice(conn, str(ev.get("text", "")))
		var msg: Dictionary = (ev as Dictionary).duplicate()
		msg["op"] = "event"
		msg["kind"] = str(ev.get("op", ""))
		msg["inbox"] = book.inbox_count(int(ev["sid"]))
		_reply(conn, msg)

func _busy_reason(c) -> String:
	if c.trade:
		return "Đang giao dịch, không thao tác đấu giá được."
	if c.stall_open:
		return "Đang bày bán quầy, không thao tác đấu giá được."
	if c.pubg_match != 0 or c.lonxon_host != 0:
		return "Đang trong trận, không thao tác đấu giá được."
	return ""

static func _err_text(code: String, message: String) -> String:
	match code:
		"stale_save":
			return "Dữ liệu nhân vật vừa đổi, thử lại."
		"auction_money":
			return "Số tiền không khớp với dữ liệu đang lưu — thao tác bị huỷ."
		"auction_inbox_gone":
			return "Mục này đã được nhận rồi."
		"account_unreachable", "internal":
			return "Đấu giá tạm bận (máy chủ dữ liệu không phản hồi), thử lại sau."
	return message if message != "" else "Đấu giá tạm bận, thử lại sau."

static func _int(a: Dictionary, k: String) -> int:
	var v: Variant = a.get(k, 0)
	if v is float or v is int:
		var f := float(v)
		if f != floorf(f) or f < 0 or f > 4_000_000_000.0:
			return -1   ## số thực / âm / khổng lồ: không hợp lệ (luật sẽ từ chối)
		return int(f)
	return -1

static func _unix() -> int:
	return int(Time.get_unix_time_from_system())

func _done(c, op: String, req_id: String, err: String, ok_text := "") -> void:
	_reply(c, _done_dict(op, req_id, err, ok_text))

static func _done_dict(op: String, req_id: String, err: String, ok_text := "") -> Dictionary:
	return {"op": "done", "act": op, "req_id": req_id, "ok": err == "", "msg": err if err != "" else ok_text}

func _reply(c, d: Dictionary) -> void:
	var b := NetProto.writer(NetProto.S_AUCTION)
	NetProto.put_json(b, d)
	gs.send(c, b)
