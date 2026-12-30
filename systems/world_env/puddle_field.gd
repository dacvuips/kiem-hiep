extends Node
class_name PuddleField
## VŨNG NƯỚC DƯỚI NỀN (WorldAmbience): khi trời Mưa sấm chớp (MUA_SAM), các vũng nước
## đọng nhanh trên mặt đất và tan dần khi tạnh mưa (Mưa nhỏ không đọng vũng nước).
## - Gắn vào `map.ground_root` (trên `_g_flat`, dưới `objects_root`) -> nhân vật / quái / cây cối luôn đứng TRÊN vũng nước.
## - Rải theo lưới toạ độ thế giới quanh camera (hash theo ô `(cx, cy)` -> chạy đi quay lại vẫn đúng vị trí cũ)
##   và lọc các ô bị chặn (`map.is_blocked`) để không đọng trên tường / vật cản.
## - Mặt gương phản chiếu: người chơi, người chơi khác, quái, NPC đi qua vũng nước sẽ hiện bóng lật ngược rung rinh
##   như soi gương trên mặt nước, cùng loé sáng phản chiếu tia chớp (`flash`) và gợn sóng khi dẫm / mưa rơi trúng.
## - Hỗ trợ cả 2D (1 Node2D vẽ bằng `_draw`) và 3D (`World3DView`: Sprite3D nằm ngang sát mặt đất).

const CELL_X := 210.0              ## bước lưới ngang (px bản đồ)
const CELL_Y := 108.0              ## bước lưới dọc (isometric 2:1)
const MARGIN := 340.0              ## phủ rộng hơn khung nhìn
const TEX_SIZE := 96               ## texture vuông 96x96 (2D nén Y còn 0.5, 3D giữ 1:1)
const VARIANT_COUNT := 5
const FADE_IN_SEC := 1.6           ## đọng nước nhanh khi bắt đầu mưa
const FADE_OUT_SEC := 5.0          ## rút nước dần khi tạnh mưa
const MAX_RIPPLES := 48
const MAX_REFLECTIONS := 32        ## tối đa số người/quái phản chiếu cùng lúc để giữ 60 FPS
const MAX_DRIPS := 180             ## tối đa số giọt nước rơi từ tán cây / mái nhà cùng lúc
const MAX_STREAMS := 520           ## tối đa số cụm rèm nước chảy liên tục (mỗi cụm 3D gồm 2 sợi nước mảnh)
const DRIP_SCAN_SEC := 0.45        ## chu kỳ quét lại tán cây / mái nhà quanh camera
const DRIP_SPLASH_LIFE := 0.34
const DRIP_HANG_SEC := 0.16        ## giọt nước đọng ở mép lá / mái trước khi tách rơi xuống
const RIPPLE_LIFE := 0.75
const STEP_COOLDOWN := 0.20        ## nhịp tạo gợn sóng khi nhân vật/quái chạy trong vũng nước
const REFL_SHADER_3D := preload("res://systems/world_env/puddle_refl_3d.gdshader")
const STREAM_SHADER_3D := preload("res://systems/world_env/rain_stream_3d.gdshader")
const SPLASH_SHADER_3D := preload("res://systems/world_env/rain_splash_3d.gdshader")

var target := 0.0                  ## 0.0 = khô, 1.0 = mưa sấm chớp (đọng vũng nước)
var amount := 0.0                  ## độ đọng vũng nước hiện tại 0..1
var drip_target := 0.0             ## 0.0 = tạnh, 0.55 = mưa nhỏ, 1.0 = mưa sấm chớp (dòng chảy mái/cây)
var drip_amount := 0.0             ## cường độ dòng chảy hiện tại 0..1
var flash := 0.0                   ## độ loé chớp 0..1 (WorldAmbience truyền)
var ambient := Color.WHITE         ## màu ánh sáng trời hiện tại

var _texs: Array[ImageTexture] = []
var _ring_tex: ImageTexture = null
var _drip_tex: ImageTexture = null
var _layer2d: Node2D = null
var _drip_layer2d: Node2D = null
var _puddles: Array = []           ## [{cx, cy, pos, variant, scale, rot, flip, threshold, rain_cd}]
var _ripples: Array = []           ## [{pos, age, max_r, strength}]
var _reflections: Array = []       ## [{feet, alpha, puddle_idx, parts}]
var _puddle_refls := {}            ## puddle_idx -> Array[rf]
var _clip_sprites2d: Array[Sprite2D] = []
var _drip_sources: Array = []      ## [{x0, x1, top_y, bot_y}] tán cây / mái nhà quanh camera
var _streams_2d: Array = []        ## [{x, top_y, ground_y, phase, speed, is_roof}] dòng nước cố định 2D
var _streams_3d: Array = []        ## [{pos, h, w, phase, speed, style}] dòng nước cố định 3D
var _eave_cache := {}              ## instance_id -> Array[Dictionary] điểm mép mái/tán cây trích từ lưới 3D thật
static var _tex_drip_cache := {}   ## "rid_istree" -> Array[[u_off, h_frac]] viền lá/mái thật (bỏ vùng trong suốt)
var _drips: Array = []             ## [{x, y, ground_y, vy}]
var _drip_splashes: Array = []     ## [{pos, age}]
var _drip_scan_t := 0.0
var _last_stream_yaw := 0.0
var _drip_spawn_acc := 0.0
var _sprites3d: Array[Sprite3D] = []
var _ripple3d: Array[Sprite3D] = []
var _refl3d: Array[MeshInstance3D] = []
var _refl_quad: QuadMesh = null
var _drip3d: Array[Sprite3D] = []
var _stream_mm3d: MultiMeshInstance3D = null
var _stream_mat3d: ShaderMaterial = null
var _splash_mm3d: MultiMeshInstance3D = null
var _splash_mat3d: ShaderMaterial = null
var _w3d: World3DView = null
var _rng := RandomNumberGenerator.new()
var _t := 0.0
var _prev_actors := {}             ## instance_id -> [pos, cooldown]
var _last_grid := Vector4i(0, 0, -1, -1)

class _PuddleCanvas2D extends Node2D:
	var owner_field: PuddleField
	func _draw() -> void:
		if owner_field != null:
			owner_field._draw_2d(self)

class _DripCanvas2D extends Node2D:
	var owner_field: PuddleField
	func _draw() -> void:
		if owner_field != null:
			owner_field._draw_drips_2d(self)

class _ReflClipCanvas2D extends Node2D:
	var owner_field: PuddleField
	var parent_sprite: Sprite2D
	var puddle_idx := -1
	func _draw() -> void:
		if owner_field != null and parent_sprite != null:
			owner_field._draw_clipped_puddle_2d(self, parent_sprite, puddle_idx)

func _ready() -> void:
	name = "PuddleField"
	_rng.randomize()

func update_state(delta: float, want_target: float, p_flash: float, p_ambient: Color, want_drip: float = -1.0) -> void:
	target = clampf(want_target, 0.0, 1.0)
	drip_target = clampf(want_target if want_drip < 0.0 else want_drip, 0.0, 1.0)
	flash = clampf(p_flash, 0.0, 1.0)
	ambient = p_ambient
	var rate := (1.0 / FADE_IN_SEC) if target > amount else (1.0 / FADE_OUT_SEC)
	amount = move_toward(amount, target, delta * rate)
	var drate := (1.0 / 1.8) if drip_target > drip_amount else (1.0 / 4.2)
	drip_amount = move_toward(drip_amount, drip_target, delta * drate)

	var map := _map()
	if (amount <= 0.001 and drip_amount <= 0.001) or map == null:
		if _layer2d != null or _drip_layer2d != null or not _sprites3d.is_empty() or not _refl3d.is_empty() or not _drip3d.is_empty() or _stream_mm3d != null:
			_clear_visuals()
		_ripples.clear()
		_reflections.clear()
		_drip_sources.clear()
		_streams_2d.clear()
		_streams_3d.clear()
		_drips.clear()
		_drip_splashes.clear()
		_prev_actors.clear()
		return

	_t += delta
	_ensure_textures()
	var three := World3DView.is_active()
	_ensure_layer2d(map, not three)
	_sync_3d(three)

	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return
	var zoom := maxf(cam.zoom.x, 0.05)
	var view := get_viewport().get_visible_rect().size / zoom
	var center := cam.get_screen_center_position()
	if amount > 0.001:
		_rebuild_grid_if_needed(map, center, view)
		_step_rain_ripples(delta)
		_step_actor_interactions(delta)
		_step_ripples(delta)
	else:
		_puddles.clear()
		_reflections.clear()
		_puddle_refls.clear()
		_ripples.clear()
		_last_grid = Vector4i(0, 0, -1, -1)
	_step_canopy_drips(delta, map, center, view, three)

	if three:
		_hide_clip_sprites_2d()
		_update_3d_visuals()
	else:
		if amount > 0.001:
			_sync_clip_sprites_2d()
		else:
			_hide_clip_sprites_2d()
		if is_instance_valid(_layer2d):
			_layer2d.queue_redraw()
		if is_instance_valid(_drip_layer2d):
			_drip_layer2d.queue_redraw()

