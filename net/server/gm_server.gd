class_name GmServer
extends RefCounted
## Bảng GM trong game (tab Người Chơi) khi ONLINE: tìm người chơi theo ID nhân vật trên CẢ tiến trình server này (không chỉ người
## đứng gần) và thao tác thật lên hồ sơ của server — game không tự sửa hồ sơ người khác được (server mới giữ bản thật).
## Game gửi qua C_EVENT {op: "gm_find" {q} | "gm_act" {act, id, ...}}; server trả S_GM {op: "players" | "done", ...}.
## Mọi lệnh chỉ nhận từ tài khoản GM (Conn.is_gm). Khoá nick / cấm chat ghi vào server tài khoản (như web Admin).

const MAX_LIST := 200
const FILTERS := ["all", "online", "offline"]

var gs   ## GameServer (không ghi kiểu: bài test dùng server giả)

func _init(server) -> void:
	gs = server

## true = đã xử lý (op của GM).
func on_event(c, a: Dictionary) -> bool:
	var op := str(a.get("op", ""))
	if op not in ["gm_find", "gm_act", "gm_mass"]:
		return false
	if not c.is_gm:
		gs.notice(c, "Lệnh này chỉ dành cho GM.")
		return true
	if op == "gm_find":
		_find(c, str(a.get("q", "")), str(a.get("filter", "all")))
	elif op == "gm_mass":
		_mass(c, a)
	else:
		_act(c, a)
	return true

# ---------------------------------------------------------------- tìm

## Mọi người chơi đang kết nối (trong map + ở Sảnh). q rỗng = tất cả; q là số = khớp ĐÚNG ID nhân vật (9 số) hoặc mã thực thể;
## q chữ = khớp đúng tên (không phân biệt hoa thường).
func find(q: String) -> Array:
	var key := q.strip_edges()
	var out := []
	for c in gs.all_player_conns():
		if key != "" and not _matches(c, key):
			continue
		out.append(row_of(c))
		if out.size() >= MAX_LIST:
			break
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x["level"]) > int(y["level"]))
	return out

func _matches(c, key: String) -> bool:
	if key.is_valid_int():
		var n := int(key)
		return c.character_id == n or (c.profile != null and c.profile.id == n) or (c.entity != null and c.entity.eid == n)
	var nm: String = c.entity.name if c.entity else (c.profile.display_name if c.profile else "")
	return nm.to_lower() == key.to_lower()

## Bộ lọc của bảng GM: "online" = người đang kết nối vào tiến trình này; "offline" = nhân vật còn lại trên máy chủ (bản đã lưu ở
## server tài khoản, chỉ xem); "all" = cả hai (người đang kết nối xếp trước). Game cũ không gửi bộ lọc = "all".
func _find(c, q: String, filter := "all") -> void:
	if filter not in FILTERS:
		filter = "all"
	var d := {"op": "players", "q": q, "filter": filter, "server": gs.process_label()}
	var list := find(q) if filter != "offline" else []
	if filter != "online":
		var r: Dictionary = await gs.account.gm_characters(q.strip_edges())
		if not gs.is_connected_conn(c):
			return
		if not r.get("ok", false):
			d["note"] = "Không tra được nhân vật offline: %s" % str(r.get("message", "máy chủ tài khoản lỗi"))
		else:
			d["offline_checked"] = true
			var saved: Array = r.get("characters", [])
			var here := 0   ## số dòng bản lưu thuộc người đang kết nối (bỏ, tránh trùng)
			for ch in saved:
				if not ch is Dictionary:
					continue
				if _target_of(str(int(ch.get("id", 0)))) != null:
					here += 1
				else:
					list.append(offline_row(ch))
			d["more"] = maxi(0, int(r.get("total", saved.size())) - saved.size())
	d["list"] = list
	gs.send_gm(c, d)

