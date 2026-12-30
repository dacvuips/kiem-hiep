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
const MAX_SPOTS_3D := 16
const PLAYER_LIGHT_PX := 400.0     ## bán kính vòng tròn sáng quanh người chơi (px bản đồ, zoom 1)
const FX_LIGHT_PX := 150.0         ## quanh viên đạn / hiệu ứng chiêu
const PLAYER_LIGHT_COLOR := Color(1.0, 0.95, 0.86)
const THU_THANH_BRIGHTEN := 0.5
const SHADER := preload("res://systems/world_env/world_light.gdshader")
const SHADER_3D := preload("res://systems/world_env/world_light_3d.gdshader")
const PuddleFieldScript := preload("res://systems/world_env/puddle_field.gd")
const SnowFieldScript := preload("res://systems/world_env/snow_field.gd")
const AutumnLeafFieldScript := preload("res://systems/world_env/autumn_leaf_field.gd")
const HouseLightFieldScript := preload("res://systems/world_env/house_light_field.gd")

## Nhuộm thêm theo mùa (nhân với màu trời).
const WEATHER_TINT := {
	WorldClock.Weather.XUAN: Color(1.0, 0.97, 0.98),
	WorldClock.Weather.HA: Color(1.0, 0.98, 0.90),
	WorldClock.Weather.THU: Color(1.0, 0.92, 0.80),
	WorldClock.Weather.DONG: Color(0.95, 0.97, 1.0),
	WorldClock.Weather.SUONG_MU: Color(0.90, 0.92, 0.95),
	WorldClock.Weather.MUA_NHO: Color(0.84, 0.87, 0.93),
	WorldClock.Weather.MUA_SAM: Color(0.60, 0.64, 0.76),
	WorldClock.Weather.TROI_QUANG: Color.WHITE,
}

static var current: WorldAmbience

var _overlay: ColorRect
var _mat: ShaderMaterial
var _mesh_3d: MeshInstance3D
var _mat_3d: ShaderMaterial
var _season_particles: SeasonParticles
var _drizzle_particles: SeasonParticles   ## mưa nhỏ chạy song song khi bật cùng Mưa sấm chớp
var _particles: SeasonParticles           ## hạt thời tiết chính (mưa nhỏ hoặc mưa sấm + tia sét)
var _layer: CanvasLayer                   ## lớp riêng khi cảnh không có CanvasLayer "UI" (màn test)
var fog: FogField
var puddles: PuddleFieldScript
var snow: SnowFieldScript
var autumn_leaves: AutumnLeafFieldScript
var house_lights: HouseLightFieldScript
var audio: WeatherAudio
var _ambient := Color(1, 1, 1)
var _tint := Color(1, 1, 1)
var _first := true
var _phase := -1
var _season := -1
var _wmask := -1
var _check_t := 0.0
var _suspended := false
var _light_cols := {}             ## texture rid -> màu quầng sáng
var _lights := PackedVector4Array()
var _light_colors := PackedColorArray()
var _spot_pos := PackedVector4Array()
var _spot_dir := PackedVector4Array()

func _ready() -> void:
	current = self
	name = "WorldAmbience"
	process_priority = 10   ## chạy sau World3DView._process() để Camera3D luôn khớp khung hình hiện tại
	_overlay = ColorRect.new()
	_overlay.name = "WorldLight"
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_overlay.material = _mat
	_overlay.visible = false
	_season_particles = SeasonParticles.new()
	_season_particles.name = "SeasonParticles"
	_drizzle_particles = SeasonParticles.new()
	_drizzle_particles.name = "DrizzleParticles"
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
	house_lights = HouseLightFieldScript.new()
	add_child(house_lights)
	audio = WeatherAudio.new()
	audio.name = "WeatherAudio"
	add_child(audio)
	_lights.resize(MAX_LIGHTS)
	_light_colors.resize(MAX_LIGHTS)
	_spot_pos.resize(MAX_SPOTS_3D)
	_spot_dir.resize(MAX_SPOTS_3D)
	_attach.call_deferred()