func _map() -> VltkMap:
	var w := VltkWorld.current
	if w == null or not is_instance_valid(w) or w.map == null or not is_instance_valid(w.map):
		return null
	return w.map

func _ensure_layer2d(map: VltkMap, show_2d: bool) -> void:
	if _layer2d == null or not is_instance_valid(_layer2d) or _layer2d.get_parent() != map.ground_root:
		if _layer2d != null and is_instance_valid(_layer2d):
			_layer2d.queue_free()
		var c := _PuddleCanvas2D.new()
		c.name = "PuddleLayer"
		c.owner_field = self
		c.z_index = 2
		map.ground_root.add_child(c)
		_layer2d = c
	_layer2d.visible = show_2d
	var drip_parent := map.above_root if map.above_root != null else map.objects_root
	if _drip_layer2d == null or not is_instance_valid(_drip_layer2d) or _drip_layer2d.get_parent() != drip_parent:
		if _drip_layer2d != null and is_instance_valid(_drip_layer2d):
			_drip_layer2d.queue_free()
		var dc := _DripCanvas2D.new()
		dc.name = "CanopyDripLayer"
		dc.owner_field = self
		dc.z_index = 5
		drip_parent.add_child(dc)
		_drip_layer2d = dc
	_drip_layer2d.visible = show_2d

func _rebuild_grid_if_needed(map: VltkMap, center: Vector2, view: Vector2) -> void:
	var half := view * 0.5 + Vector2(MARGIN, MARGIN)
	var x0 := floori((center.x - half.x) / CELL_X)
	var x1 := floori((center.x + half.x) / CELL_X)
	var y0 := floori((center.y - half.y) / CELL_Y)
	var y1 := floori((center.y + half.y) / CELL_Y)
	var g := Vector4i(x0, y0, x1, y1)
	if g == _last_grid and not _puddles.is_empty():
		return
	_last_grid = g
	_puddles.clear()
	for cy in range(y0, y1 + 1):
		for cx in range(x0, x1 + 1):
			var h := hash(Vector2i(cx, cy))
			var r := RandomNumberGenerator.new()
			r.seed = h
			## ~56% ô có vũng nước khi mưa sấm chớp; threshold thấp (<0.22) thì hiện cả khi mưa nhỏ
			var threshold := r.randf()
			if threshold > 0.56:
				continue
			var pos := Vector2(
				(float(cx) + 0.5 + r.randf_range(-0.34, 0.34)) * CELL_X,
				(float(cy) + 0.5 + r.randf_range(-0.34, 0.34)) * CELL_Y
			)
			if map.is_blocked(pos):
				continue
			## Cỡ vũng nước không đều nhau: pha trộn vũng nhỏ, vừa và lớn (lớn hơn trước một chút)
			var size_roll := r.randf()
			var puddle_scale := r.randf_range(0.75, 1.15) if size_roll < 0.35 else (
				r.randf_range(1.25, 1.85) if size_roll < 0.78 else r.randf_range(1.95, 2.55)
			)
			_puddles.append({
				"cx": cx,
				"cy": cy,
				"pos": pos,
				"variant": r.randi() % VARIANT_COUNT,
				"scale": puddle_scale,
				"rot": r.randf_range(-0.16, 0.16),
				"flip": r.randf() < 0.5,
				"threshold": threshold,
				"rain_cd": r.randf_range(0.08, 1.3),
			})

func _puddle_alpha(p: Dictionary) -> float:
	## Vũng nước có threshold thấp xuất hiện sớm (cả mưa nhỏ); vũng nhiều hơn hiện nhanh khi amount tăng.
	var th := float(p["threshold"])
	return clampf((amount * 0.64 - th) / 0.14, 0.0, 1.0)

func _step_rain_ripples(delta: float) -> void:
	if target <= 0.05:
		return
	var rate := 1.2 if target >= 0.8 else 0.55
	for p in _puddles:
		var a := _puddle_alpha(p)
		if a <= 0.15:
			continue
		p["rain_cd"] = float(p["rain_cd"]) - delta * rate
		if float(p["rain_cd"]) <= 0.0:
			p["rain_cd"] = _rng.randf_range(0.45, 1.65)
			var sc := float(p["scale"])
			var off := Vector2(_rng.randf_range(-28.0, 28.0) * sc, _rng.randf_range(-12.0, 12.0) * sc)
			_spawn_ripple((p["pos"] as Vector2) + off, _rng.randf_range(12.0, 24.0) * sc, 0.55 * a)

func _step_actor_interactions(delta: float) -> void:
	_reflections.clear()
	_puddle_refls.clear()
	if _puddles.is_empty():
		return
	var seen := {}
	for g in ["player", "other_players", "enemies", "monster", "npc_actor"]:
		for n in get_tree().get_nodes_in_group(g):
			if not (n is Node2D) or not n.is_visible_in_tree():
				continue
			var id := n.get_instance_id()
			if seen.has(id):
				continue
			seen[id] = true
			var pos := VltkMath.ground_of(n)
			var hit := _best_puddle_at(pos)
			var refl_a := float(hit[1])
			var pidx := int(hit[0])
			if refl_a > 0.02 and pidx >= 0 and _reflections.size() < MAX_REFLECTIONS:
				var parts := _collect_actor_parts(n)
				if not parts.is_empty():
					var rf := {
						"feet": pos,
						"alpha": refl_a,
						"puddle_idx": pidx,
						"parts": parts,
					}
					_reflections.append(rf)
					if not _puddle_refls.has(pidx):
						_puddle_refls[pidx] = []
					(_puddle_refls[pidx] as Array).append(rf)
			var prev_data = _prev_actors.get(id, [pos, 0.0])
			var prev_pos := prev_data[0] as Vector2
			var cd := maxf(0.0, float(prev_data[1]) - delta)
			var moved := pos.distance_to(prev_pos)
			if cd <= 0.0 and moved > 3.0 and moved < 400.0 and refl_a > 0.15:
				_spawn_ripple(pos, 32.0, 0.90)
				cd = STEP_COOLDOWN
			_prev_actors[id] = [pos, cd]
	for f in get_tree().get_nodes_in_group("fx_light"):
		if not (f is Node2D) or not f.is_visible_in_tree():
			continue
		var id2 := f.get_instance_id()
		seen[id2] = true
		var pos2 := (f as Node2D).global_position
		var prev_d2 = _prev_actors.get(id2, [pos2, 0.0])
		var cd2 := maxf(0.0, float(prev_d2[1]) - delta)
		if cd2 <= 0.0 and pos2.distance_to(prev_d2[0] as Vector2) > 5.0 and _reflection_alpha_at(pos2) > 0.15:
			_spawn_ripple(pos2, 36.0, 0.85)
			cd2 = STEP_COOLDOWN
		_prev_actors[id2] = [pos2, cd2]
	for id in _prev_actors.keys():
		if not seen.has(id):
			_prev_actors.erase(id)

## Trả về [puddle_idx, alpha] của vũng nước phù hợp nhất tại `pos`.
func _best_puddle_at(pos: Vector2) -> Array:
	var best_idx := -1
	var best_a := 0.0
	for i in _puddles.size():
		var p = _puddles[i]
		var pa := _puddle_alpha(p)
		if pa <= 0.15:
			continue
		var d := pos - (p["pos"] as Vector2)
		var sc := _effective_scale(p, pa)
		var r := 46.0 * sc
		var norm2 := (d.x * d.x) / (r * r) + (d.y * d.y) / (r * r * 0.25)
		if norm2 <= 1.25:
			var edge := clampf((1.25 - norm2) * 2.2, 0.0, 1.0)
			var a := pa * edge
			if a > best_a:
				best_a = a
				best_idx = i
	return [best_idx, best_a]

## Hệ số mờ phản chiếu (0 = ngoài vũng, 1 = giữa vũng nước).
func _reflection_alpha_at(pos: Vector2) -> float:
	return float(_best_puddle_at(pos)[1])

## Thu thập các lớp Sprite2D đang hiển thị của người chơi / quái / NPC để vẽ bóng phản chiếu.
func _collect_actor_parts(n: Node2D) -> Array:
	var parts: Array = []
	var av: Variant = n.get("avatar") if "avatar" in n else null
	if av is CharacterAvatar:
		var body := (av as CharacterAvatar)._body
		if body != null and is_instance_valid(body):
			for c in body.get_children():
				if c is Sprite2D:
					_append_part(parts, c as Sprite2D)
		return parts
	for c in n.get_children():
		if c is MonsterSprite:
			var ms := c as MonsterSprite
			if ms._sprite != null and is_instance_valid(ms._sprite):
				_append_part(parts, ms._sprite)
			return parts
	for c in n.get_children():
		if c is Sprite2D:
			_append_part(parts, c as Sprite2D)
		elif c is AnimatedSprite2D:
			var anim := c as AnimatedSprite2D
			if anim.visible and anim.sprite_frames != null and anim.sprite_frames.has_animation(anim.animation):
				var tex := anim.sprite_frames.get_frame_texture(anim.animation, anim.frame)
				if tex != null:
					parts.append({
						"tex": tex,
						"region": Rect2(Vector2.ZERO, tex.get_size()),
						"region_enabled": false,
						"centered": anim.centered,
						"offset": anim.offset,
						"flip_h": anim.flip_h,
						"gpos": anim.global_position,
						"gscale": anim.global_scale,
					})
	return parts