## Hồ sơ dựng từ bản đã lưu (xu lấy theo ví tài khoản, như lúc vào map).
static func saved_profile(ch: Dictionary) -> PlayerProfile:
	var data: Variant = ch.get("data")
	var p := PlayerProfile.from_dict(data if data is Dictionary else {})
	p.id = int(ch.get("id", 0))
	p.display_name = str(ch.get("name", p.display_name))
	p.xu = int(ch.get("xu", p.xu))
	return p

static func saved_where(ch: Dictionary) -> String:
	if bool(ch.get("online", false)):
		return "Đang online ở tiến trình khác"
	var s := maxi(0, int(ch.get("saved_ago_sec", 0)))
	var ago := "%d ngày" % (s / 86400) if s >= 86400 else ("%d giờ" % (s / 3600) if s >= 3600 else "%d phút" % (s / 60))
	return "Offline (lưu %s trước)" % ago

## Dòng danh sách từ bản đã lưu (gm_characters không kèm hồ sơ đầy đủ).
func offline_row(ch: Dictionary) -> Dictionary:
	var sect_id := str(ch.get("sect_id", ""))
	var sect := SectRegistry.get_by_id(sect_id) if sect_id != "" else null
	return {"id": str(int(ch.get("id", 0))), "eid": 0, "name": str(ch.get("name", "?")), "level": int(ch.get("level", 0)),
		"sect": sect.sect_name if sect else "Vô môn phái", "map": saved_where(ch), "offline": true}

## Xem tài khoản / nhật ký của người không kết nối vào tiến trình này — chỉ đọc.
func _act_offline(c, act: String, id: String) -> void:
	var r := {"ok": true}
	if id.is_valid_int():
		r = await gs.account.gm_character(id)
	if not gs.is_connected_conn(c):
		return
	var ch: Variant = r.get("character")
	if not r.get("ok", false) or not ch is Dictionary or str(int(ch.get("id", 0))) != id:
		_reply(c, act, false, "Không tìm thấy nhân vật ID %s trên máy chủ này." % id if r.get("ok", false)
			else "Không tra được nhân vật offline: %s" % str(r.get("message", "lỗi")), null)
		return
	if act == "inspect":
		var p := saved_profile(ch)
		gs.send_gm(c, {"op": "inspect", "id": id, "name": p.display_name, "where": saved_where(ch), "temp": false,
			"offline": true, "data": p.to_dict()})
		print("[GM] %s xem hồ sơ đã lưu của %s (ID %s)" % [c.username, p.display_name, id])
	await _send_logs_of(c, int(ch.get("account_id", 0)), id)

func row_of(c) -> Dictionary:
	var p: PlayerProfile = c.profile
	var e: ServerEntity = c.entity
	var sect := SectRegistry.get_by_id(p.sect_id) if p and p.sect_id != "" else null
	var pos: Vector2 = e.pos if e else Vector2.ZERO
	return {
		"id": str(c.character_id if c.character_id != 0 else (p.id if p else 0)),
		"eid": e.eid if e else 0,
		"name": e.name if e else (p.display_name if p else c.username),
		"level": p.level if p else (e.level if e else 0),
		"lead_level": p.lead_level if p else 0,
		"sect": sect.sect_name if sect else "Vô môn phái",
		"camp": p.get_current_camp() if p else 0,
		"map": where_of(c),
		"x": roundi(pos.x), "y": roundi(pos.y),
		"hub": c.hub,
		"muted": c.muted_until > Time.get_unix_time_from_system(),
	}

func where_of(c) -> String:
	if c.hub:
		return "Sảnh (Hub)"
	if c.pubg_match != 0:
		return "Chiến Trường Sinh Tồn"
	if c.lonxon_host != 0:
		return "Lộn Xộn"
	if c.entity and c.entity.room_id != 0:
		return "Phòng %d" % c.entity.room_id
	return gs.process_label()

# ---------------------------------------------------------------- thao tác

