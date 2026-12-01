extends Node
## Phi phong hiện trên nhân vật (lớp 16 gốc, KNpcRes::SetArmor): món -> mã hình theo cấp, lớp có hình + có thứ tự vẽ,
## đi qua mạng (NetProto v9), server tính đúng cho người khác thấy.  godot --headless --path . res://tests/mantle_look_tests.tscn

var _passes := 0
var _fails := 0

func _ready() -> void:
	print("\n--- TEST PHI PHONG TRÊN NHÂN VẬT ---")
	for gender in ["male", "female"]:
		_test_gender(gender)
	_test_proto()
	_test_server_look()
	print("RESULT %d/%d" % [_passes, _passes + _fails])
	get_tree().quit(0 if _fails == 0 else 1)

func _test_gender(gender: String) -> void:
	var data := AvatarData.get_for(gender)
	check("%s: có lớp phi phong số 16" % gender, int(data.data.get("layer_ids", {}).get("mantle", -1)) == 16)
	var seen := {}
	for lv in range(1, 8):
		var res := data.res_for_mantle(lv)
		check("%s: phi phong cấp %d có hình" % [gender, lv], res >= 0)
		seen[res] = true
	check("%s: 7 cấp là 7 mẫu khác nhau" % gender, seen.size() == 7)
	check("%s: cấp quá cao lùi về cấp 7" % gender, data.res_for_mantle(9) == data.res_for_mantle(7))
	check("%s: không có cấp -> không vẽ" % gender, data.res_for_mantle(0) == -1)

	var equipped := {}
	check("%s: chưa khoác -> mantle -1" % gender, int(Equipment.get_appearance(equipped, gender, false).get("mantle", 0)) == -1)
	var mantle := ItemGenerator.generate(ItemDatabase.Detail.MANTLE, 0, 5, 0, [])
	check("%s: tạo được phi phong cấp 5" % gender, mantle != null)
	if mantle == null:
		return
	equipped[Equipment.Part.MANTLE] = mantle
	var look := Equipment.get_appearance(equipped, gender, false)
	check("%s: ngoại hình có mã phi phong cấp 5" % gender, int(look.get("mantle", -1)) == data.res_for_mantle(5))

	var av := CharacterAvatar.new()
	av.gender = gender
	add_child(av)
	av.set_appearance(look["helm"], look["armor"], look["weapon"], -1, int(look["mantle"]))
	for action in ["stand", "run", "attack", "cast", "sit", "jump"]:
		av.play(action)
		var layer: Sprite2D = av._layers.get(16)
		check("%s: lớp phi phong hiện khi %s" % [gender, action], layer != null and layer.visible and layer.texture != null)
	for d in 8:
		av.set_direction8(d)
		var order := data.get_draw_order(av._vltk_action, d, 0)
		check("%s: hướng %d có thứ tự vẽ cho phi phong" % [gender, d], order.has(16.0) or order.has(16))
	## Cưỡi ngựa: vẫn khoác phi phong (gốc vẽ lớp 16 cả khi cưỡi).
	var horse_res: int = data.data.get("exported", {}).get("horse", [-1])[0]
	av.set_appearance(look["helm"], look["armor"], look["weapon"], horse_res, int(look["mantle"]))
	av.play("stand")
	check("%s: cưỡi ngựa vẫn có phi phong" % gender, av._layers[16].visible)
	av.set_appearance(look["helm"], look["armor"], look["weapon"], -1, -1)
	check("%s: tháo phi phong -> ẩn lớp" % gender, not av._layers[16].visible)
	av.queue_free()

func _test_proto() -> void:
	var b := StreamPeerBuffer.new()
	NetProto.put_look(b, {"gender": 1, "helm": 3, "armor": 4, "weapon": 5, "horse": -1, "mantle": 9, "aura_state": 7})
	b.seek(0)
	var got := NetProto.get_look(b)
	check("NetProto: phi phong qua mạng", int(got.get("mantle", -1)) == 9)
	check("NetProto: các mã khác vẫn đúng", int(got["helm"]) == 3 and int(got["horse"]) == -1 and int(got["aura_state"]) == 7)
	check("NetProto: đọc hết gói", b.get_available_bytes() == 0)
	var b2 := StreamPeerBuffer.new()
	NetProto.put_look(b2, {"helm": 1})
	b2.seek(0)
	check("NetProto: thiếu phi phong -> -1", int(NetProto.get_look(b2).get("mantle", 0)) == -1)

func _test_server_look() -> void:
	var p := PlayerProfile.new()
	p.equipment[Equipment.Part.MANTLE] = ItemGenerator.generate(ItemDatabase.Detail.MANTLE, 0, 7, p.get_element(), [])
	var gender := "female" if p.gender == PlayerProfile.Gender.FEMALE else "male"
	var look := GameServer.look_from_profile(p.to_dict())
	check("Server tính ngoại hình có phi phong cấp 7", int(look.get("mantle", -1)) == AvatarData.get_for(gender).res_for_mantle(7))

func check(name: String, ok: bool) -> void:
	if ok:
		_passes += 1
		print("PASS ", name)
	else:
		_fails += 1
		print("FAIL ", name)
