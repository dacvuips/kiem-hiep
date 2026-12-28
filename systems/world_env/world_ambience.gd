extends Node
class_name WorldAmbience
## Trời trong map (VltkWorld tự gắn): NGÀY / CHIỀU / ĐÊM theo WorldClock (4 tiếng thật = 1 ngày, mọi người chơi cùng giờ)
## + hiệu ứng của chu kỳ: Xuân (hoa đào rơi), Hạ (bồ công anh / đom đóm), Thu (lá phong), Đông (tuyết), Mưa nhỏ,
## Mưa sấm chớp (hạt mưa vỡ trên mặt đất, chớp + sấm cùng lúc mọi máy — WeatherAudio tự tạo tiếng), Sương mù
## (FogField: sương thật trong thế giới, len giữa cây / nhà, người đi / chiêu bay qua thì đẩy khói ra rồi khói tràn lại).
##
## Ánh sáng: 1 tấm phủ NHÂN MÀU (world_light.gdshader) nằm trên thế giới (cả lớp 3D) và dưới HUD. Đêm thì tối hẳn,
## chỉ sáng quanh NGƯỜI CHƠI (mình + người khác) và quanh CHIÊU THỨC đang bay / nổ (nhóm "fx_light": VltkMissile,
## VltkEffect, Projectile tự vào nhóm) — màu quầng sáng lấy theo màu ảnh chiêu.
## Map trong động / trong nhà (MapIndoor): không thời tiết (như server gốc), ánh sáng ngày đêm giữ nguyên.
## Không đụng: PUBG (vòng bo có thời tiết riêng). Sơn Trang dùng chung (đống lửa soi sáng qua nhóm fx_light).

const MAX_LIGHTS := 48
const PLAYER_LIGHT_PX := 290.0     ## bán kính quầng sáng quanh người (px bản đồ, zoom 1)
const FX_LIGHT_PX := 150.0         ## quanh viên đạn / hiệu ứng chiêu
const PLAYER_LIGHT_COLOR := Color(1.0, 0.90, 0.72)
const THU_THANH_BRIGHTEN := 0.5
const SHADER := preload("res://systems/world_env/world_light.gdshader")
const PuddleFieldScript := preload("res://systems/world_env/puddle_field.gd")
const SnowFieldScript := preload("res://systems/world_env/snow_field.gd")
const AutumnLeafFieldScript := preload("res://systems/world_env/autumn_leaf_field.gd")

## Nhuộm thêm theo mùa (nhân với màu trời).
const WEATHER_TINT := {
	WorldClock.Weather.XUAN: Color(1.0, 0.97, 0.98),
	WorldClock.Weather.HA: Color(1.0, 0.98, 0.90),
	WorldClock.Weather.THU: Color(1.0, 0.92, 0.80),
	WorldClock.Weather.DONG: Color(0.88, 0.94, 1.0),
	WorldClock.Weather.SUONG_MU: Color(0.90, 0.92, 0.95),
	WorldClock.Weather.MUA_NHO: Color(0.84, 0.87, 0.93),
	WorldClock.Weather.MUA_SAM: Color(0.60, 0.64, 0.76),
	WorldClock.Weather.TROI_QUANG: Color.WHITE,
}

static var current: WorldAmbience

var _overlay: ColorRect
var _mat: ShaderMaterial
var _particles: SeasonParticles
var _layer: CanvasLayer           ## lớp riêng khi cảnh không có CanvasLayer "UI" (màn test)
var fog: FogField
var puddles: PuddleFieldScript
var snow: SnowFieldScript
var autumn_leaves: AutumnLeafFieldScript
var audio: WeatherAudio
var _ambient := Color(1, 1, 1)
var _tint := Color(1, 1, 1)
var _first := true
var _phase := -1
var _weather := -1
var _check_t := 0.0
var _suspended := false
var _light_cols := {}             ## texture rid -> màu quầng sáng
var _lights := PackedVector4Array()
var _light_colors := PackedColorArray()

func _ready() -> void:
	current = self
	name = "WorldAmbience"
	_overlay = ColorRect.new()
	_overlay.name = "WorldLight"
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_overlay.material = _mat
	_overlay.visible = false
	_particles = SeasonParticles.new()
	_particles.name = "WeatherParticles"
	fog = FogField.new()
	add_child(fog)
	puddles = PuddleFieldScript.new()
	add_child(puddles)
	snow = SnowFieldScript.new()
	add_child(snow)
	autumn_leaves = AutumnLeafFieldScript.new()
	add_child(autumn_leaves)
	audio = WeatherAudio.new()
	audio.name = "WeatherAudio"
	add_child(audio)
	_lights.resize(MAX_LIGHTS)
	_light_colors.resize(MAX_LIGHTS)
	_attach.call_deferred()

func _exit_tree() -> void:
	if current == self:
		current = null
	for n in [_overlay, _particles]:
		if n != null and is_instance_valid(n):
			n.queue_free()