## Kéo hàng loạt về (x, y): scope "map" = người cùng chỗ với GM (cùng phòng), "all" = mọi người trên map thế giới của tiến trình này.
## Bỏ người ở Sảnh và trong trận PUBG / Lộn Xộn.
func _mass(c, a: Dictionary) -> void:
	var p := Vector2(float(a.get("x", 0)), float(a.get("y", 0)))
	var only_room := str(a.get("scope", "map")) == "map"
	var room: int = c.entity.room_id if c.entity else 0
	if only_room and (c.hub or c.entity == null):
		_reply(c, "mass", false, "Bạn đang ở Sảnh — vào map rồi mới kéo người được.", null)
		return
	var g = gs.grid_of(c.entity) if c.entity else gs.grid   ## MapGrid
	if not g.in_bounds(p) or g.is_blocked(p):
		p = g.free_near(p) if g.in_bounds(p) else g.open_spawn_near(g.default_center())
	var n := 0
	for t in gs.all_player_conns():
		if t.hub or t.entity == null or t.pubg_match != 0 or t.lonxon_host != 0:
			continue
		if t.entity.room_id != (room if only_room else 0):
			continue
		gs.teleport(t, p)
		if t != c:
			gs.notice(t, "[GM] Bạn được dịch chuyển tới (%d, %d)." % [roundi(p.x), roundi(p.y)])
		n += 1
	print("[GM] %s kéo %d người về (%d, %d)" % [c.username, n, roundi(p.x), roundi(p.y)])
	_reply(c, "mass", true, "Đã dịch chuyển %d người chơi tới (%d, %d)." % [n, roundi(p.x), roundi(p.y)], null)

func _act(c, a: Dictionary) -> void:
	var act := str(a.get("act", ""))
	var id := str(a.get("id", "")).strip_edges()
	var t = _target_of(id)
	if t == null:
		if act in ["inspect", "logs"]:
			await _act_offline(c, act, id)
			return
		_reply(c, act, false, "Người chơi ID %s không còn online trên máy chủ này." % id, null)
		return
	var gm_name: String = c.entity.name if c.entity else c.username
	var who: String = t.entity.name if t.entity else (t.profile.display_name if t.profile else t.username)
	var temp: bool = t.pubg_match != 0 or t.lonxon_host != 0   ## hồ sơ TẠM (PUBG / Lộn Xộn): không sửa hồ sơ
	var msg := ""
	match act:
		"inspect":
			## Xem tài khoản: gửi NGUYÊN hồ sơ server của người đó (trang bị, hành trang, rương, skill, tiền) — chỉ đọc, không sửa gì.
			_send_inspect(c, t)
			print("[GM] %s (%s) xem hồ sơ %s" % [gm_name, c.username, who])
			await _send_logs(c, t)
			return
		"logs":
			await _send_logs(c, t)
			return
		"money", "item_del", "unequip":
			if t.profile == null or temp:
				_reply(c, act, false, "%s đang dùng hồ sơ tạm (PUBG / Lộn Xộn) — không sửa được." % who, t)
				return
			msg = await _edit_assets(c, t, act, a)
		"goto":
			msg = _goto(c, t)
		"summon":
			msg = _summon(c, t)
		"stuck":
			msg = _stuck(t)
		"kick":
			gs.kick(t, "gm_kick", "Bạn đã bị GM ngắt kết nối.")
			msg = "Đã ngắt kết nối %s." % who
		"mute", "unmute", "ban":
			msg = await _sanction(c, t, act, int(a.get("minutes", 0)), str(a.get("reason", "")))
		_:
			if t.profile == null or temp:
				_reply(c, act, false, "%s đang dùng hồ sơ tạm (PUBG / Lộn Xộn) — không sửa được." % who, t)
				return
			msg = _edit_profile(t, act, a)
	var ok := not msg.begins_with("!")
	if not ok:
		msg = msg.substr(1)
	print("[GM] %s (%s) -> %s [%s]: %s" % [gm_name, c.username, who, act, msg])
	if ok and t != c and act not in ["goto", "kick", "ban", "mute", "unmute"] and gs.is_connected_conn(t):
		gs.notice(t, "[GM] %s" % msg)
	_reply(c, act, ok, msg, t if act not in ["kick", "ban"] else null)
	if act in ["money", "item_del", "unequip"] and gs.is_connected_conn(t) and gs.is_connected_conn(c):
		_send_inspect(c, t)   ## cửa sổ Xem Tài Khoản của GM vẽ lại theo hồ sơ mới + nhật ký mới
		await _send_logs(c, t)

