extends Node
class_name FogField
## SƯƠNG MÙ TRONG THẾ GIỚI (không phải tấm phủ màn hình): lưới ~200 cụm khói (ảnh assets/weather/fog/clouds) trải trên
## mặt đất quanh camera, mỗi cụm là 1 Sprite2D con của map.objects_root -> được sắp độ sâu (y-sort) CHUNG với cây,
## nhà, người, quái: cây đứng trước che khói, khói phía trước phủ chân người / gốc cây phía sau -> khói len lỏi giữa
## tán cây, đường đi, công trình. Chế độ 3D: cùng lưới đó vẽ bằng Sprite3D đứng trong cảnh 3D (có thử độ sâu).
##
## TƯƠNG TÁC: người chơi đi qua / đạn và hiệu ứng chiêu (nhóm "fx_light") ĐẨY các cụm khói ra xa (theo hướng đẩy + hướng
## di chuyển) và làm khói loãng đi; hết bị đẩy thì cụm trôi về chỗ cũ, dày lại dần -> khói tràn lấp lại chỗ trống.
## Lưới cuộn vòng theo camera (cụm ra khỏi rìa thì sang rìa đối diện), trạng thái gắn với ô bản đồ chứ không gắn màn
## hình -> đứng yên thì khói đứng yên, chạy qua thì thấy khói bị rẽ ra.
##
## CHUYỂN ĐỘNG NHƯ THẬT: cả lớp khói trôi chậm theo gió (hướng gió xoay dần); người chạy qua tạo VỆT XOÁY phía sau
## (khói bị kéo theo vào giữa vệt, hai bên cuộn ngược chiều nhau), chiêu thức tạo LỐC XOÁY quanh tâm; mỗi cụm khói tự
## xoay + kéo dãn theo vận tốc -> khói uốn lượn chứ không chỉ bị đẩy thẳng ra.

const CLOUDS := ["fog_cloud_large_1.png", "fog_cloud_large_2.png", "fog_cloud_large_3.png",
	"fog_cloud_medium_1.png", "fog_cloud_medium_2.png", "fog_cloud_medium_3.png", "fog_cloud_medium_4.png",
	"fog_puff_small_1.png", "fog_puff_small_2.png", "fog_puff_small_3.png", "fog_puff_small_4.png"]
const CLOUD_DIR := "res://assets/weather/fog/clouds/"
const SX := 200.0            ## bước lưới ngang (px bản đồ)
const SY := 90.0             ## bước lưới dọc (mặt đất 2D dẹt 1/2)
const MARGIN := 380.0        ## lưới phủ rộng hơn khung nhìn -> cụm mới sinh ở ngoài màn hình
const MAX_PUFFS := 300
const BASE_ALPHA := 0.6
const FOG_COLOR := Color(0.90, 0.93, 0.97)
const FADE_SEC := 6.0        ## sương kéo đến / tan đi
## Đẩy khói
const PLAYER_RADIUS := 120.0
const FX_RADIUS := 150.0
const PUSH_ACCEL := 750.0
const THIN_RATE := 1.5       ## khói loãng đi khi bị đẩy (mật độ / giây ở tâm)
const REFILL_RATE := 0.2     ## khói dày lại (mật độ / giây) -> ~4-5 giây lấp đầy
const SPRING := 0.9          ## lực kéo cụm khói về chỗ cũ
const DAMP := 2.2
const MAX_OFFSET := 320.0
## Gió + xoáy
const WIND_SPEED := 14.0     ## px/giây, cả lớp khói trôi theo gió
const WAKE_PULL := 1.1       ## vệt sau người chạy: kéo khói theo hướng chạy + vào giữa vệt
const WAKE_LEN := 1.8        ## vệt dài gấp mấy lần bán kính đẩy
const VORTEX := 1.3          ## lốc xoáy quanh chiêu (lực tiếp tuyến)
const SPIN_GAIN := 3.2       ## tốc độ xoay cụm khói khi bị cuộn
const SPIN_DAMP := 0.9
const CURL := 0.35           ## vận tốc bị bẻ cong theo độ xoay -> đường đi uốn lượn

var amount := 0.0            ## độ dày chung hiện tại 0..1 (trượt tới target)
var target := 0.0