## Gắn 2 tấm vào CanvasLayer "UI" ngay SAU lớp 3D (World3D) — tức trên thế giới, dưới mọi HUD.
func _attach() -> void:
	var ui := get_tree().current_scene.get_node_or_null("UI") if get_tree().current_scene != null else null
	if not (ui is CanvasLayer):
		_layer = CanvasLayer.new()
		_layer.layer = 2
		_layer.name = "WorldAmbienceLayer"
		add_child(_layer)
		ui = _layer
	ui.add_child(_overlay)
	ui.add_child(_particles)
	_fix_order()

func _fix_order() -> void:
	var ui := _overlay.get_parent()
	if ui == null:
		return
	## Chế độ ẩn cả lớp "UI" (Thủ Thành: main.gd tắt HUD thường) -> thời tiết bị ẩn theo. Chuyển sang lớp riêng cùng tầng.
	if ui is CanvasLayer and ui != _layer and not (ui as CanvasLayer).visible:
		if _layer == null:
			_layer = CanvasLayer.new()
			_layer.name = "WorldAmbienceLayer"
			add_child(_layer)
		_layer.layer = (ui as CanvasLayer).layer
		_overlay.reparent(_layer, false)
		_particles.reparent(_layer, false)
		ui = _layer
	var idx := 0
	if ui.get_child_count() > 0 and ui.get_child(0) is SubViewportContainer and ui.get_child(0) != _overlay:
		idx = 1   ## World3DView đứng đầu
	if _overlay.get_index() != idx:
		ui.move_child(_overlay, idx)
	if _particles.get_index() != idx + 1:
		ui.move_child(_particles, idx + 1)

func _process(delta: float) -> void:
	if _overlay == null or _overlay.get_parent() == null:
		return
	_check_t -= delta
	if _check_t <= 0.0:
		_check_t = 0.5
		_fix_order()
		_suspended = _should_suspend()
	if _suspended or not WorldClock.is_enabled():   ## GM tắt (bảng GM › Trời & Thời tiết)
		_overlay.visible = false
		_particles.visible = false
		fog.target = 0.0
		puddles.update_state(delta, 0.0, 0.0, Color.WHITE)
		snow.update_state(delta, 0.0, Color.WHITE)
		autumn_leaves.update_state(delta, 0.0, Color.WHITE)
		audio.update(delta, 0.0, false)
		return
	## TRONG ĐỘNG / TRONG NHÀ (MapIndoor, theo cờ IsInDoor gốc): không mưa / tuyết / sương / hạt mùa, ánh sáng ngày đêm
	## vẫn như ngoài trời.
	var indoor := MapIndoor.kind() != ""
	var m := WorldClock.minute()
	var ph := WorldClock.phase(m)
	var w := WorldClock.weather()
	if indoor:
		w = WorldClock.Weather.TROI_QUANG
	if ph != _phase or w != _weather:
		_announce(ph, w)
		_phase = ph
		_weather = w
	var k := 1.0 if _first else clampf(delta * 0.8, 0.0, 1.0)   ## đổi mùa: nhuộm trượt dần
	_tint = _tint.lerp(WEATHER_TINT.get(w, Color.WHITE), k)
	_first = false
	_ambient = WorldClock.ambient_color(m) * _tint
	var storm := w == WorldClock.Weather.MUA_SAM
	var flash := WorldClock.lightning() if storm else 0.0
	if GameManager.field_map is Dictionary and GameManager.field_map.get("thu_thanh_mode", false):
		## Thủ Thành: nhân vật ẩn nên đêm không có quầng sáng quanh người -> chỉ tối một nửa để vẫn nhìn rõ bàn cờ
		_ambient = _ambient.lerp(Color.WHITE, THU_THANH_BRIGHTEN)
	if flash > 0.0:   ## chớp: cả cảnh loé sáng (cùng lúc trên mọi máy — lịch theo giờ server)
		_ambient = _ambient.lerp(Color(0.97, 0.98, 1.0), flash * 0.85)
	_ambient.a = 1.0
	_particles.flash = flash
	audio.update(delta, 1.0 if storm else (0.5 if w == WorldClock.Weather.MUA_NHO else 0.0), storm)
	var dark := WorldClock.darkness(m)
	_particles.visible = not indoor
	_particles.set_kind(w, dark, _ambient)
	fog.target = 1.0 if w == WorldClock.Weather.SUONG_MU else 0.0
	var puddle_target := 1.0 if storm else 0.0
	puddles.update_state(delta, puddle_target, flash, _ambient)
	var snow_target := 1.0 if w == WorldClock.Weather.DONG else 0.0
	snow.update_state(delta, snow_target, _ambient)
	var leaf_target := 1.0 if w == WorldClock.Weather.THU else 0.0
	autumn_leaves.update_state(delta, leaf_target, _ambient)
	_apply_light(_collect_lights(dark))

func _apply_light(n: int) -> void:
	var white := _ambient.r > 0.995 and _ambient.g > 0.995 and _ambient.b > 0.995
	_overlay.visible = not white
	if not _overlay.visible:
		return
	_mat.set_shader_parameter("ambient", _ambient)
	_mat.set_shader_parameter("rect_size", _overlay.size)
	_mat.set_shader_parameter("light_count", n)
	_mat.set_shader_parameter("lights", _lights)
	_mat.set_shader_parameter("light_colors", _light_colors)

