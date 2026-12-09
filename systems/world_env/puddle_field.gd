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
const MAX_DRIPS := 110             ## tối đa số giọt nước rơi từ tán cây / mái nhà cùng lúc
const DRIP_SCAN_SEC := 0.45        ## chu kỳ quét lại tán cây / mái nhà quanh camera
const DRIP_SPLASH_LIFE := 0.34
const DRIP_HANG_SEC := 0.16        ## giọt nước đọng ở mép lá / mái trước khi tách rơi xuống
const RIPPLE_LIFE := 0.75
const STEP_COOLDOWN := 0.20        ## nhịp tạo gợn sóng khi nhân vật/quái chạy trong vũng nước
const REFL_SHADER_3D := preload("res://systems/world_env/puddle_refl_3d.gdshader")

var target := 0.0                  ## 0.0 = khô, 0.45 = mưa nhỏ, 1.0 = mưa sấm chớp
var amount := 0.0                  ## độ đọng hiện tại 0..1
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
var _drips: Array = []             ## [{x, y, ground_y, vy}]
var _drip_splashes: Array = []     ## [{pos, age}]
var _drip_scan_t := 0.0
var _drip_spawn_acc := 0.0
var _sprites3d: Array[Sprite3D] = []
var _ripple3d: Array[Sprite3D] = []
var _refl3d: Array[MeshInstance3D] = []
var _refl_quad: QuadMesh = null
var _drip3d: Array[Sprite3D] = []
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

func update_state(delta: float, want_target: float, p_flash: float, p_ambient: Color) -> void:
	target = clampf(want_target, 0.0, 1.0)
	flash = clampf(p_flash, 0.0, 1.0)
	ambient = p_ambient
	var rate := (1.0 / FADE_IN_SEC) if target > amount else (1.0 / FADE_OUT_SEC)
	amount = move_toward(amount, target, delta * rate)

	var map := _map()
	if amount <= 0.001 or map == null:
		if _layer2d != null or _drip_layer2d != null or not _sprites3d.is_empty() or not _refl3d.is_empty() or not _drip3d.is_empty():
			_clear_visuals()
		_ripples.clear()
		_reflections.clear()
		_drip_sources.clear()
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
	_rebuild_grid_if_needed(map, center, view)
	_step_rain_ripples(delta)
	_step_actor_interactions(delta)
	_step_ripples(delta)
	_step_canopy_drips(delta, map, center, view)

	if three:
		_hide_clip_sprites_2d()
		_update_3d_visuals()
	else:
		_sync_clip_sprites_2d()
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
		s3.scale = Vector3(sc, sc, 1.0)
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
		r3.scale = Vector3(sc, sc, 1.0)
		r3.modulate = Color(0.78, 0.90, 1.0, (1.0 - u) * float(rp["strength"]) * (0.65 + 0.35 * flash))

	## Giọt nước chảy / nhỏ giọt từ tán cây & mái nhà trong 3D
	while _drip3d.size() < _drips.size():
		var d3 := _make_sprite3d("CanopyDrip3D")
		d3.axis = Vector3.AXIS_Z
		d3.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		d3.texture = _drip_tex
		root.add_child(d3)
		_drip3d.append(d3)
	for i in _drip3d.size():
		var d3 := _drip3d[i]
		if i >= _drips.size():
			d3.visible = false
			continue
		var dr = _drips[i]
		var h_px := maxf(0.0, float(dr["ground_y"]) - float(dr["y"]))
		var vy := float(dr["vy"])
		var sy := clampf(vy / 220.0, 0.65, 1.65)
		d3.visible = true
		d3.position = World3DView.to3d(Vector2(float(dr["x"]), float(dr["ground_y"])), h_px)
		d3.scale = Vector3(0.85, sy, 1.0)
		d3.modulate = Color(0.80, 0.92, 1.0, (0.68 + 0.32 * flash) * minf(amount * 1.4, 1.0))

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

## ---------- giọt nước rớt từ tán cây & mái nhà ----------

func _step_canopy_drips(delta: float, map: VltkMap, center: Vector2, view: Vector2) -> void:
	_drip_scan_t -= delta
	if _drip_scan_t <= 0.0:
		_drip_scan_t = DRIP_SCAN_SEC
		_scan_drip_sources(map, center, view)
	if target > 0.05 and not _drip_sources.is_empty():
		var spawn_rate := (55.0 if target >= 0.8 else 24.0) * minf(amount * 1.4, 1.0)
		_drip_spawn_acc += delta * spawn_rate
		while _drip_spawn_acc >= 1.0:
			_drip_spawn_acc -= 1.0
			if _drips.size() >= MAX_DRIPS:
				break
			var src = _drip_sources[_rng.randi() % _drip_sources.size()]
			var x := _rng.randf_range(float(src["x0"]), float(src["x1"]))
			var top_y := float(src["top_y"])
			var bot_y := float(src["bot_y"])
			var start_y := _rng.randf_range(lerpf(top_y, bot_y, 0.22), lerpf(top_y, bot_y, 0.56))
			_drips.append({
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
			if _reflection_alpha_at(hit) > 0.1:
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

func _scan_drip_sources(map: VltkMap, center: Vector2, view: Vector2) -> void:
	_drip_sources.clear()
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
				_drip_sources.append({
					"x0": min_x + w * 0.14,
					"x1": max_x - w * 0.14,
					"top_y": min_y,
					"bot_y": bot_y,
				})

func _draw_drips_2d(canvas: Node2D) -> void:
	if _drips.is_empty() and _drip_splashes.is_empty():
		return
	var a_mul := minf(amount * 1.5, 1.0)
	var col_line := Color(0.80 * ambient.r + 0.20, 0.92 * ambient.g + 0.08, 1.0, (0.76 + 0.24 * flash) * a_mul)
	var col_tip := Color(0.92, 0.98, 1.0, (0.92 + 0.08 * flash) * a_mul)
	for dr in _drips:
		var x := float(dr["x"])
		var y := float(dr["y"])
		var hang := float(dr.get("hang", 0.0))
		if hang > 0.0:
			var r_hang := lerpf(2.8, 1.4, clampf(hang / DRIP_HANG_SEC, 0.0, 1.0))
			canvas.draw_circle(Vector2(x, y), r_hang, col_tip)
		else:
			var streak := clampf(float(dr["vy"]) * 0.062, 8.0, 24.0)
			canvas.draw_line(Vector2(x, y - streak), Vector2(x, y), col_line, 2.2, true)
			canvas.draw_circle(Vector2(x, y), 2.5, col_tip)
	for sp in _drip_splashes:
		var u := clampf(float(sp["age"]) / DRIP_SPLASH_LIFE, 0.0, 1.0)
		var r := lerpf(2.5, 12.0, u)
		var sa := (1.0 - u) * 0.80 * a_mul
		canvas.draw_set_transform(sp["pos"] as Vector2, 0.0, Vector2(1.0, 0.5))
		canvas.draw_arc(Vector2.ZERO, r, 0.0, TAU, 16, Color(0.84, 0.95, 1.0, sa), 1.5, true)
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
	_drips.clear()
	_drip_splashes.clear()
	_last_grid = Vector4i(0, 0, -1, -1)

func _exit_tree() -> void:
	_clear_visuals()
