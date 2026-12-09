extends Node
## Kiểm tra PuddleField: đọng nước theo thời tiết mưa, tan khi tạnh, phản chiếu chớp, gợn sóng.
##   KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/puddle_field_tests.tscn

const PuddleFieldScript := preload("res://systems/world_env/puddle_field.gd")
const WorldAmbienceScript := preload("res://systems/world_env/world_ambience.gd")

var _fail := 0

func check(test_name: String, ok: bool, info: Variant = "") -> void:
	print(("PASS " if ok else "FAIL ") + test_name + ("" if ok else "  " + str(info)))
	if not ok:
		_fail += 1

func _ready() -> void:
	var pf := PuddleFieldScript.new()
	add_child(pf)
	await get_tree().process_frame

	## 1. Sinh texture vũng nước + vòng gợn sóng + giọt nước
	pf._ensure_textures()
	check("sinh đủ 5 texture vũng nước + ring + drip", pf._texs.size() == PuddleFieldScript.VARIANT_COUNT and pf._ring_tex != null and pf._drip_tex != null, pf._texs.size())

	## 2. Đọng nước nhanh khi mưa sấm chớp (target = 1.0 trong 1.6s)
	for _i in 4:
		pf.update_state(0.4, 1.0, 0.0, Color.WHITE)
	check("mưa sấm chớp: đọng nhanh đạt 1.0 trong 1.6s", is_equal_approx(pf.amount, 1.0), pf.amount)

	## 3. Màu nước phản chiếu khi có tia chớp
	pf.flash = 0.0
	var c_dark: Color = pf._water_color(1.0)
	pf.flash = 1.0
	var c_flash: Color = pf._water_color(1.0)
	check("chớp loé làm vũng nước sáng phản chiếu", c_flash.r > c_dark.r and c_flash.b > c_dark.b, [c_dark, c_flash])

	## 4. Phản chiếu gương khi người / quái đứng trên vũng nước
	pf._puddles = [{"pos": Vector2(200, 200), "scale": 1.5, "threshold": 0.1}]
	check("ngoài vũng nước không phản chiếu", is_zero_approx(pf._reflection_alpha_at(Vector2(600, 600))))
	check("trong vũng nước phản chiếu rõ", pf._reflection_alpha_at(Vector2(200, 200)) > 0.9)

	var actor := Node2D.new()
	actor.global_position = Vector2(200, 200)
	actor.add_to_group("enemies")
	var sp := Sprite2D.new()
	sp.texture = pf._ring_tex
	actor.add_child(sp)
	add_child(actor)
	await get_tree().process_frame
	pf._step_actor_interactions(0.016)
	check("quái đi qua vũng nước tạo dữ liệu phản chiếu gắn đúng vũng", pf._reflections.size() == 1 and pf._puddle_refls.has(0) and PuddleFieldScript.REFL_SHADER_3D != null, pf._reflections.size())
	actor.queue_free()

	## 5. Gợn sóng sinh ra và tan hết sau RIPPLE_LIFE
	pf._spawn_ripple(Vector2(100, 100), 24.0, 0.8)
	check("sinh được gợn sóng", pf._ripples.size() == 1, pf._ripples.size())
	pf._step_ripples(PuddleFieldScript.RIPPLE_LIFE + 0.1)
	check("gợn sóng tan hết sau khi hết thời gian", pf._ripples.is_empty(), pf._ripples.size())

	## 6. Mưa kéo dài -> giữ ổn định ở 1.0, không phình vô hạn
	for _i in 20:
		pf.update_state(0.5, 1.0, 0.0, Color.WHITE)
	check("mưa kéo dài: amount ổn định ở 1.0", is_equal_approx(pf.amount, 1.0), pf.amount)

	## 7. Giọt nước rơi từ tán cây / mái nhà xuống đất
	pf._drip_sources = [{"x0": 80.0, "x1": 160.0, "top_y": 20.0, "bot_y": 140.0}]
	pf.target = 1.0
	pf.amount = 1.0
	pf._drips.append({"x": 120.0, "y": 135.0, "ground_y": 140.0, "vy": 200.0})
	pf._step_canopy_drips(0.1, null, Vector2.ZERO, Vector2(1280, 720))
	check("giọt nước chạm đất tạo vòng bắn nước", pf._drip_splashes.size() >= 1, pf._drip_splashes.size())

	## 8. Tạnh mưa -> rút dần về 0.0
	for _i in 20:
		pf.update_state(0.5, 0.0, 0.0, Color.WHITE)
	check("tạnh mưa: nước rút hết về 0", is_equal_approx(pf.amount, 0.0), pf.amount)

	## 8. WorldAmbience tích hợp PuddleField
	var amb := WorldAmbienceScript.new()
	add_child(amb)
	await get_tree().process_frame
	check("WorldAmbience có PuddleField", amb.puddles != null and is_instance_valid(amb.puddles))

	print("DONE fail=", _fail)
	get_tree().quit(1 if _fail > 0 else 0)