func _should_suspend() -> bool:
	return PubgManager.is_active   ## PUBG có thời tiết riêng theo bo. Sơn Trang dùng chung thời tiết thế giới.

## Thông báo khi tới giờ (mọi người cùng lúc vì cùng WorldClock). Lần đầu vào map chỉ báo buổi + hiệu ứng hiện tại.
func _announce(ph: int, w: int) -> void:
	var msg := ""
	if _phase < 0:
		msg = "%s · %s" % [WorldClock.phase_name(ph), WorldClock.weather_name(w)]
	elif w != _weather:
		match w:
			WorldClock.Weather.XUAN: msg = "Xuân về, hoa đào bay khắp chốn."
			WorldClock.Weather.HA: msg = "Hạ đến, nắng vàng rực rỡ."
			WorldClock.Weather.THU: msg = "Thu sang, lá phong rơi đầy trời."
			WorldClock.Weather.DONG: msg = "Đông tới, tuyết bắt đầu rơi."
			WorldClock.Weather.SUONG_MU: msg = "Sương mù dày đặc phủ khắp nơi..."
			WorldClock.Weather.MUA_NHO: msg = "Trời đổ mưa lất phất."
			WorldClock.Weather.MUA_SAM: msg = "Mây đen kéo đến, mưa sấm chớp ầm ầm!"
			WorldClock.Weather.TROI_QUANG: msg = "Trời quang mây tạnh."
	elif ph != _phase:
		match ph:
			WorldClock.Phase.DAWN: msg = "Trời đang sáng dần."
			WorldClock.Phase.DAY: msg = "Trời đã sáng."
			WorldClock.Phase.AFTERNOON: msg = "Trời đã về chiều."
			WorldClock.Phase.NIGHT: msg = "Màn đêm buông xuống."
	if msg == "":
		return
	var p := get_tree().get_first_node_in_group("player")
	if p != null and p.has_method("_notice"):
		p._notice(msg)

## ---------- nguồn sáng ----------

func _collect_lights(dark: float) -> int:
	var n := 0
	var strength := clampf(dark * 1.6, 0.0, 1.0)
	if strength <= 0.01:
		return 0
	var vp := get_viewport()
	var ct := vp.get_canvas_transform()
	var zoom := ct.get_scale().x
	var rect := Rect2(Vector2.ZERO, _overlay.size).grow(PLAYER_LIGHT_PX * zoom)
	var w3d := World3DView.current if World3DView.is_active() else null
	for g in ["player", "other_players"]:
		for p in get_tree().get_nodes_in_group(g):
			if n >= MAX_LIGHTS or not (p is Node2D) or not p.is_visible_in_tree():
				continue
			var feet := VltkMath.ground_of(p)
			var sp := w3d.project(feet, 40.0) if w3d != null else ct * (feet - Vector2(0, 40))
			if not rect.has_point(sp):
				continue
			_lights[n] = Vector4(sp.x, sp.y, PLAYER_LIGHT_PX * zoom, strength)
			_light_colors[n] = PLAYER_LIGHT_COLOR
			n += 1
	for f in get_tree().get_nodes_in_group("fx_light"):
		if n >= MAX_LIGHTS:
			break
		if not (f is Node2D) or not f.is_visible_in_tree():
			continue
		var pos: Vector2 = f.global_position
		var sp2 := w3d.project(pos, 30.0) if w3d != null else ct * pos
		if not rect.has_point(sp2):
			continue
		## Nguồn sáng tự đặt cỡ / màu (đống lửa Sơn Trang...): meta "light_px", "light_color".
		var r_px := float(f.get_meta("light_px", FX_LIGHT_PX))
		_lights[n] = Vector4(sp2.x, sp2.y, r_px * zoom, strength * 0.95)
		_light_colors[n] = f.get_meta("light_color") if f.has_meta("light_color") else _fx_color(f)
		n += 1
	return n

## Màu quầng sáng của chiêu = màu trung bình ảnh của nó, đẩy lên sáng nhất (ảnh cộng sáng nền đen vẫn ra đúng sắc).
func _fx_color(f: Node) -> Color:
	var tex: Texture2D = null
	for c in f.get_children():
		if c is Sprite2D and c.texture != null:
			tex = c.texture
			break
		if c is AnimatedSprite2D and c.sprite_frames != null:
			tex = c.sprite_frames.get_frame_texture(c.animation, c.frame)
			break
	if tex == null:
		return Color(1.0, 0.85, 0.6)
	var rid := tex.get_rid()
	if _light_cols.has(rid):
		return _light_cols[rid]
	var c := World3DView._avg_color(tex)
	var mx := maxf(c.r, maxf(c.g, c.b))
	c = Color(1.0, 0.85, 0.6) if mx < 0.02 else Color(c.r / mx, c.g / mx, c.b / mx)
	c = c.lerp(Color.WHITE, 0.25)   ## giữ sắc nhưng đủ sáng để soi rõ chỗ chiêu
	_light_cols[rid] = c
	return c