func _target_of(id: String):
	if not id.is_valid_int():
		return null
	var n := int(id)
	for c in gs.all_player_conns():
		if c.character_id == n or (c.profile != null and c.profile.id == n):
			return c
	return null

func _reply(c, act: String, ok: bool, msg: String, t) -> void:
	var d := {"op": "done", "act": act, "ok": ok, "msg": msg}
	if t != null and gs.is_connected_conn(t):
		d["player"] = row_of(t)
	gs.send_gm(c, d)

## "!" đầu câu = thất bại.
func _goto(c, t) -> String:
	if c.hub or c.entity == null:
		return "!Bạn đang ở Sảnh — vào map rồi mới bay đến được."
	if t.hub or t.entity == null:
		return "!Người chơi đang ở Sảnh (không đứng trên map)."
	if c.entity.room_id != t.entity.room_id:
		return "!Người chơi ở %s — khác chỗ bạn, không bay đến được." % where_of(t)
	gs.teleport(c, t.entity.pos + Vector2(32, 0))
	return "Đã bay đến cạnh %s (%d, %d)." % [t.entity.name, roundi(t.entity.pos.x), roundi(t.entity.pos.y)]

func _summon(c, t) -> String:
	if c.hub or c.entity == null:
		return "!Bạn đang ở Sảnh — vào map rồi mới kéo người được."
	if t.hub or t.entity == null:
		return "!Người chơi đang ở Sảnh (không đứng trên map)."
	if c.entity.room_id != t.entity.room_id:
		return "!Người chơi ở %s — khác chỗ bạn, không kéo được." % where_of(t)
	gs.teleport(t, c.entity.pos + Vector2(-32, 0))
	return "Đã kéo %s tới chỗ bạn." % t.entity.name

func _stuck(t) -> String:
	if t.hub or t.entity == null:
		return "!Người chơi đang ở Sảnh (không đứng trên map)."
	if t.pubg_match != 0 or t.lonxon_host != 0:
		return "!Người chơi đang trong trận PUBG / Lộn Xộn."
	var g = gs.grid_of(t.entity)   ## MapGrid
	var p: Vector2 = g.open_spawn_near(g.default_center())
	gs.teleport(t, p)
	return "Đã đưa %s về điểm an toàn (%d, %d)." % [t.entity.name, roundi(p.x), roundi(p.y)]

func _sanction(c, t, act: String, minutes: int, reason: String) -> String:
	var who: String = t.entity.name if t.entity else t.username
	if t == c:
		return "!Không tự khoá / cấm chat chính mình."
	if act != "unmute":
		minutes = clampi(minutes, 1, 60 * 24 * 365)
	if reason.strip_edges() == "":
		reason = {"ban": "GM khoá tài khoản", "mute": "GM cấm chat", "unmute": "GM mở chat"}[act]
	var gm_name: String = c.entity.name if c.entity else c.username
	var acc_id: int = t.account_id
	var r: Dictionary = await gs.account.gm_sanction(acc_id, act, minutes, reason, gm_name)
	if not r.get("ok", false):
		return "!Không lưu được lên máy chủ tài khoản: %s" % str(r.get("message", "lỗi"))
	if not gs.is_connected_conn(t):
		return "Đã %s %s (người chơi vừa thoát)." % [{"ban": "khoá nick", "mute": "cấm chat", "unmute": "mở chat"}[act], who]
	match act:
		"mute":
			t.muted_until = Time.get_unix_time_from_system() + minutes * 60
			gs.notice(t, "[GM] Bạn bị cấm chat %d phút. Lý do: %s" % [minutes, reason])
			return "Đã cấm chat %s %d phút." % [who, minutes]
		"unmute":
			t.muted_until = 0.0
			gs.notice(t, "[GM] Bạn đã được mở chat.")
			return "Đã mở chat cho %s." % who
		_:
			if gs.auction:
				gs.auction.on_account_banned(acc_id)
			gs.kick(t, "banned", "Tài khoản bị khoá %s. Lý do: %s" % [_duration_text(minutes), reason])
			return "Đã khoá nick %s %s." % [who, _duration_text(minutes)]