func _append_part(parts: Array, s: Sprite2D) -> void:
	if not s.visible or s.texture == null:
		return
	var reg := s.region_rect if s.region_enabled else Rect2(Vector2.ZERO, s.texture.get_size())
	if reg.size.x <= 0.0 or reg.size.y <= 0.0:
		return
	parts.append({
		"tex": s.texture,
		"region": reg,
		"region_enabled": s.region_enabled,
		"centered": s.centered,
		"offset": s.offset,
		"flip_h": s.flip_h,
		"gpos": s.global_position,
		"gscale": s.global_scale,
	})

func _spawn_ripple(pos: Vector2, max_r: float, strength: float) -> void:
	if _ripples.size() >= MAX_RIPPLES:
		_ripples.pop_front()
	_ripples.append({
		"pos": pos,
		"age": 0.0,
		"max_r": max_r,
		"strength": strength,
	})

func _step_ripples(delta: float) -> void:
	var i := _ripples.size() - 1
	while i >= 0:
		var rp = _ripples[i]
		rp["age"] = float(rp["age"]) + delta
		if float(rp["age"]) >= RIPPLE_LIFE:
			_ripples.remove_at(i)
		i -= 1

func _effective_scale(p: Dictionary, pa: float) -> float:
	return float(p["scale"]) * (0.65 + 0.35 * pa)

func _water_color(alpha_mul: float) -> Color:
	## Mặt gương nước: bóng mượt theo ánh sáng trời, phản chiếu bầu trời + loé sáng mạnh khi có chớp.
	var base := Color(0.24, 0.34, 0.45, 0.56)
	var lit := Color(base.r * ambient.r, base.g * ambient.g, base.b * ambient.b, base.a)
	if flash > 0.0:
		lit = lit.lerp(Color(0.80, 0.88, 1.0, 0.76), flash * 0.78)
	lit.a *= alpha_mul
	return lit

func _reflection_color(alpha_mul: float) -> Color:
	var c := Color(0.72 * ambient.r, 0.84 * ambient.g, 0.98 * ambient.b, 0.42)
	if flash > 0.0:
		c = c.lerp(Color(0.92, 0.96, 1.0, 0.62), flash * 0.7)
	c.a *= alpha_mul
	return c

func _draw_2d(canvas: Node2D) -> void:
	if _texs.is_empty():
		return
	var half := float(TEX_SIZE) * 0.5
	for i in _puddles.size():
		if _puddle_refls.has(i):
			continue   ## vũng nước có phản chiếu được vẽ bởi Sprite2D clip để cắt gọn trong vùng nước
		var p = _puddles[i]
		var a := _puddle_alpha(p)
		if a <= 0.01:
			continue
		var tex := _texs[int(p["variant"])]
		var pos := p["pos"] as Vector2
		var sc := _effective_scale(p, a)
		var sx := -sc if bool(p["flip"]) else sc
		canvas.draw_set_transform(pos, float(p["rot"]), Vector2(sx, sc * 0.5))
		canvas.draw_texture(tex, Vector2(-half, -half), _water_color(a))
		var sheen_a := (0.14 + 0.38 * flash) * a
		var sheen := Color(0.78, 0.88, 1.0, sheen_a)
		canvas.draw_set_transform(pos, float(p["rot"]), Vector2(sx * 0.72, sc * 0.34))
		canvas.draw_texture(tex, Vector2(-half, -half), sheen)

	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	for rp in _ripples:
		var u := clampf(float(rp["age"]) / RIPPLE_LIFE, 0.0, 1.0)
		var r := lerpf(3.0, float(rp["max_r"]), 1.0 - pow(1.0 - u, 2.0))
		var ra := (1.0 - u) * float(rp["strength"]) * (0.65 + 0.35 * flash)
		var col := Color(0.78, 0.90, 1.0, ra)
		var pos := rp["pos"] as Vector2
		canvas.draw_set_transform(pos, 0.0, Vector2(1.0, 0.5))
		canvas.draw_arc(Vector2.ZERO, r, 0.0, TAU, 24, col, 1.4, true)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _hide_clip_sprites_2d() -> void:
	for s in _clip_sprites2d:
		if is_instance_valid(s):
			s.visible = false

func _sync_clip_sprites_2d() -> void:
	if not is_instance_valid(_layer2d) or _texs.is_empty():
		return
	var keys := _puddle_refls.keys()
	while _clip_sprites2d.size() < keys.size():
		var sp := Sprite2D.new()
		sp.name = "PuddleClip"
		sp.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
		sp.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		var child := _ReflClipCanvas2D.new()
		child.name = "ReflDraw"
		child.owner_field = self
		child.parent_sprite = sp
		sp.add_child(child)
		_layer2d.add_child(sp)
		_clip_sprites2d.append(sp)
	for k in _clip_sprites2d.size():
		var sp := _clip_sprites2d[k]
		if not is_instance_valid(sp):
			continue
		if k >= keys.size():
			sp.visible = false
			continue
		var pidx := int(keys[k])
		var p = _puddles[pidx]
		var a := _puddle_alpha(p)
		if a <= 0.01:
			sp.visible = false
			continue
		var sc := _effective_scale(p, a)
		var sx := -sc if bool(p["flip"]) else sc
		sp.visible = true
		sp.texture = _texs[int(p["variant"])]
		sp.position = p["pos"] as Vector2
		sp.rotation = float(p["rot"])
		sp.scale = Vector2(sx, sc * 0.5)
		sp.self_modulate = _water_color(a)
		sp.modulate = Color.WHITE
		var child := sp.get_child(0) as _ReflClipCanvas2D
		child.puddle_idx = pidx
		child.queue_redraw()

func _draw_clipped_puddle_2d(canvas: Node2D, parent_sp: Sprite2D, pidx: int) -> void:
	if pidx < 0 or pidx >= _puddles.size() or not _puddle_refls.has(pidx):
		return
	var p = _puddles[pidx]
	var a := _puddle_alpha(p)
	var tex_p := _texs[int(p["variant"])]
	var half := float(TEX_SIZE) * 0.5
	var sheen_a := (0.14 + 0.38 * flash) * a
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2(0.72, 0.68))
	canvas.draw_texture(tex_p, Vector2(-half, -half), Color(0.78, 0.88, 1.0, sheen_a))

	var inv := parent_sp.transform.affine_inverse()
	for rf in _puddle_refls[pidx]:
		var feet := rf["feet"] as Vector2
		var rcol := _reflection_color(float(rf["alpha"]))
		var wave := sin(_t * 6.5 + feet.y * 0.09) * 1.5
		for part in rf["parts"]:
			var tex := part["tex"] as Texture2D
			var reg := part["region"] as Rect2
			var gpos := part["gpos"] as Vector2
			var gsc := part["gscale"] as Vector2
			var refl_pos := Vector2(feet.x + (gpos.x - feet.x) + wave, feet.y - (gpos.y - feet.y) * 0.78)
			var rsx := (-absf(gsc.x)) if bool(part["flip_h"]) else absf(gsc.x)
			var rsy := -0.78 * absf(gsc.y)
			var dst_pos := (part["offset"] as Vector2) - (reg.size * 0.5 if bool(part["centered"]) else Vector2.ZERO)
			var wx := Transform2D(0.0, Vector2(rsx, rsy), 0.0, refl_pos)
			canvas.draw_set_transform_matrix(inv * wx)
			canvas.draw_texture_rect_region(tex, Rect2(dst_pos, reg.size), reg, rcol)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## ---------- chế độ 3D (World3DView) ----------

func _sync_3d(three: bool) -> void:
	var cur := World3DView.current if three else null
	if cur != _w3d:
		_clear_3d()
		_w3d = cur