var _texs: Array[Texture2D] = []
var _n := 0
var _m := 0
var _sprites: Array[Sprite2D] = []
var _sprites3d: Array[Sprite3D] = []
var _w3d: World3DView = null
var _cx := PackedInt32Array()
var _cy := PackedInt32Array()
var _off := PackedVector2Array()
var _vel := PackedVector2Array()
var _dens := PackedFloat32Array()
var _base := PackedVector2Array()    ## chỗ gốc trong ô (lệch ngẫu nhiên theo ô)
var _ph := PackedFloat32Array()
var _amp := PackedFloat32Array()     ## độ đậm riêng của cụm
var _rot := PackedFloat32Array()     ## góc xoay cụm (rad)
var _spin := PackedFloat32Array()    ## tốc độ xoay (rad/giây)
var _sc := PackedFloat32Array()      ## cỡ gốc của cụm
var _t := 0.0
var _wind := Vector2.ZERO            ## quãng gió đã thổi (cả lưới dịch theo)
var _prev := {}                      ## instance id -> vị trí khung trước (tính hướng di chuyển)

func _process(delta: float) -> void:
	amount = move_toward(amount, target, delta / FADE_SEC)
	var map := _map()
	if amount <= 0.0 or map == null:
		if not _sprites.is_empty() and amount <= 0.0:
			_clear()
		return
	_t += delta
	## hướng gió đổi rất chậm (vài phút xoay một vòng nhỏ), tốc độ phập phồng nhẹ
	var wang := 0.25 + sin(_t * 0.013) * 0.9
	_wind += Vector2.from_angle(wang) * Vector2(1.0, 0.5) * (WIND_SPEED * (0.75 + 0.25 * sin(_t * 0.07))) * delta
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return
	var zoom := maxf(cam.zoom.x, 0.05)
	var view := get_viewport().get_visible_rect().size / zoom
	var center := cam.get_screen_center_position()
	var n := int(ceil((view.x + MARGIN * 2.0) / SX)) + 1
	var m := int(ceil((view.y + MARGIN * 2.0) / SY)) + 1
	while n * m > MAX_PUFFS and m > 4:
		m -= 1
	var three := World3DView.is_active()
	if n != _n or m != _m or _sprites.is_empty() or not is_instance_valid(_sprites[0]) or _sprites[0].get_parent() != map.objects_root:
		_build(map, n, m)
	_sync_3d(three)
	## lưới tính trong hệ toạ độ trôi theo gió -> khói trôi liên tục, cụm cuộn vòng ở rìa ngoài màn hình
	var x0 := int(floor((center.x - _wind.x - view.x * 0.5 - MARGIN) / SX))
	var y0 := int(floor((center.y - _wind.y - view.y * 0.5 - MARGIN) / SY))
	var pushers := _pushers(delta)
	var damp := exp(-DAMP * delta)
	for i in _sprites.size():
		var a := i % _n
		@warning_ignore("integer_division")
		var b := i / _n
		var cx := x0 + posmod(a - x0, _n)
		var cy := y0 + posmod(b - y0, _m)
		if cx != _cx[i] or cy != _cy[i]:
			_reset(i, cx, cy)
		var cell := Vector2(cx * SX, cy * SY) + _base[i]
		## trôi lững lờ: dao động riêng + trường xoáy chậm theo vị trí (các cụm gần nhau uốn cùng nhịp)
		var drift := Vector2(sin(_t * 0.11 + _ph[i]) * 45.0 + sin(cell.y * 0.011 + _t * 0.23) * 22.0,
				sin(_t * 0.08 + _ph[i] * 1.7) * 12.0 + cos(cell.x * 0.006 - _t * 0.19) * 9.0)
		var home := cell + _wind + drift
		var pos := home + _off[i]
		var v := _vel[i]
		var dens := _dens[i]
		var spin := _spin[i]
		for pu in pushers:
			var d: Vector2 = pos - (pu[0] as Vector2)
			var dd := Vector2(d.x, d.y * 2.0)          ## khoảng cách trên mặt đất (dọc màn hình = 1/2)
			var r: float = pu[2]
			var move: Vector2 = pu[1]
			var mspeed := move.length()
			var sense: float = pu[4]
			var dist := dd.length()
			var radial := Vector2(dd.x, dd.y * 0.5).normalized() if dist > 0.5 else Vector2.from_angle(_ph[i])
			var strength: float = pu[3]
			if sense == 0.0 and mspeed > 0.05:
				## VỆT XOÁY sau người chạy: vùng dài phía sau, kéo khói theo + vào giữa vệt, hai bên cuộn ngược nhau
				var md := move / mspeed
				var along := dd.dot(Vector2(md.x, md.y * 2.0).normalized())
				if along < 0.0 and along > -r * WAKE_LEN:
					var perp := dd - Vector2(md.x, md.y * 2.0).normalized() * along
					var pl := perp.length()
					if pl < r * 0.9:
						var fw := (1.0 - pl / (r * 0.9)) * (1.0 + along / (r * WAKE_LEN))
						var inward := Vector2(-perp.x, -perp.y * 0.5).normalized() if pl > 0.5 else Vector2.ZERO
						v += (md * 0.9 + inward * 0.6) * (fw * mspeed * WAKE_PULL * PUSH_ACCEL * delta)
						var side := signf(md.cross(radial))
						spin += side * fw * mspeed * SPIN_GAIN * delta
						dens -= fw * mspeed * THIN_RATE * 0.4 * delta
			if dist >= r:
				continue
			var f := 1.0 - dist / r
			v += (radial + move * 0.8) * (f * strength * PUSH_ACCEL * delta)
			dens -= f * strength * THIN_RATE * delta
			if sense != 0.0:
				## LỐC XOÁY quanh chiêu: lực tiếp tuyến + cụm khói tự xoay theo chiều lốc
				var tang := Vector2(-radial.y, radial.x) * sense
				v += tang * (f * VORTEX * PUSH_ACCEL * delta)
				spin += sense * f * SPIN_GAIN * 1.4 * delta
			elif mspeed > 0.05:
				## mép bị người rẽ ra cũng cuộn nhẹ (bên trái / phải ngược chiều)
				spin += signf(move.cross(radial)) * f * mspeed * SPIN_GAIN * 0.6 * delta
		spin *= exp(-SPIN_DAMP * delta)
		v = v.rotated(clampf(spin, -3.0, 3.0) * CURL * delta)   ## đường bay bẻ cong theo độ xoay -> uốn lượn
		v -= _off[i] * (SPRING * delta)
		v *= damp
		_spin[i] = spin
		_rot[i] += (spin + sin(_t * 0.09 + _ph[i]) * 0.03) * delta
		var off := _off[i] + v * delta
		if off.length() > MAX_OFFSET:
			off = off.limit_length(MAX_OFFSET)
		_off[i] = off
		_vel[i] = v
		dens = clampf(dens + REFILL_RATE * delta, 0.05, 1.0)
		_dens[i] = dens
		pos = home + off
		var alpha := BASE_ALPHA * _amp[i] * dens * amount * (0.88 + 0.12 * sin(_t * 0.5 + _ph[i] * 2.3))
		## bị cuốn nhanh thì kéo dãn theo hướng bay (tối đa +35%)
		var stretch := 1.0 + minf(v.length() / 900.0, 0.35)
		var sc := _sc[i]
		var s := _sprites[i]
		if is_instance_valid(s):
			s.position = pos
			s.modulate.a = alpha
			s.rotation = _rot[i]
			s.scale = Vector2(sc * stretch, sc * 0.8 / sqrt(stretch))
		if three and i < _sprites3d.size():
			var s3 := _sprites3d[i]
			if is_instance_valid(s3):
				s3.position = World3DView.to3d(pos) + Vector3(0, 0.02, 0)
				s3.modulate.a = alpha
				s3.scale = Vector3(sc * stretch, sc * 0.8 / sqrt(stretch), 1.0)

