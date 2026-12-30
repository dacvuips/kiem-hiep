extends Control
class_name WorldGlobe
## Icon QUẢ ĐẤT NHỎ cạnh bản đồ nhỏ (MiniMap tự gắn): quả đất tự quay chậm, phía có nắng xoay theo giờ trong ngày của
## WorldClock — ban ngày sáng trọn, chiều nửa vàng cam, đêm tối có đèn thành phố; mặt trời / mặt trăng chạy vòng quanh
## (đỉnh = giữa trưa, đáy = nửa đêm). Góc dưới có huy hiệu hiệu ứng (hoa / nắng / lá / tuyết / sương / mưa / sét / trời quang).
## Rê chuột: buổi + hiệu ứng + bao lâu tới buổi sau. GM tắt trời thì ẩn.

const SHADER := preload("res://systems/world_env/world_globe.gdshader")
const SIZE := 40.0
const GLOBE_R := 12.5

var _globe: ColorRect
var _mat: ShaderMaterial
var _t := 0.0
var _tip_t := 0.0

func _init() -> void:
	custom_minimum_size = Vector2(SIZE, SIZE)
	size = Vector2(SIZE, SIZE)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_globe = ColorRect.new()
	_globe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_globe.size = Vector2(GLOBE_R * 2.0, GLOBE_R * 2.0)
	_globe.position = Vector2(SIZE, SIZE) * 0.5 - _globe.size * 0.5
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_globe.material = _mat
	add_child(_globe)

func _process(delta: float) -> void:
	visible = WorldClock.is_enabled()
	if not visible:
		return
	_t += delta
	var m := WorldClock.minute()
	## Mặt trời: phút 90 (giữa 3 tiếng ban ngày) ở đỉnh, giữa đêm (phút 210) ở đáy -> góc = (m - 90)/240 vòng.
	var ang := (m - 90.0) / WorldClock.CYCLE_MIN * TAU
	var dark := WorldClock.darkness(m)
	var amb := WorldClock.ambient_color(m)
	## Hướng nắng chiếu lên quả đất: ngày từ phía trước, đêm từ phía sau (bên nhìn thấy tối).
	var ld := Vector3(sin(ang) * 0.9, 0.35, cos(ang))
	_mat.set_shader_parameter("light_dir", ld)
	_mat.set_shader_parameter("light_col", Color(1.0, 0.97, 0.9).lerp(Color(1.0, 0.62, 0.35), clampf((1.0 - amb.b) * 1.6, 0.0, 1.0)))
	_mat.set_shader_parameter("night", clampf(dark * 1.3, 0.0, 1.0))
	_mat.set_shader_parameter("spin", _t * 0.35)
	_tip_t -= delta
	if _tip_t <= 0.0:
		_tip_t = 1.0
		tooltip_text = _tooltip(m)
	queue_redraw()

func _draw() -> void:
	var c := Vector2(SIZE, SIZE) * 0.5
	var m := WorldClock.minute()
	var ang := (m - 90.0) / WorldClock.CYCLE_MIN * TAU
	## Vòng quỹ đạo + viền vàng như khung bản đồ nhỏ
	draw_circle(c, SIZE * 0.5 - 0.5, Color(0.06, 0.045, 0.03, 0.85))
	draw_arc(c, SIZE * 0.5 - 1.0, 0.0, TAU, 40, Color(0.55, 0.42, 0.22), 1.0, true)
	draw_arc(c, GLOBE_R + 4.5, 0.0, TAU, 40, Color(0.55, 0.42, 0.22, 0.35), 1.0, true)
	## Mặt trời (trên) / mặt trăng (đối diện) chạy trên quỹ đạo
	var orbit := GLOBE_R + 4.5
	var sun := c + Vector2(sin(ang), -cos(ang)) * orbit
	var moon := c - Vector2(sin(ang), -cos(ang)) * orbit
	var sun_up := cos(ang) > -0.15
	draw_circle(sun, 3.4 if sun_up else 2.6, Color(1.0, 0.82, 0.3, 1.0 if sun_up else 0.45))
	draw_circle(sun, 5.0, Color(1.0, 0.75, 0.25, 0.25 if sun_up else 0.08))
	draw_circle(moon, 2.8, Color(0.85, 0.9, 1.0, 0.95 if not sun_up else 0.4))
	draw_circle(moon + Vector2(1.3, -0.9), 2.3, Color(0.06, 0.045, 0.03, 0.95 if not sun_up else 0.4))   ## trăng khuyết
	var w := WorldClock.weather()
	_draw_badge(c + Vector2(SIZE * 0.32, SIZE * 0.32), w if w != WorldClock.Weather.TROI_QUANG else WorldClock.season())