func _update_3d_visuals() -> void:
	if _w3d == null or _texs.is_empty():
		return
	var root := _w3d.fx_root()
	while _sprites3d.size() < _puddles.size():
		var s3 := _make_sprite3d("Puddle3D")
		root.add_child(s3)
		_sprites3d.append(s3)
	for i in _sprites3d.size():
		var s3 := _sprites3d[i]
		if i >= _puddles.size():
			s3.visible = false
			continue
		var p = _puddles[i]
		var a := _puddle_alpha(p)
		if a <= 0.01:
			s3.visible = false
			continue
		s3.visible = true
		s3.texture = _texs[int(p["variant"])]
		var sc := _effective_scale(p, a)
		s3.flip_h = bool(p["flip"])
		s3.position = World3DView.to3d(p["pos"] as Vector2) + Vector3(0, 0.014, 0)
		s3.rotation = Vector3(0.0, -float(p["rot"]), 0.0)
		s3.scale = Vector3(sc, 1.0, sc)
		s3.modulate = _water_color(a)

	## Phản chiếu người chơi & quái trên mặt nước 3D (cắt đúng trong vùng vũng nước bằng shader)
	if _refl_quad == null:
		_refl_quad = QuadMesh.new()
		_refl_quad.size = Vector2(1.0, 1.0)
	var refl_idx := 0
	var yaw := World3DView.cam_yaw
	var back := Vector3(sin(yaw), 0.0, cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	for rf in _reflections:
		var pidx := int(rf["puddle_idx"])
		if pidx < 0 or pidx >= _puddles.size():
			continue
		var pd = _puddles[pidx]
		var pa := _puddle_alpha(pd)
		if pa <= 0.01:
			continue
		var pd_sc := _effective_scale(pd, pa)
		var pd_center3 := World3DView.to3d(pd["pos"] as Vector2)
		var pd_inv := 1.0 / maxf(float(TEX_SIZE) * World3DView.PX * pd_sc, 0.001)
		var pd_tex := _texs[int(pd["variant"])]
		var feet := rf["feet"] as Vector2
		var rcol := _reflection_color(float(rf["alpha"]))
		var wave := sin(_t * 6.5 + feet.y * 0.09) * 1.5
		for part in rf["parts"]:
			while _refl3d.size() <= refl_idx:
				var rf3 := MeshInstance3D.new()
				rf3.name = "PuddleRefl3D"
				rf3.mesh = _refl_quad
				rf3.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var sm := ShaderMaterial.new()
				sm.shader = REFL_SHADER_3D
				rf3.material_override = sm
				root.add_child(rf3)
				_refl3d.append(rf3)
			var m3 := _refl3d[refl_idx]
			refl_idx += 1
			var tex := part["tex"] as Texture2D
			var tsz := tex.get_size()
			var reg := part["region"] as Rect2
			var gpos := part["gpos"] as Vector2
			var gsc := part["gscale"] as Vector2
			var w := reg.size.x * absf(gsc.x) * World3DView.PX
			var h := reg.size.y * 0.78 * absf(gsc.y) * World3DView.PX
			var off := part["offset"] as Vector2
			var cx_off := (off.x if bool(part["centered"]) else (off.x + reg.size.x * 0.5)) * absf(gsc.x)
			var cy_off := (off.y if bool(part["centered"]) else (off.y + reg.size.y * 0.5)) * absf(gsc.y)
			var lift_px := -(gpos.y - feet.y) - cy_off
			var side_px := (gpos.x - feet.x) + cx_off + wave
			var base3 := World3DView.to3d(feet) + Vector3(0, 0.0155, 0)
			m3.visible = true
			m3.position = base3 + right * (side_px * World3DView.PX) + back * (lift_px * 0.78 * World3DView.PX)
			m3.rotation = Vector3(-PI * 0.5, yaw, 0.0)
			m3.scale = Vector3(w, h, 1.0)
			var mat := m3.material_override as ShaderMaterial
			mat.set_shader_parameter("tex_albedo", tex)
			mat.set_shader_parameter("region_uv", Vector4(reg.position.x / maxf(tsz.x, 1.0), reg.position.y / maxf(tsz.y, 1.0),
				reg.size.x / maxf(tsz.x, 1.0), reg.size.y / maxf(tsz.y, 1.0)))
			mat.set_shader_parameter("tint", rcol)
			mat.set_shader_parameter("flip_h", 1.0 if bool(part["flip_h"]) else 0.0)
			mat.set_shader_parameter("puddle_tex", pd_tex)
			mat.set_shader_parameter("puddle_center_xz", Vector2(pd_center3.x, pd_center3.z))
			mat.set_shader_parameter("puddle_inv_size", pd_inv)
			mat.set_shader_parameter("puddle_rot", -float(pd["rot"]))
			mat.set_shader_parameter("puddle_flip", 1.0 if bool(pd["flip"]) else 0.0)
	for i in range(refl_idx, _refl3d.size()):
		_refl3d[i].visible = false

	while _ripple3d.size() < _ripples.size():
		var r3 := _make_sprite3d("PuddleRipple3D")
		r3.texture = _ring_tex
		root.add_child(r3)
		_ripple3d.append(r3)
	for i in _ripple3d.size():
		var r3 := _ripple3d[i]
		if i >= _ripples.size():
			r3.visible = false
			continue
		var rp = _ripples[i]
		var u := clampf(float(rp["age"]) / RIPPLE_LIFE, 0.0, 1.0)
		var r := lerpf(3.0, float(rp["max_r"]), 1.0 - pow(1.0 - u, 2.0))
		var sc := (r * 2.0) / float(TEX_SIZE)
		r3.visible = true
		r3.position = World3DView.to3d(rp["pos"] as Vector2) + Vector3(0, 0.017, 0)
		r3.scale = Vector3(sc, 1.0, sc)
		r3.modulate = Color(0.78, 0.90, 1.0, (1.0 - u) * float(rp["strength"]) * (0.65 + 0.35 * flash))

	## Dòng nước chảy liên tục + bọt nước chạm đất từ mép mái nhà & tán cây thật trong 3D (MultiMesh, 2 draw call)
	_update_streams_3d(root)

	## Ẩn giọt rớt nguồn 2D ở chế độ 3D (tránh chấm lệch quanh công trình 3D xoay chéo)
	for d3 in _drip3d:
		if is_instance_valid(d3):
			d3.visible = false

func _ensure_stream_mm3d(root: Node3D) -> void:
	if _stream_mm3d == null or not is_instance_valid(_stream_mm3d) or _stream_mm3d.get_parent() != root:
		if _stream_mm3d != null and is_instance_valid(_stream_mm3d):
			_stream_mm3d.queue_free()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		var q := QuadMesh.new()
		q.size = Vector2(1.0, 1.0)
		mm.mesh = q
		mm.instance_count = MAX_STREAMS
		mm.visible_instance_count = 0
		_stream_mat3d = ShaderMaterial.new()
		_stream_mat3d.shader = STREAM_SHADER_3D
		_stream_mat3d.render_priority = 1   ## trước WorldLight3D (3) để tự tối/sáng đúng vòng đèn đêm
		_stream_mm3d = MultiMeshInstance3D.new()
		_stream_mm3d.name = "RainStreams3D"
		_stream_mm3d.multimesh = mm
		_stream_mm3d.material_override = _stream_mat3d
		_stream_mm3d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_stream_mm3d.custom_aabb = AABB(Vector3(-100000.0, -100.0, -100000.0), Vector3(200000.0, 200.0, 200000.0))
		root.add_child(_stream_mm3d)
	if _splash_mm3d == null or not is_instance_valid(_splash_mm3d) or _splash_mm3d.get_parent() != root:
		if _splash_mm3d != null and is_instance_valid(_splash_mm3d):
			_splash_mm3d.queue_free()
		var smm := MultiMesh.new()
		smm.transform_format = MultiMesh.TRANSFORM_3D
		smm.use_custom_data = true
		var pm := PlaneMesh.new()
		pm.size = Vector2(1.0, 1.0)
		smm.mesh = pm
		smm.instance_count = MAX_STREAMS
		smm.visible_instance_count = 0
		_splash_mat3d = ShaderMaterial.new()
		_splash_mat3d.shader = SPLASH_SHADER_3D
		_splash_mat3d.render_priority = 1
		_splash_mm3d = MultiMeshInstance3D.new()
		_splash_mm3d.name = "RainSplashes3D"
		_splash_mm3d.multimesh = smm
		_splash_mm3d.material_override = _splash_mat3d
		_splash_mm3d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_splash_mm3d.custom_aabb = AABB(Vector3(-100000.0, -100.0, -100000.0), Vector3(200000.0, 200.0, 200000.0))
		root.add_child(_splash_mm3d)

func _update_streams_3d(root: Node3D) -> void:
	if drip_amount <= 0.01 or _streams_3d.is_empty():
		if _stream_mm3d != null and is_instance_valid(_stream_mm3d):
			_stream_mm3d.visible = false
		if _splash_mm3d != null and is_instance_valid(_splash_mm3d):
			_splash_mm3d.visible = false
		return
	_ensure_stream_mm3d(root)
	var mm := _stream_mm3d.multimesh
	var smm := _splash_mm3d.multimesh
	var cnt := mini(_streams_3d.size(), MAX_STREAMS)
	var intensity := clampf(drip_amount, 0.0, 1.0)
	var speed_mul := lerpf(0.76, 1.12, intensity)
	var faded: Dictionary = _w3d._faded if is_instance_valid(_w3d) else {}
	var out_i := 0
	_stream_mat3d.set_shader_parameter("flash", flash)
	_splash_mat3d.set_shader_parameter("flash", flash)
	for i in cnt:
		var st: Dictionary = _streams_3d[i]
		## Khi model bị ẩn hoặc làm mờ để không che nhân vật (_w3d._faded / !visible) -> ẩn luôn giọt nước ngay khung này!
		var src: Variant = st.get("src")
		if src == null or not is_instance_valid(src):
			continue
		var src3 := src as Node3D
		if not src3.is_visible_in_tree() or faded.has(src3.get_instance_id()):
			continue
		var pos: Vector3 = st["pos"]
		var h: float = float(st["h"])
		var w: float = float(st["w"]) * lerpf(0.84, 1.08, intensity)
		var style: float = float(st["style"])
		var a := clampf(intensity * lerpf(0.62, 0.88, style), 0.0, 0.90)
		var custom := Color(float(st["phase"]), float(st["speed"]) * speed_mul, style, a)
		mm.set_instance_transform(out_i, Transform3D(Basis.from_scale(Vector3(w, h, 1.0)), pos))
		mm.set_instance_custom_data(out_i, custom)
		var splash_d := lerpf(0.14, 0.22, style) * lerpf(0.82, 1.12, intensity)
		smm.set_instance_transform(out_i, Transform3D(Basis.from_scale(Vector3(splash_d, 1.0, splash_d)), Vector3(pos.x, pos.y + 0.008, pos.z)))
		smm.set_instance_custom_data(out_i, custom)
		out_i += 1
	_stream_mm3d.visible = out_i > 0
	_splash_mm3d.visible = out_i > 0
	mm.visible_instance_count = out_i
	smm.visible_instance_count = out_i

func _make_sprite3d(node_name: String) -> Sprite3D:
	var s3 := Sprite3D.new()
	s3.name = node_name
	s3.axis = Vector3.AXIS_Y
	s3.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	s3.shaded = false
	s3.double_sided = true
	s3.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	s3.transparent = true
	s3.pixel_size = World3DView.PX
	s3.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	s3.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return s3

## ---------- sinh ảnh vũng nước hữu cơ (1 lần) ----------

func _ensure_textures() -> void:
	if not _texs.is_empty():
		return
	for v in VARIANT_COUNT:
		_texs.append(_build_puddle_tex(v))
	_ring_tex = _build_ring_tex()
	_drip_tex = _build_drip_tex()

## ---------- dòng nước chảy & giọt nước rớt từ tán cây & mái nhà ----------

func _step_canopy_drips(delta: float, map: VltkMap, center: Vector2, view: Vector2, three: bool) -> void:
	_drip_scan_t -= delta
	var yaw_turned := three and absf(World3DView.cam_yaw - _last_stream_yaw) > 0.05
	if _drip_scan_t <= 0.0 or yaw_turned:
		_drip_scan_t = DRIP_SCAN_SEC
		if three:
			_last_stream_yaw = World3DView.cam_yaw
			_scan_streams_3d(World3DView.to3d(center))
		else:
			_scan_drip_sources(map, center, view)
	if three:
		if not _drips.is_empty():
			_drips.clear()
		if not _drip_splashes.is_empty():
			_drip_splashes.clear()
		return
	if drip_target > 0.05 and not _drip_sources.is_empty():
		var spawn_rate := (42.0 if drip_target >= 0.8 else 18.0) * minf(drip_amount * 1.35, 1.0)
		_drip_spawn_acc += delta * spawn_rate
		while _drip_spawn_acc >= 1.0:
			_drip_spawn_acc -= 1.0
			if _drips.size() >= MAX_DRIPS:
				break
			var src = _drip_sources[_rng.randi() % _drip_sources.size()]
			var src_n: Variant = src.get("src")
			if src_n != null and (not is_instance_valid(src_n) or not (src_n as Node2D).is_visible_in_tree() or (src_n as Node2D).modulate.a < 0.35):
				continue
			var x := _rng.randf_range(float(src["x0"]), float(src["x1"]))
			var top_y := float(src["top_y"])
			var bot_y := float(src["bot_y"])
			var start_y := _rng.randf_range(lerpf(top_y, bot_y, 0.28), lerpf(top_y, bot_y, 0.56))
			_drips.append({
				"src": src_n,
				"x": x,
				"y": start_y,
				"ground_y": bot_y,
				"vy": _rng.randf_range(45.0, 85.0),
				"hang": DRIP_HANG_SEC * _rng.randf_range(0.6, 1.3),
			})
	var i := _drips.size() - 1
	while i >= 0:
		var dr = _drips[i]
		var hang := float(dr.get("hang", 0.0))
		if hang > 0.0:
			dr["hang"] = hang - delta
			i -= 1
			continue
		var vy := float(dr["vy"]) + 360.0 * delta
		var ny := float(dr["y"]) + vy * delta
		var gy := float(dr["ground_y"])
		dr["vy"] = vy
		dr["y"] = ny
		if ny >= gy:
			var hit := Vector2(float(dr["x"]), gy)
			_drip_splashes.append({"pos": hit, "age": 0.0})
			if amount > 0.05 and _reflection_alpha_at(hit) > 0.1:
				_spawn_ripple(hit, _rng.randf_range(12.0, 20.0), 0.78)
			_drips.remove_at(i)
		i -= 1
	var j := _drip_splashes.size() - 1
	while j >= 0:
		var sp = _drip_splashes[j]
		sp["age"] = float(sp["age"]) + delta
		if float(sp["age"]) >= DRIP_SPLASH_LIFE:
			_drip_splashes.remove_at(j)
		j -= 1

## Quét biên alpha thật của ảnh cây / mái 2.5D (cache 1 lần theo texture) để dòng nước chỉ rơi từ lá/ngói thật,
## không bao giờ rơi từ phần nền trong suốt trên không trung. Trả Array[[u_off (-0.5..0.5), h_frac (0..1)]].
static func _tex_drip_profile(tex: Texture2D, is_tree: bool) -> Array:
	if tex == null:
		return []
	var key := "%d_%s" % [tex.get_rid().get_id(), is_tree]
	if _tex_drip_cache.has(key):
		return _tex_drip_cache[key] as Array
	var out: Array = []
	var img := tex.get_image()
	if img == null or img.is_empty():
		_tex_drip_cache[key] = out
		return out
	if img.is_compressed():
		img.decompress()
	var w := img.get_width()
	var h := img.get_height()
	if w < 16 or h < 16:
		_tex_drip_cache[key] = out
		return out
	## Tìm giới hạn trên/dưới thực của phần đục trong ảnh để quy đổi sang tỉ lệ chiều cao h_m
	var overall_top := h
	var overall_bot := -1
	var sx := maxi(1, w / 32)
	var sy := maxi(1, h / 32)
	for py in range(0, h, sy):
		for px in range(0, w, sx):
			if img.get_pixel(px, py).a >= 0.55:
				if py < overall_top:
					overall_top = py
				if py > overall_bot:
					overall_bot = py
	var opaque_h := overall_bot - overall_top
	if opaque_h < 12:
		_tex_drip_cache[key] = out
		return out
	var cols_n := 10 if is_tree else 14
	var canopy_cut := overall_top + int(float(opaque_h) * (0.64 if is_tree else 0.92))
	for ci in cols_n:
		var u := lerpf(0.10, 0.90, float(ci) / float(cols_n - 1))
		var px := clampi(int(u * float(w - 1)), 0, w - 1)
		var leaf_bot := -1
		var solid_cnt := 0
		for py in range(overall_top, mini(h, canopy_cut + 1)):
			if img.get_pixel(px, py).a >= 0.60:
				solid_cnt += 1
				leaf_bot = py
		if solid_cnt < 4 or leaf_bot < 0:
			continue
		var h_frac := clampf(float(overall_bot - leaf_bot) / float(opaque_h), 0.22, 0.88)
		out.append([u - 0.5, h_frac])
	_tex_drip_cache[key] = out
	return out

## Trích rèm nước mưa từ TẤT CẢ các tầng mép mái ngói / rìa tán cây THẬT trên lưới 3D:
## - Nhà/đình/cổng/tháp 3D (.glb): lọc đúng node mái (*roof*, *eave*, *awning*, *canopy* — bỏ leftover, tường, vách đá,
##   trụ cột, _bong SHADOWS_ONLY, SnowCap3D). Không bỏ vật liệu MASK vì mọi .glb công trình đều xuất ở chế độ MASK.
## - Dùng láng giềng 8 hướng (flows_lower) để loại sống nóc & cạnh xéo đầu hồi -> chỉ giữ đúng mép hiên dưới cùng của TỪNG TẦNG MÁI.
## - Cây 3D (nature): kiểm tra alpha texture tại UV >= 0.65 để chỉ rơi từ tán lá thật.
## - Tự tìm cao độ đáp `land_y` (mái tầng dưới hoặc mặt đất).
func _extract_eave_streams_3d(root_node: Node3D, is_tree: bool) -> Array:
	var id := root_node.get_instance_id()
	if _eave_cache.has(id):
		return _eave_cache[id] as Array
	var roof_pts: Array[Vector3] = []
	var min_y := 1e9
	var max_y := -1e9
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			var nm := str(mi.name).to_lower()
			if mi.visible and mi.mesh != null \
					and mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY \
					and nm != "snowcap3d" and not nm.ends_with("_bong") \
					and not ("leftover" in nm):
				var is_roof_node := is_tree or (
					(("roof" in nm) or ("eave" in nm) or ("awning" in nm) or ("canopy" in nm))
					and not ("soffit" in nm) and not ("verge" in nm) and not ("trim" in nm)
				)
				var xf := mi.global_transform
				var m := mi.mesh
				for si in m.get_surface_count():
					var arr := m.surface_get_arrays(si)
					if arr.is_empty():
						continue
					var verts: Variant = arr[Mesh.ARRAY_VERTEX]
					if not (verts is PackedVector3Array) or (verts as PackedVector3Array).is_empty():
						continue
					var va := verts as PackedVector3Array
					## Cập nhật min_y / max_y trên toàn công trình (để biết đúng mặt đất của nhà)
					var y_step := maxi(1, va.size() / 400)
					for vi in range(0, va.size(), y_step):
						var wy := (xf * va[vi]).y
						if wy < min_y:
							min_y = wy
						if wy > max_y:
							max_y = wy
					if not is_roof_node:
						continue
					var uvs_v: Variant = arr[Mesh.ARRAY_TEX_UV]
					var uvs: PackedVector2Array = uvs_v if (uvs_v is PackedVector2Array) else PackedVector2Array()
					var alpha_img: Image = null
					if is_tree:
						var bm := mi.get_active_material(si) as BaseMaterial3D
						if bm != null and bm.albedo_texture != null and uvs.size() == va.size():
							alpha_img = bm.albedo_texture.get_image()
							if alpha_img != null and alpha_img.is_compressed():
								alpha_img.decompress()
					var idx_v: Variant = arr[Mesh.ARRAY_INDEX]
					var has_idx := (idx_v is PackedInt32Array) and not (idx_v as PackedInt32Array).is_empty()
					var ia: PackedInt32Array = idx_v if has_idx else PackedInt32Array()
					var tri_count := (ia.size() / 3) if has_idx else (va.size() / 3)
					if tri_count > 0:
						var t_step := maxi(1, tri_count / 3500)
						for ti in range(0, tri_count, t_step):
							var i0 := ia[ti * 3] if has_idx else (ti * 3)
							var i1 := ia[ti * 3 + 1] if has_idx else (ti * 3 + 1)
							var i2 := ia[ti * 3 + 2] if has_idx else (ti * 3 + 2)
							var wa := xf * va[i0]
							var wb := xf * va[i1]
							var wc := xf * va[i2]
							var n := (wb - wa).cross(wc - wa)
							if n.length_squared() < 1e-7:
								continue
							if not is_tree and absf(n.normalized().y) < 0.25:
								continue
							var tri_idxs := [i0, i1, i2]
							var tri_wps := [wa, wb, wc]
							for k in 3:
								var wp: Vector3 = tri_wps[k]
								if alpha_img != null:
									var uv := uvs[tri_idxs[k]]
									var px_i := posmod(int(uv.x * float(alpha_img.get_width())), alpha_img.get_width())
									var py_i := posmod(int(uv.y * float(alpha_img.get_height())), alpha_img.get_height())
									if alpha_img.get_pixel(px_i, py_i).a < 0.65:
										continue
								roof_pts.append(wp)
								if wp.y < min_y:
									min_y = wp.y
								if wp.y > max_y:
									max_y = wp.y
							## Nội suy dọc cạnh tam giác dài của mái ngói để mép mái thẳng ít đỉnh vẫn kín rèm nước
							if not is_tree:
								for ep in [[wa, wb], [wb, wc], [wc, wa]]:
									var p0: Vector3 = ep[0]
									var p1: Vector3 = ep[1]
									var elen := p0.distance_to(p1)
									if elen > 0.24:
										var segs := mini(16, int(elen / 0.16))
										for sk in range(1, segs):
											roof_pts.append(p0.lerp(p1, float(sk) / float(segs)))
		for ch in cur.get_children():
			stack.append(ch)
	var out: Array = []
	var span_y := max_y - min_y
	if roof_pts.is_empty() or span_y < 1.25:
		_eave_cache[id] = out
		return out
	var cell_xz := 0.22 if not is_tree else 0.26
	var cell_y := 0.30
	## roof_cols[Vector2i(gx, gz)] -> Dictionary[ky -> [min_wy, max_wy, sum_x, sum_z, cnt]]
	var roof_cols := {}
	for wp in roof_pts:
		var c := Vector2i(floori(wp.x / cell_xz), floori(wp.z / cell_xz))
		var ky := floori((wp.y - min_y) / cell_y)
		var rcol: Dictionary
		if roof_cols.has(c):
			rcol = roof_cols[c]
		else:
			rcol = {}
			roof_cols[c] = rcol
		if not rcol.has(ky):
			rcol[ky] = [wp.y, wp.y, wp.x, wp.z, 1]
		else:
			var b: Array = rcol[ky]
			if wp.y < float(b[0]):
				b[0] = wp.y
			if wp.y > float(b[1]):
				b[1] = wp.y
			b[2] = float(b[2]) + wp.x
			b[3] = float(b[3]) + wp.z
			b[4] = int(b[4]) + 1
	var rim: Array = []   ## [{ey, ly, px, pz}]
	var base_y := maxf(0.02, min_y + 0.02)
	var dirs4: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var dirs8: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
	for c_key in roof_cols:
		var c: Vector2i = c_key
		var rcol: Dictionary = roof_cols[c]
		for ky_key in rcol:
			var ky: int = ky_key
			var b: Array = rcol[ky]
			var ey := float(b[0])
			if ey - min_y < (1.10 if is_tree else 0.90) or ey > 10.5:
				continue
			## Phải là mép ngoài cùng của tầng mái này (ít nhất 1 trong 4 ô cạnh bên không có mái cùng tầng)
			var is_edge := false
			var out_x := 0.0
			var out_z := 0.0
			for dv in dirs4:
				var nc_key := c + dv
				var has_same := false
				if roof_cols.has(nc_key):
					var nc: Dictionary = roof_cols[nc_key]
					for nk_key in nc:
						if absi(int(nk_key) - ky) <= 2:
							has_same = true
							break
				if not has_same:
					is_edge = true
					out_x += float(dv.x)
					out_z += float(dv.y)
			if not is_edge:
				continue
			## Kiểm tra cả 8 hướng (kể cả đường chéo 45°): nếu ô kề có ngói thấp hơn 5..85cm -> nước còn chảy trượt tiếp xuống dưới
			var flows_lower := false
			for dv8 in dirs8:
				var nc8_key := c + dv8
				if not roof_cols.has(nc8_key):
					continue
				var nc8: Dictionary = roof_cols[nc8_key]
				for nk8_key in nc8:
					var n_ey := float((nc8[nk8_key] as Array)[0])
					if n_ey >= ey - 0.85 and n_ey <= ey - 0.05:
						flows_lower = true
						break
				if flows_lower:
					break
			if flows_lower:
				continue
			## Đẩy ra ngoài mép ngói 5cm theo hướng trống để rèm nước rơi gọn ngay trước mặt tường
			var ol := sqrt(out_x * out_x + out_z * out_z)
			var ox := (out_x / ol * 0.05) if (not is_tree and ol > 0.01) else 0.0
			var oz := (out_z / ol * 0.05) if (not is_tree and ol > 0.01) else 0.0
			## Nếu ngay bên dưới có mái tầng thấp hơn -> dừng đúng mặt mái tầng dưới + bắn sương nước ngay trên ngói!
			var land_y := base_y
			for below_ky in range(ky - 3, -1, -1):
				if rcol.has(below_ky):
					land_y = float((rcol[below_ky] as Array)[1]) + 0.02
					break
			var drop_h := ey - land_y
			if drop_h < 0.55:
				continue
			var cnt_f := float(b[4])
			rim.append({"ey": ey, "ly": land_y, "px": float(b[2]) / cnt_f + ox, "pz": float(b[3]) / cnt_f + oz})
	if rim.is_empty():
		_eave_cache[id] = out
		return out
	## Sắp đều theo từng tầng mái + dọc mép mái để rải rèm nước liên tiếp như nước chảy từ rãnh ngói
	rim.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ta := roundi(float(a["ey"]) / 0.6)
		var tb := roundi(float(b["ey"]) / 0.6)
		if ta != tb:
			return ta < tb
		return (float(a["px"]) + float(a["pz"])) < (float(b["px"]) + float(b["pz"]))
	)
	var min_gap := 0.28 if is_tree else 0.26
	var min_gap2 := min_gap * min_gap
	var max_pts := 12 if is_tree else 88
	var r := RandomNumberGenerator.new()
	r.seed = hash(Vector2i(roundi(float(rim[0]["px"]) * 10.0), roundi(float(rim[0]["pz"]) * 10.0))) ^ (0x71E3 if is_tree else 0x4A17)
	for item in rim:
		var px := float(item["px"])
		var pz := float(item["pz"])
		var ey := float(item["ey"])
		var ly := float(item["ly"])
		var ok := true
		for prev in out:
			var pp: Vector3 = prev["pos"]
			var pey := pp.y + float(prev["h"])
			var ddx := px - pp.x
			var ddz := pz - pp.z
			var ddy := ey - pey
			if ddx * ddx + ddz * ddz + ddy * ddy < min_gap2:
				ok = false
				break
		if not ok:
			continue
		var h := maxf(0.55, ey - ly)
		out.append({
			"src": root_node,
			"pos": Vector3(px, ly, pz),
			"h": h,
			"w": r.randf_range(0.038, 0.056) if is_tree else r.randf_range(0.056, 0.082),
			"phase": r.randf() * TAU,
			"speed": r.randf_range(2.2, 3.0) if is_tree else r.randf_range(2.7, 3.7),
			"style": 0.58 if is_tree else 1.0,
		})
		if out.size() >= max_pts:
			break
	_eave_cache[id] = out
	return out