func _map() -> VltkMap:
	var w := VltkWorld.current
	if w == null or not is_instance_valid(w) or w.map == null or not is_instance_valid(w.map):
		return null
	return w.map

func _load_textures() -> void:
	if not _texs.is_empty():
		return
	for f in CLOUDS:
		var t := load(CLOUD_DIR + f) as Texture2D
		if t != null:
			_texs.append(t)

func _build(map: VltkMap, n: int, m: int) -> void:
	_clear()
	_load_textures()
	if _texs.is_empty():
		return
	_n = n
	_m = m
	var count := n * m
	for arr in [_cx, _cy]:
		arr.resize(count)
		arr.fill(-2147483648)
	for arr in [_off, _vel, _base]:
		arr.resize(count)
		arr.fill(Vector2.ZERO)
	for arr in [_dens, _ph, _amp, _sc]:
		arr.resize(count)
		arr.fill(1.0)
	for arr in [_rot, _spin]:
		arr.resize(count)
		arr.fill(0.0)
	for i in count:
		var s := Sprite2D.new()
		s.name = "FogPuff"
		s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		s.self_modulate = FOG_COLOR
		s.modulate = Color(1, 1, 1, 0)
		map.objects_root.add_child(s)
		_sprites.append(s)

## Ô mới của cụm khói: hình / cỡ / lệch lấy theo băm ô -> quay lại chỗ cũ thấy đúng cụm khói cũ.
func _reset(i: int, cx: int, cy: int) -> void:
	_cx[i] = cx
	_cy[i] = cy
	var h := hash(Vector2i(cx, cy))
	var r := RandomNumberGenerator.new()
	r.seed = h
	var tex := _texs[r.randi() % _texs.size()]
	var sc := r.randf_range(0.85, 1.35)
	_base[i] = Vector2(r.randf_range(-0.45, 0.45) * SX, r.randf_range(-0.45, 0.45) * SY)
	_ph[i] = r.randf() * TAU
	_amp[i] = r.randf_range(0.7, 1.0)
	_off[i] = Vector2.ZERO
	_vel[i] = Vector2.ZERO
	_dens[i] = 1.0
	_sc[i] = sc
	_rot[i] = r.randf_range(-0.15, 0.15)
	_spin[i] = 0.0
	var flip := r.randf() < 0.5
	var s := _sprites[i]
	if is_instance_valid(s):
		s.texture = tex
		s.flip_h = flip
		s.scale = Vector2(sc, sc * 0.8)
		s.offset = Vector2(0, -tex.get_height() * 0.32)   ## thân khói nhô lên trên đường chân (dày ~1 người)
	if i < _sprites3d.size():
		var s3 := _sprites3d[i]
		if is_instance_valid(s3):
			s3.texture = tex
			s3.flip_h = flip
			s3.scale = Vector3(sc, sc * 0.8, 1.0)
			s3.offset = Vector2(0, tex.get_height() * 0.5)   ## mép dưới chạm đất (không bị mặt đất cắt)

