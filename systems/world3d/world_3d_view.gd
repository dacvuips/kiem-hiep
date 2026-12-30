extends Node
class_name World3DView
## CHẾ ĐỘ 3D của map đánh quái (Cài đặt -> "Map đánh quái dạng 3D"). Chỉ là LỚP HIỂN THỊ: mọi thứ vẫn chạy ở bản 2D
## (vị trí quái / người chơi / đạn lấy từ server như cũ, combat y nguyên). Mỗi khung hình đọc lại thế giới 2D rồi đặt
## KHỐI 3D tương ứng — sau này thay khối bằng model (xem make_* bên dưới, mỗi loại 1 hàm).
##
## Đọc từ đâu:
##   - Mặt đất: ảnh nền vùng (VltkMap._g_base), mảng phủ (_g_covers), vật nằm sát đất (_g_flat) -> tấm phẳng dán ảnh.
##   - Nhà / cây / tường: holder ảnh tĩnh trong objects_root / above_root -> khối hộp, màu = màu trung bình của ảnh.
##   - Nhân vật / quái / NPC / người chơi khác: CharacterBody2D hoặc nhóm enemies/player/other_players/allies/npc_actor.
##   - Chiêu: VltkMissile / VltkEffect / Projectile -> CHÉP FRAME 2D (ActorFrames3D, cộng sáng như 2D); LightningBeam -> tia 3D.
##   - Xác quái (MonsterCorpse) -> chép frame chết; đồ rơi (GroundDrop, vẽ tay bằng _draw) -> cầu nhỏ; số sát thương -> chữ 3D.
## Toạ độ: logic VLTK (x, 2·y màn hình) -> 3D (x·PX, z·PX, y_logic·PX); 1 đơn vị 3D = 100 px logic.
## Camera nghiêng 30° (cos 30° ≈ 0,866 = hệ số độ cao Z_SCREEN gốc) nên khung nhìn gần giống bản 2D; hướng Bắc ở trên
## như 2D để joystick / phím đi đúng chiều.
##
## Bấm chuột trên map: Player gọi World3DView.mouse_world() thay vì get_global_mouse_position() -> tia từ camera 3D chạm
## khối nhân vật (chọn mục tiêu) hoặc mặt đất (đi tới) rồi đổi về toạ độ 2D.

const PX := 0.01
const Z_SCREEN := 0.866          ## độ cao Z -> lệch màn hình (VltkMath.Z_SCREEN)
const PITCH_DEG := 30.0
const FOV := 40.0
const BASE_DIST := 10.0          ## khoảng camera ở zoom 1 (2D): thấy bề ngang ~ như bản 2D
const SCAN_INTERVAL := 0.25      ## quét vật thể tĩnh / mặt đất mới nạp (giây)

static var current: World3DView
## Góc camera (giữ qua các lần vào map). yaw 0 = nhìn về Bắc như bản 2D.
static var cam_yaw := 0.0
static var cam_pitch_deg := PITCH_DEG
const PITCH_MIN := 12.0   ## góc thấp nhất (giữ đường chân trời ở ~21% phía trên màn hình)
const PITCH_MAX := 45.0   ## góc cao nhất (nhìn chéo từ trên xuống, không bị chúi thẳng đứng)

var _world: VltkWorld
var _container: SubViewportContainer
var _vp: SubViewport
var _cam: Camera3D
var _sun: DirectionalLight3D
var _env: Environment
var _sky_mat: ShaderMaterial
var _edge_mesh: MeshInstance3D
var _edge_mat: ShaderMaterial
var _edge_map: VltkMap = null
const SKY_SHADER := preload("res://systems/world3d/sky_3d.gdshader")
const MAP_EDGE_SHADER := preload("res://systems/world3d/map_edge_3d.gdshader")
const INDOOR_DARK := Color(0.02, 0.025, 0.045)   ## nền / sương xa trong động (khớp sky_3d.gdshader indoor)
var _root3d: Node3D
var _ground_root: Node3D
var _static_root: Node3D
var _dyn_root: Node3D
var _scan_t := 0.0

var _ground := {}     ## instance id (Sprite2D / holder 2D) -> Node3D
var _ground_seq := 0  ## nâng mỗi tấm nền 1 chút (thứ tự nạp) để chỗ 2 tấm chồng nhau không nhấp nháy
var _floor: MeshInstance3D   ## nền dự phòng dưới cùng (như ảnh trời / nền của bản 2D) — chỗ vùng chưa nạp không bị đen
var _statics := {}    ## instance id holder -> Node3D
var _dynamic := {}    ## instance id -> {"src": Node2D, "node": Node3D, "kind": String, ...}
var _range_ring3d: MeshInstance3D
var _range_radius3d := -1.0
var _move_marker3d: Node3D
var _move_outer3d: MeshInstance3D
var _move_inner3d: MeshInstance3D
var _aim_arrow3d: MeshInstance3D
var _aim_arrow_mat: StandardMaterial3D
var _target_ring3d: Node3D        ## vòng đỏ dưới chân mục tiêu đang chọn (bản 3D của TargetRing) — 1 node dùng lại
var _target_arcs3d: MeshInstance3D

static var _mat_cache := {}
static var _color_cache := {}    ## texture rid -> Color trung bình
static var _box := BoxMesh.new()

## ---------- bật / tắt ----------

## Gọi khi vào map và khi đổi cài đặt: bật thì dựng, tắt thì gỡ.
static func sync() -> void:
	var want := GameSettings.render_3d() and VltkWorld.current != null and is_instance_valid(VltkWorld.current)
	if want and (current == null or not is_instance_valid(current)):
		var v := World3DView.new()
		v.name = "World3DView"
		VltkWorld.current.add_child(v)
	elif not want and current != null and is_instance_valid(current):
		current.queue_free()
		current = null

static func is_active() -> bool:
	return current != null and is_instance_valid(current) and current.is_inside_tree()

## Đưa góc nhìn camera 3D về gốc ban đầu giống 2D (nhìn hướng Bắc 0°, nghiêng 30°); giữ nguyên chế độ 3D.
static func reset_camera() -> void:
	cam_yaw = 0.0
	cam_pitch_deg = PITCH_DEG
	if current != null and is_instance_valid(current):
		current._yaw_pending = 0.0
		current._pitch_pending = 0.0
		current._update_camera()

func _ready() -> void:
	current = self
	_world = get_parent() as VltkWorld
	_build_viewport()

func _exit_tree() -> void:
	for l in _num_pool:   ## nằm ngoài cây -> tự giải phóng
		l.free()
	_num_pool.clear()
	_set_load_radius(-1)   ## trả bán kính nạp bản đồ về như 2D
	_sync_2d(false)
	if current == self:
		current = null
	if _container != null and is_instance_valid(_container):
		_container.queue_free()


func _build_viewport() -> void:
	_container = SubViewportContainer.new()
	_container.name = "World3D"
	_container.stretch = true
	_container.mouse_filter = Control.MOUSE_FILTER_IGNORE   ## chuột đi thẳng xuống game (Player._unhandled_input)
	_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.msaa_3d = Viewport.MSAA_2X
	_container.add_child(_vp)
	## Nằm DƯỚI mọi HUD: con đầu tiên của CanvasLayer "UI" trong Main (HUD khác ở layer cao hơn). Không có thì layer riêng.
	var ui := get_tree().current_scene.get_node_or_null("UI") if get_tree().current_scene != null else null
	if ui is CanvasLayer:
		ui.add_child(_container)
		ui.move_child(_container, 0)
	else:
		var layer := CanvasLayer.new()
		layer.layer = 1
		layer.name = "World3DLayer"
		add_child(layer)
		layer.add_child(_container)
	_container.visibility_changed.connect(_sync_2d)

	_root3d = Node3D.new()
	_vp.add_child(_root3d)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	_env = env.environment
	## BẦU TRỜI thay nền đen: hạ camera thấp / map nhỏ thì phía chân trời là trời xanh có mây trôi (sky_3d.gdshader).
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = SKY_SHADER
	var sky := Sky.new()
	sky.sky_material = _sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	env.environment.background_mode = Environment.BG_SKY
	env.environment.sky = sky
	env.environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	## Sương xa (theo độ sâu): mép bản đồ / mặt đất xa nhạt dần vào màu chân trời -> không thấy đường cắt đất - trời.
	env.environment.fog_enabled = true
	env.environment.fog_mode = Environment.FOG_MODE_DEPTH
	env.environment.fog_density = 1.0
	env.environment.fog_sky_affect = 0.0
	env.environment.fog_depth_curve = 1.6
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.7, 0.7, 0.72)
	env.environment.ambient_light_energy = 0.9
	_root3d.add_child(env)
	var sun := DirectionalLight3D.new()
	_sun = sun
	sun.basis = Basis.looking_at(sun_dir(), Vector3.UP)   ## -Z của đèn = hướng nắng chiếu (xem _shadow_caster)
	sun.light_energy = 0.8
	sun.shadow_enabled = true
	sun.shadow_bias = 0.02
	sun.shadow_normal_bias = 0.0
	sun.shadow_blur = 1.5
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 40.0
	_root3d.add_child(sun)
	_ground_root = Node3D.new()
	_static_root = Node3D.new()
	_dyn_root = Node3D.new()
	_root3d.add_child(_ground_root)
	_root3d.add_child(_static_root)
	_root3d.add_child(_dyn_root)
	_build_ground_indicators()
	_floor = MeshInstance3D.new()
	var fp := PlaneMesh.new()
	fp.size = Vector2(400, 400)
	_floor.mesh = fp
	_floor.material_override = _color_material(Color(0.30, 0.26, 0.20))
	_floor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_root3d.add_child(_floor)
	## Lớp sương mây trắng xóa đường cắt thẳng ở 4 mép bản đồ & phủ biển mây bên ngoài (như MapEdge2D ở bản 2D).
	_edge_mat = ShaderMaterial.new()
	_edge_mat.shader = MAP_EDGE_SHADER
	_edge_mat.render_priority = -40
	_edge_mesh = MeshInstance3D.new()
	_edge_mesh.name = "MapEdge3D"
	var ep := PlaneMesh.new()
	ep.size = Vector2(400, 400)
	_edge_mesh.mesh = ep
	_edge_mesh.material_override = _edge_mat
	_edge_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_edge_mesh.visible = false
	_root3d.add_child(_edge_mesh)
	_cam = Camera3D.new()
	_cam.fov = FOV
	_cam.far = 200.0
	_root3d.add_child(_cam)

## ---------- xoay góc nhìn ----------
## Xoay camera (không có nút trên màn hình):
##   - Điện thoại: vuốt 1 ngón trên chỗ trống (kiểu PUBG, xem dưới); 2 ngón tay trên map (không trên nút HUD): kéo ngang = xoay, kéo dọc = ngẩng / cúi, chụm / mở = zoom.
##   - Máy tính: giữ chuột giữa + kéo, hoặc giữ Alt + kéo chuột trái (laptop không có chuột giữa).
var _mid_drag := false

## Kéo chuột / ngón tay KHÔNG xoay ngay: cộng vào phần "còn nợ", mỗi khung hình trả dần (_smooth_rotate) -> sự kiện chuột
## đến không đều (nhiều cái 1 khung, khung khác không có) không còn làm camera giật cục. Đặt thẳng cam_yaw (test, nạp map)
## vẫn ăn ngay vì chỉ phần nợ được làm mượt.
const ROTATE_SMOOTH := 18.0   ## 1/giây — ~55 ms đuổi kịp tay
var _yaw_pending := 0.0
var _pitch_pending := 0.0

func _drag_rotate(rel: Vector2) -> void:
	_yaw_pending -= rel.x * 0.008
	_pitch_pending += rel.y * 0.25

func _smooth_rotate(delta: float) -> void:
	if _yaw_pending == 0.0 and _pitch_pending == 0.0:
		return
	var k := 1.0 - exp(-ROTATE_SMOOTH * delta)
	var dy := _yaw_pending * k
	var dp := _pitch_pending * k
	if absf(_yaw_pending) < 0.0005:
		dy = _yaw_pending
	if absf(_pitch_pending) < 0.02:
		dp = _pitch_pending
	_yaw_pending -= dy
	cam_yaw = wrapf(cam_yaw + dy, -PI, PI)
	var p := clampf(cam_pitch_deg + dp, PITCH_MIN, PITCH_MAX)
	_pitch_pending = 0.0 if p != cam_pitch_deg + dp else _pitch_pending - dp   ## chạm giới hạn -> bỏ phần nợ
	cam_pitch_deg = p

## ---- 2 ngón tay trên map ----
## Chỉ chạm KHÔNG rơi vào nút HUD mới tới được _unhandled_input -> giữ joystick + bấm skill không bao giờ thành xoay.
## 2 ngón chạm map chưa phải xoay ngay: phải KÉO quá GESTURE_START_PX mới bắt đầu (chạm 2 ngón chọn quái / bấm đi vẫn bình
## thường). Nhấc tay thì bắt ở _input (luôn tới, kể cả ngón trượt lên nút rồi mới nhấc) -> không còn "ngón ma".
const GESTURE_START_PX := 24.0
var _touches := {}          ## index -> vị trí (chỉ các chạm bắt đầu trên map)
var _pinch_dist := 0.0
var _gesture_on := false
var _gesture_acc := 0.0     ## quãng kéo cộng dồn khi đang có 2 ngón, chưa bắt đầu xoay

## ---- 1 ngón trên map (kiểu PUBG) ----
## Điện thoại: vuốt 1 ngón trên chỗ trống của map (không trên nút / joystick) = xoay camera; chạm nhanh vẫn là đi tới / chọn
## mục tiêu (Player làm lúc NHẤC tay, hỏi touch_rotated()). Chỉ chạm thật — chạm giả từ chuột máy tính (DEVICE_ID_EMULATION)
## không tính, máy tính vẫn bấm-giữ chuột để đi như cũ.
const SWIPE_GAIN := 0.6       ## nhân với độ nhạy kéo (_drag_rotate): vuốt hết bề ngang màn hình ~ 1 vòng
var _swipe_index := -1        ## ngón đang vuốt xoay (-1 = không)
var _swipe_acc := 0.0
static var _touch_rotated := false   ## lần chạm 1 ngón gần nhất đã thành vuốt xoay -> Player bỏ "chạm = đi"

static func swipe_rotate_enabled() -> bool:
	return is_active() and DisplayServer.is_touchscreen_available()

static func touch_rotated() -> bool:
	return _touch_rotated

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch and e.pressed:
		_touches[e.index] = e.position
		_pinch_dist = _touch_spread()
		_gesture_acc = 0.0
		if _touches.size() == 1:
			_touch_rotated = false
			_swipe_acc = 0.0
			_swipe_index = e.index if e.device != InputEvent.DEVICE_ID_EMULATION else -1
		else:
			_swipe_index = -1   ## ngón thứ 2 -> cử chỉ 2 ngón (xoay + zoom) bên dưới
	elif e is InputEventScreenDrag and _touches.has(e.index):
		_touches[e.index] = e.position
		if _touches.size() < 2:
			if e.index == _swipe_index:
				if not _touch_rotated:
					_swipe_acc += e.relative.length()
					if _swipe_acc < GESTURE_START_PX:
						return
					_touch_rotated = true
					_cancel_touch_walk()
				_drag_rotate(e.relative * SWIPE_GAIN)
				get_viewport().set_input_as_handled()
			return
		if not _gesture_on:
			_gesture_acc += e.relative.length()
			if _gesture_acc < GESTURE_START_PX:
				return
			_gesture_on = true
			_touch_rotated = true
			_cancel_touch_walk()
			_pinch_dist = _touch_spread()
		## Mỗi ngón góp 1/n chuyển động -> kéo 2 ngón cùng chiều = xoay; khoảng cách đổi = zoom.
		_drag_rotate(e.relative / float(_touches.size()))
		var d := _touch_spread()
		if _pinch_dist > 1.0 and d > 1.0:
			_pinch_zoom(d / _pinch_dist)
		_pinch_dist = d
		get_viewport().set_input_as_handled()

## Nhấc tay: gọi từ _input để không bỏ sót.
func _touch_released(index: int) -> void:
	_touches.erase(index)
	if index == _swipe_index:
		_swipe_index = -1
	_pinch_dist = _touch_spread()
	if _touches.size() < 2:
		_gesture_on = false
		_gesture_acc = 0.0

## Ngón đầu chạm map đã thành "bấm chuột trái" giả lập (Player chạy tới / bám theo ngón) -> hủy khi thành cử chỉ 2 ngón.
func _cancel_touch_walk() -> void:
	var p := get_tree().get_first_node_in_group("player")
	if p == null:
		return
	if "_mouse_holding" in p:
		p.set("_mouse_holding", false)
	if "_move_follow_held" in p:
		p.set("_move_follow_held", false)
	if p.has_method("_clear_move_target"):
		p.call("_clear_move_target")

func _touch_spread() -> float:
	if _touches.size() < 2:
		return 0.0
	var pts: Array = _touches.values()
	return (pts[0] as Vector2).distance_to(pts[1])

func _pinch_zoom(ratio: float) -> void:
	var p := get_tree().get_first_node_in_group("player")
	if p != null and p.has_method("set_camera_zoom") and p.has_method("get_camera_zoom") and absf(ratio - 1.0) > 0.002:
		p.set_camera_zoom(p.get_camera_zoom() * ratio)

func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch and not e.pressed:
		_touch_released(e.index)
	## Đang xoay bằng 2 ngón: chặn chuột giả lập từ cảm ứng (không cho Player chạy theo ngón).
	if _gesture_on and e is InputEventMouse and e.device == InputEvent.DEVICE_ID_EMULATION:
		get_viewport().set_input_as_handled()
		return
	## Bắt ngay từ _input để Player không coi là bấm đi / ra chiêu.
	if e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_MIDDLE:
			_mid_drag = e.pressed
			get_viewport().set_input_as_handled()
		elif e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed and e.alt_pressed and not _over_gui():
				_mid_drag = true
				get_viewport().set_input_as_handled()
			elif not e.pressed and _mid_drag:
				_mid_drag = false
				get_viewport().set_input_as_handled()
	elif e is InputEventMouseMotion and _mid_drag:
		_drag_rotate(e.relative)
		get_viewport().set_input_as_handled()

## Con trỏ đang trên 1 ô giao diện THỰC SỰ nhận chuột (STOP ở chính nó hoặc cha) — khung chứa PASS thì không tính.
func _over_gui() -> bool:
	var c: Node = get_viewport().gui_get_hovered_control()
	while c is Control:
		if c == _container or c is MoveJoystick:   ## vùng joystick ảo thực chất là mặt map
			return false
		if (c as Control).mouse_filter == Control.MOUSE_FILTER_STOP and (c as Control).is_visible_in_tree():
			return true
		c = c.get_parent()
	return false

## Hướng phím / joystick (theo MÀN HÌNH: lên = ra xa camera) -> hướng trong thế giới 2D khi camera đã xoay.
## Camera chưa xoay (hoặc tắt 3D) thì trả nguyên.
static func screen_dir_to_world(v: Vector2) -> Vector2:
	if v == Vector2.ZERO or not is_active() or is_zero_approx(cam_yaw):
		return v
	var right := Vector3(cos(cam_yaw), 0, -sin(cam_yaw))
	var back := Vector3(sin(cam_yaw), 0, cos(cam_yaw))
	var d := right * v.x + back * v.y            ## mặt đất 3D (x, z logic)
	var w := Vector2(d.x, d.z * 0.5)              ## logic -> 2D (y màn hình = y logic / 2)
	return w.normalized() * v.length() if w != Vector2.ZERO else v

## ---------- toạ độ ----------

## 2D (màn hình) -> 3D trên mặt đất.
static func to3d(p2: Vector2, height_px: float = 0.0) -> Vector3:
	return Vector3(p2.x * PX, height_px * PX, p2.y * 2.0 * PX)

## Điểm bản đồ 2D (chân, nâng `height_px`) -> toạ độ khung hình (cùng hệ CanvasLayer UI). WorldAmbience đặt quầng sáng.
func project(p2: Vector2, height_px: float = 0.0) -> Vector2:
	if _cam == null:
		return Vector2.ZERO
	return _cam.unproject_position(to3d(p2, height_px * Z_SCREEN))

## Gốc cảnh 3D để lớp thời tiết (FogField) gắn sương mù vào.
func fx_root() -> Node3D:
	return _root3d