func _scan_streams_3d(focus3: Vector3) -> void:
	_streams_3d.clear()
	if _w3d == null or not is_instance_valid(_w3d):
		return
	if _eave_cache.size() > 512:
		_eave_cache.clear()
	var max_d2 := 16.5 * 16.5
	var cands: Array = []   ## [{d2, st}]
	for id in _w3d._statics:
		var sroot: Variant = _w3d._statics[id]
		if sroot == null or not is_instance_valid(sroot) or not (sroot is Node3D):
			continue
		var sr := sroot as Node3D
		if not sr.visible or not sr.is_inside_tree():
			continue
		## 1) Công trình 3D (.glb gắn qua layout_owner hoặc _structure_model trực tiếp): trích đúng node mái roof_*
		if sr.has_meta("layout_owner") or (not sr.has_meta("cards") and sr.get_child_count() > 0):
			var cached_st := _extract_eave_streams_3d(sr, false)
			for st in cached_st:
				var p: Vector3 = st["pos"]
				var dd := (p.x - focus3.x) * (p.x - focus3.x) + (p.z - focus3.z) * (p.z - focus3.z)
				if dd <= max_d2:
					cands.append({"d2": dd, "st": st})
			continue
		## 2) Cây cối (wind): chỉ lấy cây cao thật (>= 1.55m), bám đúng bề mặt đứng `vsurf` (bỏ mặt bóng đất!)
		var cards: Array = sr.get_meta("cards", [])
		for c in cards:
			if not (c is MeshInstance3D) or not is_instance_valid(c):
				continue
			var mi := c as MeshInstance3D
			if not mi.visible or mi.mesh == null or not mi.is_inside_tree():
				continue
			var gp := mi.global_position
			var dx := gp.x - focus3.x
			var dz := gp.z - focus3.z
			var d2 := dx * dx + dz * dz
			if d2 > max_d2:
				continue
			var is_tree := mi.has_meta("wind")
			if not is_tree:
				continue
			var h_m := float(mi.get_meta("h", 0.0))
			if h_m < 1.55:
				continue
			## Cây 3D thật (nature): trích trực tiếp rìa tán lá đục từ lưới 3D
			if mi.has_meta("nature"):
				var tree_st := _extract_eave_streams_3d(mi, true)
				for st2 in tree_st:
					cands.append({"d2": d2, "st": st2})
				continue
			var vsurf := int(mi.get_meta("vsurf", -1))
			if vsurf < 0 or vsurf >= mi.mesh.get_surface_count():
				continue
			var varr := mi.mesh.surface_get_arrays(vsurf)
			if varr.is_empty() or not (varr[Mesh.ARRAY_VERTEX] is PackedVector3Array):
				continue
			var vva := varr[Mesh.ARRAY_VERTEX] as PackedVector3Array
			if vva.is_empty():
				continue
			var vx_min := 1e9
			var vx_max := -1e9
			var vy_max := 0.0
			for vv in vva:
				if vv.x < vx_min:
					vx_min = vv.x
				if vv.x > vx_max:
					vx_max = vv.x
				if vv.y > vy_max:
					vy_max = vv.y
			var span_w := vx_max - vx_min
			if span_w < 0.45 or vy_max < 1.35:
				continue
			var tex: Texture2D = mi.get_meta("tex", null)
			var prof := _tex_drip_profile(tex, true)
			if prof.is_empty():
				continue
			var r := RandomNumberGenerator.new()
			r.seed = hash(Vector2i(roundi(gp.x * 10.0), roundi(gp.z * 10.0))) ^ 0x71E3
			var mxf := mi.global_transform
			for pr in prof:
				var u_off := float(pr[0])
				var h_frac := float(pr[1])
				var eh := clampf(vy_max * h_frac, 0.55, 3.8)
				var local_x := vx_min + (u_off + 0.5) * span_w
				var wp := mxf * Vector3(local_x, 0.0, 0.0)
				cands.append({
					"d2": d2,
					"st": {
						"src": mi,
						"pos": Vector3(wp.x, 0.02, wp.z),
						"h": eh,
						"w": r.randf_range(0.038, 0.055),
						"phase": r.randf() * TAU,
						"speed": r.randf_range(2.2, 2.9),
						"style": 0.56,
					},
				})
	if cands.size() > MAX_STREAMS:
		cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["d2"]) < float(b["d2"]))
	var limit := mini(cands.size(), MAX_STREAMS)
	for i in limit:
		_streams_3d.append(cands[i]["st"])

