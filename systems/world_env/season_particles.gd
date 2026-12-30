extends Control
class_name SeasonParticles
## Hạt thời tiết trên khung hình (WorldAmbience): Xuân = cánh hoa đào, Hạ = bồ công anh (ngày) / đom đóm (chiều, đêm),
## Thu = lá phong (ảnh assets/weather/autumn/leaves), Đông = tuyết. Sương mù không có hạt ở đây (FogField vẽ trong thế giới).
## Mưa nhỏ / Mưa sấm chớp: mỗi hạt mưa có 1 điểm mặt đất riêng (rải khắp khung) — rơi xiên tới đó thì VỠ: vòng nước loang
## dẹt theo mặt đất + 2 giọt văng lên; mưa sấm thêm chớp loé trắng + tia sét theo lịch WorldClock.lightning (mọi người cùng lúc).
## Mọi hạt thời tiết (hoa, bồ công anh / đom đóm, lá phong, mưa, tuyết) + vệt nước / đốm tuyết đều nằm trong TOẠ ĐỘ THẾ GIỚI
## (toạ độ mặt đất bản đồ `g` + độ cao `h`), mỗi khung hình chiếu ra màn hình: người chơi chạy hay xoay camera thì hạt
## giữ đúng vị trí trong thế giới, không bị trôi lệch theo màn hình. Chế độ 3D chiếu qua camera 3D (World3DView) ->
## hạt ở xa nhỏ / chậm hơn trên màn, ở gần to; xoay camera thì mọi hạt xoay theo thế giới.
## Tối thì hạt tối theo màu trời (trừ đom đóm).
## Vẽ bằng _draw 1 node, không node con -> rẻ cho điện thoại / web.

const LEAF_DIR := "res://assets/weather/autumn/leaves/"
const PETAL_COLORS := [Color(1.0, 0.78, 0.86), Color(1.0, 0.86, 0.92), Color(0.98, 0.68, 0.80), Color(1.0, 0.94, 0.96)]

var _kind := -1
var _dark := 0.0
var _ambient := Color.WHITE
var _alpha := 0.0
var _want_kind := -1
var _night_mode := false        ## Hạ: đom đóm thay bồ công anh
var _parts: Array = []
var _leaves: Array[Texture2D] = []
var _t := 0.0
var _splashes: Array = []       ## [{g, t, big}] vệt nước bắn khi hạt mưa chạm đất (g = điểm bản đồ)
var flash := 0.0                ## độ chớp hiện tại 0..1 (WorldAmbience đặt)
var _bolt := PackedVector2Array()
var _bolt_branch := PackedVector2Array()
var _bolt_id := -1
const SPLASH_LIFE := 0.32
var _flakes: Array = []         ## [{g, t, size}] bông tuyết đã chạm đất: nằm lại rồi tan dần (g = điểm bản đồ)
## Phép chiếu bản đồ -> khung hình của khung hiện tại (2D: canvas transform; 3D: camera 3D).
var _w3d: World3DView = null
var _ct := Transform2D.IDENTITY
const FLAKE_LIFE := 3.6
const MAX_FLAKES := 520

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)

func set_kind(kind: int, dark: float, ambient: Color) -> void:
	_want_kind = kind
	_dark = dark
	_ambient = ambient

func _process(delta: float) -> void:
	_t += delta
	var night := _want_kind == WorldClock.Weather.HA and _dark > 0.15
	## Đổi loại: mờ dần hết hạt cũ rồi mới dựng hạt mới.
	if _want_kind != _kind or night != _night_mode:
		_alpha = maxf(0.0, _alpha - delta * 0.7)
		if _alpha <= 0.0 or _parts.is_empty():
			_kind = _want_kind
			_night_mode = night
			_build()
	else:
		_alpha = minf(1.0, _alpha + delta * 0.4)
	if _parts.is_empty():
		if _alpha > 0.0:
			queue_redraw()
		return
	_refresh_proj()
	_step(delta)
	_step_splashes(delta)
	queue_redraw()

func _view() -> Vector2:
	var s := size
	return s if s.x > 1 and s.y > 1 else Vector2(1280, 720)

## ---------- chiếu bản đồ <-> khung hình ----------

func _refresh_proj() -> void:
	_w3d = World3DView.current if World3DView.is_active() else null
	_ct = get_viewport().get_canvas_transform() if is_inside_tree() else Transform2D.IDENTITY