func _exit_tree() -> void:
	if current == self:
		current = null
	for n in [_overlay, _season_particles, _drizzle_particles, _particles, _mesh_3d]:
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
	ui.add_child(_season_particles)
	ui.add_child(_drizzle_particles)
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
		_season_particles.reparent(_layer, false)
		_drizzle_particles.reparent(_layer, false)
		_particles.reparent(_layer, false)
		ui = _layer
	var idx := 0
	if ui.get_child_count() > 0 and ui.get_child(0) is SubViewportContainer and ui.get_child(0) != _overlay:
		idx = 1   ## World3DView đứng đầu
	if _overlay.get_index() != idx:
		ui.move_child(_overlay, idx)
	if _season_particles.get_index() != idx + 1:
		ui.move_child(_season_particles, idx + 1)
	if _drizzle_particles.get_index() != idx + 2:
		ui.move_child(_drizzle_particles, idx + 2)
	if _particles.get_index() != idx + 3:
		ui.move_child(_particles, idx + 3)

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
		if _mesh_3d != null and is_instance_valid(_mesh_3d):
			_mesh_3d.visible = false
		_season_particles.visible = false
		_drizzle_particles.visible = false
		_particles.visible = false
		fog.target = 0.0
		puddles.update_state(delta, 0.0, 0.0, Color.WHITE, 0.0)
		snow.update_state(delta, 0.0, Color.WHITE)
		autumn_leaves.update_state(delta, 0.0, Color.WHITE)
		house_lights.update_state(delta, 0.0, true)
		audio.update(delta, 0.0, false)
		return
	## TRONG ĐỘNG / TRONG NHÀ (MapIndoor, theo cờ IsInDoor gốc): không mưa / tuyết / sương / hạt mùa, ánh sáng ngày đêm
	## vẫn như ngoài trời.
	var indoor := MapIndoor.kind() != ""
	var m := WorldClock.minute()
	var ph := WorldClock.phase(m)
	var s := WorldClock.season()
	var wmask := 0 if indoor else WorldClock.weather_mask()
	if ph != _phase or s != _season or wmask != _wmask:
		_announce(ph, s, wmask, indoor)
		_phase = ph
		_season = s
		_wmask = wmask
	var has_fog := (wmask & WorldClock.FLAG_SUONG_MU) != 0
	var has_rain := (wmask & WorldClock.FLAG_MUA_NHO) != 0
	var has_storm := (wmask & WorldClock.FLAG_MUA_SAM) != 0
	var sky_tint := Color.WHITE
	if has_fog:
		sky_tint *= WEATHER_TINT[WorldClock.Weather.SUONG_MU]
	if has_storm:
		sky_tint *= WEATHER_TINT[WorldClock.Weather.MUA_SAM]
	elif has_rain:
		sky_tint *= WEATHER_TINT[WorldClock.Weather.MUA_NHO]
	var k := 1.0 if _first else clampf(delta * 0.8, 0.0, 1.0)   ## đổi mùa/thời tiết: nhuộm trượt dần
	var target_tint: Color = (Color.WHITE if indoor else WEATHER_TINT.get(s, Color.WHITE)) * sky_tint
	_tint = _tint.lerp(target_tint, k)
	_first = false
	_ambient = WorldClock.ambient_color(m) * _tint
	var flash := WorldClock.lightning() if has_storm else 0.0
	if GameManager.field_map is Dictionary and GameManager.field_map.get("thu_thanh_mode", false):
		## Thủ Thành: nhân vật ẩn nên đêm không có quầng sáng quanh người -> chỉ tối một nửa để vẫn nhìn rõ bàn cờ
		_ambient = _ambient.lerp(Color.WHITE, THU_THANH_BRIGHTEN)
	if flash > 0.0:   ## chớp: cả cảnh loé sáng (cùng lúc trên mọi máy — lịch theo giờ server)
		_ambient = _ambient.lerp(Color(0.97, 0.98, 1.0), flash * 0.85)
	_ambient.a = 1.0
	_particles.flash = flash
	audio.update(delta, 1.0 if has_storm else (0.5 if has_rain else 0.0), has_storm)
	var dark := WorldClock.darkness(m)
	_season_particles.visible = not indoor
	_season_particles.set_kind(WorldClock.Weather.TROI_QUANG if indoor else s, dark, _ambient)
	## Chạy song song cả Mưa nhỏ lẫn Mưa sấm chớp khi bật cùng lúc
	var main_rain := WorldClock.Weather.MUA_SAM if has_storm else (WorldClock.Weather.MUA_NHO if has_rain else WorldClock.Weather.TROI_QUANG)
	var extra_drizzle := WorldClock.Weather.MUA_NHO if (has_storm and has_rain) else WorldClock.Weather.TROI_QUANG
	_drizzle_particles.visible = not indoor
	_drizzle_particles.set_kind(extra_drizzle, dark, _ambient)
	_particles.visible = not indoor
	_particles.set_kind(main_rain, dark, _ambient)
	fog.target = 1.0 if has_fog else 0.0
	var puddle_target := 1.0 if has_storm else 0.0
	var drip_target := 1.0 if has_storm else (0.55 if has_rain else 0.0)
	puddles.update_state(delta, puddle_target, flash, _ambient, drip_target)
	var snow_target := 1.0 if (not indoor and s == WorldClock.Weather.DONG) else 0.0
	snow.update_state(delta, snow_target, _ambient)
	var leaf_target := 1.0 if (not indoor and s == WorldClock.Weather.THU) else 0.0
	autumn_leaves.update_state(delta, leaf_target, _ambient)
	house_lights.update_state(delta, dark, indoor)
	_apply_light(_collect_lights(dark))