func _scan_drip_sources(map: VltkMap, center: Vector2, view: Vector2) -> void:
	_drip_sources.clear()
	_streams_2d.clear()
	if map == null:
		return
	var pad := MARGIN + 220.0
	var rect := Rect2(center - view * 0.5 - Vector2(pad, pad), view + Vector2(pad * 2.0, pad * 2.0))
	for root in [map.objects_root, map.above_root]:
		if root == null or not is_instance_valid(root):
			continue
		var above: bool = (root == map.above_root)
		for h in root.get_children():
			if not (h is Node2D) or not (h as Node2D).is_visible_in_tree():
				continue
			if h.get_script() != null or h.is_in_group("npc_actor"):
				continue
			var h2 := h as Node2D
			if not rect.has_point(h2.global_position):
				continue
			var img_path := str(h.get_meta("img", ""))
			var kind := World3DView.image_kind(img_path)
			if kind == "flat":
				continue
			var is_plant := kind == "plant"
			for c in h2.get_children():
				if not (c is Sprite2D):
					continue
				var sp := c as Sprite2D
				if not sp.visible or sp.texture == null:
					continue
				var raw_sz := sp.region_rect.size if sp.region_enabled else sp.texture.get_size()
				if raw_sz.x < 16.0 or raw_sz.y < 16.0:
					continue
				var origin := sp.offset - (raw_sz * 0.5 if sp.centered else Vector2.ZERO)
				var gt := sp.global_transform
				var p0 := gt * origin
				var p1 := gt * (origin + Vector2(raw_sz.x, 0.0))
				var p2 := gt * (origin + Vector2(0.0, raw_sz.y))
				var p3 := gt * (origin + raw_sz)
				var min_x := minf(minf(p0.x, p1.x), minf(p2.x, p3.x))
				var max_x := maxf(maxf(p0.x, p1.x), maxf(p2.x, p3.x))
				var min_y := minf(minf(p0.y, p1.y), minf(p2.y, p3.y))
				var max_y := maxf(maxf(p0.y, p1.y), maxf(p2.y, p3.y))
				var w := max_x - min_x
				var hh := max_y - min_y
				if w < 32.0 or hh < 48.0:
					continue
				if not above and hh <= w * 0.55:
					continue
				var bot_y := maxf(h2.global_position.y, max_y - hh * 0.08)
				if bot_y - min_y < 28.0:
					continue
				var x0 := min_x + w * 0.14
				var x1 := max_x - w * 0.14
				_drip_sources.append({
					"src": h2,
					"x0": x0,
					"x1": x1,
					"top_y": min_y,
					"bot_y": bot_y,
				})
				if _streams_2d.size() < MAX_STREAMS:
					var is_roof := above or (not is_plant and w >= 56.0 and hh >= 56.0)
					var r2 := RandomNumberGenerator.new()
					r2.seed = hash(Vector2i(roundi(min_x), roundi(min_y))) ^ 0x57EA
					var n_st := clampi(int(w / (14.0 if is_roof else 20.0)), 6 if is_roof else 4, 24 if is_roof else 10)
					for k in n_st:
						if _streams_2d.size() >= MAX_STREAMS:
							break
						var u := 0.5 if n_st == 1 else lerpf(0.06, 0.94, float(k) / float(n_st - 1))
						var sx := lerpf(x0, x1, u) + r2.randf_range(-5.0, 5.0)
						var sy_top := lerpf(min_y, bot_y, r2.randf_range(0.36, 0.54))
						if bot_y - sy_top < 22.0:
							continue
						_streams_2d.append({
							"src": h2,
							"x": sx,
							"top_y": sy_top,
							"ground_y": bot_y,
							"phase": r2.randf() * TAU,
							"speed": r2.randf_range(2.2, 3.2) if is_roof else r2.randf_range(1.7, 2.5),
							"is_roof": is_roof,
						})