## Điểm bản đồ `g`, cao `h` px trên mặt đất -> khung hình.
func _scr(g: Vector2, h: float) -> Vector2:
	if _w3d != null:
		return _w3d.project(g, h)
	return _ct * (g - Vector2(0, h))

## Khung hình -> điểm mặt đất bản đồ (Vector2.INF: trên chân trời, không có đất).
func _ground(s: Vector2) -> Vector2:
	if _w3d != null:
		return _w3d.ground_at(s)
	return _ct.affine_inverse() * s

## Số px màn hình cho 1 px thế giới tại điểm g (3D: xa nhỏ, gần to).
func _scale_at(g: Vector2) -> float:
	if _w3d != null:
		return clampf((_w3d.project(g, 0.0) - _w3d.project(g, 20.0)).length() / 20.0, 0.15, 3.0)
	return _ct.get_scale().x

func _in_view(s: Vector2, m: float) -> bool:
	var v := _view()
	return s.x > -m and s.y > -m and s.x < v.x + m and s.y < v.y + m

## Hạt bay (Xuân / Hạ / Thu): đặt trong không gian thế giới (điểm đất g + độ cao h), `mid` = rải đều trong khung nhìn.
func _place_air(p: Dictionary, mid: bool) -> void:
	var v := _view()
	var h := 0.0
	match _kind:
		WorldClock.Weather.XUAN:
			h = randf_range(20.0, 360.0) if mid else randf_range(260.0, 380.0)
		WorldClock.Weather.THU:
			h = randf_range(20.0, 380.0) if mid else randf_range(280.0, 400.0)
		WorldClock.Weather.HA:
			if _night_mode:
				h = randf_range(15.0, 175.0)
			else:
				h = randf_range(20.0, 320.0) if mid else randf_range(10.0, 90.0)
	var g := Vector2.INF
	for i in 6:
		var s := Vector2(randf_range(-40.0, v.x + 40.0), randf_range(-20.0, v.y + 40.0))
		if _w3d == null:
			g = _ground(s) + Vector2(0.0, h)
		else:
			g = _ground(Vector2(s.x, clampf(s.y + h * 0.65, 20.0, v.y + 180.0)))
		if g != Vector2.INF:
			break
	if g == Vector2.INF:
		g = _ground(v * 0.5)
	p["g"] = g
	p["h"] = h

## Hạt mưa / tuyết: chọn 1 điểm đất ngẫu nhiên trong khung (đất thật của bản đồ), `mid` = đang rơi giữa chừng.
func _place_ground(p: Dictionary, mid: bool) -> void:
	var v := _view()
	var g := Vector2.INF
	for i in 6:
		g = _ground(Vector2(randf_range(-30.0, v.x + 30.0), randf_range(-10.0, v.y + 40.0)))
		if g != Vector2.INF:
			break
	if g == Vector2.INF:
		g = _ground(v * 0.5)
	p["g"] = g
	p["rem"] = float(p["fall"]) / float(p["vs"]) * (randf() if mid else 1.0)

func _build() -> void:
	_parts.clear()
	var count := 0
	match _kind:
		WorldClock.Weather.XUAN: count = 46
		WorldClock.Weather.HA: count = 34 if _night_mode else 16
		WorldClock.Weather.THU: count = 26
		WorldClock.Weather.DONG: count = 130
		WorldClock.Weather.MUA_NHO: count = 165
		WorldClock.Weather.MUA_SAM: count = 580
		_: count = 0
	if _kind == WorldClock.Weather.THU and _leaves.is_empty():
		_load_leaves()
	_splashes.clear()
	_flakes.clear()
	_refresh_proj()
	for i in count:
		var p := _spawn()
		if p.has("vs"):   ## lúc đầu hạt đã đang rơi giữa chừng
			_place_ground(p, true)
		_parts.append(p)

func _load_leaves() -> void:
	var d := DirAccess.open(LEAF_DIR)
	if d == null:
		return
	for f in d.get_files():
		var fn := f.trim_suffix(".import").trim_suffix(".remap")
		if not fn.ends_with(".png"):
			continue
		var t := load(LEAF_DIR + fn) as Texture2D
		if t != null and not _leaves.has(t):
			_leaves.append(t)
		if _leaves.size() >= 24:
			break

