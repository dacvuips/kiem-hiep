extends Node
## Vật nhỏ dưới nền dạng 3D (World3DView.make_nature): mọi model trong layouts_nature.json nạp được, đặt đúng chỗ, làm mờ / trả lại đúng.
##   KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/nature_3d_tests.tscn

const View := preload("res://systems/world3d/world_3d_view.gd")

var _fail := 0

func check(test_name: String, ok: bool, info: Variant = "") -> void:
	print(("PASS " if ok else "FAIL ") + test_name + ("" if ok else "  " + str(info)))
	if not ok:
		_fail += 1

func _sprite(pos: Vector2) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = PlaceholderTexture2D.new()
	s.position = pos
	add_child(s)
	return s

func _ready() -> void:
	View.nature_3d = true
	View._load_nature()
	var total: int = View._nature_by_img.size()
	check("có danh sách vật nhỏ", total > 400, total)
	var broken: Array = []
	var heavy: Array = []
	var sunk: Array = []
	for img in View._nature_by_img:
		var e: Dictionary = View._nature_by_img[img]
		var m: Dictionary = View._nature_model(e["file"], e["plant"])
		if m.is_empty():
			broken.append(e["file"])
			continue
		var mesh: Mesh = m["mesh"]
		if mesh.get_surface_count() > 2 or (m["normal"] as Array).size() != (m["faded"] as Array).size():
			heavy.append(e["file"])
		if mesh.get_aabb().position.y < -0.25 or mesh.get_aabb().size.y < 0.01:
			sunk.append([e["file"], mesh.get_aabb()])
	check("mọi model nạp được", broken.is_empty(), broken)
	check("mỗi model 1 lưới, tối đa 2 mặt vật liệu", heavy.is_empty(), heavy)
	check("không model nào chìm dưới đất / dẹt", sunk.is_empty(), sunk)

	var img0 := ""
	for img in View._nature_by_img:
		if View._nature_by_img[img]["plant"] and View._nature_by_img[img]["first"]:
			img0 = img
			break
	var sp := _sprite(Vector2(320, 640))
	var root := View.make_nature(sp, "thu_muc/" + img0 + ".png")
	check("ảnh có model -> 1 lưới", root != null and root.get_child_count() == 1)
	if root != null and root.get_child_count() == 1:
		var mi := root.get_child(0) as MeshInstance3D
		var want := View.to3d(Vector2(320, 640) + (View._nature_by_img[img0]["offset"] as Vector2))
		check("đặt đúng chân vật", mi.position.is_equal_approx(want), [mi.position, want])
		var normal := mi.get_surface_override_material(0)
		View._set_card_faded(mi, true)
		check("che nhân vật -> vật liệu mờ", mi.get_surface_override_material(0) != normal)
		View._set_card_faded(mi, false)
		check("hết che -> trả vật liệu cũ", mi.get_surface_override_material(0) == normal)
		root.free()
	check("ảnh lạ -> dựng như cũ", View.make_nature(sp, "khong_co_anh_nay.png") == null)
	check("cây to không dựng 3D", not View.has_nature("73b7ff7e_3.png"))
	View.nature_3d = false
	check("tắt cờ -> dựng như cũ", View.make_nature(sp, img0) == null)
	View.nature_3d = true
	print("RESULT ", "ALL PASS" if _fail == 0 else "%d FAIL" % _fail)
	get_tree().quit(1 if _fail > 0 else 0)