func _draw_drips_2d(canvas: Node2D) -> void:
	if _streams_2d.is_empty() and _drips.is_empty() and _drip_splashes.is_empty():
		return
	var a_mul := clampf(drip_amount, 0.0, 1.0)
	if a_mul <= 0.01:
		return
	var flash_boost := 0.78 + 0.22 * flash
	## 1) Dòng nước chảy liên tục từ mép mái nhà & tán cây xuống mặt đất
	var speed_mul := lerpf(0.75, 1.12, a_mul)
	for st in _streams_2d:
		var src2: Variant = st.get("src")
		if src2 != null and (not is_instance_valid(src2) or not (src2 as Node2D).is_visible_in_tree() or (src2 as Node2D).modulate.a < 0.35):
			continue
		var x := float(st["x"])
		var top_y := float(st["top_y"])
		var gy := float(st["ground_y"])
		var phase := float(st["phase"])
		var speed := float(st["speed"]) * speed_mul
		var is_roof := bool(st["is_roof"])
		var pulse := 0.72 + 0.28 * sin(_t * speed * 2.4 + phase)
		var thread_a := (0.36 if is_roof else 0.24) * pulse * a_mul * flash_boost
		var thread_w := (0.40 if is_roof else 0.28) * lerpf(0.85, 1.08, a_mul)
		var col_thread := Color(0.84, 0.91, 0.98, thread_a)
		## Vẽ sợi nước mảnh gợn nhẹ từ mép mái xuống đất
		var prev := Vector2(x, top_y)
		for seg in range(1, 5):
			var f := float(seg) * 0.25
			var sway := sin(f * 8.0 - _t * speed * 4.5 + phase) * (1.2 if is_roof else 0.9) * f
			var cur := Vector2(x + sway, lerpf(top_y, gy, f))
			canvas.draw_line(prev, cur, col_thread, thread_w, true)
			prev = cur
		## Vệt nước trắng bạc đứt đoạn trượt nhanh dọc theo dòng (như dòng nước tuôn khỏi rãnh ngói)
		var beads := 4 if is_roof else 3
		for b in beads:
			var u := fposmod(_t * speed * 1.05 + phase * 0.16 + float(b) / float(beads), 1.0)
			var by := lerpf(top_y, gy, u)
			var b_sway := sin(u * 8.0 - _t * speed * 4.5 + phase) * (1.2 if is_roof else 0.9) * u
			var b_len := clampf((gy - top_y) * 0.19, 8.0, 22.0)
			var ba := smoothstep(0.0, 0.10, u) * smoothstep(1.0, 0.86, u) * (0.88 if is_roof else 0.68) * a_mul * flash_boost
			var col_bead := Color(0.96, 0.98, 1.0, ba)
			canvas.draw_line(Vector2(x + b_sway, maxf(top_y, by - b_len)), Vector2(x + b_sway, by), col_bead, thread_w * 0.95, true)
		## Sương nước bắn mịn + vòng gợn ngay dưới chân dòng chảy
		var su := fposmod(_t * speed * 0.78 + phase * 0.16, 1.0)
		var sr := lerpf(2.0, 9.5 if is_roof else 7.0, su)
		var sa := (1.0 - su) * (0.64 if is_roof else 0.46) * a_mul * flash_boost
		canvas.draw_set_transform(Vector2(x, gy), 0.0, Vector2(1.0, 0.5))
		canvas.draw_circle(Vector2.ZERO, 4.8 if is_roof else 3.2, Color(0.90, 0.95, 1.0, (0.20 if is_roof else 0.13) * a_mul * flash_boost))
		canvas.draw_arc(Vector2.ZERO, sr, 0.0, TAU, 14, Color(0.88, 0.95, 1.0, sa), 1.0, true)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	## 2) Giọt nước rớt lẻ bổ sung
	var col_line := Color(0.82, 0.92, 1.0, (0.72 + 0.28 * flash) * a_mul)
	var col_tip := Color(0.94, 0.98, 1.0, (0.90 + 0.10 * flash) * a_mul)
	for dr in _drips:
		var dsrc: Variant = dr.get("src")
		if dsrc != null and (not is_instance_valid(dsrc) or not (dsrc as Node2D).is_visible_in_tree() or (dsrc as Node2D).modulate.a < 0.35):
			continue
		var x := float(dr["x"])
		var y := float(dr["y"])
		var hang := float(dr.get("hang", 0.0))
		if hang > 0.0:
			var r_hang := lerpf(0.9, 0.45, clampf(hang / DRIP_HANG_SEC, 0.0, 1.0))
			canvas.draw_circle(Vector2(x, y), r_hang, col_tip)
		else:
			var streak := clampf(float(dr["vy"]) * 0.062, 8.0, 22.0)
			canvas.draw_line(Vector2(x, y - streak), Vector2(x, y), col_line, 0.55, true)
			canvas.draw_circle(Vector2(x, y), 0.7, col_tip)
	for sp in _drip_splashes:
		var u := clampf(float(sp["age"]) / DRIP_SPLASH_LIFE, 0.0, 1.0)
		var r := lerpf(2.5, 11.5, u)
		var sa := (1.0 - u) * 0.78 * a_mul
		canvas.draw_set_transform(sp["pos"] as Vector2, 0.0, Vector2(1.0, 0.5))
		canvas.draw_arc(Vector2.ZERO, r, 0.0, TAU, 16, Color(0.86, 0.95, 1.0, sa), 1.4, true)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _build_drip_tex() -> ImageTexture:
	var img := Image.create(8, 24, false, Image.FORMAT_RGBA8)
	for y in 24:
		var v := float(y) / 23.0
		var half_w := lerpf(0.6, 2.6, pow(v, 1.4))
		for x in 8:
			var dx := absf(float(x) - 3.5)
			if dx <= half_w:
				var alpha := (1.0 - dx / maxf(half_w, 0.01)) * lerpf(0.25, 1.0, v)
				img.set_pixel(x, y, Color(0.85, 0.95, 1.0, clampf(alpha, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)

func _build_puddle_tex(variant: int) -> ImageTexture:
	var img := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8)
	var r := RandomNumberGenerator.new()
	r.seed = 9001 + variant * 137
	var lobes := []
	for _k in 4:
		lobes.append([
			Vector2(r.randf_range(-0.22, 0.22), r.randf_range(-0.22, 0.22)),
			r.randf_range(0.30, 0.46),
			r.randf_range(0.75, 1.25),
		])
	var half := float(TEX_SIZE) * 0.5
	for y in TEX_SIZE:
		var ny := (float(y) + 0.5 - half) / half
		for x in TEX_SIZE:
			var nx := (float(x) + 0.5 - half) / half
			var p := Vector2(nx, ny)
			var field := 0.0
			for lb in lobes:
				var d := (p - (lb[0] as Vector2))
				d.x *= float(lb[2])
				var rad := float(lb[1])
				var dist := d.length() / rad
				if dist < 1.0:
					field = maxf(field, 1.0 - dist * dist)
			if field <= 0.04:
				continue
			## Viền mềm + tâm gương sáng bóng hơn + ánh phản chiếu nhẹ ở mép
			var edge := smoothstep(0.04, 0.22, field)
			var rim := smoothstep(0.05, 0.16, field) * (1.0 - smoothstep(0.18, 0.34, field))
			var shade := lerpf(0.86, 1.04, smoothstep(0.22, 0.85, field)) + rim * 0.32
			img.set_pixel(x, y, Color(minf(shade, 1.0), minf(shade * 1.02, 1.0), minf(shade * 1.08, 1.0), edge))
	return ImageTexture.create_from_image(img)

func _build_ring_tex() -> ImageTexture:
	var img := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8)
	var half := float(TEX_SIZE) * 0.5
	for y in TEX_SIZE:
		var ny := (float(y) + 0.5 - half) / half
		for x in TEX_SIZE:
			var nx := (float(x) + 0.5 - half) / half
			var dist := Vector2(nx, ny).length()
			var band := 1.0 - absf(dist - 0.84) / 0.10
			if band > 0.0:
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(band, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)