func _spawn() -> Dictionary:
	var p := {"ph": randf() * TAU, "rot": randf() * TAU}
	match _kind:
		WorldClock.Weather.XUAN:
			p["vel"] = Vector2(randf_range(10.0, 32.0), randf_range(-8.0, 12.0))
			p["fv"] = randf_range(28.0, 55.0)
			p["size"] = randf_range(3.0, 5.5)
			p["spin"] = randf_range(-2.5, 2.5)
			p["col"] = PETAL_COLORS[randi() % PETAL_COLORS.size()]
			_place_air(p, true)
		WorldClock.Weather.HA:
			if _night_mode:
				p["vel"] = Vector2(randf_range(-12.0, 12.0), randf_range(-8.0, 8.0))
				p["size"] = randf_range(1.8, 3.0)
				p["blink"] = randf_range(0.6, 1.6)
			else:
				p["vel"] = Vector2(randf_range(8.0, 22.0), randf_range(-6.0, 6.0))
				p["fv"] = randf_range(5.0, 15.0)
				p["size"] = randf_range(2.5, 4.0)
			_place_air(p, true)
		WorldClock.Weather.THU:
			p["vel"] = Vector2(randf_range(24.0, 55.0), randf_range(-10.0, 16.0))
			p["fv"] = randf_range(30.0, 58.0)
			p["spin"] = randf_range(-1.8, 1.8)
			p["sc"] = randf_range(0.28, 0.5)
			p["tex"] = _leaves[randi() % _leaves.size()] if not _leaves.is_empty() else null
			_place_air(p, true)
		WorldClock.Weather.MUA_NHO, WorldClock.Weather.MUA_SAM:
			## Hạt mưa sống trong THẾ GIỚI: điểm đất g (bản đồ) + còn rem giây nữa chạm đất; rơi thẳng vs px/s, gió ngang.
			var storm := _kind == WorldClock.Weather.MUA_SAM
			p["vs"] = randf_range(620, 820) if storm else randf_range(430, 560)
			p["wind"] = randf_range(-150, -110) if storm else randf_range(-55, -35)
			p["len"] = randf_range(20, 34) if storm else randf_range(12, 20)
			p["fall"] = randf_range(260, 620)
			_place_ground(p, false)
		WorldClock.Weather.DONG:
			var depth := randf()
			p["vs"] = lerpf(35, 95, depth)
			p["wind"] = randf_range(-8, 14)
			p["size"] = lerpf(1.2, 3.6, depth)
			p["fall"] = randf_range(180, 520) * lerpf(0.7, 1.2, depth)
			_place_ground(p, false)
	return p