static func to2d(p3: Vector3) -> Vector2:
	return Vector2(p3.x / PX, p3.z / PX * 0.5)

## Điểm 2D dưới con trỏ — thay cho get_global_mouse_position() khi chế độ 3D bật (Player, SkillBarUI, đồ rơi).
## Trả về theo quy ước của get_global_mouse_position: điểm "tâm thân" (chân - FEET_OFFSET); bấm trúng khối nhân vật
## thì trả đúng global_position của nó để pick_target_at chọn được.
## `as_body` = false: trả đúng điểm mặt đất (vật nằm trên đất như đồ rơi), không trừ FEET_OFFSET / không chọn nhân vật.
static func mouse_world(fallback_node: CanvasItem, as_body: bool = true) -> Vector2:
	if not is_active():
		return fallback_node.get_global_mouse_position()
	return current._screen_to_world(current.get_viewport().get_mouse_position(), as_body)

## Như trên nhưng từ toạ độ màn hình (cú chạm joystick, sự kiện chuột).
static func screen_to_world(screen_pos: Vector2, viewport: Viewport, as_body: bool = true) -> Vector2:
	if not is_active():
		return viewport.get_canvas_transform().affine_inverse() * screen_pos
	return current._screen_to_world(screen_pos, as_body)

func _screen_to_world(screen_pos: Vector2, as_body: bool = true) -> Vector2:
	var from := _cam.project_ray_origin(screen_pos)
	var dir := _cam.project_ray_normal(screen_pos)
	## 1) trúng nhân vật / quái: so trên MÀN HÌNH (khung chân -> đỉnh đầu), không bắn tia vào hộp 3D.
	if as_body:
		var best := _actor_at_screen(screen_pos)
		if best != null:
			## Trả đúng GIỮA THÂN (cách Player.pick_target_at đo) -> con này cách 0, quái đứng chồng sát không giành mất.
			var h: float = best.call("get_body_height") if best.has_method("get_body_height") else 60.0   ## = Player.TARGET_DEFAULT_HEIGHT
			return best.global_position + Vector2(0.0, -h * 0.5)
	## 2) mặt đất y = 0
	if absf(dir.y) < 0.0001:
		return to2d(from)
	var t0 := -from.y / dir.y
	var hit := from + dir * maxf(t0, 0.0)
	return to2d(hit) - (Vector2(0, VltkWorld.FEET_OFFSET) if as_body else Vector2.ZERO)

const PICK_MIN_HALF_PX := 22.0   ## khung bấm tối thiểu nửa bề ngang (px màn hình) — quái nhỏ / ở xa vẫn bấm được
const PICK_PAD_PX := 16.0        ## nới thêm quanh khung: bấm hơi trượt vẫn chọn (ưu tiên con gần con trỏ nhất)

## Nhân vật / quái có hình nằm dưới điểm màn hình. Chiếu chân + đỉnh đầu ra màn hình rồi lấy khung chữ nhật —
## đúng ở MỌI góc camera (trước đây bắn tia vào hộp 3D mỏng 0,25 theo trục thế giới: camera hạ thấp / xoay
## là tia trượt khỏi hộp, rơi xuống đất ở tít phía sau quái -> không chọn được).
## Trúng thẳng khung: con có tâm gần chỗ bấm nhất; chỉ trúng phần nới: con có khung gần con trỏ nhất.
func _actor_at_screen(screen_pos: Vector2) -> Node2D:
	var cam_fwd := -_cam.global_basis.z
	var cam_right := _cam.global_basis.x
	var best_front: Node2D = null
	var best_depth := INF
	var best_near: Node2D = null
	var best_gap := INF
	for id in _dynamic:
		var e: Dictionary = _dynamic[id]
		if e["kind"] != "actor" or not is_instance_valid(e["src"]):
			continue
		var src: Node2D = e["src"]
		if src.is_in_group("player") and not src.is_in_group("other_players"):
			continue   ## chính mình: bấm quanh chân phải là đi, không bị thân mình chặn
		var n3: Node3D = e["node"]
		if not n3.visible:
			continue
		var feet := n3.global_position
		if _cam.is_position_behind(feet):
			continue
		var half: Vector3 = e["half"]
		var top := feet + Vector3(0, half.y * 2.0, 0)
		var sf := _cam.unproject_position(feet)
		var st := _cam.unproject_position(top)
		var hw := maxf(PICK_MIN_HALF_PX, _cam.unproject_position(feet + cam_right * half.x).distance_to(sf))
		var cx := (sf.x + st.x) * 0.5
		var y0 := minf(sf.y, st.y)
		var y1 := maxf(sf.y, st.y)
		var gx := maxf(0.0, absf(screen_pos.x - cx) - hw)
		var gy := maxf(0.0, maxf(y0 - screen_pos.y, screen_pos.y - y1))
		if gx == 0.0 and gy == 0.0:
			## Đám đông chồng nhau: khung có lề trong suốt -> con có TÂM gần chỗ bấm nhất (đo theo cỡ khung) thắng;
			## gần ngang nhau thì con đứng trước camera thắng.
			var nx := (screen_pos.x - cx) / hw
			var ny := (screen_pos.y - (y0 + y1) * 0.5) / maxf(8.0, (y1 - y0) * 0.5)
			var depth := (feet - _cam.global_position).dot(cam_fwd)
			var score := nx * nx + ny * ny + depth * 0.001
			if score < best_depth:
				best_depth = score
				best_front = e["src"]
		elif gx <= PICK_PAD_PX and gy <= PICK_PAD_PX:
			var gap := gx * gx + gy * gy
			if gap < best_gap:
				best_gap = gap
				best_near = e["src"]
	return best_front if best_front != null else best_near

## Điểm MẶT ĐẤT (toạ độ bản đồ 2D) dưới 1 điểm khung hình; Vector2.INF nếu tia không chạm đất (trên đường chân trời).
## Lớp thời tiết (SeasonParticles) dùng để rải hạt mưa / tuyết lên đất thật.
func ground_at(screen_pos: Vector2) -> Vector2:
	if _cam == null:
		return Vector2.INF
	var from := _cam.project_ray_origin(screen_pos)
	var dir := _cam.project_ray_normal(screen_pos)
	if dir.y > -0.02:
		return Vector2.INF
	return to2d(from + dir * (-from.y / dir.y))

static func _ray_box(o: Vector3, d: Vector3, c: Vector3, h: Vector3) -> float:
	var tmin := -INF
	var tmax := INF
	for i in 3:
		if absf(d[i]) < 1e-6:
			if o[i] < c[i] - h[i] or o[i] > c[i] + h[i]:
				return INF
			continue
		var t1 := (c[i] - h[i] - o[i]) / d[i]
		var t2 := (c[i] + h[i] - o[i]) / d[i]
		tmin = maxf(tmin, minf(t1, t2))
		tmax = minf(tmax, maxf(t1, t2))
	return tmin if tmax >= maxf(tmin, 0.0) else INF

## ---------- mỗi khung hình ----------

func _process(delta: float) -> void:
	if _world == null or _world.map == null:
		return
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = SCAN_INTERVAL
		_scan_ground()
		_scan_statics()
		_watch_roots()
		_scan_dynamic()   ## quét đủ (phòng node đổi nhóm / loại sau khi vào cây); giữa 2 lần quét chỉ xử lý node mới vào / ra
		_sync_2d()
	else:
		_take_changes()
	## Camera TRƯỚC người / quái: chúng chọn hướng ảnh + xoay phần chân nằm đất theo camera của CHÍNH khung này
	## (trước đây trễ 1 khung -> lúc xoay chân / bóng lắc theo sau thân).
	_smooth_rotate(delta)
	_update_camera()
	_update_dynamic(delta)
	_update_ground_indicators()
	_fade_occluders(delta)
	_update_sky()

## BẢN 2D (đất, nhà, cây, trời, người, quái, chiêu) nằm DƯỚI lớp 3D kín màn hình -> không vẽ, khỏi tốn gấp đôi. Chỉ tắt ở
## RenderingServer: `visible` của node giữ nguyên (3D đọc nó để ẩn / hiện), logic 2D vẫn chạy đủ.
## KHÔNG tắt Projectile: nó tự huỷ theo VisibleOnScreenNotifier2D, tắt vẽ là nó tưởng đã ra khỏi màn hình.
## Lớp 3D bị ẩn (Thủ Thành tắt cả "UI") hoặc gỡ -> vẽ lại ngay. Gọi lại mỗi lần quét: node đổi visible là Godot tự bật vẽ.
var _covered := false
func _sync_2d(covered := true) -> void:
	_covered = covered and _container != null and is_instance_valid(_container) and _container.is_visible_in_tree()
	for id in _dynamic:
		_draw_2d(_dynamic[id], not _covered)
	if _world == null or not is_instance_valid(_world) or _world.map == null or not is_instance_valid(_world.map):
		return
	var map: VltkMap = _world.map
	var items: Array = [map._g_base, map._g_covers, map._g_flat, map.above_root]
	if _world.sky_node != null and is_instance_valid(_world.sky_node):
		items.append(_world.sky_node)
	for h in map.objects_root.get_children():
		if _statics.has(h.get_instance_id()):
			items.append(h)
	for n: CanvasItem in items:
		RenderingServer.canvas_item_set_visible(n.get_canvas_item(), not _covered and n.is_visible_in_tree())

func _draw_2d(e: Dictionary, on: bool) -> void:
	if e["kind"] == "projectile" or not is_instance_valid(e["src"]):
		return
	var n: CanvasItem = e["src"]
	RenderingServer.canvas_item_set_visible(n.get_canvas_item(), on and n.visible and (not n.is_inside_tree() or n.is_visible_in_tree()))

## Bầu trời theo giờ / thời tiết (WorldClock, mọi máy như nhau). Mây trôi cùng hướng gió với sương mù 2D.
func _update_sky() -> void:
	if _sky_mat == null:
		return
	## Trong động / trong nhà (MapIndoor): không có trời -> nền tối như đêm, xa tan vào bóng tối.
	var indoor := MapIndoor.kind() != ""
	_sky_mat.set_shader_parameter("indoor", indoor)
	if _edge_mat != null:
		_edge_mat.set_shader_parameter("dark_mode", indoor)
	if indoor:
		_env.fog_light_color = INDOOR_DARK
		return
	var on := WorldClock.is_enabled()
	var night := WorldClock.darkness() if on else 0.0
	if _sun != null:
		## Ban đêm tắt hẳn ánh nắng từ trên trời xuống để chỉ còn ánh đèn hắt ra từ các ngôi nhà & đổ bóng thật
		_sun.light_energy = lerpf(0.8, 0.0, smoothstep(0.35, 0.85, night))
	var s := WorldClock.season() if on else WorldClock.Weather.XUAN
	var wmask := WorldClock.weather_mask() if on else 0
	var cover := 0.6 if s == WorldClock.Weather.DONG else (0.15 if s == WorldClock.Weather.HA else 0.22)
	var grey := 0.2 if s == WorldClock.Weather.DONG else 0.0
	if (wmask & WorldClock.FLAG_SUONG_MU) != 0:
		cover = maxf(cover, 0.75)
		grey = maxf(grey, 0.25)
	if (wmask & WorldClock.FLAG_MUA_NHO) != 0:
		cover = maxf(cover, 0.85)
		grey = maxf(grey, 0.55)
	if (wmask & WorldClock.FLAG_MUA_SAM) != 0:
		cover = maxf(cover, 0.97)
		grey = maxf(grey, 0.9)
	_sky_mat.set_shader_parameter("night", night)
	_sky_mat.set_shader_parameter("cover", cover)
	_sky_mat.set_shader_parameter("grey", grey)
	_sky_mat.set_shader_parameter("sun_dir", -sun_dir())
	if _edge_mat != null:
		_edge_mat.set_shader_parameter("night", night)
		_edge_mat.set_shader_parameter("grey", grey)
	## màu sương xa = màu chân trời của bầu trời (cùng công thức trong shader)
	var hz := Color(0.86, 0.90, 0.94).lerp(Color(0.20, 0.24, 0.36), night)
	hz = hz.lerp(hz * 0.75 + Color(0.14, 0.14, 0.14), grey * 0.6)
	_env.fog_light_color = hz

## CAMERA PHỐI CẢNH (cam_ortho = false, mặc định): xa nhỏ gần to, có chiều sâu, lớp sương xa và bầu trời chân trời 360°.
## cam_ortho = true: chiếu thẳng (orthographic) khớp bản 2D từng điểm.
static var cam_ortho := false
func _update_camera() -> void:
	var p := get_tree().get_first_node_in_group("player") as Node2D
	var focus2 := VltkMath.ground_of(p) if p != null else Vector2.ZERO
	var zoom := 1.0
	var cam2 := get_viewport().get_camera_2d()
	if cam2 != null:
		zoom = maxf(cam2.zoom.x, 0.1)
		focus2 = cam2.get_screen_center_position()   ## tâm màn hình 2D (đã tính bám mượt / giới hạn map)
	var pitch := deg_to_rad(cam_pitch_deg)
	var back := Vector3(sin(cam_yaw) * cos(pitch), sin(pitch), cos(cam_yaw) * cos(pitch))
	if cam_ortho:
		## Tâm màn hình 2D là 1 điểm trên MẶT ĐẤT (x, 2y logic) -> camera nhìn đúng điểm đó.
		## Hạ camera thấp hơn 30° (nhìn ngang nhân vật): KHÔNG tự zoom (user chốt) — cỡ khung giữ như 2D, chỉ nhắm dần lên
		## ngang thân người để nhân vật ở giữa màn hình. 30° trở lên giữ đúng khung 2D (khớp từng điểm).
		var low := clampf((PITCH_DEG - cam_pitch_deg) / (PITCH_DEG - PITCH_MIN), 0.0, 1.0)
		var target := to3d(focus2) + Vector3(0, 0.45 * low, 0)
		_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		_cam.keep_aspect = Camera3D.KEEP_HEIGHT
		_cam.size = get_viewport().get_visible_rect().size.y / zoom * PX
		_cam.near = 0.05
		## Lùi đủ xa để MÉP DƯỚI khung nhìn vẫn ở trên mặt đất khi hạ thấp (chiếu thẳng: lùi không đổi cỡ hình).
		var pitch_c := maxf(sin(pitch), 0.02)
		var dist := maxf(40.0, _cam.size * 0.5 * cos(pitch) / pitch_c + 3.0)
		_cam.far = dist + 160.0
		_set_fog_range(dist)
		_cam.position = target + back * dist
		_update_load_radius(pitch)
		_cam.look_at(target, Vector3.UP)
		if _floor != null:
			_floor.position = Vector3(target.x, -0.03, target.z)
		_update_map_edge(target)
		return
	## PHỐI CẢNH (cam_ortho = false): xa nhỏ, gần to. Khoảng lùi chọn sao cho TẠI ĐIỂM NHÌN (nhân vật) khung cao đúng bằng khung
	## 2D -> nhân vật / cỡ hình quanh nhân vật như bản 2D; phía trên màn hình (xa) nhỏ dần, phía dưới (gần) to dần.
	var low_p := clampf((PITCH_DEG - cam_pitch_deg) / (PITCH_DEG - PITCH_MIN), 0.0, 1.0)
	var target_p := to3d(focus2) + Vector3(0, 0.45 * low_p, 0)
	var frame_h := get_viewport().get_visible_rect().size.y / zoom * PX
	_cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	_cam.keep_aspect = Camera3D.KEEP_HEIGHT
	_cam.fov = FOV
	var dist_p := frame_h * 0.5 / tan(deg_to_rad(FOV * 0.5))
	_cam.near = 0.1
	_cam.far = dist_p + 200.0
	_set_fog_range(dist_p)
	_cam.position = target_p + back * dist_p
	_cam.look_at(target_p, Vector3.UP)
	_update_load_radius(pitch, frame_h, dist_p)
	if _floor != null:
		_floor.position = Vector3(target_p.x, -0.03, target_p.z)
	_update_map_edge(target_p)

## Cập nhật khung 4 mép bản đồ (min_x..max_x, min_y..max_y) cho tấm sương mây trắng xóa mép nền 3D.
func _update_map_edge(center: Vector3) -> void:
	if _edge_mesh == null or _edge_mat == null:
		return
	var map: VltkMap = _world.map if _world != null and is_instance_valid(_world) else null
	if map == null or not is_instance_valid(map) or map.data.is_empty() or not map.data.has("min_x") or not map.data.has("max_y"):
		_edge_mesh.visible = false
		return
	if _edge_map != map:
		_edge_map = map
		var d := map.data
		var x0 := (map.global_position.x + float(d["min_x"]) * 512.0) * PX
		var z0 := (map.global_position.y + float(d["min_y"]) * 512.0) * 2.0 * PX
		var x1 := (map.global_position.x + (float(d["max_x"]) + 1.0) * 512.0) * PX
		var z1 := (map.global_position.y + (float(d["max_y"]) + 1.0) * 512.0) * 2.0 * PX
		_edge_mat.set_shader_parameter("map_min", Vector2(x0, z0))
		_edge_mat.set_shader_parameter("map_max", Vector2(x1, z1))
	_edge_mesh.position = Vector3(center.x, 0.009, center.z)
	_edge_mesh.visible = true

## Sương xa bắt đầu sau điểm nhìn (nhân vật) ~18 m -> quanh người vẫn rõ, xa dần mới nhạt vào chân trời.
func _set_fog_range(focus_dist: float) -> void:
	if _env == null:
		return
	_env.fog_depth_begin = focus_dist + 18.0
	_env.fog_depth_end = focus_dist + 70.0

## Hạ camera thấp: khung nhìn trải sâu ra trước / sau (~40 m ở 5°) -> NẠP THÊM vùng bản đồ quanh nhân vật cho kín
## đất / nhà / cây (VltkMap.load_radius_regions, vùng 512 px). Góc 30° trở lên: giữ bán kính gốc của map như 2D.
const MAX_LOAD_RADIUS := 5        ## tối đa 11 x 11 vùng
var _base_radius := -1
func _update_load_radius(pitch: float, frame_h: float = 0.0, dist: float = 0.0) -> void:
	var want := -1
	if dist > 0.0:
		## Phối cảnh: mép trên khung nhìn chạm đất xa hơn nhiều (góc tia trên = nghiêng - nửa FOV; gần ngang thì chặn 40 m).
		var half_w := frame_h * 0.5 * _vp.size.x / maxf(1.0, _vp.size.y) * 2.0   ## ngang ở xa rộng ra
		var top_ang := pitch - deg_to_rad(FOV * 0.5)
		var height := dist * sin(pitch)
		var reach := 40.0 if top_ang < deg_to_rad(2.0) else minf(40.0, height / tan(top_ang) - dist * cos(pitch))
		want = ceili(maxf(maxf(reach, frame_h) / PX / 1024.0, half_w / PX / 512.0)) + 1
		_set_load_radius(want)
		return
	if cam_pitch_deg < PITCH_DEG - 0.5:
		var half_h := _cam.size * 0.5                                   ## m nửa chiều cao khung
		var half_w := half_h * _vp.size.x / maxf(1.0, _vp.size.y)       ## m nửa bề ngang
		var depth := half_h * cos(pitch) / maxf(sin(pitch), 0.02)       ## m sâu mỗi phía trên mặt đất
		## m -> px logic (/PX) -> vùng: ngang 512 px logic, dọc 512 px màn hình = 1024 px logic. Xoay camera: lấy cả 2 trục.
		var need := ceili(maxf(depth / PX / 1024.0, half_w / PX / 512.0)) + 1
		want = need
	_set_load_radius(want)

## r < 0 = trả về bán kính gốc.
func _set_load_radius(r: int) -> void:
	## CHỈ chế độ 3D đổi bán kính nạp; bản 2D giữ nguyên số vùng gốc của map (tắt 3D / rời map -> trả về ngay).
	var map: VltkMap = _world.map if _world != null and is_instance_valid(_world) else null
	if map == null or not is_instance_valid(map):
		return
	if _base_radius < 0:
		_base_radius = map.load_radius_regions
	var v := _base_radius if r < 0 else clampi(maxi(r, _base_radius), _base_radius, MAX_LOAD_RADIUS)
	if map.load_radius_regions != v:
		map.load_radius_regions = v

