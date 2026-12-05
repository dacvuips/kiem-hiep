extends Node
## Logic ArenaServer bằng GameServer GIẢ: Đại hội / Liên đấu đủ 2 người vẫn chờ, cả 2 bấm Sẵn sàng mới vào chuẩn bị + đếm giờ;
## 1 người chết (GameServer gọi on_died TRƯỚC khi gắn cờ chết) -> trận kết thúc ngay, đúng người thắng; Tự tìm đối thủ cũng có phe.
##   KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/arena_ready_tests.tscn
var _fail := 0

func check(n: String, c: bool, info: Variant = "") -> void:
	print("PASS " if c else "FAIL ", n, "  ", info)
	if not c: _fail += 1

class FakeConn:
	var character_id := 0
	var profile: PlayerProfile
	var entity: ServerEntity
	var view_cell := Vector2i.ZERO
	var msgs: Array = []
	var kicked := ""
	func last(op: String) -> Dictionary:
		for i in range(msgs.size() - 1, -1, -1):
			if str(msgs[i].get("op")) == op:
				return msgs[i]
		return {}

class FakeAccount:
	var server_id := 1
	var reports: Array = []
	func report_arena(st: Dictionary) -> void:
		reports.append(st)

class FakeGs:
	var t := 0.0
	var grid: MapGrid
	var account := FakeAccount.new()
	var _by_character := {}
	var _players_by_eid := {}
	func _env(_k: String, d: String) -> String:
		return d
	func now() -> float:
		return t
	func in_world_conns() -> Array:
		return _by_character.values()
	func send(c, b: StreamPeerBuffer) -> void:
		var r := NetProto.reader(b.data_array)
		if r.get_u8() == NetProto.S_ARENA:
			c.msgs.append(NetProto.unpack_arena_msg(r))
	func teleport(c, p: Vector2) -> void:
		c.entity.pos = p
	func kick(c, code: String, _m: String) -> void:
		c.kicked = code

var gs := FakeGs.new()
var arena: ArenaServer

func _conn(cid: int, n: String) -> FakeConn:
	var c := FakeConn.new()
	c.character_id = cid
	c.profile = PlayerProfile.new()
	c.profile.display_name = n
	c.profile.level = 100
	c.profile.sect_id = "hoa_son"
	c.entity = ServerEntity.new()
	c.entity.eid = cid % 1000
	c.entity.hp = 100
	gs._by_character[cid] = c
	gs._players_by_eid[c.entity.eid] = c
	return c

func _op(c, op: int, args: Dictionary = {}) -> void:
	var b := StreamPeerBuffer.new()
	b.put_u8(op)
	NetProto.put_str(b, JSON.stringify(args))
	b.seek(0)
	arena.on_arena(c, b)

func _room(c) -> Dictionary:
	return arena.rooms.get(arena.room_of.get(c.character_id, ""), {})

func _ready() -> void:
	gs.grid = MapGrid.load_from(PkRules.ARENA_DIR)
	arena = ArenaServer.new(gs)
	var a := _conn(111111111, "Hỏa Nhẫn")
	var b := _conn(222222222, "Lăng Hạo Nhiên")

	## 1) Tạo + vào phòng Liên đấu: đủ 2 người vẫn chờ Sẵn sàng.
	_op(a, ArenaServer.OP_CREATE, {"mode": PkRules.Mode.LIEN_DAU})
	var id := str(_room(a).get("id", ""))
	_op(b, ArenaServer.OP_JOIN, {"room": id})
	check("đủ 2 người: vẫn chờ (chưa vào trận)", str(_room(a).get("state")) == ArenaServer.WAITING, _room(a).get("state"))
	var st: Dictionary = b.last("state")
	check("gói trạng thái có tên người đấu", st.get("fighters", []) == ["Hỏa Nhẫn", "Lăng Hạo Nhiên"], st.get("fighters"))
	check("gói trạng thái: chưa ai sẵn sàng", st.get("team_a_ready", []) == [false] and st.get("team_b_ready", []) == [false], st)
	_op(a, ArenaServer.OP_READY, {"ready": true})
	check("1 người sẵn sàng: vẫn chờ", str(_room(a).get("state")) == ArenaServer.WAITING)
	check("gói trạng thái: A đã sẵn sàng", (b.last("state").get("team_a_ready", []) as Array) == [true], b.last("state"))
	_op(b, ArenaServer.OP_READY, {"ready": true})
	check("cả 2 sẵn sàng: vào chuẩn bị", str(_room(a).get("state")) == ArenaServer.PREPARE, _room(a).get("state"))

	## 2) Hết chuẩn bị -> đánh; B chết (cờ chết chưa gắn lúc on_died) -> A thắng ngay.
	arena.tick(float(PkRules.PREPARE_SEC) + 0.1)
	check("hết chuẩn bị: đang đánh", str(_room(a).get("state")) == ArenaServer.FIGHT, _room(a).get("state"))
	arena.on_died(b)
	check("B chết: trận kết thúc", str(_room(a).get("state")) == ArenaServer.ENDED, _room(a).get("state"))
	check("A thắng", bool(a.last("result").get("win", false)) and not bool(b.last("result").get("win", true)), [a.last("result"), b.last("result")])

	## 3) Lỡ on_died không tới: tick thấy cờ chết -> kết thúc.
	var c := _conn(333333333, "Ba")
	var d := _conn(444444444, "Bốn")
	_op(c, ArenaServer.OP_CREATE, {"mode": PkRules.Mode.LIEN_DAU})
	_op(d, ArenaServer.OP_JOIN, {"room": str(_room(c).get("id", ""))})
	_op(c, ArenaServer.OP_READY, {"ready": true})
	_op(d, ArenaServer.OP_READY, {"ready": true})
	arena.tick(float(PkRules.PREPARE_SEC) + 0.1)
	c.entity.flags |= NetProto.FLAG_DEAD
	arena.tick(0.1)
	check("tick: phe chết hết -> kết thúc, D thắng", str(_room(c).get("state")) == ArenaServer.ENDED and bool(d.last("result").get("win", false)),
		[_room(c).get("state"), d.last("result")])

	## 4) Tự tìm đối thủ: người vào sau có phe B, chờ Sẵn sàng.
	var e := _conn(555555555, "Năm")
	var f := _conn(666666666, "Sáu")
	_op(e, ArenaServer.OP_MATCH, {"mode": PkRules.Mode.LIEN_DAU})
	_op(f, ArenaServer.OP_MATCH, {"mode": PkRules.Mode.LIEN_DAU})
	var r4 := _room(f)
	check("tự tìm: 2 người 2 phe", (r4.get("team_a", []) as Array).size() == 1 and (r4.get("team_b", []) as Array).size() == 1, r4)
	check("tự tìm: chờ Sẵn sàng", str(r4.get("state")) == ArenaServer.WAITING, r4.get("state"))

	## 5) Thách đấu (chủ phòng bấm Bắt đầu): chủ phòng mặc định sẵn sàng như cũ.
	var g := _conn(777777777, "Bảy")
	_op(g, ArenaServer.OP_CREATE, {"mode": PkRules.Mode.THACH_DAU, "team_size": 1})
	check("Thách đấu: chủ phòng sẵn sàng sẵn", bool((_room(g).get("ready", {}) as Dictionary).get(g.character_id, false)), _room(g).get("ready"))

	print("RESULT fail=", _fail)
	get_tree().quit(1 if _fail > 0 else 0)