func _step(delta: float) -> void:
	for p in _parts:
		var vel: Vector2 = p.get("vel", Vector2.ZERO)
		var ph := float(p["ph"])
		var sway := sin(_t * 1.3 + ph)
		match _kind:
			WorldClock.Weather.XUAN:
				p["g"] = (p["g"] as Vector2) + (vel + Vector2(sway * 22.0, cos(_t * 1.1 + ph) * 8.0)) * delta
				p["h"] = float(p["h"]) - float(p["fv"]) * delta
				p["rot"] += float(p["spin"]) * delta
				if float(p["h"]) <= 0.0:
					_place_air(p, false)
				elif not _in_view(_scr(p["g"], float(p["h"])), 140.0):
					_place_air(p, true)
			WorldClock.Weather.HA:
				if _night_mode:
					p["g"] = (p["g"] as Vector2) + (vel + Vector2(sin(_t * 0.7 + ph) * 14.0, cos(_t * 0.8 + ph) * 8.0)) * delta
					p["h"] = clampf(float(p["h"]) + cos(_t * 0.9 + ph) * 12.0 * delta, 12.0, 190.0)
					if not _in_view(_scr(p["g"], float(p["h"])), 140.0):
						_place_air(p, true)
				else:
					p["g"] = (p["g"] as Vector2) + (vel + Vector2(0.0, sway * 8.0)) * delta
					p["h"] = float(p["h"]) + (float(p["fv"]) + sway * 4.0) * delta
					if float(p["h"]) > 360.0:
						_place_air(p, false)
					elif not _in_view(_scr(p["g"], float(p["h"])), 140.0):
						_place_air(p, true)
			WorldClock.Weather.THU:
				p["g"] = (p["g"] as Vector2) + (vel + Vector2(sway * 28.0, cos(_t * 1.2 + ph) * 10.0)) * delta
				p["h"] = float(p["h"]) - float(p["fv"]) * delta
				p["rot"] += float(p["spin"]) * delta
				if float(p["h"]) <= 0.0:
					if WorldAmbience.current != null and WorldAmbience.current.autumn_leaves != null:
						WorldAmbience.current.autumn_leaves.add_fallen_leaf(p["g"], p.get("tex"), float(p.get("sc", 0.35)), float(p.get("rot", 0.0)))
					_place_air(p, false)
				elif not _in_view(_scr(p["g"], float(p["h"])), 140.0):
					_place_air(p, true)
			WorldClock.Weather.DONG:
				p["rem"] = float(p["rem"]) - delta
				if float(p["rem"]) <= 0.0:   ## chạm đất: nằm lại đúng chỗ đó trên bản đồ thành đốm tuyết rồi tan
					if _flakes.size() < MAX_FLAKES:
						_flakes.append({"g": p["g"], "t": 0.0, "size": float(p["size"])})
					p.merge(_spawn(), true)
				elif not _in_view(_scr(p["g"], 0.0), 140.0):   ## người chạy xa: đất đó ra khỏi khung -> rải lại trong khung
					_place_ground(p, true)
			WorldClock.Weather.MUA_NHO, WorldClock.Weather.MUA_SAM:
				p["rem"] = float(p["rem"]) - delta
				if float(p["rem"]) <= 0.0:
					if _splashes.size() < 560:
						_splashes.append({"g": p["g"], "t": 0.0,
							"big": _kind == WorldClock.Weather.MUA_SAM, "dir": signf(randf() - 0.5)})
					p.merge(_spawn(), true)
				elif not _in_view(_scr(p["g"], 0.0), 140.0):
					_place_ground(p, true)

func _step_splashes(delta: float) -> void:
	var j := 0
	while j < _flakes.size():
		_flakes[j]["t"] += delta
		if float(_flakes[j]["t"]) >= FLAKE_LIFE:
			_flakes.remove_at(j)
		else:
			j += 1
	var i := 0
	while i < _splashes.size():
		_splashes[i]["t"] += delta
		if float(_splashes[i]["t"]) >= SPLASH_LIFE:
			_splashes.remove_at(i)
		else:
			i += 1