func _ensure_3d_light(cam: Camera3D) -> void:
	if _mesh_3d != null and is_instance_valid(_mesh_3d):
		if _mesh_3d.get_parent() != cam:
			_mesh_3d.reparent(cam, false)
		return
	_mat_3d = ShaderMaterial.new()
	_mat_3d.shader = SHADER_3D
	_mat_3d.render_priority = 3   ## sau đất / tuyết (1), trước tên / thanh máu Label3D (9..10)
	var qm := QuadMesh.new()
	qm.size = Vector2(2.0, 2.0)
	_mesh_3d = MeshInstance3D.new()
	_mesh_3d.name = "WorldLight3D"
	_mesh_3d.mesh = qm
	_mesh_3d.material_override = _mat_3d
	_mesh_3d.extra_cull_margin = 16384.0
	_mesh_3d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh_3d.visible = false
	cam.add_child(_mesh_3d)

func _apply_light(n: int) -> void:
	var white := _ambient.r > 0.995 and _ambient.g > 0.995 and _ambient.b > 0.995
	if white:
		_overlay.visible = false
		if _mesh_3d != null and is_instance_valid(_mesh_3d):
			_mesh_3d.visible = false
		return
	var w3d := World3DView.current if World3DView.is_active() else null
	var use_3d := w3d != null and w3d._cam != null and _overlay.size.y > 0.0
	if use_3d:
		_overlay.visible = false
		_ensure_3d_light(w3d._cam)
		_mesh_3d.visible = true
		_mat_3d.set_shader_parameter("ambient", _ambient)
		_mat_3d.set_shader_parameter("light_count", n)
		_mat_3d.set_shader_parameter("lights", _lights)
		_mat_3d.set_shader_parameter("light_colors", _light_colors)
		var sc := 0
		if house_lights != null:
			for sp in house_lights.get_spot_lights_3d():
				if sc >= MAX_SPOTS_3D:
					break
				_spot_pos[sc] = sp["pos"] as Vector4
				_spot_dir[sc] = sp["dir"] as Vector4
				sc += 1
		_mat_3d.set_shader_parameter("spot_count", sc)
		_mat_3d.set_shader_parameter("spot_pos", _spot_pos)
		_mat_3d.set_shader_parameter("spot_dir", _spot_dir)
		return
	if _mesh_3d != null and is_instance_valid(_mesh_3d):
		_mesh_3d.visible = false
	_overlay.visible = true
	_mat.set_shader_parameter("ambient", _ambient)
	_mat.set_shader_parameter("rect_size", _overlay.size)
	_mat.set_shader_parameter("light_count", n)
	_mat.set_shader_parameter("lights", _lights)
	_mat.set_shader_parameter("light_colors", _light_colors)

func _should_suspend() -> bool:
	return PubgManager.is_active   ## PUBG có thời tiết riêng theo bo. Sơn Trang dùng chung thời tiết thế giới.