func _clear_3d() -> void:
	for arr in [_sprites3d, _ripple3d, _refl3d, _drip3d]:
		for s3 in arr:
			if is_instance_valid(s3):
				s3.queue_free()
		arr.clear()
	if _stream_mm3d != null and is_instance_valid(_stream_mm3d):
		_stream_mm3d.queue_free()
	_stream_mm3d = null
	_stream_mat3d = null
	if _splash_mm3d != null and is_instance_valid(_splash_mm3d):
		_splash_mm3d.queue_free()
	_splash_mm3d = null
	_splash_mat3d = null
	_streams_3d.clear()
	_eave_cache.clear()
	_w3d = null

func _clear_visuals() -> void:
	_clip_sprites2d.clear()
	if _layer2d != null and is_instance_valid(_layer2d):
		_layer2d.queue_free()
	_layer2d = null
	if _drip_layer2d != null and is_instance_valid(_drip_layer2d):
		_drip_layer2d.queue_free()
	_drip_layer2d = null
	_clear_3d()
	_puddles.clear()
	_reflections.clear()
	_puddle_refls.clear()
	_drip_sources.clear()
	_streams_2d.clear()
	_drips.clear()
	_drip_splashes.clear()
	_last_grid = Vector4i(0, 0, -1, -1)

func _exit_tree() -> void:
	_clear_visuals()
