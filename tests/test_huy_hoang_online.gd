extends "res://tests/field_tests.gd"
## Phòng hái Quả Huy Hoàng trên field server (cùng cách chạy field_tests; server đặt HUY_HOANG_SHIFT để đang trong đợt).

func run() -> void:
	var a := await make_bot("h")
	var b := await make_bot("k")
	check("2 bot vào field server", a.in_world and b.in_world, [a.in_world, b.in_world, a.error_code, b.error_code])
	if not (a.in_world and b.in_world):
		return
	var ra := await field(a, FieldServer.OP_FRUIT, {"map_id": 182})
	check("vào map hái quả", ra.get("op") == "room", ra)
	var rb := await field(b, FieldServer.OP_FRUIT, {"map_id": 182})
	check("người thứ 2 vào chung phòng", rb.get("id") == ra.get("id"), [ra.get("id"), rb.get("id")])
	await sleep(0.5)
	await wait_until(func() -> bool: return sees_player(a, b) and sees_player(b, a), 5.0)
	check("2 người thấy nhau trong map", sees_player(a, b) and sees_player(b, a), [a.known.size(), b.known.size()])
	check("server gửi trạng thái quả", a.field_msgs.any(func(m): return m.get("op") == "fruit"))
	await sleep(3.0)
	check("map hái quả không có quái", monsters_of(a).is_empty(), monsters_of(a).size())
	var n := a.field_msgs.size()
	a.field(FieldServer.OP_FRUIT_PICK, {"i": 0})
	await wait_until(func() -> bool: return a.field_msgs.slice(n).any(func(m): return m.get("op") == "fruit_wait"), 5.0)
	var replies := a.field_msgs.slice(n).filter(func(m): return m.get("op") == "fruit_wait")
	check("server từ chối hái khi không đủ điều kiện", not replies.is_empty(), a.field_msgs.slice(n))
	if not replies.is_empty():
		print("   lý do: ", replies[0].get("msg"))