static func _duration_text(minutes: int) -> String:
	if minutes % (60 * 24) == 0:
		return "%d ngày" % (minutes / (60 * 24))
	if minutes % 60 == 0:
		return "%d giờ" % (minutes / 60)
	return "%d phút" % minutes

## Sửa hồ sơ server của người chơi `t` rồi gửi bản chuẩn xuống máy họ (profile_changed). Trả câu báo ("!" = lỗi).
func _edit_profile(t, act: String, a: Dictionary) -> String:
	var p: PlayerProfile = t.profile
	var who: String = t.entity.name if t.entity else p.display_name
	var msg := ""
	match act:
		"level":
			var v := int(a.get("value", 0))
			var old := p.level
			p.gm_set_level(v if bool(a.get("abs", false)) else p.level + v)
			if t.entity:
				t.entity.level = p.level
				t.entity.touch()
			msg = "Cấp của %s: %d -> %d." % [who, old, p.level]
		"lead":
			var v := int(a.get("value", 0))
			var max_lead := SocialRules.max_lead_level()
			if max_lead <= 0:
				max_lead = 100
			var old := p.lead_level
			p.lead_level = clampi(v if bool(a.get("abs", false)) else p.lead_level + v, 0, max_lead)
			msg = "Cấp lãnh đạo của %s: %d -> %d." % [who, old, p.lead_level]
		"points":
			var pot := clampi(int(a.get("potential", 0)), -1_000_000, 1_000_000)
			var sk := clampi(int(a.get("skill", 0)), -100_000, 100_000)
			p.potential_points = maxi(0, p.potential_points + pot)
			p.skill_points = maxi(0, p.skill_points + sk)
			msg = "Đã cộng %+d tiềm năng, %+d kỹ năng cho %s (còn %d / %d)." % [pot, sk, who, p.potential_points, p.skill_points]
		"skills":
			var sect := SectRegistry.get_by_id(p.sect_id)
			if sect == null:
				return "!%s chưa vào môn phái." % who
			for skill in sect.skills:
				p.skill_levels[skill.id] = skill.max_level
			msg = "Đã học full %d kỹ năng %s cho %s." % [sect.skills.size(), sect.sect_name, who]
		"reset":
			var res: Dictionary = p.refund_all_points()
			msg = "Đã tẩy tủy %s (hoàn %d tiềm năng, %d kỹ năng)." % [who, int(res.get("potential", 0)), int(res.get("skill", 0))]
		"hkmp":
			if t.trade != null:
				return "!%s đang giao dịch, thử lại sau." % who
			var gid := ItemDatabase.default_gold_group_for_sect(p.sect_id)
			var members: Array[int] = ItemDatabase.get_gold_set_members(gid)
			if members.is_empty():
				members = ItemDatabase.get_gold_set_members(1)
			var n := 0
			for idx in members:
				var item := ItemGenerator.generate_gold(idx, 10)
				if item and p.add_item(item):
					n += 1
			if n == 0:
				return "!Hành trang của %s đã đầy." % who
			msg = "Đã cấp %d món Hoàng Kim Môn Phái cho %s." % [n, who]
		"unlock":
			p.security_hash = ""
			p.security_locked = false
			msg = "Đã xoá mật mã rương bảo vệ của %s." % who
		"camp":
			var camp_id := int(a.get("camp", -1))
			if camp_id < 0 or camp_id > 8:
				return "!Phe không hợp lệ."
			gs.set_camp(t, camp_id)
			return "Đã đổi phe %s sang %s." % [who, Camp.get_camp_name(camp_id)]
		"rename":
			return "!Đổi tên khi online cần làm ở web Admin (tên nhân vật là duy nhất trong cơ sở dữ liệu)."
		_:
			return "!Lệnh GM không hỗ trợ: %s" % act
	gs.profile_changed(t)
	return msg

