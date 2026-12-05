extends Node
## Gói S_ARENA "state": ArenaServer._state_for đưa team_a/team_b là thông tin thành viên {cid, name, ...} (không phải số cid).
## Trước đây pack_arena_msg gọi int(Dictionary) -> lỗi, người trong phòng không nhận trạng thái phòng.
##   KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/arena_proto_tests.tscn
var _fail := 0

func check(n: String, c: bool, info: Variant = "") -> void:
	print("PASS " if c else "FAIL ", n, "  ", info)
	if not c: _fail += 1

func _round_trip(msg: Dictionary) -> Dictionary:
	var b := StreamPeerBuffer.new()
	NetProto.pack_arena_msg(b, msg)
	b.seek(0)
	return NetProto.unpack_arena_msg(b)

func _ready() -> void:
	var st := _round_trip({"op": "state", "id": "123456", "mode": 4, "state": "waiting", "left": 0, "spectators": 0,
		"role": "fighter", "my_team": "a",
		"team_a": [{"cid": 111222333, "name": "Hỏa Nhẫn", "level": 120, "sect_id": "hoa_son"}], "team_a_eids": [7],
		"team_b": [{"cid": 444555666, "name": "Lăng Hạo Nhiên"}], "team_b_eids": [9]})
	check("đội A: cid", st.get("team_a", []) == [111222333], st.get("team_a"))
	check("đội A: tên + eid", st.get("team_a_names", []) == ["Hỏa Nhẫn"] and st.get("team_a_eids", []) == [7], st)
	check("đội B: cid + tên", st.get("team_b", []) == [444555666] and st.get("team_b_names", []) == ["Lăng Hạo Nhiên"], st)
	## Dạng cũ (cid số + danh sách tên riêng) vẫn chạy.
	var old := _round_trip({"op": "state", "id": "1", "team_a": [5], "team_a_eids": [1], "team_a_names": ["A"], "team_b": []})
	check("dạng cũ cid số", old.get("team_a", []) == [5] and old.get("team_a_names", []) == ["A"], old)
	var ac: GDScript = load("res://net/client/arena_client.gd")
	check("arena_client.gd biên dịch được", ac != null and ac.can_instantiate())
	print("RESULT fail=", _fail)
	get_tree().quit(1 if _fail > 0 else 0)