## Khối tĩnh che nhân vật (nằm giữa camera và nhân vật) -> làm mờ, như game 3D góc nhìn từ trên.
var _faded := {}
var _bill_yaw := 0.0
const FADE_INTERVAL := 0.1   ## giây: xét vật che 10 lần / giây là đủ (duyệt mọi nhà / cây mỗi khung rất tốn)
var _fade_t := 0.0
func _fade_occluders(delta: float) -> void:
	var p := get_tree().get_first_node_in_group("player") as Node2D
	if p == null:
		return
	var turned := not is_equal_approx(_bill_yaw, cam_yaw)
	_bill_yaw = cam_yaw
	if turned or _cover_cards.size() > _cover_prune_at:
		## Cỏ / đá lớp phủ: quay theo camera; bỏ tấm đã gỡ (vùng map dỡ ra) — chỉ duyệt khi xoay hoặc danh sách phình ra.
		var keep: Array = []
		for c in _cover_cards:
			if is_instance_valid(c):
				if turned:
					_turn_card(c as Node3D)
				keep.append(c)
		_cover_cards = keep
		_cover_prune_at = keep.size() * 2 + 256
	if turned:   ## xoay camera: tấm cây / đá quay theo NGAY khung này
		for id in _statics:
			if is_instance_valid(_statics[id]):
				for c in (_statics[id] as Node3D).get_meta("cards", []):
					if is_instance_valid(c) and (c as Node).has_meta("billboard"):
						_turn_card(c as Node3D)
	_fade_t -= delta
	if _fade_t > 0.0:
		return
	_fade_t = FADE_INTERVAL
	var pp := to3d(VltkMath.ground_of(p)) + Vector3(0, 0.45, 0)
	## Camera chiếu thẳng: tia song song hướng nhìn -> lấy điểm xuất phát lùi từ nhân vật ngược hướng nhìn.
	var from := pp + _cam.global_basis.z * 40.0 if _cam.projection == Camera3D.PROJECTION_ORTHOGONAL else _cam.global_position
	var dir := pp - from
	var dist := dir.length()
	if dist < 0.001:
		return
	dir /= dist
	var now := {}
	for id in _statics:
		var raw_root: Variant = _statics[id]
		if not is_instance_valid(raw_root):
			continue
		var root := raw_root as Node3D
		if not root.visible:
			continue
		for c in root.get_meta("cards", []):
			if not is_instance_valid(c):
				continue
			var mi := c as MeshInstance3D
			var d2 := Vector2(mi.position.x - pp.x, mi.position.z - pp.z)
			if d2.length_squared() > 900.0:   ## 30 m: nhìn thấp thì cây / nhà xa phía trước cũng che
				continue
			if int(mi.get_meta("vsurf")) < 0:
				continue
			if _ray_card(from, dir, mi) < dist or _covers_player(mi, pp):
				now[mi.get_instance_id()] = mi
	for k in _faded.keys():
		if not now.has(k):
			var raw_m: Variant = _faded[k]
			if is_instance_valid(raw_m):
				_set_card_faded(raw_m as MeshInstance3D, false)
			_faded.erase(k)
	for k in now:
		if not _faded.has(k):
			var m: MeshInstance3D = now[k]
			_set_card_faded(m, true)
			_faded[k] = m

## Tấm hình phủ lên nhân vật trên MÀN HÌNH (khung chiếu 8 góc chứa điểm thân / đầu / chân) và đứng GẦN camera hơn
## -> che. Bắt được tán cây chồng nhiều lớp khi hạ camera thấp mà 1 tia có thể trượt.
func _covers_player(mi: MeshInstance3D, pp: Vector3) -> bool:
	var back := _cam.global_basis.z
	var box := mi.global_transform * mi.get_aabb()
	if (box.get_center() - pp).dot(back) <= 0.3:
		return false
	var r := Rect2()
	for i in 8:
		var q := _cam.unproject_position(box.get_endpoint(i))
		r = Rect2(q, Vector2.ZERO) if i == 0 else r.expand(q)
	for h in [0.0, 0.45, 0.85]:
		if r.has_point(_cam.unproject_position(pp + Vector3(0, h - 0.45, 0))):
			return true
	return false

## Tia (o, d) cắt phần ĐỨNG của tấm hình (theo từng đoạn chân đế) -> khoảng cách, INF nếu trượt.
static func _ray_card(o: Vector3, d: Vector3, mi: MeshInstance3D) -> float:
	var xf := mi.global_transform
	var feet: PackedVector3Array = mi.get_meta("feet")
	var hmax := float(mi.get_meta("h"))
	var best := INF
	for i in feet.size() - 1:
		var b0: Vector3 = xf * feet[i]
		var b1: Vector3 = xf * feet[i + 1]
		var along := b1 - b0
		var n := along.cross(Vector3.UP)
		var den := d.dot(n)
		if along.length_squared() < 1e-6 or absf(den) < 1e-6:
			continue
		var t := (b0 - o).dot(n) / den
		if t <= 0.0 or t >= best:
			continue
		var hit := o + d * t
		var sp := (hit - b0).dot(along) / along.length_squared()
		var hy := hit.y - b0.y
		if sp >= 0.0 and sp <= 1.0 and hy >= 0.0 and hy <= hmax:
			best = t
	return best

## ---------- mặt đất ----------

func _scan_ground() -> void:
	var map: VltkMap = _world.map
	var seen := {}
	for s in map._g_base.get_children():
		if s is Sprite2D:
			_ensure_ground(s, s, 0.0, seen)
	for s in map._g_covers.get_children():
		if s is Sprite2D:
			var ck := cover_kind(str(s.get_meta("img", "")))
			if ck != "" or has_nature(str(s.get_meta("img", ""))):
				_ensure_cover_card(s as Sprite2D, ck, seen)
			else:
				_ensure_ground(s, s, _cover_lift(s), seen, false)
	for h in map._g_flat.get_children():
		for s in h.get_children():
			if s is Sprite2D:
				_ensure_ground(h, s, 0.004, seen)
	_drop_missing(_ground, seen)

func _ensure_ground(key_node: Node, s: Sprite2D, lift: float, seen: Dictionary, by_seq := true) -> void:
	var id := key_node.get_instance_id() * 31 + s.get_instance_id()
	seen[id] = true
	if _ground.has(id) or s.texture == null:
		return
	_ground_seq = (_ground_seq + 1) % 64
	_tint_floor(s.texture)
	## Nâng theo thứ tự nạp (chỗ 2 tấm nền chồng mép không nhấp nháy): tối đa 0,00155 — nền gốc luôn DƯỚI lớp phủ (0,002).
	_ground[id] = make_ground_quad(s, lift + ((_ground_seq % 32) * 0.00005 if by_seq else 0.0))
	_ground_root.add_child(_ground[id])

## Độ nâng lớp phủ nằm phẳng THEO ĐÚNG THỨ TỰ VẼ 2D (VltkMap._insert_cover: khoá k = thứ tự·1e12 + (lớp+1000)·1e9 + y).
## Trước đây nâng theo thứ tự nạp (vòng 64) -> mảng đất nạp sau đè lên sân lát đá, sân mất từng mảng.
## Dải 0,002..0,004: thứ tự (bước 0,0009) > lớp (bước 0,0004) > y theo nhóm 256 px (bước 0,00004, vòng 2048 px).
static func _cover_lift(s: Sprite2D) -> float:
	if not s.has_meta("k"):
		return 0.002
	var k := int(s.get_meta("k"))
	var order := clampi(k / 1000000000000 - 1, 0, 1)
	var layer := clampi((k % 1000000000000) / 1000000000 - 1000, 0, 2)
	var yb := int(fposmod(float(k % 1000000000), 2048.0) / 256.0)
	return 0.002 + order * 0.0009 + layer * 0.0004 + yb * 0.00004

## Lớp phủ là CỎ / HOA / CÂY / ĐÁ (2D vẽ dưới chân nhân vật, 3D dán phẳng thì xoay camera thấy như vẽ trên đất) -> tấm
## hình DỰNG ĐỨNG quay theo camera như vật thể (cỏ hoa lắc gió, đá đứng yên). Lớp phủ không có đường sắp độ sâu ->
## chân đế = mép dưới phần đặc của ảnh.
var _cover_cards: Array = []
var _cover_prune_at := 256
func _ensure_cover_card(s: Sprite2D, ck: String, seen: Dictionary) -> void:
	var id := s.get_instance_id() * 31 + s.get_instance_id()
	seen[id] = true
	if _ground.has(id) or s.texture == null:
		return
	var small := make_nature(s, str(s.get_meta("img", "")))
	if small != null:
		_ground[id] = small
		_ground_root.add_child(small)
		return
	var rect := s.get_rect()
	var reg := s.region_rect if s.region_enabled else Rect2(Vector2.ZERO, Vector2(s.texture.get_size()))
	var us := PackedFloat32Array()
	for i in 9:
		us.append(lerpf(rect.position.x, rect.end.x, (i + 0.5) / 9.0))
	var low := -INF
	for v in _column_lows(s.texture, reg, rect, us):
		if not is_nan(v):
			low = maxf(low, v)
	if is_inf(low):
		low = rect.end.y
	s.set_meta("foot_y", (s.global_transform * Vector2(0.0, low)).y)
	var card := _make_card(s, s, true, ck == "plant", ck == "plant" and is_clump(str(s.get_meta("img", ""))))
	if card == null:
		_ensure_ground(s, s, 0.002, seen)
		return
	var root := Node3D.new()
	root.add_child(card)
	_ground[id] = root
	_ground_root.add_child(root)
	_cover_cards.append(card)

## Nền dự phòng (chỗ chưa nạp: nhìn thấp thấy rất xa trước / sau) lấy MÀU TRUNG BÌNH của các tấm đất đã nạp, không chịu
## ánh sáng (như đất 3D) -> liền màu với mặt đất thay vì 1 dải màu be.
var _floor_sum := Vector3.ZERO
var _floor_n := 0
func _tint_floor(tex: Texture2D) -> void:
	if _floor == null or tex == null or _floor_n >= 16:
		return
	var c := _avg_color(tex)
	_floor_sum += Vector3(c.r, c.g, c.b)
	_floor_n += 1
	var m := StandardMaterial3D.new()
	var a := _floor_sum / _floor_n
	m.albedo_color = Color(a.x, a.y, a.z)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_floor.material_override = m

## Tấm phẳng dán ảnh nền, 4 góc lấy đúng biến đổi của Sprite2D (kể cả co giãn / xô nghiêng).
func make_ground_quad(s: Sprite2D, lift: float) -> MeshInstance3D:
	var rect := s.get_rect()
	var xf := s.global_transform
	var corners := [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]
	var uvs := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	if s.region_enabled:
		var tsz := Vector2(s.texture.get_size())
		var r := s.region_rect
		uvs = [r.position / tsz, Vector2(r.end.x, r.position.y) / tsz, r.end / tsz, Vector2(r.position.x, r.end.y) / tsz]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in [0, 1, 2, 0, 2, 3]:
		st.set_normal(Vector3.UP)
		st.set_uv(uvs[i])
		st.add_vertex(to3d(xf * corners[i], lift / PX))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	## Ảnh nền vùng có viền TRONG SUỐT chồng sang vùng bên (2D bỏ qua chỗ trong suốt) -> phải cắt alpha, không thì
	## viền đó vẽ thành dải ĐEN đè lên vùng kế bên.
	mi.material_override = _ground_material(s.texture)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

## Vật liệu mặt đất: màu như ảnh 2D + nhận bóng thật của mặt trời (ground_shadow.gdshader).
const GROUND_SHADER := preload("res://systems/world3d/ground_shadow.gdshader")
## cut: ngưỡng alpha cắt (0,7 = bỏ cả bóng vẽ sẵn nửa trong suốt của ảnh vật — đã có bóng thật).
static func _ground_material(tex: Texture2D, cut: float = 0.5) -> ShaderMaterial:
	var key := "g%d_%s" % [tex.get_rid().get_id(), cut]
	if not _mat_cache.has(key):
		var m := ShaderMaterial.new()
		m.shader = GROUND_SHADER
		m.set_shader_parameter("tex", tex)
		m.set_shader_parameter("cut", cut)
		_mat_cache[key] = m
	return _mat_cache[key]

static func _tex_material(tex: Texture2D, cutout: bool) -> StandardMaterial3D:
	var key := "t%d_%s" % [tex.get_rid().get_id(), cutout]
	if not _mat_cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_texture = tex
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
		if cutout:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		_mat_cache[key] = m
	return _mat_cache[key]