# ---------------------------------------------------------------- xem tài khoản: tiền + đồ (có nhật ký)

const MONEY_FIELDS := {"gold": "Ngân lượng", "storage_gold": "Tiền rương", "xu": "Tiền Xu", "jade": "Kim Nguyên Bảo"}

func _send_inspect(c, t) -> void:
	var who: String = t.entity.name if t.entity else (t.profile.display_name if t.profile else t.username)
	gs.send_gm(c, {"op": "inspect", "id": str(t.character_id), "name": who, "where": where_of(t),
		"temp": t.pubg_match != 0 or t.lonxon_host != 0, "data": t.profile.to_dict()})

## Nhật ký GM của TÀI KHOẢN người đó (bảng account_gm_logs ở server tài khoản) -> S_GM {op: "logs", id, ok, logs}.
func _send_logs(c, t) -> void:
	await _send_logs_of(c, t.account_id, str(t.character_id))

func _send_logs_of(c, account_id: int, id: String) -> void:
	var r: Dictionary = await gs.account.gm_logs(account_id)
	if not gs.is_connected_conn(c):
		return
	gs.send_gm(c, {"op": "logs", "id": id, "ok": bool(r.get("ok", false)), "logs": r.get("logs", []),
		"msg": str(r.get("message", ""))})

## Tìm món theo uid: {item, where: "bag" | "storage" | "equip", part}; rỗng = không có.
static func find_item(p: PlayerProfile, uid: String) -> Dictionary:
	if uid == "":
		return {}
	for it: ItemInstance in p.inventory:
		if it.uid == uid:
			return {"item": it, "where": "bag", "part": -1}
	for it: ItemInstance in p.storage.inventory:
		if it.uid == uid:
			return {"item": it, "where": "storage", "part": -1}
	for part in p.equipment:
		var it: ItemInstance = p.equipment[part]
		if it and it.uid == uid:
			return {"item": it, "where": "equip", "part": int(part)}
	return {}

## Kiểm tra lệnh còn làm được trên hồ sơ HIỆN TẠI; trả "" = được, không thì câu lỗi ("!" đầu).
static func check_asset_act(p: PlayerProfile, act: String, a: Dictionary) -> String:
	match act:
		"money":
			var f := str(a.get("field", ""))
			if not MONEY_FIELDS.has(f):
				return "!Loại tiền không hợp lệ."
			var amount := int(a.get("amount", 0))
			if amount <= 0:
				return "!Số tiền trừ phải lớn hơn 0."
			var cur := int(p.get(f))
			if amount > cur:
				return "!Chỉ còn %s %s — không trừ %s được." % [InventoryPopup.format_money(cur), MONEY_FIELDS[f], InventoryPopup.format_money(amount)]
		"item_del":
			if find_item(p, str(a.get("uid", ""))).is_empty():
				return "!Món đồ không còn trên người chơi (đã dùng / bán / chuyển)."
		"unequip":
			var found := find_item(p, str(a.get("uid", "")))
			if found.is_empty() or found["where"] != "equip":
				return "!Món đồ không còn đang mặc."
			var spot := p.find_free_spot_any((found["item"] as ItemInstance).get_size())
			if spot.z < 0:
				return "!Hành trang đầy — không tháo vào túi được (có thể xoá thay vì tháo)."
	return ""