## Thông báo khi tới giờ (mọi người cùng lúc vì cùng WorldClock). Lần đầu vào map chỉ báo buổi + mùa + thời tiết hiện tại.
func _announce(ph: int, s: int, wmask: int, indoor: bool = false) -> void:
	var msg := ""
	if _phase < 0:
		msg = "%s · %s" % [WorldClock.phase_name(ph), WorldClock.weather_mask_name(0) if indoor else WorldClock.combo_name(s, wmask)]
	elif wmask != _wmask:
		if wmask == 0:
			msg = "Trời quang mây tạnh."
		elif wmask == WorldClock.FLAG_SUONG_MU:
			msg = "Sương mù dày đặc phủ khắp nơi..."
		elif wmask == WorldClock.FLAG_MUA_NHO:
			msg = "Trời đổ mưa lất phất."
		elif wmask == WorldClock.FLAG_MUA_SAM:
			msg = "Mây đen kéo đến, mưa sấm chớp ầm ầm!"
		else:
			msg = "Thời tiết chuyển sang: %s." % WorldClock.weather_mask_name(wmask)
	elif not indoor and s != _season:
		match s:
			WorldClock.Weather.XUAN: msg = "Xuân về, hoa đào bay khắp chốn."
			WorldClock.Weather.HA: msg = "Hạ đến, nắng vàng rực rỡ."
			WorldClock.Weather.THU: msg = "Thu sang, lá phong rơi đầy trời."
			WorldClock.Weather.DONG: msg = "Đông tới, tuyết bắt đầu rơi."
	elif ph != _phase:
		match ph:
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
	var w3d := World3DView.current if World3DView.is_active() else null
	var use_3d := w3d != null and w3d._cam != null and _overlay.size.y > 0.0
	var focus3 := Vector2.ZERO
	if use_3d:
		var me := get_tree().get_first_node_in_group("player") as Node2D
		if me != null:
			var f3 := World3DView.to3d(VltkMath.ground_of(me))
			focus3 = Vector2(f3.x, f3.z)
		else:
			var co: Vector3 = w3d._cam.global_position
			focus3 = Vector2(co.x, co.z)
	var rect := Rect2(Vector2.ZERO, _overlay.size).grow(PLAYER_LIGHT_PX * zoom)
	for g in ["player", "other_players"]:
		for p in get_tree().get_nodes_in_group(g):
			if n >= MAX_LIGHTS or not (p is Node2D) or not p.is_visible_in_tree():
				continue
			var feet := VltkMath.ground_of(p)
			if use_3d:
				var p3 := World3DView.to3d(feet)
				var g2 := Vector2(p3.x, p3.z)
				if g2.distance_squared_to(focus3) > 900.0:   ## > 30m trên mặt đất
					continue
				_lights[n] = Vector4(g2.x, g2.y, PLAYER_LIGHT_PX * World3DView.PX, strength)
			else:
				var sp := ct * feet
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
		## Nguồn sáng tự đặt cỡ / màu (đống lửa Sơn Trang...): meta "light_px", "light_color".
		var r_px := float(f.get_meta("light_px", FX_LIGHT_PX))
		if use_3d:
			var f3 := World3DView.to3d(pos)
			var g2 := Vector2(f3.x, f3.z)
			if g2.distance_squared_to(focus3) > 900.0:
				continue
			_lights[n] = Vector4(g2.x, g2.y, r_px * World3DView.PX, strength * 0.95)
		else:
			var sp2 := ct * pos
			if not rect.has_point(sp2):
				continue
			_lights[n] = Vector4(sp2.x, sp2.y, r_px * zoom, strength * 0.95)
		_light_colors[n] = f.get_meta("light_color") if f.has_meta("light_color") else _fx_color(f)
		n += 1
	## Ánh đèn nhà chế độ 2D (3D dùng nón chiếu định hướng spot_pos/spot_dir để không rọi từ trên trời xuống mái!)
	if not use_3d and house_lights != null and n < MAX_LIGHTS:
		for hl in house_lights.get_world_lights(false):
			if n >= MAX_LIGHTS:
				break
			var r_px_h := float(hl["r_px"])
			var st_h := float(hl["strength"])
			var hsp := ct * (hl["pos2"] as Vector2)
			if not rect.has_point(hsp):
				continue
			_lights[n] = Vector4(hsp.x, hsp.y, r_px_h * zoom, st_h)
			_light_colors[n] = hl["color"] as Color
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