## Thanh máu trên đầu: 2 tấm (nền tối + phần máu) LUÔN QUAY MẶT VỀ CAMERA như tên (billboard), vẽ đè mọi thứ như 2D.
## Phần máu tính từ MÉP TRÁI: ảnh trắng HP_TEX_W x 1 px, cắt vùng rộng HP_TEX_W·tỉ lệ máu, gốc đặt ở mép trái thanh
## (offset tính trong mặt phẳng tấm nên xoay camera góc nào cũng đúng).
const HP_TEX_W := 100.0
const HP_BAR_W := 0.5     ## m (≈ 50 px như thanh máu 2D)
const HP_BAR_H := 0.06
static var _hp_tex: ImageTexture
func _make_hp_bar(c: Color) -> Node3D:
	if _hp_tex == null:
		var img := Image.create(int(HP_TEX_W), 1, false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		_hp_tex = ImageTexture.create_from_image(img)
	var bar := Node3D.new()
	for i in 2:
		var sp := Sprite3D.new()
		sp.texture = _hp_tex
		sp.centered = false
		sp.region_enabled = true
		sp.region_rect = Rect2(0, 0, HP_TEX_W, 1)
		sp.pixel_size = HP_BAR_W / HP_TEX_W
		sp.scale = Vector3(1.0, HP_BAR_H / sp.pixel_size, 1.0)
		sp.offset = Vector2(-HP_TEX_W * 0.5, -0.5)
		sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sp.shaded = false
		sp.no_depth_test = true
		sp.render_priority = 10 + i
		sp.modulate = Color(0.05, 0.05, 0.05, 0.75) if i == 0 else c
		sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bar.add_child(sp)
	return bar

static func _color_material(c: Color, emissive: bool = false, alpha: float = 1.0) -> StandardMaterial3D:
	var key := "c%s_%s_%.2f" % [c.to_html(false), emissive, alpha]
	if not _mat_cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(c, alpha)
		m.roughness = 0.9
		if alpha < 1.0:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		if emissive:
			m.emission_enabled = true
			m.emission = c
			m.emission_energy_multiplier = 1.6
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat_cache[key] = m
	return _mat_cache[key]

func _drop_missing(table: Dictionary, seen: Dictionary) -> void:
	for id in table.keys():
		if not seen.has(id):
			var n: Node = table[id]
			if is_instance_valid(n):
				n.queue_free()
			table.erase(id)

## ---------- nhà / cây / tường ----------

## Holder tĩnh của map: Node2D không script, có Sprite2D con, không phải NPC.
static func _is_static_holder(n: Node) -> bool:
	if not (n is Node2D) or n.get_script() != null or n.is_in_group("npc_actor"):
		return false
	for c in n.get_children():
		if c is Sprite2D:
			return true
	return false

func _scan_statics() -> void:
	var map: VltkMap = _world.map
	var seen := {}
	for root in [map.objects_root, map.above_root]:
		for h in root.get_children():
			if not _is_static_holder(h):
				continue
			var id: int = h.get_instance_id()
			seen[id] = true
			if not _statics.has(id):
				var n := make_structure(h, root == map.above_root)
				if n != null:
					_statics[id] = n
					_static_root.add_child(n)
			elif is_instance_valid(_statics[id]):
				(_statics[id] as Node3D).visible = (h as Node2D).is_visible_in_tree()
	_drop_missing(_statics, seen)

## 1 vật thể map (nhà / cây / tường / đá / vật cản) -> 3D. Ưu tiên:
##   1. MODEL thả vào: res://data/avatar3d/structures/<tên ảnh>.glb (hoặc user://avatar3d/structures/, đuôi .gltf .fbx
##      .tscn). <tên ảnh> = tên file ảnh 2D của vật đó, bỏ đuôi. Gốc model = GIỮA CHÂN ĐẾ ảnh, mặt quay +Z (về phía
##      camera mặc định), 1 m = 100 px. Không sửa code.
##   2. TẤM HÌNH DỰNG TỪ ẢNH 2D (_make_card): phần ảnh phía trên đường chân đế dựng đứng, phần dưới (nền, bóng vẽ sẵn)
##      nằm phẳng dưới đất -> camera mặc định thấy y hệt 2D, xoay camera thì thấy nhà / tường đứng thật. Tường xiên
##      (ảnh có ma trận xô nghiêng) dựng theo đúng đường chéo chân tường; CÂY luôn quay mặt về camera.
## KHỐI cũ (_make_blocks) vẫn dựng, để ẩn trong node "Khoi" — xem nhanh chỗ đặt / cỡ model (bật visible).
const CELL2 := Vector2(32, 16)   ## ô vật cản trên màn hình 2D (VltkMap.cell)
const STRUCT_DIRS := ["user://avatar3d/structures/", "res://data/avatar3d/structures/"]
const STRUCT_EXTS := ["glb", "gltf", "fbx", "tscn"]
const FADE_ALPHA := 0.12   ## vật che nhân vật: gần trong suốt (nhìn thấp có 3-4 lớp cây chồng nhau)
static var _struct_model_file := {}   ## tên ảnh -> đường dẫn model ("" = không có)

func make_structure(h: Node2D, above: bool) -> Node3D:
	var small := _make_nature_of(h)   ## cỏ, hoa, đá, gỗ, vật nhỏ dưới nền: model 3D thật
	if small != null:
		return small
	var blocks := _make_blocks(h, above)
	if blocks == null:
		return null
	var root := Node3D.new()
	root.visible = h.is_visible_in_tree()
	blocks.name = "Khoi"
	blocks.visible = false
	root.add_child(blocks)
	var sprites: Array = []
	for c in h.get_children():
		if c is Sprite2D and (c as Sprite2D).texture != null:
			sprites.append(c)
	if sprites.is_empty():
		blocks.visible = true
		return root
	if _world != null and is_instance_valid(_world) and _world.map != null:
		_layout_map = str(_world.map.map_dir).get_file()
	var lay := _layout_piece(h, sprites[0])
	if not lay.is_empty():
		_attach_layout(root, lay)
		return root
	var model := _structure_model(h)
	if model != null:
		var base := _card_base(sprites[0], h, (sprites[0] as Sprite2D).global_transform)
		model.position = base["pivot"]
		soft_alpha_display(model)
		root.add_child(model)
		start_structure_anim(model, h.global_position)
		return root
	var kind := image_kind(str(h.get_meta("img", "")))
	if kind == "flat":
		## Gợn sóng / sóng biển / cá trên mặt nước: nằm phẳng như mặt nước (dựng đứng thì thành vệt trắng dựng giữa hồ).
		for sp in sprites:
			var fq := make_ground_quad(sp, 0.006)
			fq.material_override = _tex_soft_material((sp as Sprite2D).texture, 1.0)
			root.add_child(fq)
		return root
	var plant := kind == "plant"
	## Ảnh chưa có tên trong danh mục (không phải mảnh nhà / tường ghép): 1 ảnh hẹp và cao, không xô nghiêng = cột, cột cờ,
	## tượng... đứng riêng -> quay theo camera như đá.
	if kind == "" and not above and sprites.size() == 1 and _is_pole_like(sprites[0]):
		kind = "prop"
	## Ảnh chưa có tên, DẸT NGANG (cao <= 0,55 bề ngang: mảng sàn đá, cột đổ nằm đất, ván...): NẰM PHẲNG như 2D. Dựng tấm
	## gấp khúc thì thành vệt dọc nhạt màu, che bóng phía sau (và mờ đi khi nhân vật đi qua).
	if kind == "" and not above and sprites.size() == 1 and _is_floor_like(sprites[0]):
		var fq := make_ground_quad(sprites[0], 0.006)
		fq.material_override = _tex_soft_material((sprites[0] as Sprite2D).texture, 1.0)
		root.add_child(fq)
		return root
	var composite := kind == "composite"
	if composite:
		kind = ""
	var color := _avg_color((sprites[0] as Sprite2D).texture) if kind == "" and not composite else Color.BLACK
	var cards: Array = []
	for sp in sprites:
		var sheared := absf((sp as Sprite2D).global_transform.x.y) > 0.01
		## Cây cỏ: theo danh sách ảnh (tools/export_tree_sprites.py). Ảnh ngoài danh sách (map xuất sau danh mục): đoán
		## theo màu xanh như cũ (chỉ ảnh không xô nghiêng). Đá / gốc cây ("prop"): cũng quay theo camera nhưng không lắc.
		var is_tree := plant or (kind == "" and not above and not sheared and color.g > color.r * 1.04 and color.g > color.b * 1.1)
		var card := _make_card(sp, h, is_tree or kind == "prop", is_tree, is_tree and is_clump(str(h.get_meta("img", ""))))
		if card != null:
			root.add_child(card)
			cards.append(card)
	root.set_meta("cards", cards)
	root.set_meta("above", above)
	return root

static var _used_rect_cache := {}
## Ảnh dáng cột: không xô nghiêng, phần có hình hẹp (<= 112 px) và cao gấp >= 1,8 lần bề ngang.
static func _is_pole_like(sp: Sprite2D) -> bool:
	if absf(sp.global_transform.x.y) > 0.01:
		return false
	if sp.texture == null:
		return false
	var key := sp.texture.get_rid().get_id()
	if not _used_rect_cache.has(key):
		var r := Rect2i()
		var img := sp.texture.get_image()
		if img != null and not img.is_empty():
			if img.is_compressed():
				img.decompress()
			r = img.get_used_rect()
		_used_rect_cache[key] = r
	var used: Rect2i = _used_rect_cache[key]
	var w := used.size.x * absf(sp.global_transform.x.x)
	var hh := used.size.y * absf(sp.global_transform.y.y)
	return w > 4.0 and w <= 112.0 and hh >= w * 1.8

static func _is_floor_like(sp: Sprite2D) -> bool:
	if not _is_pole_like(sp) and _used_rect_cache.has(sp.texture.get_rid().get_id()):
		var used: Rect2i = _used_rect_cache[sp.texture.get_rid().get_id()]
		var w := used.size.x * absf(sp.global_transform.x.x)
		var hh := used.size.y * absf(sp.global_transform.y.y)
		return w > 24.0 and hh <= w * 0.55
	return false

## CÔNG TRÌNH THEO BỐ CỤC (data/avatar3d/structures/layouts.json, ghi bởi tools/structure3d.py): 1 model thay CẢ CỤM
## mảnh ảnh (nhà / tháp ráp nhiều mảnh, ảnh xô nghiêng). Mỗi mảnh: tên ảnh + vị trí góc trên trái của nó trong ẢNH THAM
## CHIẾU của model (ảnh ráp). Gốc ảnh tham chiếu trên map = gốc Sprite2D của mảnh - (x, y); model đặt tại
## to3d(gốc + pivot) (pivot = điểm ảnh tham chiếu ứng với gốc model, trên mặt đất). Mảnh nào của cụm tới trước thì đặt
## model, các mảnh khác để trống; mảnh giữ model bị giải phóng (vùng map dỡ đi) thì mảnh khác còn lại nhận model.
const LAYOUTS_FILE := "res://data/avatar3d/structures/layouts.json"
static var _layouts := {}         ## tên model -> {pivot, pieces}
static var _layout_by_img := {}   ## tên ảnh mảnh -> [{name, x, y}]
static var _layouts_loaded := false
static var _layout_unattached := {}   ## tên model có bố cục nhưng attached = false -> không đặt theo cách nào
static var _layout_map := ""          ## tên thư mục map đang dựng ("map_202"), so với mục "maps" của layouts.json
## CỤM ĐANG CÓ TRÊN MAP: tên model -> [{key, origin, members: [root của từng mảnh]}]. Các mảnh của 1 vách trong dữ liệu
## map lệch nhau vài px (làm tròn khi xuất, ảnh ráp lại theo mép) nên gốc tính ra không trùng khít: gom theo khoảng cách
## (LAYOUT_JOIN_PX, hoặc "tol" riêng của model). 1 cụm không có 2 mảnh cùng ảnh -> 2 vách sát nhau không bị gộp làm 1.
const LAYOUT_JOIN_PX := 8.0
var _layout_clusters := {}

static func _load_layouts() -> void:
	if _layouts_loaded:
		return
	_layouts_loaded = true
	if not JsonFile.exists(LAYOUTS_FILE):
		return
	var d: Variant = JSON.parse_string(JsonFile.read_text(LAYOUTS_FILE))
	if not d is Dictionary:
		return
	var models: Dictionary = d.get("models", {})
	for name in models:
		var L: Dictionary = models[name]
		if not bool(L.get("attached", true)):
			_layout_unattached[name] = true   ## đã dựng nhưng chưa gắn map (structure3d.py attach)
			continue
		_layouts[name] = L   ## có mục "maps" = chỉ gắn ở các map đó (structure3d.py attach --map)
		if L.has("cut_of"):
			continue   ## bản cắt: chỉ đặt qua mục "cuts" của model gốc (_layout_cut)
		for p in L.get("pieces", []):
			var img := str(p["img"])
			if not _layout_by_img.has(img):
				_layout_by_img[img] = []
			_layout_by_img[img].append({"name": str(name), "x": float(p["x"]), "y": float(p["y"])})

## Model được gắn ở map đang dựng? Không có mục "maps" = mọi map.
static func _layout_on_map(name: String) -> bool:
	var maps: Array = (_layouts.get(name, {}) as Dictionary).get("maps", [])
	return maps.is_empty() or maps.has(_layout_map)

## Chỗ này map chỉ dùng một phần số mảnh -> tên bản cắt chỉ gồm các mảnh đó ("" = dùng nguyên model). Danh sách chỗ ghi
## sẵn trong layouts.json ("cuts": {map: [[x, y, tên bản cắt]]}, structure3d.py cuts) vì map dỡ / nạp dần từng vùng: lúc
## mảnh đầu tới chưa biết các mảnh kia có hay không. Tên "-" = chưa dựng bản cắt: chỗ đó giữ ảnh 2D, không hiện thừa khối.
static func _layout_cut(name: String, img: String, origin: Vector2) -> String:
	var L: Dictionary = _layouts[name]
	var best_d := float(L.get("tol", LAYOUT_JOIN_PX))
	var best := ""
	for c: Array in (L.get("cuts", {}) as Dictionary).get(_layout_map, []):
		var d := maxf(absf(float(c[0]) - origin.x), absf(float(c[1]) - origin.y))
		var cn := str(c[2])
		if d <= best_d and cn == "-":
			best_d = d
			best = cn
		elif d <= best_d and _layouts.has(cn) and _struct_model_path(cn) != "" \
				and (_layouts[cn]["pieces"] as Array).any(func(p): return str(p["img"]) == img):
			best_d = d
			best = cn
	return best

## Mảnh ảnh này thuộc cụm có model? -> {key, name, origin}; {} = không.
static func _layout_piece(h: Node2D, sp: Sprite2D) -> Dictionary:
	_load_layouts()
	var img := str(h.get_meta("img", "")).get_file().get_basename()
	if img == "" or not _layout_by_img.has(img):
		return {}
	for e in _layout_by_img[img]:
		if not _layout_on_map(e["name"]) or _struct_model_path(e["name"]) == "":
			continue
		var origin: Vector2 = sp.global_transform.origin - Vector2(e["x"], e["y"])
		var cut := _layout_cut(e["name"], img, origin)
		if cut == "-":
			continue
		if cut != "":
			for p in _layouts[cut]["pieces"]:
				if str(p["img"]) == img:
					origin = sp.global_transform.origin - Vector2(float(p["x"]), float(p["y"]))
			return {"key": "%s@%d,%d" % [cut, roundi(origin.x), roundi(origin.y)], "name": cut, "origin": origin, "img": img}
		return {"key": "%s@%d,%d" % [e["name"], roundi(origin.x), roundi(origin.y)], "name": e["name"], "origin": origin, "img": img}
	return {}

## Cụm đang có nhận được mảnh này (gần nhất trong tầm gom, chưa có ảnh này); {} = phải mở cụm mới.
func _find_layout_cluster(lay: Dictionary) -> Dictionary:
	var best := {}
	var best_d := float((_layouts.get(lay["name"], {}) as Dictionary).get("tol", LAYOUT_JOIN_PX))
	var alive: Array = []
	for c: Dictionary in _layout_clusters.get(lay["name"], []):
		var members: Array = (c["members"] as Array).filter(func(n): return is_instance_valid(n) and not (n as Node).is_queued_for_deletion())
		c["members"] = members
		if members.is_empty():
			continue
		alive.append(c)
		var o: Vector2 = c["origin"]
		var d := maxf(absf(o.x - lay["origin"].x), absf(o.y - lay["origin"].y))
		if d > best_d:
			continue
		if d >= 1.0 and members.any(func(n): return (n.get_meta("layout") as Dictionary)["img"] == lay["img"]):
			continue
		best = c
		best_d = d
	_layout_clusters[lay["name"]] = alive
	return best

func _attach_layout(root: Node3D, lay: Dictionary) -> void:
	var c := _find_layout_cluster(lay)
	if c.is_empty():
		c = {"key": lay["key"], "origin": lay["origin"], "members": []}
		(_layout_clusters[lay["name"]] as Array).append(c)
	lay = lay.duplicate()
	lay["cluster"] = c
	lay["origin"] = c["origin"]   ## cả cụm dùng 1 gốc: mảnh khác nhận lại model thì model không nhích
	root.set_meta("layout", lay)
	(c["members"] as Array).append(root)
	for m in c["members"]:
		if m != root and (m as Node).has_meta("layout_owner"):
			return
	_place_layout_model(root)

func _place_layout_model(root: Node3D) -> void:
	var lay: Dictionary = root.get_meta("layout")
	var model := _load_struct_model(lay["name"])
	if model == null:
		return
	var pv: Array = (_layouts[lay["name"]] as Dictionary).get("pivot", [0, 0])
	model.position = to3d(lay["origin"] + Vector2(float(pv[0]), float(pv[1])))
	## "lift" (px ảnh): vật đứng TRÊN vật khác (phần trên cổng đá trên 4 trụ, tháp đèn trên nóc chòi). Dời dọc tia nhìn
	## (cao thêm lift px + ra trước lift px): góc mặc định không đổi 1 điểm ảnh, xoay camera thì vẫn chồng đúng chỗ.
	var lift := float((_layouts[lay["name"]] as Dictionary).get("lift", 0.0)) / 100.0
	model.position += Vector3(0, lift / cos(deg_to_rad(30.0)), lift / sin(deg_to_rad(30.0)))
	soft_alpha_display(model)
	root.add_child(model)
	start_structure_anim(model, lay["origin"])
	root.set_meta("layout_owner", true)
	root.tree_exiting.connect(_on_layout_owner_exit.bind(root), CONNECT_ONE_SHOT)

func _on_layout_owner_exit(root: Node3D) -> void:
	for m in ((root.get_meta("layout") as Dictionary)["cluster"] as Dictionary)["members"]:
		if m != root and is_instance_valid(m) and (m as Node).is_inside_tree() and not (m as Node).is_queued_for_deletion():
			_place_layout_model(m)
			return

## VẬT NHỎ DƯỚI NỀN (cỏ, hoa, bụi, lau, đá, gốc cây, khúc gỗ, hũ, thùng...): data/avatar3d/structures/nature/<tên>.glb,
## chỗ đặt ở layouts_nature.json (ghi bởi tools/structure3d_build/nature/finish.py; cùng cách tính với layouts.json).
## Map có hàng nghìn chỗ đặt nên mỗi vật chỉ là 1 MeshInstance3D: lưới + vật liệu nạp 1 lần, dùng chung. Cây cỏ dùng shader
## gió như tấm cây. Cây to không nằm trong danh sách (vẫn là tấm hình quay theo camera).
const NATURE_DIR := "res://data/avatar3d/structures/nature/"
const NATURE_FILE := "res://data/avatar3d/structures/layouts_nature.json"
static var nature_3d := true          ## model 3D cho vật nhỏ dưới nền (layouts_nature.json); false = tấm hình đứng như cũ
static var _nature_by_img := {}       ## tên ảnh -> {file, plant, offset, first}
static var _nature_loaded := false
static var _nature_models := {}       ## tên file -> {mesh, normal: [vật liệu], faded: [vật liệu]}; {} = không nạp được

static func _load_nature() -> void:
	_nature_loaded = true
	var d: Variant = JSON.parse_string(JsonFile.read_text(NATURE_FILE)) if JsonFile.exists(NATURE_FILE) else null
	if not d is Dictionary:
		return
	var models: Dictionary = d.get("models", {})
	for name in models:
		var L: Dictionary = models[name]
		var pieces: Array = L.get("pieces", [])
		for i in pieces.size():
			_nature_by_img[str(pieces[i]["img"])] = {"file": str(L.get("model", name)), "plant": str(L.get("kind", "")) == "plant", "first": i == 0,
				"offset": Vector2(float(L["pivot"][0]) - float(pieces[i]["x"]), float(L["pivot"][1]) - float(pieces[i]["y"]))}

static func _nature_model(file: String, plant: bool) -> Dictionary:
	if _nature_models.has(file):
		return _nature_models[file]
	var out := {}
	var path := NATURE_DIR + file + ".glb"
	var ps := load(path) as PackedScene if ResourceLoader.exists(path) else null
	var scene := ps.instantiate() if ps != null else null
	if scene != null:
		var meshes: Array = []
		_collect_mesh_instances(scene, meshes)
		if not meshes.is_empty() and (meshes[0] as MeshInstance3D).mesh != null:
			var mesh: Mesh = (meshes[0] as MeshInstance3D).mesh
			var normal: Array = []
			var faded: Array = []
			for i in mesh.get_surface_count():
				var bm := mesh.surface_get_material(i) as BaseMaterial3D
				var tex: Texture2D = bm.albedo_texture if bm != null else null
				if tex == null:
					continue
				var cut := bm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED
				if plant and tree_wind:
					var w := _wind_material(tex, false)
					w.set_shader_parameter("scissor", 0.5)   ## ảnh đã bỏ bóng vẽ sẵn: giữ được lá mảnh hơn ngưỡng 0,7
					normal.append(w)
					faded.append(_wind_material(tex, true))
				else:
					normal.append(_tex_material(tex, cut))
					faded.append(_tex_soft_material(tex, FADE_ALPHA))
			if normal.size() == mesh.get_surface_count():
				out = {"mesh": mesh, "normal": normal, "faded": faded}
		scene.free()
	_nature_models[file] = out
	return out

## Vật nhỏ ứng với ảnh `img` của sprite này; null = không có model (dựng như cũ).
static func make_nature(sp: Sprite2D, img: String) -> Node3D:
	if not nature_3d:
		return null
	if not _nature_loaded:
		_load_nature()
	var e: Dictionary = _nature_by_img.get(img.get_file().get_basename(), {})
	if e.is_empty():
		return null
	var m := _nature_model(e["file"], e["plant"])
	if m.is_empty():
		return null
	var root := Node3D.new()
	if not e["first"]:
		return root   ## lát thứ 2 của vật bị cắt đôi: lát đầu đã đặt cả model
	var mi := MeshInstance3D.new()
	mi.mesh = m["mesh"]
	mi.position = to3d(sp.global_transform.origin + (e["offset"] as Vector2))
	mi.set_meta("nature", e["file"])
	_set_nature_faded(mi, false)
	var box := mi.mesh.get_aabb()
	var z := box.get_center().z
	mi.set_meta("vsurf", 0)
	mi.set_meta("feet", PackedVector3Array([Vector3(box.position.x, 0, z), Vector3(box.end.x, 0, z)]))
	mi.set_meta("h", box.end.y)
	if e["plant"]:   ## lớp tuyết phủ (SnowField) nhận cây qua 2 mục này
		mi.set_meta("tex", (m["mesh"].surface_get_material(0) as BaseMaterial3D).albedo_texture)
		mi.set_meta("wind", true)
	mi.extra_cull_margin = 0.2
	root.add_child(mi)
	return root

static func has_nature(img: String) -> bool:
	if not _nature_loaded:
		_load_nature()
	var e: Dictionary = _nature_by_img.get(img.get_file().get_basename(), {}) if nature_3d else {}
	return not e.is_empty() and not _nature_model(e["file"], e["plant"]).is_empty()

func _make_nature_of(h: Node2D) -> Node3D:
	for c in h.get_children():
		if c is Sprite2D and (c as Sprite2D).texture != null:
			var root := make_nature(c as Sprite2D, str(h.get_meta("img", "")))
			if root != null:
				root.visible = h.is_visible_in_tree()
				root.set_meta("cards", root.get_children())
			return root
	return null

static func _set_nature_faded(mi: MeshInstance3D, faded: bool) -> void:
	var mats: Array = (_nature_models[mi.get_meta("nature")] as Dictionary)["faded" if faded else "normal"]
	for i in mats.size():
		mi.set_surface_override_material(i, mats[i])

## Bản làm mờ (vật che nhân vật) / bản thường của tấm hình hoặc vật nhỏ.
static func _set_card_faded(mi: MeshInstance3D, faded: bool) -> void:
	if mi.has_meta("nature"):
		_set_nature_faded(mi, faded)
	else:
		mi.set_surface_override_material(int(mi.get_meta("vsurf")), _vert_material(mi, faded))

## Model thay ảnh (theo tên file ảnh trong map). null = chưa có.
static func _structure_model(h: Node2D) -> Node3D:
	var name := str(h.get_meta("img", "")).get_file().get_basename()
	if name == "":
		return null
	_load_layouts()
	if _layout_unattached.has(name) or (_layouts.has(name) and not _layout_on_map(name)):
		return null
	return _load_struct_model(name)

static func _load_struct_model(name: String) -> Node3D:
	var file := _struct_model_path(name)
	if file == "":
		return null
	if file.ends_with(".tscn"):
		var ps := load(file) as PackedScene
		var n := ps.instantiate() if ps != null else null
		return n if n is Node3D else null
	return Model3DLoader._load_scene(file)

static func _struct_model_path(name: String) -> String:
	if not _struct_model_file.has(name):
		var found := ""
		for base in STRUCT_DIRS:
			for ext in STRUCT_EXTS:
				var f: String = base + name + "." + ext
				if FileAccess.file_exists(f) or ResourceLoader.exists(f):
					found = f
					break
			if found != "":
				break
		_struct_model_file[name] = found
	return _struct_model_file[name]

## MÀU MỀM + BÓNG ĐÚNG cho model vật thể có vật liệu CẮT ALPHA (cành, lá, cỏ: glTF alphaMode MASK):
##  - lưới vẽ màu: đổi sang alpha trộn có tiền-độ-sâu -> viền cành mờ y như ảnh 2D gốc (cắt alpha bỏ mất điểm ảnh
##    mờ < 50%: cành lởm chởm, viền tối - đo bằng color_match_gate trượt), KHÔNG đổ bóng (Godot không đổ bóng từ
##    vật liệu trộn);
##  - bản sao "<tên>_bong" cùng lưới, giữ vật liệu cắt alpha gốc, CHỈ ĐỔ BÓNG -> bóng nắng đúng hình cành.
## Bản sao là con của lưới gốc nên lắc gió theo. Vật liệu mềm dùng chung (cache theo vật liệu gốc).
static var _soft_mat_cache := {}
static func soft_alpha_display(model: Node) -> void:
	var meshes: Array = []
	_collect_mesh_instances(model, meshes)
	for mi: MeshInstance3D in meshes:
		if mi.mesh == null:
			continue
		var n := mi.mesh.get_surface_count()
		var soft: Array = []
		var any := false
		for s in n:
			var bm := mi.get_active_material(s) as BaseMaterial3D
			if bm != null and bm.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
				var key := bm.get_instance_id()
				if not _soft_mat_cache.has(key):
					var sm := bm.duplicate() as BaseMaterial3D
					sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
					_soft_mat_cache[key] = sm
				soft.append(_soft_mat_cache[key])
				any = true
			else:
				soft.append(null)
		if not any:
			continue
		var twin := MeshInstance3D.new()
		twin.name = str(mi.name) + "_bong"
		twin.mesh = mi.mesh
		twin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		for s in n:
			twin.set_surface_override_material(s, mi.get_active_material(s))
		mi.add_child(twin)
		for s in n:
			if soft[s] != null:
				mi.set_surface_override_material(s, soft[s])
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

static func _collect_mesh_instances(n: Node, out: Array) -> void:
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		_collect_mesh_instances(c, out)

## CHUYỂN ĐỘNG TUỲ CHỌN của model vật thể map: file .glb CÓ đoạn chuyển động (cây gió, cờ bay, lửa...) thì tự phát lặp;
## file KHÔNG có (nhà, tường...) thì đứng yên - không cần cờ gì. Có nhiều đoạn: ưu tiên tên trong STRUCT_ANIM_NAMES,
## không có thì lấy đoạn đầu (bỏ "RESET"). Mỗi bản bắt đầu lệch nhịp theo vị trí (cả rừng không lắc đều tăm tắp).
## Chỉ chạy khi đang thấy trên màn hình (VisibleOnScreenNotifier3D) -> ngoài màn hình không tốn CPU.
const STRUCT_ANIM_NAMES := ["idle", "loop", "wind", "Idle", "Loop", "Wind"]
static func start_structure_anim(model: Node3D, seed_pos: Vector2) -> AnimationPlayer:
	var player := Model3DLoader._find_player(model)
	if player == null:
		return null
	var pick := ""
	var names := player.get_animation_list()
	for n in STRUCT_ANIM_NAMES:
		if names.has(n):
			pick = n
			break
	if pick == "":
		for n in names:
			if n != "RESET":
				pick = n
				break
	if pick == "":
		return null
	var anim := player.get_animation(pick)
	if anim.loop_mode == Animation.LOOP_NONE:
		anim.loop_mode = Animation.LOOP_LINEAR
	player.play(pick)
	var phase := fposmod(sin(seed_pos.x * 12.9898 + seed_pos.y * 78.233) * 43758.5453, 1.0)
	player.seek(phase * anim.length, true)
	var aabb := _model_aabb(model, Transform3D.IDENTITY)
	if aabb.size != Vector3.ZERO:
		var vis := VisibleOnScreenNotifier3D.new()
		vis.name = "AnimVis"
		vis.aabb = aabb
		model.add_child(vis)
		player.active = false   ## bật khi vào màn hình (chưa từng thấy thì không chạy)
		vis.screen_entered.connect(player.set.bind(&"active", true))
		vis.screen_exited.connect(player.set.bind(&"active", false))
	return player

static func _model_aabb(n: Node, xf: Transform3D) -> AABB:
	var out := AABB()
	var first := true
	for c in n.get_children():
		if not c is Node3D:
			continue
		var cx: Transform3D = xf * (c as Node3D).transform
		var b := AABB()
		var has := false
		if c is VisualInstance3D:
			b = cx * (c as VisualInstance3D).get_aabb()
			has = true
		var sub := _model_aabb(c, cx)
		if sub.size != Vector3.ZERO:
			b = b.merge(sub) if has else sub
			has = true
		if has:
			out = b if first else out.merge(b)
			first = false
	return out

## Loại ảnh vật thể map theo tên spr gốc. Ảnh tên băm sprites/<crc32 tên spr gốc>_<frame>.png -> tra mã băm trong
## data/maps/tree_sprites.json (tools/export_tree_sprites.py):
##   "plant" cây, hoa cỏ, lau sậy, tre... -> quay theo camera + lắc gió
##   "prop"  đá tảng, đá núi, gốc cây đứng lẻ -> quay theo camera, đứng yên (tấm cố định xoay camera thành vệt mỏng)
##   "flat"  gợn sóng, sóng biển, cá trên mặt nước -> nằm phẳng
##   ""      còn lại (nhà, tường, đồ vật...) -> tấm hình dựng theo chân đế
const TREE_LIST := "res://data/maps/tree_sprites.json"
static var _image_kinds: Dictionary = {}
static var _tree_loaded := false
static func image_kind(img: String) -> String:
	if not _tree_loaded:
		_tree_loaded = true
		var d = JSON.parse_string(JsonFile.read_text(TREE_LIST)) if JsonFile.exists(TREE_LIST) else null
		if d is Dictionary:
			for pair in [["composite", "composite"], ["hashes", "plant"], ["props", "prop"], ["flat", "flat"]]:
				for k in d.get(pair[0], []):
					_image_kinds[str(k)] = pair[1]
			for k in d.get("clump", []):
				_clumps[str(k)] = true
			for pair in [["cover_plant", "plant"], ["cover_prop", "prop"]]:
				for k in d.get(pair[0], []):
					_cover_kinds[str(k)] = pair[1]
	if img == "":
		return ""
	return str(_image_kinds.get(img.get_file().get_basename().get_slice("_", 0), ""))

## Cây MỌC THÀNH CỤM nhiều thân (xương rồng, lau sậy, bụi tre): mỗi cột ảnh đứng ở gốc riêng (_make_card).
static var _clumps: Dictionary = {}
static func is_clump(img: String) -> bool:
	image_kind("")   ## nạp danh sách
	return img != "" and _clumps.has(img.get_file().get_basename().get_slice("_", 0))

## Lớp phủ mặt đất: "plant" / "prop" = dựng đứng (cỏ, hoa, cây, đá), "" = nằm phẳng (đường, gạch, sườn núi...).
static var _cover_kinds: Dictionary = {}
static func cover_kind(img: String) -> String:
	image_kind("")   ## nạp danh sách
	if img == "":
		return ""
	return str(_cover_kinds.get(img.get_file().get_basename().get_slice("_", 0), ""))

static func is_plant_image(img: String) -> bool:
	return image_kind(img) == "plant"

## Cây trong map VLTK hay vẽ XÔ NGHIÊNG (ma trận 2x2, cột ảnh lệch dọc theo bề ngang) -> dựng thẳng lại trước khi quay
## theo camera, không thì tấm hình bị kéo xiên. Giữ đúng cột giữa ảnh (cùng chỗ đứng, cùng chiều cao như 2D).
static func _upright(xf: Transform2D, rect: Rect2) -> Transform2D:
	if absf(xf.x.y) <= 0.01 and absf(xf.y.x) <= 0.01:
		return xf
	var mid := (rect.position.x + rect.end.x) * 0.5
	var sx := xf.x.length()
	var sy := absf(xf.y.y)
	var anchor := xf * Vector2(mid, 0.0)
	return Transform2D(Vector2(sx, 0.0), Vector2(0.0, sy), anchor - Vector2(sx * mid, 0.0))

## Hàng ảnh làm CHÂN ĐẾ (toạ độ trong ảnh) + điểm giữa chân đế (3D). Ảnh xô nghiêng (tường chéo): hàng dưới cùng của
## ảnh nằm đúng chân tường. Ảnh thường: đường sắp độ sâu của holder (y của holder) là mép đất phía trước.
func _card_base(sp: Sprite2D, h: Node2D, xf: Transform2D) -> Dictionary:
	var rect := sp.get_rect()
	var vb := rect.end.y
	if absf(xf.x.y) <= 0.01 and absf(xf.y.y) > 0.0001:
		var foot_y := float(h.get_meta("foot_y", h.global_position.y))   ## lớp phủ: mép dưới phần đặc (không có holder)
		vb = clampf((foot_y - xf.origin.y) / xf.y.y, rect.position.y, rect.end.y)
	var mid := Vector2((rect.position.x + rect.end.x) * 0.5, vb)
	return {"vb": vb, "pivot": to3d(xf * mid)}

## Tấm hình dựng từ ảnh 2D, chia CỘT dọc (CARD_COL px ảnh). Mỗi cột có CHÂN ĐẾ riêng (hàng ảnh vb[i]):
##   - Nhà, tường, đá...: chân đế từng cột = MÉP DƯỚI PHẦN ĐẶC của chính ảnh ở cột đó (_column_lows) = chỗ vật chạm đất
##     như đã vẽ -> tường nhiều ảnh nối nhau dựng LIỀN (2 ảnh kề chung điểm chân trên màn hình), nhà gấp theo mép nền.
##     Giới hạn trong dải [đường sắp độ sâu - bề ngang·0,6 ; đường sắp độ sâu + 1 ô] để mặt nền / bậc thềm không dựng đứng.
##   - Cây (quay theo camera) / cột trống: đường sắp độ sâu của holder.
## Điểm ảnh trên chân đế dựng đứng thẳng trên điểm chân cùng cột (cao = px màn hình / 0,866) -> góc camera mặc định
## thấy đúng từng điểm như 2D; dưới chân đế nằm đất. Đỉnh lưới tính so với giữa chân đế (node đặt ở đó).
const CARD_COL := 16.0
func _make_card(sp: Sprite2D, h: Node2D, billboard: bool, wind: bool = true, clump: bool = false) -> MeshInstance3D:
	var tex := sp.texture
	var rect := sp.get_rect()
	if rect.size.x < 2.0 or rect.size.y < 2.0:
		return null
	var xf := sp.global_transform
	if billboard:
		xf = _upright(xf, rect)
	var base := _card_base(sp, h, xf)
	var pivot: Vector3 = base["pivot"]
	var ky := xf.y.length() / Z_SCREEN   ## 1 px ảnh theo chiều dọc -> px chiều cao 3D
	var tsz := Vector2(tex.get_size())
	var reg := sp.region_rect if sp.region_enabled else Rect2(Vector2.ZERO, tsz)
	var n := maxi(1, ceili(rect.size.x / CARD_COL))
	var us := PackedFloat32Array()
	for i in n + 1:
		us.append(lerpf(rect.position.x, rect.end.x, float(i) / n))
	var vb := PackedFloat32Array()
	vb.resize(n + 1)
	var foot_vb := float(base["vb"])
	if billboard and xf.y.y > 0.0001:
		## Vật quay theo camera (cây, cột, cờ, đá, chum...): chân = CHỖ VẬT CHẠM ĐẤT TRONG ẢNH, không phải đường sắp độ
		## sâu của holder. Đường sắp độ sâu có thể CAO hơn chân vẽ (đoạn thân dưới bị cắt / gãy gốc) hoặc THẤP hơn (đáy
		## ảnh còn khoảng trong suốt / bóng vẽ mờ -> vật bị nâng lên, lơ lửng trên nền).
		##   Đá / cột / chum: mép dưới phần đặc thấp nhất.  Cây: GỐC THÂN theo màu vỏ cây (lá rủ thấp hơn gốc không tính).
		_column_lows(tex, reg, rect, us)   ## nạp hồ sơ cột điểm ảnh (cache)
		var low := _lowest_solid(tex, reg, rect)
		if wind:
			var trunk := _trunk_base(tex, reg, rect)
			if trunk > -INF:
				low = trunk
		if low > -INF:
			## Giới hạn quanh đường sắp độ sâu (ảnh lạ / nhận sai thân): lên tối đa 1/4 ảnh, cây xuống tối đa 30 % ảnh.
			var down := foot_vb + maxf(40.0, rect.size.y * 0.3) if wind else rect.end.y
			low = clampf(low, foot_vb - rect.size.y * 0.25, down)
			base["vb"] = clampf(low, rect.position.y, rect.end.y)
			pivot = to3d(xf * Vector2((rect.position.x + rect.end.x) * 0.5, base["vb"]))
	vb.fill(float(base["vb"]))
	if billboard and clump and xf.y.y > 0.0001:
		## Cụm nhiều cây (xương rồng, lau sậy, tre): cột thuộc CÂY KHÁC phía sau (mảng hình tách rời) đứng ở gốc của cây đó
		## -> lùi ra sau, chạm đất thay vì treo lơ lửng. Cành / lá dính liền thân theo gốc của thân (cây cọ, tay xương rồng
		## không bị kéo xuống đất). Lệch theo chiều sâu của tấm, quay theo camera vẫn đúng trước / sau.
		var vb0 := float(base["vb"])
		var plows := _part_lows(tex, reg, rect, us)
		for i in plows.size():
			if not is_nan(plows[i]) and plows[i] < vb0 - 2.0:
				vb[i] = maxf(plows[i], vb0 - rect.size.y * 0.6)
	if not billboard and xf.y.y > 0.0001:
		var lows := _column_lows(tex, reg, rect, us)
		var foot_y := float(h.global_position.y)
		var w := rect.size.x * xf.x.length()
		for i in lows.size():
			## y màn hình = gốc.y + u·x.y + v·y.y (ảnh có thể hơi xô) -> đổi giới hạn màn hình sang hàng ảnh của cột i
			var v_lo := (foot_y - w * 0.6 - CELL2.y - xf.origin.y - us[i] * xf.x.y) / xf.y.y
			var v_hi := (foot_y + CELL2.y - xf.origin.y - us[i] * xf.x.y) / xf.y.y
			var v := vb[i] if is_nan(lows[i]) else clampf(lows[i], v_lo, v_hi)
			vb[i] = clampf(v, rect.position.y, rect.end.y)
	var mesh := ArrayMesh.new()
	var vsurf := -1
	var height := 0.0
	## Vật quay theo camera: KHÔNG có mảng nằm đất vẽ nguyên ảnh (dưới chân đế chỉ còn bóng nửa trong suốt + viền — nằm đè
	## lên bóng cây bên cạnh thành mảng sáng cắt chéo). Bóng: bóng thật của mặt trời (_shadow_caster).
	## Cây: phần ảnh DƯỚI gốc thân (cỏ / rễ / lá rủ trước gốc) nằm phẳng trên đất — không dựng đứng (thân bị nâng lơ lửng
	## trên đám cỏ) và không cắt mất. Đá / cột...: không có phần nằm (chân = mép dưới phần đặc).
	for part in (2 if not billboard or wind else 1):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var any := false
		for i in n:
			var c0 := Vector2(us[i], rect.position.y if part == 0 else vb[i])
			var c1 := Vector2(us[i + 1], rect.position.y if part == 0 else vb[i + 1])
			var c2 := Vector2(us[i + 1], vb[i + 1] if part == 0 else rect.end.y)
			var c3 := Vector2(us[i], vb[i] if part == 0 else rect.end.y)
			if c3.y - c0.y < 0.5 and c2.y - c1.y < 0.5:
				continue
			any = true
			var q := [c0, c1, c2, c3]
			var bq := [vb[i], vb[i + 1], vb[i + 1], vb[i]]
			for k in [0, 1, 2, 0, 2, 3]:
				var c: Vector2 = q[k]
				st.set_normal(Vector3.BACK if part == 0 else Vector3.UP)
				st.set_uv((reg.position + (c - rect.position) / rect.size * reg.size) / tsz)
				st.add_vertex(_card_point(xf, c, bq[k], ky, pivot, part == 1))
			if part == 0:
				height = maxf(height, maxf(vb[i] - rect.position.y, vb[i + 1] - rect.position.y) * ky * PX)
		if not any:
			continue
		st.commit(mesh)
		if part == 0:
			vsurf = mesh.get_surface_count() - 1
	if mesh.get_surface_count() == 0:
		return null
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pivot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_meta("tex", tex)
	if billboard:
		mi.rotation.y = cam_yaw
		mi.set_meta("billboard", true)
		if wind:
			mi.set_meta("wind", true)
			## Cây lắc: mở rộng khung bao để không bị cắt khỏi khung nhìn khi ngọn lệch ra.
			mi.extra_cull_margin = 0.5
	for i in mesh.get_surface_count():
		## phần nằm của vật quay theo camera: vật liệu mặt đất (nhận bóng thật, bỏ bóng vẽ sẵn) -> không đè lên bóng
		var flat_mat: Material = _ground_material(tex, 0.7) if billboard else _tex_soft_material(tex, 1.0)
		mi.set_surface_override_material(i, _vert_material(mi, false) if i == vsurf else flat_mat)
	## Làm mờ khi che nhân vật: đường chân đế gấp khúc (so với pivot) + chiều cao phần đứng (m).
	var feet := PackedVector3Array()
	for i in n + 1:
		feet.append(_card_point(xf, Vector2(us[i], vb[i]), vb[i], ky, pivot, false))
	mi.set_meta("feet", feet)
	mi.set_meta("h", height)
	mi.set_meta("vsurf", vsurf)
	if billboard and vsurf >= 0 and height > 0.0:
		mi.add_child(_shadow_caster(mi, mesh, vsurf, pivot))
	return mi

## BÓNG THẬT: mặt trời (DirectionalLight3D, hướng SUN_DIR) đổ bóng lên mặt đất (ground_shadow.gdshader nhận bóng).
## Vật quay theo camera (cây, cột, đá, chum...) đổ bóng bằng 1 BẢN SAO phần đứng chỉ để đổ bóng (SHADOWS_ONLY), luôn
## QUAY MẶT VỀ PHÍA MẶT TRỜI (không xoay theo camera) -> bóng đủ hình, gốc ở chân vật, KHÔNG ĐỔI khi xoay camera,
## cây lắc thì bóng lắc theo (cùng shader gió). Ảnh bóng vẽ sẵn nửa trong suốt bị cắt alpha nên không bị trùng bóng.
## Hướng nắng theo bóng vẽ sẵn của VLTK (ngả phải và ra sau, dài ~ 0,75 chiều cao).
const SUN_H := Vector3(0.62, 0.0, -0.78)    ## hướng bóng trên mặt đất (x = phải màn hình, z = xuống màn hình)
const SUN_ELEV_DEG := 53.0                  ## độ cao mặt trời: bóng dài = cao / tan(53°) ~ 0,75 cao
static func sun_dir() -> Vector3:
	var e := deg_to_rad(SUN_ELEV_DEG)
	return (SUN_H.normalized() * cos(e) + Vector3.DOWN * sin(e)).normalized()

## Tấm hình quay theo camera (tấm đổ bóng là top_level nên đứng yên, quay về mặt trời).
func _turn_card(card: Node3D) -> void:
	card.rotation.y = cam_yaw

func _shadow_caster(mi: MeshInstance3D, mesh: ArrayMesh, vsurf: int, pivot: Vector3) -> MeshInstance3D:
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh.surface_get_arrays(vsurf))
	var c := MeshInstance3D.new()
	c.name = "DoBong"
	c.mesh = am
	c.material_override = _vert_material(mi, false)
	c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	c.extra_cull_margin = mi.extra_cull_margin
	## Con của tấm hình (ẩn / hiện theo tấm) nhưng toạ độ thế giới riêng: không xoay theo camera. Mặt tấm (+z cục bộ)
	## hướng về phía mặt trời.
	c.top_level = true
	c.transform = Transform3D(Basis(Vector3.UP, atan2(-SUN_H.x, -SUN_H.z)), pivot)
	return c