## Huy hiệu hiệu ứng góc dưới-phải.
func _draw_badge(p: Vector2, w: int) -> void:
	draw_circle(p, 6.0, Color(0.06, 0.045, 0.03, 0.95))
	draw_arc(p, 6.0, 0.0, TAU, 20, Color(0.55, 0.42, 0.22), 1.0, true)
	match w:
		WorldClock.Weather.XUAN:
			for i in 5:
				var a := TAU * i / 5.0
				draw_circle(p + Vector2(cos(a), sin(a)) * 2.2, 1.6, Color(1.0, 0.72, 0.84))
			draw_circle(p, 1.1, Color(1.0, 0.9, 0.5))
		WorldClock.Weather.HA:
			for i in 8:
				var a := TAU * i / 8.0
				draw_line(p + Vector2(cos(a), sin(a)) * 2.8, p + Vector2(cos(a), sin(a)) * 4.4, Color(1.0, 0.8, 0.3), 1.0)
			draw_circle(p, 2.2, Color(1.0, 0.85, 0.35))
		WorldClock.Weather.THU:
			draw_set_transform(p, -0.6, Vector2(1.0, 0.55))
			draw_circle(Vector2.ZERO, 3.8, Color(0.95, 0.5, 0.15))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			draw_line(p + Vector2(-3, 2), p + Vector2(3, -2), Color(0.6, 0.3, 0.1), 0.8)
		WorldClock.Weather.DONG:
			for i in 3:
				var a := PI * i / 3.0
				draw_line(p - Vector2(cos(a), sin(a)) * 4.0, p + Vector2(cos(a), sin(a)) * 4.0, Color(0.85, 0.93, 1.0), 1.0)
		WorldClock.Weather.SUONG_MU:
			for i in 3:
				var y := -2.5 + i * 2.5
				draw_line(p + Vector2(-4, y), p + Vector2(4, y), Color(0.85, 0.88, 0.92, 0.9), 1.2)
		WorldClock.Weather.MUA_NHO:
			for i in 3:
				var x := -2.5 + i * 2.5
				draw_line(p + Vector2(x + 1, -3), p + Vector2(x - 0.5, 2.5), Color(0.6, 0.78, 1.0), 1.0)
		WorldClock.Weather.MUA_SAM:
			var pts := PackedVector2Array([p + Vector2(1.2, -4.5), p + Vector2(-1.8, 0.5), p + Vector2(0.8, 0.5), p + Vector2(-1.2, 4.5)])
			draw_polyline(pts, Color(1.0, 0.92, 0.35), 1.4, true)
		WorldClock.Weather.TROI_QUANG:   ## trời trong: chấm xanh da trời
			draw_circle(p, 3.0, Color(0.55, 0.8, 1.0))

func _tooltip(m: float) -> String:
	var ph := WorldClock.phase(m)
	var next_min := {WorldClock.Phase.DAY: 180.0, WorldClock.Phase.AFTERNOON: 200.0,
		WorldClock.Phase.NIGHT: WorldClock.CYCLE_MIN}
	var next_name := {WorldClock.Phase.DAY: "Buổi chiều", WorldClock.Phase.AFTERNOON: "Ban đêm",
		WorldClock.Phase.NIGHT: "Ban ngày"}
	var left := int((float(next_min[ph]) - m) * 60.0)
	var wl := WorldClock.seconds_to_next_cycle()
	return "%s · %s\n%s sau %d phút\nĐổi mùa/thời tiết sau %d giờ %02d phút" % [WorldClock.phase_name(ph), WorldClock.combo_name(),
		next_name[ph], maxi(1, ceili(left / 60.0)), floori(wl / 3600.0), floori((wl % 3600) / 60.0)]