func _draw() -> void:
	_refresh_proj()   ## camera đã cập nhật xong khung này -> hạt khớp đúng đất, không trễ 1 khung
	_draw_flash()
	if _parts.is_empty() or _alpha <= 0.0:
		return
	## Hạt thường tối theo trời (đêm tuyết vẫn thấy nhưng không trắng chói); đom đóm tự sáng.
	var lum := clampf(maxf(_ambient.r, maxf(_ambient.g, _ambient.b)) * 1.15, 0.35, 1.0)
	var shade := Color(lum, lum, lum)
	for p in _parts:
		match _kind:
			WorldClock.Weather.XUAN:
				var pos := _scr(p["g"], float(p["h"]))
				if not _in_view(pos, 40.0):
					continue
				var ks := clampf(_scale_at(p["g"]), 0.35, 2.2)
				var c: Color = (p["col"] as Color) * shade
				c.a = 0.9 * _alpha
				draw_set_transform(pos, float(p["rot"]), Vector2(ks, 0.55 * ks))
				draw_circle(Vector2.ZERO, float(p["size"]), c)
				draw_circle(Vector2(float(p["size"]) * 0.35, 0), float(p["size"]) * 0.6, c.lightened(0.25))
			WorldClock.Weather.HA:
				var pos := _scr(p["g"], float(p["h"]))
				if not _in_view(pos, 40.0):
					continue
				var sz_h := float(p["size"]) * clampf(_scale_at(p["g"]), 0.35, 2.2)
				if _night_mode:
					var b := 0.5 + 0.5 * sin(_t * TAU / float(p["blink"]) + float(p["ph"]))
					var a := b * _alpha * clampf(_dark * 1.5, 0.0, 1.0)
					draw_set_transform(pos, 0.0, Vector2.ONE)
					draw_circle(Vector2.ZERO, sz_h * 4.0, Color(0.75, 1.0, 0.35, 0.10 * a))
					draw_circle(Vector2.ZERO, sz_h * 2.0, Color(0.85, 1.0, 0.45, 0.25 * a))
					draw_circle(Vector2.ZERO, sz_h, Color(1.0, 1.0, 0.75, 0.95 * a))
				else:
					var w := Color(1, 1, 1, 0.55 * _alpha) * shade
					draw_set_transform(pos, 0.0, Vector2.ONE)
					draw_circle(Vector2.ZERO, sz_h * 1.8, Color(w.r, w.g, w.b, 0.18 * _alpha))
					draw_circle(Vector2.ZERO, sz_h * 0.6, Color(w.r, w.g, w.b, 0.8 * _alpha))
			WorldClock.Weather.THU:
				var tex: Texture2D = p.get("tex")
				if tex == null:
					continue
				var pos := _scr(p["g"], float(p["h"]))
				if not _in_view(pos, 60.0):
					continue
				var sz := tex.get_size() * float(p["sc"]) * clampf(_scale_at(p["g"]), 0.35, 2.2)
				draw_set_transform(pos, float(p["rot"]), Vector2.ONE)
				draw_texture_rect(tex, Rect2(-sz * 0.5, sz), false, Color(shade.r, shade.g, shade.b, 0.9 * _alpha))
			WorldClock.Weather.MUA_NHO, WorldClock.Weather.MUA_SAM:
				## Đầu hạt = vị trí lúc còn rem giây; đuôi = vị trí trước đó len/vs giây (cùng chiếu 3D -> xa thì ngắn).
				var g: Vector2 = p["g"]
				var rem: float = p["rem"]
				var vs: float = p["vs"]
				var wd := Vector2(float(p["wind"]), 0.0)
				var head := _scr(g - wd * rem, vs * rem)
				if not _in_view(head, 40.0):
					continue
				var rt := rem + float(p["len"]) / vs
				var tail := _scr(g - wd * rt, vs * rt)
				var k := clampf((head - tail).length() / float(p["len"]), 0.3, 2.0)   ## xa < 1 < gần
				var rc := Color(0.78, 0.84, 0.96) * shade.lerp(Color.WHITE, flash * 0.6)
				rc.a = (0.50 if _kind == WorldClock.Weather.MUA_SAM else 0.38) * _alpha * clampf(0.45 + 0.55 * k, 0.4, 1.0)
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
				var rw := (0.68 if _kind == WorldClock.Weather.MUA_SAM else 0.52) * clampf(k, 0.55, 1.15)
				draw_line(head, tail, rc, rw, true)
			WorldClock.Weather.DONG:
				var g2: Vector2 = p["g"]
				var rem2: float = p["rem"]
				## lắc ngang nhỏ dần về 0 lúc chạm đất -> rơi đúng vào điểm đất của nó
				var sway_x := sin(_t * 1.3 + float(p["ph"])) * 9.0 * minf(rem2 * 1.5, 1.0)
				var sp2 := _scr(g2 - Vector2(float(p["wind"]) * rem2 - sway_x, 0.0), float(p["vs"]) * rem2)
				if not _in_view(sp2, 20.0):
					continue
				var sc := Color(0.96, 0.98, 1.0) * shade
				sc.a = (0.55 + 0.4 * (float(p["size"]) - 1.2) / 2.4) * _alpha
				draw_set_transform(sp2, 0.0, Vector2.ONE)
				draw_circle(Vector2.ZERO, float(p["size"]) * clampf(_scale_at(g2), 0.35, 2.2), sc)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_draw_flakes(shade)
	_draw_splashes(shade)

func _ground_y_ratio() -> float:
	if _w3d != null:
		return sin(deg_to_rad(clampf(World3DView.cam_pitch_deg, 10.0, 85.0)))
	return 0.5

