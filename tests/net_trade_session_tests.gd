extends Node
## NetTradeSession (giao dịch online, kể cả "Giao dịch theo ID"): đồ mình bỏ vào phòng bị ẩn khỏi túi; khi kết thúc,
## THÀNH CÔNG thì món đã đưa đi không được quay lại túi (đồ "ma"), HUỶ thì không nhân đôi và không mất đồ.

var _passes := 0
var _fails := 0

func _ready() -> void:
	_test_success_no_ghost()
	_test_cancel_no_duplicate()
	_test_cancel_restores_missing()
	_test_server_strips_traded_away()
	print("RESULT ", _passes, "/", _passes + _fails)
	get_tree().quit(0 if _fails == 0 else 1)

func _ring() -> ItemInstance:
	var it := ItemInstance.new()
	it.base_index = ItemDatabase.find_base(ItemDatabase.Detail.RING, 0, 1)
	return it

func _has(p: PlayerProfile, uid: String) -> int:
	var n := 0
	for it in p.inventory:
		if it.uid == uid:
			n += 1
	for it in p.storage.inventory:
		if it.uid == uid:
			n += 1
	return n

## Mô phỏng: bỏ `it` vào phòng giao dịch (server trả S_TRADE_STATE có món đó bên mình).
func _offer(t: NetTradeSession, it: ItemInstance) -> void:
	var empty := {"money": 0, "locked": false, "ok": false, "ok_age_ms": 0, "items": []}
	var mine := empty.duplicate(true)
	mine.items = [it.to_dict()]
	t.apply_state(mine, empty)

## Mô phỏng S_PROFILE: chép bản chuẩn của server vào hồ sơ máy.
func _server_profile(p: PlayerProfile, canonical: PlayerProfile) -> void:
	p.copy_from(PlayerProfile.from_dict(canonical.to_dict()))

func _test_success_no_ghost() -> void:
	var p := PlayerProfile.new()
	var it := _ring()
	var keep := _ring()
	p.inventory.append(it)
	p.inventory.append(keep)
	var canonical := PlayerProfile.from_dict(p.to_dict())
	var t := NetTradeSession.new(p, 7, "BenKia")
	_offer(t, it)
	check("Bỏ vào phòng: món ẩn khỏi túi", _has(p, it.uid) == 0)
	## Server: giao dịch xong -> món đã sang bên kia, bản chuẩn không còn nó.
	for i in range(canonical.inventory.size() - 1, -1, -1):
		if canonical.inventory[i].uid == it.uid:
			canonical.inventory.remove_at(i)
	_server_profile(p, canonical)
	t.end(true, "Giao dịch thành công!")
	check("Thành công: món đã đưa đi KHÔNG quay lại túi", _has(p, it.uid) == 0)
	check("Thành công: món khác vẫn còn", _has(p, keep.uid) == 1)

func _test_cancel_no_duplicate() -> void:
	var p := PlayerProfile.new()
	var it := _ring()
	p.inventory.append(it)
	var canonical := PlayerProfile.from_dict(p.to_dict())
	var t := NetTradeSession.new(p, 7, "BenKia")
	_offer(t, it)
	_server_profile(p, canonical)   ## huỷ: server trả món về túi
	t.end(false, "Giao dịch đã bị huỷ.")
	check("Huỷ: món về túi đúng 1 bản", _has(p, it.uid) == 1)

func _test_cancel_restores_missing() -> void:
	var p := PlayerProfile.new()
	var it := _ring()
	p.inventory.append(it)
	var t := NetTradeSession.new(p, 7, "BenKia")
	_offer(t, it)
	t.end(false, "Giao dịch đã bị huỷ.")   ## không nhận được bản chuẩn
	check("Huỷ (mất bản chuẩn): món được trả lại", _has(p, it.uid) == 1)

## Server: bản game gửi lên còn món đã giao đi (đồ "ma") -> bỏ, kể cả khi tin máy; món đã quay về (server có) -> giữ.
func _test_server_strips_traded_away() -> void:
	var p := PlayerProfile.new()
	var gone := _ring()
	var back := _ring()
	var keep := _ring()
	p.inventory.append(gone)
	p.storage.inventory.append(back)
	p.inventory.append(keep)
	var client := p.to_dict()
	var server := PlayerProfile.new()
	server.inventory.append(keep)
	server.inventory.append(back)   ## món này giao đi rồi nhận lại
	var out := ProfileGuard.strip_items(client, {gone.uid: true, back.uid: true}, ProfileGuard.items_by_uid(server.to_dict()))
	var uids := ProfileGuard.items_by_uid(out)
	check("Server: bỏ món đã giao đi khỏi bản game gửi", not uids.has(gone.uid))
	check("Server: giữ món đã quay về", uids.has(back.uid))
	check("Server: giữ món không liên quan", uids.has(keep.uid))
	var merged := ProfileGuard.merge(server.to_dict(), out, 0, true)
	check("Server (tin máy): bản gộp không còn món đã giao", not ProfileGuard.items_by_uid(merged).has(gone.uid))

func check(desc: String, cond: bool) -> void:
	if cond:
		_passes += 1
		print("PASS ", desc)
	else:
		_fails += 1
		print("FAIL ", desc)
