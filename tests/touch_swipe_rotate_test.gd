extends Node
## Vuốt 1 ngón xoay camera 3D (kiểu PUBG) + chạm nhanh vẫn đi; chuột máy tính KHÔNG xoay.
##   godot --path . --resolution 1280x720 res://tests/touch_swipe_rotate_test.tscn
var runner := false
var _emu_touch_dev := 999
func _input(e: InputEvent) -> void:
	if runner and e is InputEventScreenTouch and e.pressed:
		_emu_touch_dev = e.device
func _ready() -> void:
	if not runner:
		var r = get_script().new()
		r.runner = true
		get_tree().root.add_child.call_deferred(r)
		return
	GameSettings._load()
	GameSettings._render_3d = true
	GameSettings._render_choice_pending = false
	GameManager.game_mode = GameManager.GameMode.MAIN_MAP
	GameManager.field_map = MapCatalog.get_by_id(20)
	GameManager.current_stage = null
	get_tree().change_scene_to_file.call_deferred("res://Main.tscn")
	await get_tree().create_timer(6.0).timeout
	for pop in get_tree().root.find_children("*", "SocialWindow", true, false):
		pop.queue_free()
	for blk in get_tree().root.find_children("SectBlocker", "", true, false):
		blk.get_parent().queue_free()
	await get_tree().create_timer(0.5).timeout
	var ok := true
	var pt := Vector2(640, 250)
	## 1) Chuột thật: bấm-kéo -> không xoay.
	var y0 := World3DView.cam_yaw
	_mouse(pt, true)
	for i in 8:
		var m := InputEventMouseMotion.new()
		m.position = pt + Vector2(10 * (i + 1), 0)
		m.relative = Vector2(10, 0)
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		Input.parse_input_event(m)
		await get_tree().process_frame
	_mouse(pt + Vector2(80, 0), false)
	await get_tree().create_timer(0.4).timeout
	print("emulated touch device=", _emu_touch_dev, " (EMULATION=", InputEvent.DEVICE_ID_EMULATION, ")")
	print("mouse drag yaw delta=", World3DView.cam_yaw - y0)
	if absf(World3DView.cam_yaw - y0) > 0.001:
		ok = false
	## 2) Chạm thật 1 ngón + vuốt -> xoay, touch_rotated.
	var v := World3DView.current
	y0 = World3DView.cam_yaw
	_touch(v, pt, true)
	for i in 10:
		var d := InputEventScreenDrag.new()
		d.index = 0
		d.position = pt + Vector2(-12 * (i + 1), 0)
		d.relative = Vector2(-12, 0)
		v._unhandled_input(d)
	_touch(v, pt + Vector2(-120, 0), false)
	await get_tree().create_timer(0.5).timeout
	print("swipe yaw delta=", World3DView.cam_yaw - y0, " rotated=", World3DView.touch_rotated())
	if absf(World3DView.cam_yaw - y0) < 0.2 or not World3DView.touch_rotated():
		ok = false
	## 3) Chạm nhanh -> không xoay, touch_rotated false (Player đi).
	y0 = World3DView.cam_yaw
	_touch(v, pt, true)
	var d2 := InputEventScreenDrag.new()
	d2.index = 0
	d2.relative = Vector2(3, 0)
	d2.position = pt + Vector2(3, 0)
	v._unhandled_input(d2)
	_touch(v, pt, false)
	await get_tree().create_timer(0.3).timeout
	print("tap yaw delta=", World3DView.cam_yaw - y0, " rotated=", World3DView.touch_rotated())
	if absf(World3DView.cam_yaw - y0) > 0.001 or World3DView.touch_rotated():
		ok = false
	print("RESULT ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)

func _mouse(p: Vector2, down: bool) -> void:
	var b := InputEventMouseButton.new()
	b.button_index = MOUSE_BUTTON_LEFT
	b.pressed = down
	b.position = p
	b.global_position = p
	Input.parse_input_event(b)

func _touch(v: World3DView, p: Vector2, down: bool) -> void:
	var t := InputEventScreenTouch.new()
	t.index = 0
	t.device = 0
	t.pressed = down
	t.position = p
	if down:
		v._unhandled_input(t)
	else:
		v._touch_released(0)