## Điểm (u, v) trong ảnh -> 3D so với pivot. Phần đứng: thẳng trên điểm chân (u, vb) của cùng cột; phần nằm: đất.
static func _card_point(xf: Transform2D, c: Vector2, vb: float, ky: float, pivot: Vector3, flat: bool) -> Vector3:
	if not flat:
		return to3d(xf * Vector2(c.x, vb), maxf(0.0, vb - c.y) * ky) - pivot
	return to3d(xf * c, 0.8) - pivot

## Mép dưới phần ĐẶC (alpha >= 0,7 — bỏ bóng vẽ sẵn alpha ~0,5) của ảnh tại từng mốc cột `us` (toạ độ ảnh) -> hàng
## ảnh; NAN = cột trống. Mỗi mốc lấy trung vị các cột điểm ảnh quanh nó (bỏ nhiễu lá / chóp lẻ), rồi lọc trung vị 3 mốc.
## Hồ sơ cột tính 1 lần cho mỗi ảnh (cache theo texture).
static var _lows_cache := {}
## Mép dưới phần ĐẶC thấp nhất của ảnh (hàng ảnh), theo TỪNG CỘT điểm ảnh (thân cây mảnh vài px không bị cành bên
## cạnh kéo lên như trung vị _column_lows). Bỏ cột lẻ: cần >= 2 cột liền nhau xuống tới đó. -INF = ảnh trống.
## GỐC THÂN CÂY (hàng ảnh): mép dưới thấp nhất của 1 dải >= 5 cột điểm ảnh liền nhau mà điểm đáy là màu VỎ CÂY (không
## xanh lá). Lá rủ xuống thấp hơn gốc không tính -> thân cây chạm đất, không lơ lửng. -INF = không thấy thân.
static var _bark_cache := {}
static func _trunk_base(tex: Texture2D, reg: Rect2, rect: Rect2) -> float:
	var key := tex.get_rid().get_id()
	var low: PackedInt32Array = _lows_cache.get(key, PackedInt32Array())
	var bark: PackedByteArray = _bark_cache.get(key, PackedByteArray())
	if bark.size() != low.size() or low.is_empty():
		return -INF
	const RUN := 5
	var best := -1
	var x0 := int(reg.position.x)
	var x1 := mini(int(reg.end.x), low.size())
	var run := 0
	for x in range(x0, x1):
		if bark[x] == 0 or low[x] < int(reg.position.y):
			run = 0
			continue
		run += 1
		if run >= RUN:
			var m := low[x]
			for j in range(x - RUN + 1, x):
				m = mini(m, low[j])
			best = maxi(best, mini(m, int(reg.end.y) - 1))
	if best < 0:
		return -INF
	return rect.position.y + (float(best) + 1.0 - reg.position.y) * rect.size.y / reg.size.y