## Bông tuyết đã chạm đất: lúc chạm bung nhẹ (đốm dẹt to ra) + vài hạt li ti tung lên, rồi nằm im và tan mờ dần.
func _draw_flakes(shade: Color) -> void:
	var gy_ratio := _ground_y_ratio()
	for fl in _flakes:
		var t: float = fl["t"]
		var pos := _scr(fl["g"], 0.0)
		if not _in_view(pos, 20.0):
			continue
		var sz: float = float(fl["size"]) * clampf(_scale_at(fl["g"]), 0.3, 2.2)
		var k := t / FLAKE_LIFE
		var c := Color(0.95, 0.97, 1.0) * shade
		c.a = clampf(1.0 - pow(k, 1.6), 0.0, 1.0) * 0.8 * _alpha
		var grow := 1.0 + minf(t / 0.12, 1.0) * 0.6          ## bẹp ra khi chạm đất
		draw_set_transform(pos, 0.0, Vector2(1.0, gy_ratio))
		draw_circle(Vector2.ZERO, sz * grow, c)
		draw_circle(Vector2.ZERO, sz * grow * 1.9, Color(c.r, c.g, c.b, c.a * 0.18))
		if t < 0.25:
			var dk := t / 0.25
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			var pc := Color(c.r, c.g, c.b, c.a * (1.0 - dk))
			var up := sin(dk * PI) * (2.0 + sz)
			draw_circle(pos + Vector2(-dk * (3.0 + sz), -up), 0.8, pc)
			draw_circle(pos + Vector2(dk * (2.5 + sz), -up * 0.8), 0.7, pc)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## Vệt nước bắn: vòng loang tròn nằm phẳng đúng góc chiếu mặt đất + 2 giọt văng lên theo đường cong rồi rơi.
func _draw_splashes(shade: Color) -> void:
	var gy_ratio := _ground_y_ratio()
	for sp in _splashes:
		var t: float = sp["t"]
		var k := t / SPLASH_LIFE
		var big: bool = sp["big"]
		var pos := _scr(sp["g"], 0.0)
		if not _in_view(pos, 20.0):
			continue
		var s := clampf(_scale_at(sp["g"]), 0.3, 2.2)   ## 3D: vệt nước xa nhỏ, gần to
		var c := Color(0.82, 0.88, 0.98) * shade.lerp(Color.WHITE, flash * 0.6)
		c.a = (1.0 - k) * (0.7 if big else 0.55) * _alpha
		var r := (2.0 + k * (11.0 if big else 7.0)) * s
		draw_set_transform(pos, 0.0, Vector2(1.0, gy_ratio))
		draw_arc(Vector2.ZERO, r, 0.0, TAU, 14, c, 0.85, true)
		if k < 0.55:
			var dk := k / 0.55
			var up := sin(dk * PI) * (7.0 if big else 4.5) * s
			var side := dk * (9.0 if big else 6.0) * s
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			var dc := Color(c.r, c.g, c.b, c.a * 1.2)
			draw_circle(pos + Vector2(-side, -up), 0.85, dc)
			draw_circle(pos + Vector2(side * 0.8, -up * 0.8), 0.75, dc)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## Chớp: loé trắng xanh cả khung + tia sét gấp khúc từ mép trên (dựng theo mã của lần chớp -> máy nào cũng cùng hình).
func _draw_flash() -> void:
	if flash <= 0.01 or _kind != WorldClock.Weather.MUA_SAM:
		return
	var v := _view()
	draw_rect(Rect2(Vector2.ZERO, v), Color(0.85, 0.9, 1.0, flash * 0.22))
	var ls := WorldClock.lightning_start()
	var h: int = ls[2]
	if h != _bolt_id:
		_bolt_id = h
		_make_bolt(h, v)
	if flash > 0.35 and _bolt.size() > 1:
		var a := clampf((flash - 0.35) / 0.65, 0.0, 1.0)
		draw_polyline(_bolt, Color(0.6, 0.7, 1.0, 0.35 * a), 7.0, true)
		draw_polyline(_bolt, Color(0.95, 0.97, 1.0, 0.95 * a), 2.2, true)
		if _bolt_branch.size() > 1:
			draw_polyline(_bolt_branch, Color(0.9, 0.94, 1.0, 0.7 * a), 1.4, true)

func _make_bolt(h: int, v: Vector2) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = h
	_bolt = PackedVector2Array()
	var p := Vector2(r.randf_range(v.x * 0.15, v.x * 0.85), -10.0)
	var end_y := r.randf_range(v.y * 0.35, v.y * 0.6)
	_bolt.append(p)
	while p.y < end_y:
		p += Vector2(r.randf_range(-38, 38), r.randf_range(22, 48))
		_bolt.append(p)
	_bolt_branch = PackedVector2Array()
	var from := _bolt[mini(2, _bolt.size() - 1)]
	_bolt_branch.append(from)
	for i in 4:
		from += Vector2(r.randf_range(10, 34) * (1.0 if r.randf() < 0.5 else -1.0), r.randf_range(16, 34))
		_bolt_branch.append(from)
