extends Node
## Kiểm tra chuyển động tuỳ chọn của model vật thể map (World3DView.start_structure_anim):
## file có đoạn chuyển động -> phát lặp, lệch nhịp theo vị trí, chỉ chạy khi trên màn hình; không có -> đứng yên.
##   KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/structure_anim_tests.tscn

const View := preload("res://systems/world3d/world_3d_view.gd")

var _fail := 0

func check(test_name: String, ok: bool, info: Variant = "") -> void:
	print(("PASS " if ok else "FAIL ") + test_name + ("" if ok else "  " + str(info)))
	if not ok:
		_fail += 1

func _make_model(anim_names: Array) -> Node3D:
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.name = "Than"
	mi.mesh = BoxMesh.new()
	root.add_child(mi)
	if anim_names.is_empty():
		return root
	var player := AnimationPlayer.new()
	root.add_child(player)
	var lib := AnimationLibrary.new()
	for n in anim_names:
		var a := Animation.new()
		a.length = 2.0
		var t := a.add_track(Animation.TYPE_VALUE)
		a.track_set_path(t, NodePath("Than:rotation:z"))
		a.track_insert_key(t, 0.0, 0.0)
		a.track_insert_key(t, 1.0, 0.3)
		a.track_insert_key(t, 2.0, 0.0)
		lib.add_animation(n, a)
	player.add_animation_library("", lib)
	return root