## u0 / u1 (toạ độ ảnh, tuỳ chọn): chỉ xét dải cột đó (cây: quanh THÂN — lá rủ thấp hơn gốc không kéo chân xuống).
static func _lowest_solid(tex: Texture2D, reg: Rect2, rect: Rect2, u0 := -INF, u1 := INF) -> float:
	var low: PackedInt32Array = _lows_cache.get(tex.get_rid().get_id(), PackedInt32Array())
	var best := -1
	var kx := reg.size.x / rect.size.x
	var x0 := maxi(int(reg.position.x), int(reg.position.x + (u0 - rect.position.x) * kx) if u0 > -INF else 0)
	var x1 := mini(mini(int(reg.end.x), low.size()), int(ceil(reg.position.x + (u1 - rect.position.x) * kx)) if u1 < INF else 1 << 30)
	for x in range(x0, x1):
		if low[x] < int(reg.position.y):
			continue
		var v := low[x]
		if x + 1 < x1:
			v = mini(v, low[x + 1])
		elif x > x0:
			v = mini(v, low[x - 1])
		best = maxi(best, mini(v, int(reg.end.y) - 1))
	if best < 0:
		return -INF
	return rect.position.y + (float(best) + 1.0 - reg.position.y) * rect.size.y / reg.size.y

## Mép dưới của MẢNG HÌNH LIỀN (cây riêng trong cụm) chứa điểm đáy của từng cột — theo mốc `us`, hàng ảnh; NAN = trống.
## Mảng hình: các ô 3x3 px có điểm đặc nối liền nhau (8 hướng). Cành / tay dính thân cùng mảng với thân -> cùng gốc.
static var _part_cache := {}
static func _part_lows(tex: Texture2D, reg: Rect2, rect: Rect2, us: PackedFloat32Array) -> PackedFloat32Array:
	var key := tex.get_rid().get_id()
	if not _part_cache.has(key):
		var per_x := PackedInt32Array()
		var img := tex.get_image()
		if img != null and not img.is_empty():
			if img.is_compressed():
				img.decompress()
			if img.get_format() != Image.FORMAT_RGBA8:
				img.convert(Image.FORMAT_RGBA8)
			var data := img.get_data()
			var iw := img.get_width()
			var ih := img.get_height()
			const C := 3
			var cw := ceili(iw / float(C))
			var ch := ceili(ih / float(C))
			var solid := PackedByteArray()
			solid.resize(cw * ch)
			for y in ih:
				for x in iw:
					if data[(y * iw + x) * 4 + 3] >= 179:
						solid[(y / C) * cw + x / C] = 1
			var lab := PackedInt32Array()
			lab.resize(cw * ch)
			lab.fill(-1)
			var comp_low := PackedInt32Array()
			for start in cw * ch:
				if solid[start] == 0 or lab[start] >= 0:
					continue
				var id := comp_low.size()
				var lowc := 0
				var stack := PackedInt32Array([start])
				lab[start] = id
				while not stack.is_empty():
					var c: int = stack[stack.size() - 1]
					stack.resize(stack.size() - 1)
					var cx := c % cw
					var cy := c / cw
					lowc = maxi(lowc, cy)
					for dy in range(-1, 2):
						for dx in range(-1, 2):
							var nx := cx + dx
							var ny := cy + dy
							if nx < 0 or ny < 0 or nx >= cw or ny >= ch:
								continue
							var n := ny * cw + nx
							if solid[n] == 1 and lab[n] < 0:
								lab[n] = id
								stack.append(n)
				comp_low.append(mini(ih - 1, lowc * C + C - 1))
			per_x.resize(iw)
			per_x.fill(-1)
			for x in iw:
				var cx := x / C
				var cy := ch - 1
				while cy >= 0:
					var l := lab[cy * cw + cx]
					if l >= 0:
						per_x[x] = comp_low[l]
						break
					cy -= 1
		_part_cache[key] = per_x
	var px: PackedInt32Array = _part_cache[key]
	var out := PackedFloat32Array()
	var kx := reg.size.x / rect.size.x
	var ky := reg.size.y / rect.size.y
	for u in us:
		var x := clampi(int(reg.position.x + (u - rect.position.x) * kx), int(reg.position.x), mini(int(reg.end.x), px.size()) - 1)
		## trung vị các cột quanh mốc (bỏ nhiễu)
		var vals: Array[int] = []
		for xx in range(maxi(int(reg.position.x), x - 4), mini(mini(int(reg.end.x), px.size()), x + 5)):
			if px[xx] >= int(reg.position.y):
				vals.append(px[xx])
		if vals.is_empty():
			out.append(NAN)
			continue
		vals.sort()
		out.append(rect.position.y + (float(mini(vals[vals.size() / 2], int(reg.end.y) - 1)) + 1.0 - reg.position.y) / ky)
	return out

static func _column_lows(tex: Texture2D, reg: Rect2, rect: Rect2, us: PackedFloat32Array) -> PackedFloat32Array:
	var key := tex.get_rid().get_id()
	if not _lows_cache.has(key):
		var low := PackedInt32Array()
		var bark := PackedByteArray()
		var img := tex.get_image()
		if img != null and not img.is_empty():
			if img.is_compressed():
				img.decompress()
			if img.get_format() != Image.FORMAT_RGBA8:
				img.convert(Image.FORMAT_RGBA8)
			var data := img.get_data()
			var iw := img.get_width()
			low.resize(iw)
			bark.resize(iw)
			for x in iw:
				low[x] = -1
				bark[x] = 0
				var y := img.get_height() - 1
				while y >= 0:
					var o := (y * iw + x) * 4
					if data[o + 3] >= 179:   ## alpha >= 0,7
						low[x] = y
						## màu điểm đáy KHÔNG xanh lá (vỏ cây nâu / xám / đen) -> cột thuộc thân / rễ
						bark[x] = 1 if float(data[o + 1]) <= float(data[o]) * 1.08 + 4.0 else 0
						break
					y -= 1
		_lows_cache[key] = low
		_bark_cache[key] = bark
	var low: PackedInt32Array = _lows_cache[key]
	var out := PackedFloat32Array()
	if low.is_empty():
		for u in us:
			out.append(NAN)
		return out
	var kx := reg.size.x / rect.size.x
	var ky := reg.size.y / rect.size.y
	for u in us:
		var cx := reg.position.x + (u - rect.position.x) * kx
		var vals: Array[int] = []
		for x in range(int(cx - CARD_COL * 0.5 * kx), int(cx + CARD_COL * 0.5 * kx) + 1):
			if x >= int(reg.position.x) and x < int(reg.end.x) and x < low.size() and low[x] >= int(reg.position.y):
				vals.append(mini(low[x], int(reg.end.y) - 1))
		if vals.is_empty():
			out.append(NAN)
			continue
		vals.sort()
		out.append(rect.position.y + (float(vals[vals.size() / 2]) + 1.0 - reg.position.y) / ky)
	var sm := out.duplicate()
	for i in range(1, out.size() - 1):
		if not is_nan(out[i - 1]) and not is_nan(out[i]) and not is_nan(out[i + 1]):
			var t := [out[i - 1], out[i], out[i + 1]]
			t.sort()
			sm[i] = t[1]
	return sm

## Phần đứng của tấm hình: cắt alpha ngưỡng CAO — bóng vẽ sẵn trong ảnh VLTK là điểm đen alpha ~50%, ngưỡng 0,5 sẽ
## giữ chúng thành mảng đen dựng đứng; bóng đã có ở phần nằm đất.
static func _card_material(tex: Texture2D) -> StandardMaterial3D:
	var key := "k%d" % tex.get_rid().get_id()
	if not _mat_cache.has(key):
		var m := (_tex_material(tex, true)).duplicate() as StandardMaterial3D
		m.alpha_scissor_threshold = 0.7
		_mat_cache[key] = m
	return _mat_cache[key]

## CÂY LẮC THEO GIÓ: phần đứng của tấm hình cây dùng shader gió (tree_wind*.gdshader, tính trên GPU, lệch pha theo
## vị trí cây). tree_wind = false: cây đứng yên như cũ (StandardMaterial3D).
static var tree_wind := true
const WIND_SHADER := preload("res://systems/world3d/tree_wind.gdshader")
const WIND_FADED_SHADER := preload("res://systems/world3d/tree_wind_faded.gdshader")

## Vật liệu phần đứng của tấm hình: cây (billboard) -> shader gió, còn lại -> _card_material. faded = bản làm mờ khi che.
static func _vert_material(mi: MeshInstance3D, faded: bool) -> Material:
	var tex: Texture2D = mi.get_meta("tex")
	if tree_wind and mi.has_meta("wind"):
		return _wind_material(tex, faded)
	return _tex_soft_material(tex, FADE_ALPHA) if faded else _card_material(tex)

static func _wind_material(tex: Texture2D, faded: bool) -> ShaderMaterial:
	var key := "w%d_%s" % [tex.get_rid().get_id(), faded]
	if not _mat_cache.has(key):
		var m := ShaderMaterial.new()
		m.shader = WIND_FADED_SHADER if faded else WIND_SHADER
		m.set_shader_parameter("tex", tex)
		if faded:
			m.set_shader_parameter("fade_alpha", FADE_ALPHA)
		_mat_cache[key] = m
	return _mat_cache[key]

static func _tex_soft_material(tex: Texture2D, alpha: float) -> StandardMaterial3D:
	var key := "s%d_%.2f" % [tex.get_rid().get_id(), alpha]
	if not _mat_cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_texture = tex
		m.albedo_color = Color(1, 1, 1, alpha)
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat_cache[key] = m
	return _mat_cache[key]

## Khối thử của 1 vật thể (giữ làm chỗ / cỡ cho model). Ảnh VLTK nhìn xiên nên không biết thẳng chân đế -> lấy CHÂN ĐẾ
## từ lưới vật cản của map (ô bị chặn nằm dưới ảnh, sát đường sắp độ sâu): nhà = khối trên nền nhà, cây = thân trên ô
## gốc + tán lơ lửng, vật trang trí không chặn đường = khối thấp. Màu = màu trung bình của ảnh.
func _make_blocks(h: Node2D, above: bool) -> Node3D:
	var box2 := Rect2()
	var tex: Texture2D = null
	var first := true
	for s in h.get_children():
		if not (s is Sprite2D) or (s as Sprite2D).texture == null:
			continue
		var sp := s as Sprite2D
		tex = sp.texture
		var r := sp.get_rect()
		var xf := sp.global_transform
		for p in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
			var q: Vector2 = xf * p
			box2 = Rect2(q, Vector2.ZERO) if first else box2.expand(q)
			first = false
	if first or box2.size.x < 4.0:
		return null
	var color := _avg_color(tex)
	var w := box2.size.x
	var foot_y := h.global_position.y      ## đường sắp độ sâu = mép đất phía trước
	var root := Node3D.new()
	root.visible = h.is_visible_in_tree()
	if above:   ## mái / vật lơ lửng (lớp trên): tấm mỏng trên cao
		var hgt := maxf(0.0, (foot_y - box2.end.y) / Z_SCREEN)
		root.add_child(_block(Rect2(box2.position.x, foot_y * 2.0 - w * 0.5, w, w * 0.5), hgt, 12.0, color))
		return root
	var foot := _blocked_footprint(Rect2(box2.position.x, foot_y - minf(w * 0.4, 160.0), w, minf(w * 0.4, 160.0) + 12.0))
	var is_tree := color.g > color.r * 1.04 and color.g > color.b * 1.1
	if is_tree:
		## Thân: ô gốc bị chặn (hoặc 1 ô giữa chân ảnh), cao ~55% ảnh; tán: hộp rộng ở phần trên.
		var total := maxf(40.0, (foot_y - box2.position.y) / Z_SCREEN)
		var trunk := foot if foot.size != Vector2.ZERO else Rect2(box2.position.x + w * 0.5 - 12.0, foot_y * 2.0 - 24.0, 24.0, 24.0)
		trunk = Rect2(trunk.get_center() - Vector2(10, 10), Vector2(20, 20))
		root.add_child(_block(trunk, 0.0, total * 0.6, Color(0.36, 0.25, 0.16)))
		var cw := w * 0.7
		var cd := minf(w * 0.5, 220.0)
		root.add_child(_block(Rect2(trunk.get_center().x - cw * 0.5, trunk.get_center().y - cd * 0.5, cw, cd),
			total * 0.45, total * 0.55, color))
		return root
	if foot.size == Vector2.ZERO:
		## Không chặn đường: đá nhỏ, bụi, đồ trang trí -> khối thấp.
		var d := clampf(w * 0.3, 16.0, 96.0)
		root.add_child(_block(Rect2(box2.position.x + w * 0.15, foot_y * 2.0 - d, w * 0.7, d), 0.0,
			clampf((foot_y - box2.position.y) / Z_SCREEN * 0.35, 8.0, 40.0), color))
		return root
	## Nhà / tường / đá lớn: khối đúng nền bị chặn; cao = phần ảnh còn lại sau khi trừ bề sâu nền (×0,5 trên màn hình).
	var height := maxf(24.0, (foot_y - box2.position.y - foot.size.y * 0.5) / Z_SCREEN)
	root.add_child(_block(foot, 0.0, height, color))
	return root

## Hộp bao các ô vật cản trong vùng `area` (toạ độ màn hình 2D) -> Rect2 toạ độ LOGIC (x, y·2). Rỗng = không ô nào chặn.
func _blocked_footprint(area: Rect2) -> Rect2:
	var map: VltkMap = _world.map
	var out := Rect2()
	var found := false
	var y := area.position.y
	while y <= area.end.y:
		var x := area.position.x
		while x <= area.end.x:
			if map.is_blocked(Vector2(x, y)):
				var c := map.world_to_cell(Vector2(x, y))
				var cell_logic := Rect2(c.x * CELL2.x, c.y * CELL2.y * 2.0, CELL2.x, CELL2.y * 2.0)
				out = cell_logic if not found else out.merge(cell_logic)
				found = true
			x += CELL2.x
		y += CELL2.y
	return out if found else Rect2()

