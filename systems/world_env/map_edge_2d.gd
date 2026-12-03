extends Node
class_name MapEdge2D
## MÉP BẢN ĐỒ chế độ 2D (VltkWorld tự gắn) — thay khoảng đen ngoài mép map bằng 2 lớp:
##   1. KHOÁ CAMERA trong khung bản đồ (+ lố ra OVERSHOOT px để thấy mép mây): đi sát mép thì camera dừng, nhân vật lệch
##      khỏi giữa màn hình. Map hẹp hơn màn hình theo chiều nào thì camera đứng giữa map theo chiều đó.
##   2. BIỂN MÂY: tấm nền cả màn hình nằm DƯỚI thế giới (chỗ không có đất: ngoài mép, vùng chưa nạp kịp) + dải sương phủ
##      mép trong của map cho đất tan dần vào mây. Cùng 1 hàm mây theo toạ độ thế giới -> mép trong / ngoài liền nhau.
## Màu ngày / đêm / mưa: lớp WorldLight (nhân màu cả khung hình) tự nhuộm, không tính thêm.
## Chế độ 3D: tắt cả 2 lớp và bỏ khoá camera (3D có bầu trời riêng, xem World3DView / sky_3d.gdshader).
## Map trong động / trong nhà (MapIndoor): không biển mây, mép map chìm vào bóng tối.
## Map có ảnh nền sky.jpg riêng (VltkWorld.sky_node) thì ảnh đó nằm trên biển mây, vẫn hiện như cũ.

const BG_SHADER := preload("res://systems/world_env/cloud_sea_bg.gdshader")
const BAND_SHADER := preload("res://systems/world_env/map_edge_band.gdshader")
const REGION_PX := 512.0
const OVERSHOOT := 90.0          ## camera được lố ra ngoài mép (px màn hình) -> thấy viền mây, không thấy khoảng trống
const BAND_PX := 220.0           ## độ rộng dải sương mép trong
const BAND_PAD := 96.0           ## tấm sương lố ra ngoài khung (ảnh đất mép thò ra ngoài vùng 512 px)
const NO_LIMIT := 10000000

var _layer: CanvasLayer
var _bg: ColorRect
var _bg_mat: ShaderMaterial
var _band: ColorRect
var _band_mat: ShaderMaterial
var _band_map: VltkMap = null
var _rect := Rect2()             ## khung map, toạ độ trong VltkMap
var _cam: Camera2D = null        ## camera đang bị khoá (để trả lại khi 3D / rời map)

func _ready() -> void:
	name = "MapEdge2D"
	_layer = CanvasLayer.new()
	_layer.name = "CloudSeaLayer"
	_layer.layer = -1            ## dưới thế giới 2D (layer 0)
	add_child(_layer)
	_bg = ColorRect.new()
	_bg.name = "CloudSea"
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg_mat = ShaderMaterial.new()
	_bg_mat.shader = BG_SHADER
	_bg.material = _bg_mat
	_bg.visible = false
	_layer.add_child(_bg)

func _exit_tree() -> void:
	_release_camera()
	if _band != null and is_instance_valid(_band):
		_band.queue_free()

func _process(_delta: float) -> void:
	var map := _map()
	var three := World3DView.is_active()
	var cam := get_viewport().get_camera_2d()
	if map == null or three or cam == null or not _read_rect(map):
		_bg.visible = false
		if _band != null and is_instance_valid(_band):
			_band.visible = false
		_release_camera()
		return
	if cam != _cam:
		_release_camera()
		_cam = cam
	_clamp_camera(cam, map)
	_ensure_band(map)
	_band.visible = true
	## Trong động / trong nhà: ngoài mép là bóng tối (không mây), mép đất chìm dần vào tối.
	var indoor := MapIndoor.kind() != ""
	_band_mat.set_shader_parameter("dark_mode", indoor)
	_bg_mat.set_shader_parameter("dark_mode", indoor)
	## nền biển mây: toạ độ thế giới của góc màn hình
	var vs := get_viewport().get_visible_rect().size
	var zoom := maxf(cam.zoom.x, 0.01)
	var tl := cam.get_screen_center_position() - vs * 0.5 / zoom
	_bg.visible = true
	_bg_mat.set_shader_parameter("cam_tl", tl)
	_bg_mat.set_shader_parameter("inv_zoom", 1.0 / zoom)
	_bg_mat.set_shader_parameter("rect_size", vs)

func _map() -> VltkMap:
	var w := VltkWorld.current
	if w == null or not is_instance_valid(w) or w.map == null or not is_instance_valid(w.map):
		return null
	return w.map

## Khung bản đồ theo vùng 512 px (min_x..max_x, min_y..max_y trong map.json). Chưa nạp xong map.json -> false.
func _read_rect(map: VltkMap) -> bool:
	var d := map.data
	if d.is_empty() or not d.has("min_x") or not d.has("max_y"):
		return false
	var x0 := float(d["min_x"]) * REGION_PX
	var y0 := float(d["min_y"]) * REGION_PX
	_rect = Rect2(x0, y0, (float(d["max_x"]) + 1.0) * REGION_PX - x0, (float(d["max_y"]) + 1.0) * REGION_PX - y0)
	return _rect.has_area()

func _clamp_camera(cam: Camera2D, map: VltkMap) -> void:
	var r := Rect2(map.global_position + _rect.position, _rect.size)
	var view := get_viewport().get_visible_rect().size / maxf(cam.zoom.x, 0.01)
	var over := OVERSHOOT / maxf(cam.zoom.x, 0.01)
	var lim_x := _axis(r.position.x, r.end.x, view.x, over)
	var lim_y := _axis(r.position.y, r.end.y, view.y, over)
	cam.limit_left = lim_x.x
	cam.limit_right = lim_x.y
	cam.limit_top = lim_y.x
	cam.limit_bottom = lim_y.y

## Giới hạn 1 trục: map rộng hơn khung nhìn -> mép map (+ lố); hẹp hơn -> khung nhìn đặt giữa map.
static func _axis(a: float, b: float, view: float, over: float) -> Vector2i:
	if b - a + over * 2.0 >= view:
		return Vector2i(floori(a - over), ceili(b + over))
	var c := (a + b) * 0.5
	return Vector2i(floori(c - view * 0.5), ceili(c + view * 0.5))

func _release_camera() -> void:
	if _cam != null and is_instance_valid(_cam):
		_cam.limit_left = -NO_LIMIT
		_cam.limit_top = -NO_LIMIT
		_cam.limit_right = NO_LIMIT
		_cam.limit_bottom = NO_LIMIT
	_cam = null

## Dải sương: 1 tấm đúng cỡ khung map, nằm trên mặt đất (Ground z -100), dưới người / cây (Objects z 0).
func _ensure_band(map: VltkMap) -> void:
	if _band == null or not is_instance_valid(_band) or _band_map != map:
		if _band != null and is_instance_valid(_band):
			_band.queue_free()
		_band = ColorRect.new()
		_band.name = "MapEdgeBand"
		_band.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_band.z_index = -99
		_band_mat = ShaderMaterial.new()
		_band_mat.shader = BAND_SHADER
		_band_mat.set_shader_parameter("band", BAND_PX)
		_band_mat.set_shader_parameter("pad", BAND_PAD)
		_band.material = _band_mat
		map.add_child(_band)
		_band_map = map
	var br := _rect.grow(BAND_PAD)
	if _band.position != br.position or _band.size != br.size:
		_band.position = br.position
		_band.size = br.size
		_band_mat.set_shader_parameter("rect_size", br.size)
	_band_mat.set_shader_parameter("origin", map.global_position + _rect.position)