## Xoá / tháo đồ, trừ tiền. Thứ tự: (1) chờ DB khớp RAM, (2) kiểm tra, (3) GHI NHẬT KÝ (không ghi được = không làm),
## (4) kiểm tra lại (lúc chờ người chơi có thể đã tiêu / dùng), (5) sửa + lưu ngay, chờ DB ghi xong mới báo thành công.
func _edit_assets(c, t, act: String, a: Dictionary) -> String:
	var who: String = t.entity.name if t.entity else t.profile.display_name
	if t.trade != null:
		return "!%s đang giao dịch — chờ xong rồi thử lại." % who
	if t.stall_open and act != "money":
		return "!%s đang bày bán — đóng quầy rồi mới sửa đồ." % who
	var reason := str(a.get("reason", "")).strip_edges().left(200)
	if reason == "":
		return "!Phải nhập lý do (được ghi vào nhật ký tài khoản)."
	if not await gs.flush_save(t):
		return "!Chưa lưu được hồ sơ người chơi (vừa thoát / đang lưu) — thử lại."
	var p: PlayerProfile = t.profile
	var err := check_asset_act(p, act, a)
	if err != "":
		return err
	var detail := {"act": act}
	var found := {}
	if act == "money":
		var f := str(a["field"])
		detail.merge({"field": f, "field_name": MONEY_FIELDS[f], "amount": int(a["amount"]), "before": int(p.get(f))})
	else:
		found = find_item(p, str(a["uid"]))
		var it: ItemInstance = found["item"]
		detail.merge({"uid": it.uid, "item_name": it.get_display_name(), "where": found["where"], "part": found["part"],
			"item": it.to_dict()})
	var gm_name: String = c.entity.name if c.entity else c.username
	var log_act: String = {"money": "money_take", "item_del": "item_delete", "unequip": "item_unequip"}[act]
	var lr: Dictionary = await gs.account.gm_log(t.account_id, t.character_id, who, log_act, reason, gm_name, c.account_id, detail)
	if not lr.get("ok", false):
		return "!Không ghi được nhật ký lên máy chủ tài khoản (%s) — chưa làm gì." % str(lr.get("message", "lỗi"))
	if not gs.is_connected_conn(t) or t.profile != p:
		return "!Người chơi vừa thoát — chưa làm gì (nhật ký #%d ghi ý định)." % int(lr.get("id", 0))
	err = check_asset_act(p, act, a)
	if err != "":
		return err + " (nhật ký #%d ghi ý định, chưa làm gì)" % int(lr.get("id", 0))
	var msg := ""
	match act:
		"money":
			var f := str(a["field"])
			var amount := int(a["amount"])
			p.set(f, int(p.get(f)) - amount)
			msg = "Đã trừ %s %s của %s (còn %s)." % [InventoryPopup.format_money(amount), MONEY_FIELDS[f], who,
				InventoryPopup.format_money(int(p.get(f)))]
		"item_del":
			found = find_item(p, str(a["uid"]))
			var it: ItemInstance = found["item"]
			match str(found["where"]):
				"bag":
					p.inventory.erase(it)
				"storage":
					p.storage.remove_item(it)
				_:
					p.equipment.erase(int(found["part"]))
					if int(found["part"]) == Equipment.Part.HORSE:
						p.riding = false
					p.equipment_changed.emit()
			msg = "Đã xoá %s của %s." % [it.get_display_name(), who]
		"unequip":
			found = find_item(p, str(a["uid"]))
			var it: ItemInstance = found["item"]
			if not p.unequip(int(found["part"])):
				return "!Hành trang đầy — không tháo được."
			msg = "Đã tháo %s của %s vào hành trang." % [it.get_display_name(), who]
	gs.profile_changed(t)
	if not await gs.flush_save(t):
		return "!%s Nhưng chưa ghi xong vào cơ sở dữ liệu (người chơi vừa thoát?) — kiểm tra lại." % msg
	return msg + " (nhật ký #%d)" % int(lr.get("id", 0))