## Hộp trên nền `foot` (toạ độ logic px), đáy cao `base` px, cao `height` px.
func _block(foot: Rect2, base: float, height: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _box
	mi.material_override = _color_material(color)
	mi.scale = Vector3(maxf(foot.size.x, 4.0), maxf(height, 2.0), maxf(foot.size.y, 4.0)) * PX
	mi.position = Vector3(foot.get_center().x, base + height * 0.5, foot.get_center().y) * PX
	mi.set_meta("color", color)
	return mi

static func _avg_color(tex: Texture2D) -> Color:
	if tex == null:
		return Color(0.5, 0.45, 0.4)
	var key := tex.get_rid().get_id()
	if _color_cache.has(key):
		return _color_cache[key]
	var c := Color(0.5, 0.45, 0.4)
	var img := tex.get_image()
	if img != null and not img.is_empty():
		if img.is_compressed():
			img.decompress()
		var sum := Vector3.ZERO
		var n := 0
		var step := maxi(1, maxi(img.get_width(), img.get_height()) / 24)
		for y in range(0, img.get_height(), step):
			for x in range(0, img.get_width(), step):
				var p := img.get_pixel(x, y)
				if p.a > 0.5:
					sum += Vector3(p.r, p.g, p.b)
					n += 1
		if n > 0:
			sum /= n
			c = Color(sum.x, sum.y, sum.z)
	_color_cache[key] = c
	return c

## ---------- nhân vật / quái / chiêu ----------

const DamageNumber := preload("res://effects/damage_number.gd")
func _kind_of(n: Node) -> String:
	if n is DamageNumber:   ## đông nhất, xét trước
		return "damage"
	if n is VltkMissile:
		return "missile"
	if n is VltkEffect:
		return "effect"
	if n is Projectile:
		return "projectile"
	if n is LightningBeam:
		return "beam"
	if n is GroundDrop:
		return "drop"
	if n is MonsterCorpse:
		return "corpse"
	if n is CharacterBody2D or n.is_in_group("npc_actor") or n.is_in_group("enemies") or n.is_in_group("player") \
			or n.is_in_group("other_players") or n.is_in_group("allies"):
		return "actor"
	return ""

func _scan_dynamic() -> void:
	_entered.clear()
	_exited.clear()
	var map: VltkMap = _world.map
	var seen := {}
	for root in [map.objects_root, _world]:
		for n in root.get_children():
			if n is Node2D:
				var id: int = n.get_instance_id()
				if _dynamic.has(id) or _add_dynamic(n):
					seen[id] = true
	for id in _dynamic.keys():
		if not seen.has(id) or not is_instance_valid(_dynamic[id]["src"]):
			_drop_dynamic(id)

func _add_dynamic(n: Node2D) -> bool:
	var id: int = n.get_instance_id()
	if _statics.has(id):   ## nhà / cây đã dựng: khỏi dò loại
		return false
	var kind := _kind_of(n)
	if kind == "":
		return false
	var e := _make_dynamic(n, kind)
	if e.is_empty():
		return false
	_dynamic[id] = e
	_dyn_root.add_child(e["node"])
	if _covered:
		_draw_2d(e, false)
	return true

func _drop_dynamic(id: int) -> void:
	var e: Dictionary = _dynamic[id]
	_draw_2d(e, true)   ## node dùng lại (ObjectPool): trả về trạng thái vẽ bình thường
	if is_instance_valid(e["node"]):
		if e["kind"] == "damage" and _num_pool.size() < NUM_POOL_MAX:
			_dyn_root.remove_child(e["node"])
			_num_pool.append(e["node"])
		else:
			e["node"].queue_free()
	_dynamic.erase(id)

const NUM_POOL_MAX := 256
var _num_pool: Array[Label3D] = []

## Node vào / ra 2 gốc (objects_root, world) giữa 2 lần quét: chỉ ghi lại, _take_changes xử lý ở khung hình kế.
var _entered: Array = []
var _exited: Array[int] = []
func _watch_roots() -> void:
	for root: Node in [_world.map.objects_root, _world]:
		if not root.child_entered_tree.is_connected(_on_child_entered):
			root.child_entered_tree.connect(_on_child_entered)
			root.child_exiting_tree.connect(_on_child_exiting)

func _on_child_entered(n: Node) -> void:
	if n is Node2D:
		_entered.append(n)

func _on_child_exiting(n: Node) -> void:
	_exited.append(n.get_instance_id())

func _take_changes() -> void:
	for id in _exited:
		if _dynamic.has(id):
			_drop_dynamic(id)
	_exited.clear()
	for n in _entered:
		if is_instance_valid(n) and n.is_inside_tree() and not _dynamic.has(n.get_instance_id()) \
				and (n.get_parent() == _world or n.get_parent() == _world.map.objects_root):
			_add_dynamic(n)
	_entered.clear()

func _make_dynamic(n: Node2D, kind: String) -> Dictionary:
	match kind:
		"actor":
			return make_actor(n)
		"missile", "projectile", "effect":
			## Đạn / hiệu ứng chiêu: CHÉP FRAME 2D (ActorFrames3D) — ảnh, vùng cắt, độ cao, cộng sáng y bản 2D.
			var f := ActorFrames3D.new(n)
			f.show_shadow = false
			f.soft = true
			f.skill_light = true   ## vật đặc đổ bóng mặt trời, lớp cộng sáng hắt vầng sáng xuống đất
			return {"src": n, "kind": kind, "node": f}
		"beam":
			## Tia nối (Line2D): thanh sáng 3D nối 2 đầu, màu / độ mờ theo Line2D.
			var b := MeshInstance3D.new()
			b.mesh = _box
			b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var bm := StandardMaterial3D.new()
			bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			bm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			b.material_override = bm
			return {"src": n, "kind": kind, "node": b}
		"drop":
			return {"src": n, "kind": kind, "node": _make_drop()}
		"corpse":
			## Xác quái: diễn động tác CHẾT bằng chính frame 2D (ActorFrames3D).
			return {"src": n, "kind": kind, "node": ActorFrames3D.new(n)}
		"damage":
			## Đông quái sinh vài trăm số mỗi giây -> dùng lại Label3D.
			var l: Label3D = _num_pool.pop_back()
			if l == null:
				l = Label3D.new()
				l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				l.no_depth_test = true
				l.font_size = 40
				l.outline_size = 10
				l.pixel_size = 0.006
			return {"src": n, "kind": kind, "node": l, "y0": n.global_position.y, "al": -1.0}
	return {}

## Nhân vật / quái / NPC -> HÌNH DỰNG TỪ FRAME 2D (ActorFrames3D: đứng/chạy/đánh/chiêu/chết y bản 2D) + tên + thanh máu.
## Có model thì TỰ DÙNG model, không sửa code (docs/huong_dan_model_3d.md):
##   người: Actor3DRig (model cả người, hoặc model từng bộ phận gắn vào khe khối)
##   quái:  data/avatar3d/models/quai_<mã hình quái>/   ·   NPC: data/avatar3d/models/npc_<tên file ảnh NPC>/
## Khối màu cũ vẫn giữ làm dự phòng khi nguồn 2D không có hình nào.
func make_actor(n: Node2D) -> Dictionary:
	var color := Color(0.9, 0.85, 0.3)       ## NPC
	var size := Vector3(0.36, 0.9, 0.36)
	if n.is_in_group("player"):
		color = Color(0.2, 0.55, 1.0)
	elif n is RemotePlayer or n.is_in_group("other_players"):
		color = Color(0.3, 0.9, 0.95)
	elif n.is_in_group("allies"):
		color = Color(0.35, 0.9, 0.45)
	elif n.is_in_group("enemies") or n is VltkMonster or n.is_in_group("monster"):
		color = Color(0.9, 0.25, 0.2)
		size = Vector3(0.5, 0.6, 0.5)
		if n is VltkMonster and (n as VltkMonster).data.get("boss", false):
			size *= 1.6
	elif n.is_in_group("critter"):
		color = Color(0.6, 0.6, 0.6)
		size = Vector3(0.25, 0.25, 0.25)
	var root := Node3D.new()
	var pivot: Node3D
	var frames := ActorFrames3D.new(n)
	root.add_child(frames)
	var model: Character3D = null
	var fallback: Node3D = null
	var av: Variant = n.get("avatar") if "avatar" in n else null
	if av is CharacterAvatar:
		## Người (player / người chơi khác / bot): rig GHÉP BỘ PHẬN như 2D — khe đầu, thân, tay, vũ khí, ngựa theo mã hình;
		## rig tự chọn model cả người / model bộ phận / hình frame.
		var rig := Actor3DRig.new(av)
		rig.frames = frames
		rig.visible = false
		pivot = rig
		root.add_child(pivot)
		size = Vector3(0.4, 0.9, 0.3)
	else:
		var mdir := Model3DLoader.model_dir(_model_name_of(n))
		if mdir != "":
			model = Character3D.new()
			if model.load_model(mdir):
				root.add_child(model)
				frames.visible = false
			else:
				model.free()
				model = null
		## Khối dự phòng (khi không có hình 2D nào): 1 khối + mũi chỉ hướng.
		fallback = Node3D.new()
		fallback.visible = false
		root.add_child(fallback)
		var body := MeshInstance3D.new()
		body.mesh = _box
		body.material_override = _color_material(color)
		body.scale = size
		body.position.y = size.y * 0.5
		fallback.add_child(body)
		var nose := MeshInstance3D.new()
		nose.mesh = _box
		nose.material_override = _color_material(color.darkened(0.5))
		nose.scale = Vector3(0.1, 0.1, 0.22)
		nose.position = Vector3(0, size.y * 0.75, size.z * 0.5 + 0.08)
		pivot = Node3D.new()
		pivot.add_child(nose)
		fallback.add_child(pivot)
	var label := Label3D.new()
	label.text = _name_of(n)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 28
	label.outline_size = 8
	label.pixel_size = 0.005
	label.no_depth_test = true   ## tên + thanh máu luôn đè lên trên như 2D (không bị người / hào quang đứng trước che)
	label.render_priority = 10
	label.modulate = color.lightened(0.4)
	label.position.y = size.y + 0.32
	root.add_child(label)
	var hp := _make_hp_bar(Color(0.95, 0.2, 0.2) if color.r > 0.8 and color.g < 0.4 else Color(0.3, 0.95, 0.35))
	hp.position.y = size.y + 0.18
	root.add_child(hp)
	return {"src": n, "kind": "actor", "node": root, "pivot": pivot, "hp": hp, "label": label,
		"half": size * 0.5, "last": VltkMath.ground_of(n), "yaw": 0.0, "frames": frames, "model": model,
		"fallback": fallback}

## Tên thư mục model của quái / NPC (Model3DLoader.model_dir). "" = không có.
static func _model_name_of(n: Node) -> String:
	if n is VltkMonster:
		return "quai_" + str((n as VltkMonster).data.get("res", ""))
	if n.has_meta("npc"):
		var d: Dictionary = n.get_meta("npc")
		var img := str(d.get("img", ""))
		if img != "":
			return "npc_" + img.get_file().get_basename()
	return ""

## Động tác quái 2D -> tên động tác chung của model (Model3DLoader.GAME_ACTIONS).
const MONSTER_ACTION_3D := {"stand": "stand", "walk": "run", "run": "run", "attack1": "attack", "attack2": "attack2",
	"magic": "cast", "hurt": "hurt", "die": "die"}

static func _name_of(n: Node) -> String:
	if "display_name" in n and str(n.get("display_name")) != "":
		return str(n.get("display_name"))
	if "profile" in n and n.get("profile") != null and "display_name" in n.get("profile"):
		return str(n.get("profile").display_name)
	if "data" in n and n.get("data") is Dictionary:
		return str((n.get("data") as Dictionary).get("name", ""))
	if n.has_meta("npc"):
		var d: Dictionary = n.get_meta("npc")
		return str(d.get("name_vi", d.get("name", "")))
	return ""

func _blob(c: Color, radius: float, emissive: bool, alpha: float = 1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = radius
	s.height = radius * 2.0
	s.radial_segments = 12
	s.rings = 6
	mi.mesh = s
	mi.material_override = _color_material(c, emissive, alpha)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

## Ngoài khung nhìn (chừa lề `margin` m cho hình cao / rộng) thì khỏi dựng hình.
var _view_inv := Transform3D()
var _view_tan := Vector2.ONE    ## tan nửa góc nhìn ngang / dọc
func _prepare_view() -> void:
	_view_inv = _cam.global_transform.affine_inverse()
	var t := tan(deg_to_rad(_cam.fov * 0.5))
	_view_tan = Vector2(t * _vp.size.x / maxf(1.0, _vp.size.y), t)

func _in_view(p: Vector3, margin: float) -> bool:
	if _cam.projection == Camera3D.PROJECTION_ORTHOGONAL:
		return true
	var q := _view_inv * p
	if q.z > margin:
		return false
	var d := maxf(-q.z, 0.0)
	return absf(q.x) <= d * _view_tan.x + margin and absf(q.y) <= d * _view_tan.y + margin

const VIEW_MARGIN := 3.0      ## m: nhân vật / quái (cộng thêm chiều cao hình — boss)
const VIEW_MARGIN_FX := 6.0   ## m: chiêu (vòng nổ rộng)
## ĐÔNG QUÁI: con ở xa người chơi chỉ đổi hình vài lần mỗi giây; vị trí + thanh máu vẫn đúng từng khung. Đổi động tác, đổi
## màu nhuộm (trúng đòn, băng), xoay camera thì đổi hình ngay. Boss và lúc ít quái không áp dụng.
const CROWD_MIN := 30          ## số quái đang hiện từ mức này mới giảm nhịp
const NEAR_M := 3.5            ## m quanh người chơi: luôn đủ nhịp
const MID_M := 6.0
const MID_MSEC := 90
const FAR_MSEC := 150
var _crowd := 0                ## số quái hiện ở khung trước
var _center := Vector3.ZERO    ## chỗ người chơi đứng

## true = khung này con quái giữ hình cũ (đã đặt vị trí + thanh máu).
func _hold_pose(e: Dictionary, m: VltkMonster, n3: Node3D, now: int) -> bool:
	var ms: MonsterSprite = m._sprite
	if _crowd < CROWD_MIN or ms == null or ms._sprite == null or e["model"] != null:
		return false
	var due: int = e.get("pose_due", 0)
	if now < due and e["pose_act"] == ms.pose_action and e["pose_yaw"] == cam_yaw and e.get("pose_pitch", -1.0) == cam_pitch_deg and e["pose_col"] == ms._sprite.modulate:
		n3.position = to3d(VltkMath.ground_of(m))
		if e["pose_hp"] != m.health:
			e["pose_hp"] = m.health
			_sync_hp_2d(e, e["hp"])
		return true
	var d2 := n3.position.distance_squared_to(_center)
	if d2 < NEAR_M * NEAR_M or bool(m.data.get("boss", false)):
		e["pose_due"] = 0
		return false
	var step := MID_MSEC if d2 < MID_M * MID_M else FAR_MSEC
	## Lần đầu lệch nhịp theo từng con -> cả đợt sinh cùng lúc không đổi hình cùng 1 khung.
	e["pose_due"] = now + (step if due > 0 else int(m.get_instance_id() >> 1) % step)
	e["pose_act"] = ms.pose_action
	e["pose_yaw"] = cam_yaw
	e["pose_pitch"] = cam_pitch_deg
	e["pose_col"] = ms._sprite.modulate
	e["pose_hp"] = m.health
	return false

func _update_dynamic(delta: float) -> void:
	_prepare_view()
	var now := Time.get_ticks_msec()
	var seen := 0
	var p := get_tree().get_first_node_in_group("player") as Node2D
	if p != null:
		_center = to3d(VltkMath.ground_of(p))
	ActorFrames3D.rebuild_until = Time.get_ticks_usec() + ActorFrames3D.REBUILD_BUDGET_USEC
	for id in _dynamic:
		var e: Dictionary = _dynamic[id]
		var src: Node2D = e["src"]
		var n3: Node3D = e["node"]
		if not is_instance_valid(src) or not is_instance_valid(n3):
			continue
		var margin := VIEW_MARGIN + float((e["half"] as Vector3).y) * 2.0 if e["kind"] == "actor" else VIEW_MARGIN_FX
		n3.visible = src.is_visible_in_tree() and _in_view(to3d(src.global_position), margin)
		if not n3.visible:
			continue
		match e["kind"]:
			"actor":
				if src is VltkMonster:
					seen += 1
					if _hold_pose(e, src, n3, now):
						continue
				_update_actor(e, src, delta)
				if (e["frames"] as ActorFrames3D).waiting():
					e["pose_due"] = 1   ## hết hạn mức dựng hình khung này -> khung sau dựng bù, không chờ hết nhịp
			"missile", "effect":
				## Gốc node 2D = điểm đất của đạn (to_world(logic)); độ cao Z đã nằm trong vị trí Sprite2D.
				n3.position = to3d(src.global_position)
				(n3 as ActorFrames3D).refresh(src.global_position, delta)
			"projectile":
				## Đạn kiểu cũ bay ở tầm thân (2D đặt ở chân - FEET_OFFSET).
				var gp := src.global_position + Vector2(0, VltkWorld.FEET_OFFSET)
				n3.position = to3d(gp)
				(n3 as ActorFrames3D).refresh(gp, delta)
			"beam":
				_update_beam(n3 as MeshInstance3D, src)
			"drop":
				n3.position = to3d(src.global_position)
				_update_drop(n3, src as GroundDrop)
			"corpse":
				n3.position = to3d(src.global_position)
				(n3 as ActorFrames3D).refresh(src.global_position, delta)
			"damage":
				var lab := n3 as Label3D
				var t: Label = src.text
				if t != null:
					## Đổi màu / độ mờ là Label3D dựng lại cả lưới chữ -> mờ dần theo 8 nấc thay vì mỗi khung 1 lần.
					var al := ceilf(src.modulate.a * 8.0) / 8.0
					if al != e["al"] or lab.text != t.text:
						e["al"] = al
						lab.text = t.text
						lab.modulate = Color(t.get_theme_color("font_color"), al)
				var rise := maxf(0.0, float(e["y0"]) - src.global_position.y)
				n3.position = to3d(Vector2(src.global_position.x, float(e["y0"])) + Vector2(0, VltkWorld.FEET_OFFSET),
					90.0 + rise / Z_SCREEN)
	_crowd = seen

## Vật rớt trên đất: CHÉP KHUNG HÌNH 2D (GroundDrop.ground_frame: tiền / bí kíp / ảnh rơi đất của món / icon) thành tấm
## đứng quay theo camera + tên màu phẩm chất ở trên, y như 2D. Không có ảnh thì ô màu nhỏ.
func _make_drop() -> Node3D:
	var root := Node3D.new()
	var sp := Sprite3D.new()
	sp.name = "Hinh"
	sp.centered = false
	sp.region_enabled = true
	sp.shaded = false
	sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sp.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sp.pixel_size = PX / Z_SCREEN
	root.add_child(sp)
	var box := _blob(Color(1.0, 0.82, 0.2), 0.06, true)
	box.name = "O"
	box.position.y = 0.1
	root.add_child(box)
	var l := Label3D.new()
	l.name = "Ten"
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.render_priority = 9
	l.font_size = 20                  ## 2D: chữ 11 px, viền 3 (chữ 3D hơi to hơn cùng cỡ)
	l.outline_size = 6
	l.outline_modulate = Color(0, 0, 0, 0.9)
	l.pixel_size = 0.005
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	l.position.y = 30.0 * PX / Z_SCREEN
	root.add_child(l)
	return root

func _update_drop(n3: Node3D, g: GroundDrop) -> void:
	var sp := n3.get_node("Hinh") as Sprite3D
	var box := n3.get_node("O") as MeshInstance3D
	var l := n3.get_node("Ten") as Label3D
	var hidden := g.blink_hidden()
	var fr := g.ground_frame()
	sp.visible = not hidden and not fr.is_empty()
	box.visible = not hidden and fr.is_empty()
	l.visible = not hidden
	if sp.visible:
		var src: Rect2 = fr["src"]
		var dst: Rect2 = fr["dst"]
		var k := dst.size.x / maxf(src.size.x, 1.0)
		if sp.texture != fr["tex"]:
			sp.texture = fr["tex"]
		sp.region_rect = src
		sp.scale = Vector3(k * Z_SCREEN, k, 1.0)
		## Gốc Sprite3D (centered = false) ở góc dưới-trái, trục y lên; đáy không chìm dưới đất.
		sp.offset = Vector2(dst.position.x / k, -minf(dst.end.y, 0.0) / k)
	var txt := g.label_text()
	if l.text != txt:
		l.text = txt
	var c := g.label_color()
	l.modulate = c.lightened(0.25) if g.is_hovered() else c

## Tia nối: thanh dẹt từ điểm đầu tới điểm cuối của Line2D, ở tầm thân (~40 px), dày theo bề rộng nét.
func _update_beam(b: MeshInstance3D, src: Node2D) -> void:
	var line := src.get_node_or_null("Line2D") as Line2D
	if line == null or line.get_point_count() < 2:
		b.visible = false
		return
	var p0 := to3d(src.global_position + Vector2(0, VltkWorld.FEET_OFFSET), 40.0)
	var p1 := to3d(src.global_position + line.get_point_position(line.get_point_count() - 1) \
		+ Vector2(0, VltkWorld.FEET_OFFSET), 40.0)
	var len := p0.distance_to(p1)
	if len < 0.01:
		b.visible = false
		return
	var thick := maxf(line.width, 2.0) * PX
	b.transform = Transform3D(Basis.looking_at((p1 - p0) / len, Vector3.UP) * Basis.from_scale(Vector3(thick, thick, len)),
		(p0 + p1) * 0.5)
	var c := line.default_color
	(b.material_override as StandardMaterial3D).albedo_color = Color(c, c.a * line.modulate.a * src.modulate.a)

func _update_actor(e: Dictionary, src: Node2D, delta: float) -> void:
	var frames: ActorFrames3D = e["frames"]
	var g := frames.actor_ground() if frames != null else VltkMath.ground_of(src)
	var n3: Node3D = e["node"]
	n3.position = to3d(g)
	var mv: Vector2 = g - e["last"]
	e["last"] = g
	if mv.length_squared() > 0.25:
		var v3 := Vector3(mv.x, 0, mv.y * 2.0)
		e["yaw"] = atan2(v3.x, v3.z)
	var pivot: Node3D = e["pivot"]
	var fb: Node3D = e["fallback"]
	if fb != null and fb.visible:   ## mũi chỉ hướng của khối dự phòng (rig người tự quay theo hướng avatar 2D)
		pivot.rotation.y = lerp_angle(pivot.rotation.y, float(e["yaw"]), minf(1.0, delta * 12.0))
	var top := float(e["half"].y) * 2.0
	var model: Character3D = e["model"]
	## Cài đặt "Tắt ảnh người / quái": không dựng hình / model, chỉ còn tên + thanh máu.
	var body_hidden := frames.body_hidden()
	if body_hidden != bool(e.get("body_hidden", false)):
		e["body_hidden"] = body_hidden
		if not body_hidden:
			_set_actor_body_hidden(e, false)
	if body_hidden:
		_set_actor_body_hidden(e, true)   ## mỗi khung: rig đổi trang bị có thể tự hiện lại model
		var label_h: Label3D = e["label"]
		label_h.position.y = top + 0.22
		(e["hp"] as Node3D).position.y = top + 0.08
		var hp_h: Node3D = e["hp"]
		var ratio_h := 1.0
		if "health" in src and "max_health" in src and float(src.get("max_health")) > 0.0:
			ratio_h = clampf(float(src.get("health")) / float(src.get("max_health")), 0.0, 1.0)
		(hp_h.get_child(1) as Sprite3D).region_rect = Rect2(0, 0, maxf(1.0, HP_TEX_W * ratio_h), 1)
		hp_h.visible = "health" in src and "max_health" in src
		_sync_name_hp_2d(e, src, label_h, hp_h)
		return
	if model != null:
		if src is VltkMonster:
			var m := src as VltkMonster
			var a := TAU * float(m._dir64) / float(VltkMath.MAX_DIR)
			model.face_world(Vector3(-sin(a), 0.0, cos(a)))   ## hướng 64: 0 = xuống (+Z), 16 = trái (-X)
			var act: String = MONSTER_ACTION_3D.get(m._action, "stand")
			if model.action != act:
				model.play(act)
		else:
			model.face_world(Vector3(sin(float(e["yaw"])), 0.0, cos(float(e["yaw"]))))
	elif frames.visible:
		frames.refresh(g, delta)
		top = frames.top
		if frames.uses_full_billboard():
			top *= Z_SCREEN / maxf(cos(deg_to_rad(cam_pitch_deg)), 0.5)
		e["half"] = Vector3(maxf(0.2, frames.width * 0.5), top * 0.5, 0.25)
	if fb != null:
		fb.visible = model == null and frames.empty and not frames.has_image_source()
	if pivot is Actor3DRig and (pivot as Actor3DRig).mode != "frames":
		top = 0.9
	var label: Label3D = e["label"]
	var hp: Node3D = e["hp"]
	if not is_equal_approx(label.position.y, top + 0.22):
		label.position.y = top + 0.22
		hp.position.y = top + 0.08
	## Có thanh máu 2D thì _sync_name_hp_2d chép từ đó (đặt cả 2 nơi là thanh máu dựng lại 2 lần mỗi khung).
	var hb: Variant = e.get("hp2d")
	if hb == null or not is_instance_valid(hb):
		## Như 2D: ai có máu (người chơi, quái, người khác) LUÔN hiện thanh máu; NPC đứng không có máu thì không.
		hp.visible = "health" in src and "max_health" in src
		var ratio := 1.0
		if hp.visible and float(src.get("max_health")) > 0.0:
			ratio = clampf(float(src.get("health")) / float(src.get("max_health")), 0.0, 1.0)
		(hp.get_child(1) as Sprite3D).region_rect = Rect2(0, 0, maxf(1.0, HP_TEX_W * ratio), 1)
	_sync_name_hp_2d(e, src, label, hp)

## Ẩn / hiện mọi phần HÌNH của 1 nhân vật 3D (rig, model, khung hình, khối dự phòng) — tên + thanh máu giữ nguyên.
## Hiện lại: trả đúng trạng thái gốc (rig tự chọn lại model / bộ phận / khung hình).
func _set_actor_body_hidden(e: Dictionary, hidden: bool) -> void:
	var n3: Node3D = e["node"]
	var frames: ActorFrames3D = e["frames"]
	var model: Character3D = e["model"]
	var pivot: Node3D = e["pivot"]
	if hidden:
		for c in n3.get_children():
			if c != e["label"] and c != e["hp"] and c is Node3D:
				(c as Node3D).visible = false
		return
	if pivot is Actor3DRig:
		(pivot as Actor3DRig)._choose_mode()
	elif model != null:
		model.visible = true
		frames.visible = false
	else:
		frames.visible = true
	## khối dự phòng: _update_actor tự đặt lại mỗi khung

## TÊN + THANH MÁU CHÉP Y BẢN 2D (chữ, màu, ẩn / hiện): màu tên theo phe / boss / trận đấu / hóa trang..., màu máu
## xanh -> vàng -> đỏ theo % (HealthBar 2D tự tính) hoặc màu cố định. Không tự đoán màu riêng cho 3D.
##   - Tên: NamePlate (quái) / Label tên (người chơi _name_label, người khác _label, NPC map: Label con).
##   - Máu: HealthBar (ui/health_bar.gd) con của nhân vật.
func _sync_name_hp_2d(e: Dictionary, src: Node2D, label: Label3D, hp: Node3D) -> void:
	var name_n: Variant = e.get("name2d")
	var hp_n: Variant = e.get("hp2d")
	var now := Time.get_ticks_msec()
	if ((name_n == null or not is_instance_valid(name_n)) or (hp_n == null or not is_instance_valid(hp_n))) \
			and now >= int(e.get("ui_next", 0)):
		e["ui_next"] = now + 1000
		## Nhãn / thanh máu 2D có thể dựng sau (đổi phe, vào trận...) -> tìm lại tới khi có (rẻ: chỉ con trực tiếp).
		## Ưu tiên biến đã biết của từng loại, không có mới dò con.
		for k in ["_name_plate", "_name_label", "_label"]:
			if (name_n == null or not is_instance_valid(name_n)) and k in src and src.get(k) is CanvasItem:
				name_n = src.get(k)
		for k in ["_health_bar", "_head_hp_bar", "_hp_bar"]:
			if (hp_n == null or not is_instance_valid(hp_n)) and k in src and src.get(k) is Node2D:
				hp_n = src.get(k)
		for c in src.get_children():
			if (name_n == null or not is_instance_valid(name_n)) and (c is NamePlate or (c is Label and str((c as Label).text) != "")):
				name_n = c
			elif (hp_n == null or not is_instance_valid(hp_n)) and c is Node2D and "fill_style" in c and c.get_node_or_null("Bar") is ProgressBar:
				hp_n = c
		e["name2d"] = name_n
		e["hp2d"] = hp_n
	## Tên quái gần như không đổi -> chép 10 lần / giây; máu thì mỗi khung.
	var name_due: bool = not src is VltkMonster or now >= int(e.get("name_next", 0))
	if name_due and name_n != null and is_instance_valid(name_n):
		e["name_next"] = now + 100
		var nn: CanvasItem = name_n
		var txt := ""
		var col := Color.WHITE
		var icon: Texture2D = null
		if nn is NamePlate:
			txt = str(nn.get("_text"))
			col = nn.get("_name_color")
			icon = nn.get("_icon")
		else:
			txt = (nn as Label).text
			col = (nn as Label).get_theme_color("font_color")
		if label.text != txt:
			label.text = txt
		label.modulate = Color(col, col.a * nn.modulate.a)
		label.visible = nn.is_visible_in_tree()
		_sync_name_icon(label, icon, txt)
	if not src is VltkMonster:   ## quái không có bang / quầy
		var guild_up := _sync_guild_tag(e, src, label)
		_sync_stall_sign(e, src, label, guild_up)
	_sync_hp_2d(e, hp)

func _sync_hp_2d(e: Dictionary, hp: Node3D) -> void:
	var hp_n: Variant = e.get("hp2d")
	if hp_n != null and is_instance_valid(hp_n):
		var hb: Node2D = hp_n
		hp.visible = hb.is_visible_in_tree()
		var fs: StyleBoxFlat = hb.get("fill_style")
		if fs != null:
			(hp.get_child(1) as Sprite3D).modulate = fs.bg_color
		var bar := hb.get_node_or_null("Bar") as ProgressBar
		if bar != null and bar.max_value > 0.0:
			(hp.get_child(1) as Sprite3D).region_rect = Rect2(0, 0, maxf(1.0, HP_TEX_W * clampf(bar.value / bar.max_value, 0.0, 1.0)), 1)

## BIỂN "Mở giao dịch" / tên quầy trên đầu người chơi: chép từ StallSign 2D (Player._stall_sign, RemotePlayer._sign) thành
## Label3D nằm ngay trên dòng tên (cùng chữ, cùng màu như 2D: xanh ngọc = mở giao dịch, vàng = tên quầy).
func _sync_stall_sign(e: Dictionary, src: Node2D, label: Label3D, guild_up: bool = false) -> void:
	var sg: Variant = e.get("sign2d")
	if sg == null or not is_instance_valid(sg):
		sg = null
		for k in ["_stall_sign", "_sign"]:
			if k in src and src.get(k) is StallSign:
				sg = src.get(k)
				break
		if sg == null:
			return
		e["sign2d"] = sg
	var s2: StallSign = sg
	var l3 := label.get_node_or_null("Bien") as Label3D
	if not s2.is_visible_in_tree() or s2.title == "":
		if l3 != null:
			l3.visible = false
		return
	if l3 == null:
		l3 = Label3D.new()
		l3.name = "Bien"
		l3.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l3.no_depth_test = true
		l3.render_priority = 10
		l3.font_size = label.font_size
		l3.outline_size = 8
		l3.pixel_size = label.pixel_size
		l3.outline_modulate = Color(0, 0, 0, 0.95)
		l3.position.y = 0.2
		label.add_child(l3)
	var t := s2.title   ## bỏ emoji 🤝 / 🏷 (font 3D có thể không vẽ được)
	if t.begins_with("🤝"):
		t = "Mở giao dịch"
	if l3.text != t:
		l3.text = t
	l3.modulate = s2._label.get_theme_color("font_color")
	l3.position.y = 0.4 if guild_up else 0.2   ## như 2D: biển nằm trên nhãn bang, nhãn bang nằm trên tên
	l3.visible = true

## NHÃN BANG HỘI "[Tên bang]" + huy hiệu trên dòng tên (chép từ GuildTag 2D). Trả true khi đang hiện.
func _sync_guild_tag(e: Dictionary, src: Node2D, label: Label3D) -> bool:
	var gt: Variant = e.get("guild2d")
	if gt == null or not is_instance_valid(gt):
		gt = null
		if "_guild_tag" in src and src.get("_guild_tag") is GuildTag:
			gt = src.get("_guild_tag")
		if gt == null:
			return false
		e["guild2d"] = gt
	var g2: GuildTag = gt
	var l3 := label.get_node_or_null("Bang") as Label3D
	if not g2.visible or not g2.has_guild():
		if l3 != null:
			l3.visible = false
		return false
	if l3 == null:
		l3 = Label3D.new()
		l3.name = "Bang"
		l3.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l3.no_depth_test = true
		l3.render_priority = 10
		l3.font_size = int(label.font_size * 0.85)
		l3.outline_size = 8
		l3.pixel_size = label.pixel_size
		l3.outline_modulate = Color(0, 0, 0, 0.95)
		l3.modulate = GuildTag.GUILD_COLOR
		l3.position.y = 0.2
		label.add_child(l3)
	var sig := "%s|%d" % [g2._text, g2._emblem_id]
	if l3.get_meta("sig", "") != sig:
		l3.set_meta("sig", sig)
		l3.text = g2._text
		var font: Font = l3.font if l3.font != null else ThemeDB.fallback_font
		var tw := font.get_string_size(g2._text, HORIZONTAL_ALIGNMENT_LEFT, -1, l3.font_size).x
		var sp := l3.get_node_or_null("Icon") as Sprite3D
		var icon: Texture2D = g2._icon
		if icon == null:
			if sp != null:
				sp.visible = false
			l3.offset = Vector2.ZERO
		else:
			if sp == null:
				sp = Sprite3D.new()
				sp.name = "Icon"
				sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				sp.no_depth_test = true
				sp.render_priority = 10
				sp.shaded = false
				sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
				sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				l3.add_child(sp)
			var k := float(l3.font_size) / float(GuildTag.FONT_SIZE)
			var iw := GuildTag.ICON_DRAW_SIZE.x * k
			var total := iw + GuildTag.GAP * k + tw
			sp.texture = icon
			sp.pixel_size = l3.pixel_size * iw / maxf(1.0, float(icon.get_width()))
			sp.offset = Vector2((-total * 0.5 + iw * 0.5) * float(icon.get_width()) / iw, font.get_ascent(l3.font_size) * 0.35 * float(icon.get_width()) / iw)
			sp.visible = true
			l3.offset = Vector2(-total * 0.5 + iw + GuildTag.GAP * k + tw * 0.5, 0.0)
	l3.visible = true
	return true

## Ảnh hệ ngũ hành trước tên quái (như NamePlate 2D). Tấm quay về camera; dời sang trái bằng offset (tính trong mặt
## phẳng tấm) nên xoay camera góc nào cũng nằm sát đầu tên. Cỡ theo tỉ lệ chữ 3D / chữ 2D.
func _sync_name_icon(label: Label3D, icon: Texture2D, txt: String) -> void:
	var sp := label.get_node_or_null("SeriesIcon") as Sprite3D
	if icon == null:
		if sp != null:
			sp.visible = false
		return
	if sp == null:
		sp = Sprite3D.new()
		sp.name = "SeriesIcon"
		sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sp.no_depth_test = true
		sp.render_priority = 10
		sp.shaded = false
		sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
		sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		label.add_child(sp)
	var k := float(label.font_size) / float(NamePlate.FONT_SIZE)   ## 1 px chữ 2D -> px chữ 3D
	sp.pixel_size = label.pixel_size * k
	sp.texture = icon
	if sp.get_meta("txt", "") != txt:
		sp.set_meta("txt", txt)
		var font: Font = label.font if label.font != null else ThemeDB.fallback_font
		var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, label.font_size).x / k   ## px 2D
		sp.offset = Vector2(-(tw * 0.5 + NamePlate.GAP + icon.get_width() * 0.5), 0.0)
	sp.modulate = Color(1, 1, 1, label.modulate.a)
	sp.visible = true

## ---------- vòng tầm skill & dấu điểm đến trên mặt đất 3D ----------

static func _make_unshaded_mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = col
	return m

static func _make_ring_mesh(inner_r: float, outer_r: float, segments: int = 24) -> ArrayMesh:
	var verts := PackedVector3Array()
	for i in segments:
		var a0 := TAU * float(i) / float(segments)
		var a1 := TAU * float(i + 1) / float(segments)
		var p00 := Vector3(cos(a0) * inner_r, 0.0, sin(a0) * inner_r)
		var p01 := Vector3(cos(a0) * outer_r, 0.0, sin(a0) * outer_r)
		var p10 := Vector3(cos(a1) * inner_r, 0.0, sin(a1) * inner_r)
		var p11 := Vector3(cos(a1) * outer_r, 0.0, sin(a1) * outer_r)
		verts.append_array([p00, p01, p11, p00, p11, p10])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh

func _build_ground_indicators() -> void:
	_range_ring3d = MeshInstance3D.new()
	_range_ring3d.mesh = ImmediateMesh.new()
	_range_ring3d.material_override = _make_unshaded_mat(Color(1.0, 1.0, 1.0, 0.45))
	_range_ring3d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_range_ring3d.visible = false
	_dyn_root.add_child(_range_ring3d)

	_move_marker3d = Node3D.new()
	_move_marker3d.visible = false
	var ring_mesh := _make_ring_mesh(0.82, 1.0, 24)
	_move_outer3d = MeshInstance3D.new()
	_move_outer3d.mesh = ring_mesh
	_move_outer3d.material_override = _make_unshaded_mat(Color(MoveTargetMarker.COLOR, 0.9))
	_move_outer3d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_move_marker3d.add_child(_move_outer3d)
	_move_inner3d = MeshInstance3D.new()
	_move_inner3d.mesh = ring_mesh
	_move_inner3d.material_override = _make_unshaded_mat(Color(MoveTargetMarker.COLOR, 0.5))
	_move_inner3d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_move_marker3d.add_child(_move_inner3d)
	_dyn_root.add_child(_move_marker3d)

	_aim_arrow3d = MeshInstance3D.new()
	_aim_arrow3d.mesh = _make_aim_arrow_mesh()
	var aim_tex := AimArrow._get_texture()
	_aim_arrow_mat = _make_unshaded_mat(Color.WHITE if aim_tex != null else AimArrow.COLOR)
	if aim_tex != null:
		_aim_arrow_mat.albedo_texture = aim_tex
	_aim_arrow3d.material_override = _aim_arrow_mat
	_aim_arrow3d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_aim_arrow3d.visible = false
	_dyn_root.add_child(_aim_arrow3d)

	## VÒNG ĐỎ CHỌN MỤC TIÊU: cùng màu / cỡ với TargetRing 2D (elip 30x11 px màn hình = vòng tròn 30 px trên đất).
	_target_ring3d = Node3D.new()
	_target_ring3d.visible = false
	var tr_r := TargetRing.RADIUS.x * PX
	var tr_line := MeshInstance3D.new()
	tr_line.mesh = _make_ring_mesh(tr_r - 0.012, tr_r + 0.012, 40)
	tr_line.material_override = _make_unshaded_mat(TargetRing.COLOR_RING)
	tr_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_target_ring3d.add_child(tr_line)
	_target_arcs3d = MeshInstance3D.new()
	_target_arcs3d.mesh = _make_arcs_mesh(tr_r - 0.022, tr_r + 0.022, TargetRing.ARCS, 0.55, 12)
	_target_arcs3d.material_override = _make_unshaded_mat(TargetRing.COLOR_ARC)
	_target_arcs3d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_target_ring3d.add_child(_target_arcs3d)
	_dyn_root.add_child(_target_ring3d)

## `count` cung đều nhau trên vành (inner_r..outer_r), mỗi cung dài `fill` phần của 1 khoảng — như các cung xoay của TargetRing.
static func _make_arcs_mesh(inner_r: float, outer_r: float, count: int, fill: float, steps: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var span := TAU / float(count) * fill
	for k in count:
		var start := TAU * float(k) / float(count)
		for i in steps:
			var a0 := start + span * float(i) / float(steps)
			var a1 := start + span * float(i + 1) / float(steps)
			var p00 := Vector3(cos(a0) * inner_r, 0.0, sin(a0) * inner_r)
			var p01 := Vector3(cos(a0) * outer_r, 0.0, sin(a0) * outer_r)
			var p10 := Vector3(cos(a1) * inner_r, 0.0, sin(a1) * inner_r)
			var p11 := Vector3(cos(a1) * outer_r, 0.0, sin(a1) * outer_r)
			verts.append_array([p00, p01, p11, p00, p11, p10])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh

static func _make_aim_arrow_mesh() -> ArrayMesh:
	var verts := PackedVector3Array([
		Vector3(0.0, 0.0, -0.5), Vector3(1.0, 0.0, -0.5), Vector3(1.0, 0.0, 0.5),
		Vector3(0.0, 0.0, -0.5), Vector3(1.0, 0.0, 0.5), Vector3(0.0, 0.0, 0.5),
	])
	## Đầu mũi tên nằm bên trái aim_arrow.png (u = 0), đuôi bên phải (u = 1).
	var uvs := PackedVector2Array([
		Vector2(1.0, 0.0), Vector2(0.0, 0.0), Vector2(0.0, 1.0),
		Vector2(1.0, 0.0), Vector2(0.0, 1.0), Vector2(1.0, 1.0),
	])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh

func _rebuild_range_ring3d(radius_px: float, spacing_px: float, dot_r_px: float) -> void:
	var im := _range_ring3d.mesh as ImmediateMesh
	im.clear_surfaces()
	var r := radius_px * PX
	if r <= 0.0 or spacing_px <= 0.0:
		return
	var count := maxi(8, int(round(TAU * radius_px / spacing_px)))
	var d := maxf(dot_r_px * PX * 1.4, 0.015)
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in count:
		var a := TAU * float(i) / float(count)
		var cx := cos(a) * r
		var cz := sin(a) * r
		var p0 := Vector3(cx - d, 0.0, cz - d)
		var p1 := Vector3(cx + d, 0.0, cz - d)
		var p2 := Vector3(cx + d, 0.0, cz + d)
		var p3 := Vector3(cx - d, 0.0, cz + d)
		im.surface_add_vertex(p0)
		im.surface_add_vertex(p1)
		im.surface_add_vertex(p2)
		im.surface_add_vertex(p0)
		im.surface_add_vertex(p2)
		im.surface_add_vertex(p3)
	im.surface_end()

func _update_ground_indicators() -> void:
	var p := get_tree().get_first_node_in_group("player") as Node2D
	if p == null or not is_instance_valid(p):
		_range_ring3d.visible = false
		_move_marker3d.visible = false
		_aim_arrow3d.visible = false
		_target_ring3d.visible = false
		return
	_update_target_ring3d(p)
	var ri := p.get_node_or_null("RangeIndicator") as Node2D
	if ri != null and ri.is_visible_in_tree():
		var r := float(ri.get("radius"))
		if r > 0.0:
			if not is_equal_approx(_range_radius3d, r):
				_range_radius3d = r
				_rebuild_range_ring3d(r, float(ri.get("spacing")), float(ri.get("dot_radius")))
			_range_ring3d.position = to3d(VltkMath.ground_of(p), 2.5)
			_range_ring3d.visible = true
		else:
			_range_ring3d.visible = false
	else:
		_range_ring3d.visible = false

	var mm: Variant = p.get("_move_marker")
	if mm is Node2D and is_instance_valid(mm) and (mm as Node2D).visible:
		var t := float(mm.get("_t"))
		var r := (10.0 + 2.5 * sin(t)) * PX
		_move_marker3d.position = to3d((mm as Node2D).global_position + Vector2(0, VltkWorld.FEET_OFFSET), 3.0)
		_move_outer3d.scale = Vector3(r, 1.0, r)
		_move_inner3d.scale = Vector3(r * 0.45, 1.0, r * 0.45)
		_move_marker3d.visible = true
	else:
		_move_marker3d.visible = false

	var aa: Variant = p.get("_aim_arrow")
	if aa is Node2D and is_instance_valid(aa) and (aa as Node2D).visible:
		var o2: Vector2 = aa.get("_origin")
		var t2: Vector2 = aa.get("_tip")
		var o3 := to3d(o2, 4.0)
		var d3 := to3d(t2, 4.0) - o3
		d3.y = 0.0
		var len3 := d3.length()
		if len3 >= 0.01:
			_aim_arrow3d.position = o3
			_aim_arrow3d.rotation.y = atan2(-d3.z, d3.x)
			_aim_arrow3d.scale = Vector3(len3, 1.0, AimArrow.THICKNESS * PX * 1.4)
			var base_col := Color.WHITE if _aim_arrow_mat.albedo_texture != null else AimArrow.COLOR
			_aim_arrow_mat.albedo_color = Color(base_col.r, base_col.g, base_col.b, (aa as Node2D).modulate.a * base_col.a)
			_aim_arrow3d.visible = true
		else:
			_aim_arrow3d.visible = false
	else:
		_aim_arrow3d.visible = false

## Vòng đỏ 3D đi theo TargetRing 2D của Player: có vòng 2D (gắn con của mục tiêu, tự mất khi bỏ chọn / mục tiêu chết bị xoá)
## thì hiện ở chân mục tiêu (cùng chỗ đặt hình người/quái 3D: VltkMath.ground_of), xoay cùng góc với vòng 2D.
func _update_target_ring3d(p: Node2D) -> void:
	var ring: Variant = p.get("_target_ring")
	if ring == null or not is_instance_valid(ring) or not (ring is TargetRing) or not (ring as Node).is_inside_tree():
		_target_ring3d.visible = false
		return
	var tgt := (ring as Node).get_parent() as Node2D
	if tgt == null or not tgt.visible or tgt.is_queued_for_deletion():
		_target_ring3d.visible = false
		return
	_target_ring3d.position = to3d(VltkMath.ground_of(tgt), 2.0)
	_target_arcs3d.rotation.y = -float((ring as TargetRing).get("_angle"))   ## 2D: góc tăng theo chiều kim đồng hồ (y xuống) = -yaw 3D
	_target_ring3d.visible = true