func _ready() -> void:
	## 1. Nhà / tường: không có chuyển động -> không làm gì
	var house := _make_model([])
	add_child(house)
	check("model không có chuyển động: đứng yên", View.start_structure_anim(house, Vector2(10, 20)) == null)
	check("model không chuyển động: không gắn AnimVis", house.get_node_or_null("AnimVis") == null)

	## 2. Cây có đoạn "wind": phát lặp, ưu tiên tên, bỏ RESET
	var tree := _make_model(["RESET", "sway_extra", "wind"])
	add_child(tree)
	var p := View.start_structure_anim(tree, Vector2(100, 200))
	check("cây: trả về AnimationPlayer", p != null)
	check("cây: ưu tiên đoạn 'wind'", p != null and p.current_animation == "wind", p.current_animation if p else "")
	check("cây: đặt lặp", p != null and p.get_animation("wind").loop_mode == Animation.LOOP_LINEAR)
	check("cây: có AnimVis với khung bao", tree.get_node_or_null("AnimVis") != null and (tree.get_node("AnimVis") as VisibleOnScreenNotifier3D).aabb.size != Vector3.ZERO)
	check("cây: chưa thấy trên màn hình thì tạm dừng", p != null and not p.active)

	## 3. Không có tên ưu tiên -> lấy đoạn đầu khác RESET
	var flag := _make_model(["RESET", "co_bay"])
	add_child(flag)
	var p2 := View.start_structure_anim(flag, Vector2(5, 5))
	check("cờ: lấy đoạn đầu khác RESET", p2 != null and p2.current_animation == "co_bay", p2.current_animation if p2 else "")

	## 4. Lệch nhịp theo vị trí
	var a := _make_model(["idle"])
	var b := _make_model(["idle"])
	add_child(a)
	add_child(b)
	var pa := View.start_structure_anim(a, Vector2(320, 480))
	var pb := View.start_structure_anim(b, Vector2(352, 496))
	check("2 cây khác chỗ: lệch nhịp", pa != null and pb != null and absf(pa.current_animation_position - pb.current_animation_position) > 0.01,
		[pa.current_animation_position if pa else -1, pb.current_animation_position if pb else -1])

	## 5. Model thật: cây 0e46cecc_13 (img2threejs) - unlit + cắt alpha + clip "wind"; hiển thị màu mềm + bản sao đổ bóng
	var real := Model3DLoader._load_scene("res://data/avatar3d/structures/0e46cecc_13.glb")
	check("cây thật: nạp được GLB", real != null)
	if real != null:
		add_child(real)
		var rp := Model3DLoader._find_player(real)
		check("cây thật: có đoạn 'wind'", rp != null and rp.has_animation("wind"), rp.get_animation_list() if rp else [])
		var meshes: Array = []
		View._collect_mesh_instances(real, meshes)
		var m0 := (meshes[0] as MeshInstance3D).get_active_material(0) as BaseMaterial3D if not meshes.is_empty() else null
		check("cây thật: vật liệu unlit + cắt alpha", m0 != null and m0.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED
			and m0.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR, [m0.shading_mode, m0.transparency] if m0 else null)
		View.soft_alpha_display(real)
		var ok_soft := true
		var twins := 0
		for mi: MeshInstance3D in meshes:
			var tw := mi.get_node_or_null(str(mi.name) + "_bong") as MeshInstance3D
			if tw == null:
				ok_soft = false
				continue
			twins += 1
			var sm := mi.get_active_material(0) as BaseMaterial3D
			var shm := tw.get_active_material(0) as BaseMaterial3D
			ok_soft = ok_soft and mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF \
				and tw.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY \
				and sm.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS \
				and shm.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		check("cây thật: mọi lưới vẽ màu mềm + có bản sao chỉ đổ bóng", ok_soft and twins == meshes.size(), [twins, meshes.size()])
		var crown := real.find_child("crown", true, false)
		check("cây thật: bản sao bóng nằm trong tán lắc gió", crown != null and crown.find_child("*_bong", true, false) != null)
		var rp2 := View.start_structure_anim(real, Vector2(1, 2))
		check("cây thật: phát đoạn 'wind'", rp2 != null and rp2.current_animation == "wind")

	## 6. Công trình theo bố cục (layouts.json): mảnh nào của cụm cũng tính ra cùng 1 gốc ảnh ráp (giả lập đã gắn map)
	View._load_layouts()
	if not View._layouts.has("0c463014") and View._layout_unattached.has("0c463014"):
		var L: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(View.LAYOUTS_FILE))["models"]["0c463014"]
		View._layouts["0c463014"] = L
		for lp in L["pieces"]:
			if not View._layout_by_img.has(lp["img"]):
				View._layout_by_img[lp["img"]] = []
			View._layout_by_img[lp["img"]].append({"name": "0c463014", "x": float(lp["x"]), "y": float(lp["y"])})
	var keys := []
	for piece in [["0c463014_0", Vector2(0, 6)], ["0c463014_1", Vector2(80, 0)]]:
		var hh := Node2D.new()
		hh.set_meta("img", "res://world/maps/shared_sprites/%s.png" % piece[0])
		var sp := Sprite2D.new()
		sp.position = Vector2(1000, 2000) + piece[1]
		hh.add_child(sp)
		add_child(hh)
		keys.append(View._layout_piece(hh, sp).get("key", ""))
	check("bố cục: 2 mảnh tháp canh cùng khoá cụm", keys[0] == "0c463014@1000,2000" and keys[1] == keys[0], keys)
	var lone := Node2D.new()
	lone.set_meta("img", "res://world/maps/shared_sprites/0e46cecc_13.png")
	var lsp := Sprite2D.new()
	lone.add_child(lsp)
	add_child(lone)
	check("bố cục: ảnh không thuộc cụm -> không", View._layout_piece(lone, lsp).is_empty())

	## 7. Gom cụm lệch vài px: 1 vách = 1 model; vách khác sát bên (trùng ảnh) và mảnh ở xa = cụm riêng
	var v: Variant = View.new()
	var join := func(img: String, o: Vector2) -> Node3D:
		var rn := Node3D.new()
		add_child(rn)
		v._attach_layout(rn, {"key": "%s@%s" % [img, o], "name": "0c463014", "origin": o, "img": img})
		return rn
	var r0: Node3D = join.call("0c463014_0", Vector2(1000, 2000))
	var r1: Node3D = join.call("0c463014_1", Vector2(1002, 1999))
	check("gom cụm: mảnh lệch 2 px vào cùng cụm, 1 model", (v._layout_clusters["0c463014"] as Array).size() == 1
		and r0.has_meta("layout_owner") and not r1.has_meta("layout_owner"))
	var r2: Node3D = join.call("0c463014_0", Vector2(1005, 2000))
	check("gom cụm: trùng ảnh sát bên -> cụm riêng", (v._layout_clusters["0c463014"] as Array).size() == 2 and r2.has_meta("layout_owner"))
	var r3: Node3D = join.call("0c463014_1", Vector2(1040, 2000))
	check("gom cụm: mảnh ở xa -> cụm riêng", (v._layout_clusters["0c463014"] as Array).size() == 3 and r3.has_meta("layout_owner"))
	r0.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	check("gom cụm: mảnh giữ model bị gỡ -> mảnh kia nhận model, đúng gốc cũ", r1.has_meta("layout_owner")
		and (r1.get_meta("layout") as Dictionary)["origin"] == Vector2(1000, 2000))
	View._layouts["0c463014"] = (View._layouts["0c463014"] as Dictionary).duplicate()
	View._layouts["0c463014"]["maps"] = ["map_202"]
	View._layout_map = "map_117"
	var off := not View._layout_on_map("0c463014")
	View._layout_map = "map_202"
	check("gắn riêng 1 map: map khác không hiện, đúng map thì hiện", off and View._layout_on_map("0c463014"))
	v.free()

	## 8. Bản cắt: chỗ map chỉ dùng một phần số mảnh -> model "<tên>_c<mảnh>"; chỗ khác / map khác -> không dùng bản cắt
	var bad: Array = []
	var n_cut := 0
	for base in View._layouts:
		for row in ((View._layouts[base] as Dictionary).get("cuts", {}) as Dictionary).get("map_202", []):
			n_cut += 1
			var cn := str(row[2])
			var o := Vector2(row[0], row[1])
			for pc in (View._layouts.get(cn, {"pieces": []}) as Dictionary)["pieces"]:
				if View._layout_cut(base, pc["img"], o + Vector2(3, -2)) != cn or View._layout_cut(base, pc["img"], o + Vector2(400, 0)) == cn:
					bad.append([base, cn])
			for pc in View._layouts[base]["pieces"]:   ## mảnh map không dùng thì không được nhận bản cắt này
				var inside: bool = (View._layouts[cn]["pieces"] as Array).any(func(q): return q["img"] == pc["img"])
				if not inside and View._layout_cut(base, pc["img"], o) == cn:
					bad.append([base, cn, pc["img"]])
	check("bản cắt map_202: đúng chỗ, đúng mảnh", n_cut > 0 and bad.is_empty(), [n_cut, bad])
	View._layout_map = "map_117"
	check("bản cắt: map khác không dùng", View._layout_cut("27e83786", "27e83786_0", Vector2(52683, 45911)) == "")

	print("RESULT " + ("OK" if _fail == 0 else "FAIL %d" % _fail))
	get_tree().quit(1 if _fail > 0 else 0)