## Chế độ 3D: 1 Sprite3D đứng (quay mặt camera) cho mỗi cụm, có thử độ sâu -> cây / nhà 3D đứng trước che khói.
func _sync_3d(three: bool) -> void:
	var cur := World3DView.current if three else null
	if cur != _w3d:
		for s3 in _sprites3d:
			if is_instance_valid(s3):
				s3.queue_free()
		_sprites3d.clear()
		_w3d = cur
		if cur != null:
			var root := cur.fx_root()
			for i in _sprites.size():
				var s3 := Sprite3D.new()
				s3.name = "FogPuff3D"
				s3.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				s3.shaded = false
				s3.double_sided = true
				s3.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
				s3.transparent = true
				s3.pixel_size = World3DView.PX
				s3.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
				s3.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				s3.modulate = Color(FOG_COLOR.r, FOG_COLOR.g, FOG_COLOR.b, 0.0)
				root.add_child(s3)
				_sprites3d.append(s3)
			for i in _sprites.size():
				_cx[i] = -2147483648   ## dựng lại hình cho bản 3D ở khung này
	for s in _sprites:
		if is_instance_valid(s):
			s.visible = not three

## Ai đang đẩy khói: [vị trí chân, hướng di chuyển (độ dài 0..1), bán kính, lực, chiều lốc (0 = người, ±1 = chiêu)].
func _pushers(delta: float) -> Array:
	var out := []
	var seen := {}
	for g in ["player", "other_players"]:
		for p in get_tree().get_nodes_in_group(g):
			if p is Node2D and p.is_visible_in_tree():
				var pos := VltkMath.ground_of(p)
				var mv := _motion(p, pos, delta, seen)
				out.append([pos, mv, PLAYER_RADIUS, 0.45 + mv.length() * 1.1, 0.0])
	for f in get_tree().get_nodes_in_group("fx_light"):
		if out.size() >= 48:
			break
		if f is Node2D and f.is_visible_in_tree():
			var pos2: Vector2 = f.global_position
			var mv2 := _motion(f, pos2, delta, seen)
			var sense := 1.0 if ((f.get_instance_id() >> 4) & 1) == 0 else -1.0   ## chiều lốc mỗi chiêu một khác
			out.append([pos2, mv2, FX_RADIUS, 1.5, sense])
	for id in _prev.keys():
		if not seen.has(id):
			_prev.erase(id)
	return out

func _motion(n: Node, pos: Vector2, delta: float, seen: Dictionary) -> Vector2:
	var id := n.get_instance_id()
	seen[id] = true
	var mv := Vector2.ZERO
	if _prev.has(id) and delta > 0.0:
		var v: Vector2 = (pos - (_prev[id] as Vector2)) / delta
		if v.length() < 3000.0:      ## dịch chuyển tức thời (về thành) không tính
			mv = v / 300.0
			if mv.length() > 1.0:
				mv = mv.normalized()
	_prev[id] = pos
	return mv

func _clear() -> void:
	for s in _sprites:
		if is_instance_valid(s):
			s.queue_free()
	for s3 in _sprites3d:
		if is_instance_valid(s3):
			s3.queue_free()
	_sprites.clear()
	_sprites3d.clear()
	_w3d = null
	_n = 0
	_m = 0

func _exit_tree() -> void:
	_clear()
