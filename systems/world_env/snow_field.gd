extends Node
class_name SnowField
## TUYẾT ĐỌNG TRÊN MẶT ĐẤT, TÁN CÂY & MÁI NHÀ (WorldAmbience):
## Khi thời tiết là Mùa Đông / Tuyết rơi (WorldClock.Weather.DONG), các bãi tuyết trắng dần đọng trên mặt đất
## và lớp tuyết phủ bám theo đường viền tán cây / mái nhà; tan dần khi hết tuyết.
## Hỗ trợ đầy đủ cả 2D và 3D (World3DView, bao gồm cây lắc theo gió).

const CELL_X := 220.0
const CELL_Y := 112.0
const MARGIN := 340.0
const TEX_SIZE := 96
const VARIANT_COUNT := 5
const FADE_IN_SEC := 2.4
const FADE_OUT_SEC := 5.5
const CAP_SCAN_SEC := 0.45

const TREE_WIND_SNOW_SHADER := preload("res://systems/world_env/tree_wind_snow.gdshader")

var target := 0.0
var amount := 0.0
var ambient := Color.WHITE

var _texs: Array[ImageTexture] = []
var _patches: Array = []          ## [{cx, cy, pos, variant, scale, rot, flip, threshold}]
var _cap_targets: Array = []      ## [{sp: Sprite2D, tex: Texture2D, cap: Texture2D, reg: Rect2, dst: Vector2, xf: Transform2D}]
var _layer2d: Node2D = null
var _cap_layer2d: Node2D = null
var _sprites3d: Array[Sprite3D] = []
var _caps3d: Array = []           ## [{parent: MeshInstance3D, cap: MeshInstance3D, mat: Material, is_tree: bool}]
var _patched_statics := {}        ## static_id -> true
var _w3d: World3DView = null
var _last_grid := Vector4i(0, 0, -1, -1)
var _cap_scan_t := 0.0

static var _cap_cache := {}       ## "rid_istree" -> ImageTexture | null
static var _green_cache := {}     ## rid -> bool

class _SnowCanvas2D extends Node2D:
	var owner_field: SnowField
	func _draw() -> void:
		if owner_field != null:
			owner_field._draw_ground_2d(self)

class _CanopySnowCanvas2D extends Node2D:
	var owner_field: SnowField
	func _draw() -> void:
		if owner_field != null:
			owner_field._draw_caps_2d(self)

func _ready() -> void:
	name = "SnowField"

func update_state(delta: float, want_target: float, p_ambient: Color) -> void:
	target = clampf(want_target, 0.0, 1.0)
	ambient = p_ambient
	var rate := (1.0 / FADE_IN_SEC) if target > amount else (1.0 / FADE_OUT_SEC)
	amount = move_toward(amount, target, delta * rate)

	var map := _map()
	if amount <= 0.001 or map == null:
		if _layer2d != null or _cap_layer2d != null or not _sprites3d.is_empty() or not _caps3d.is_empty():
			_clear_visuals()
		_cap_targets.clear()
		return

	_ensure_textures()
	var three := World3DView.is_active()
	_ensure_layers2d(map, not three)
	_sync_3d(three)

	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return
	var zoom := maxf(cam.zoom.x, 0.05)
	var view := get_viewport().get_visible_rect().size / zoom
	var center := cam.get_screen_center_position()
	_rebuild_grid_if_needed(map, center, view)

	if three:
		_update_3d_visuals()
	else:
		_cap_scan_t -= delta
		if _cap_scan_t <= 0.0 or _cap_targets.is_empty():
			_cap_scan_t = CAP_SCAN_SEC
			_scan_caps_2d(map, center, view)
		if is_instance_valid(_layer2d):
			_layer2d.queue_redraw()
		if is_instance_valid(_cap_layer2d):
			_cap_layer2d.queue_redraw()

func _map() -> VltkMap:
	var w := VltkWorld.current
	if w == null or not is_instance_valid(w) or w.map == null or not is_instance_valid(w.map):
		return null
	return w.map

func _ensure_layers2d(map: VltkMap, show_2d: bool) -> void:
	if _layer2d == null or not is_instance_valid(_layer2d) or _layer2d.get_parent() != map.ground_root:
		if _layer2d != null and is_instance_valid(_layer2d):
			_layer2d.queue_free()
		var c := _SnowCanvas2D.new()
		c.name = "SnowGroundLayer"
		c.owner_field = self
		c.z_index = 2
		map.ground_root.add_child(c)
		_layer2d = c
	_layer2d.visible = show_2d

	var cap_parent := map.above_root if map.above_root != null else map.objects_root
	if _cap_layer2d == null or not is_instance_valid(_cap_layer2d) or _cap_layer2d.get_parent() != cap_parent:
		if _cap_layer2d != null and is_instance_valid(_cap_layer2d):
			_cap_layer2d.queue_free()
		var cc := _CanopySnowCanvas2D.new()
		cc.name = "CanopySnowLayer"
		cc.owner_field = self
		cc.z_index = 6
		cap_parent.add_child(cc)
		_cap_layer2d = cc
	_cap_layer2d.visible = show_2d

func _rebuild_grid_if_needed(map: VltkMap, center: Vector2, view: Vector2) -> void:
	var half := view * 0.5 + Vector2(MARGIN, MARGIN)
	var x0 := floori((center.x - half.x) / CELL_X)
	var x1 := floori((center.x + half.x) / CELL_X)
	var y0 := floori((center.y - half.y) / CELL_Y)
	var y1 := floori((center.y + half.y) / CELL_Y)
	var g := Vector4i(x0, y0, x1, y1)
	if g == _last_grid and not _patches.is_empty():
		return
	_last_grid = g
	_patches.clear()
	for cy in range(y0, y1 + 1):
		for cx in range(x0, x1 + 1):
			var r := RandomNumberGenerator.new()
			r.seed = hash(Vector2i(cx, cy)) ^ 0x51A09
			var threshold := r.randf()
			if threshold > 0.54:
				continue
			var pos := Vector2(
				(float(cx) + 0.5 + r.randf_range(-0.34, 0.34)) * CELL_X,
				(float(cy) + 0.5 + r.randf_range(-0.34, 0.34)) * CELL_Y
			)
			if map.is_blocked(pos):
				continue
			var size_roll := r.randf()
			var sc := r.randf_range(0.85, 1.25) if size_roll < 0.35 else (
				r.randf_range(1.30, 1.90) if size_roll < 0.80 else r.randf_range(2.00, 2.65)
			)
			_patches.append({
				"cx": cx,
				"cy": cy,
				"pos": pos,
				"variant": r.randi() % VARIANT_COUNT,
				"scale": sc,
				"rot": r.randf_range(-0.22, 0.22),
				"flip": r.randf() < 0.5,
				"threshold": threshold,
			})

func _patch_alpha(p: Dictionary) -> float:
	var th := float(p["threshold"])
	return clampf((amount * 0.66 - th) / 0.16, 0.0, 1.0)

func _effective_scale(p: Dictionary, a: float) -> float:
	return float(p["scale"]) * lerpf(0.76, 1.0, a)

func _snow_tint(alpha_mul: float) -> Color:
	## WorldLight (2D) / WorldLight3D (3D) đã nhân _ambient lên toàn bộ thế giới (kể cả tuyết) 1 lần rồi;
	## không nhân thêm ambient ở đây để tránh tuyết bị ám xanh dương (nhân đôi) hoặc bị xám đen trong vòng sáng ban đêm.
	return Color(1.0, 1.0, 1.0, alpha_mul)

## ---------- 2D ----------

func _draw_ground_2d(canvas: Node2D) -> void:
	if _texs.is_empty():
		return
	var half := float(TEX_SIZE) * 0.5
	for p in _patches:
		var a := _patch_alpha(p)
		if a <= 0.01:
			continue
		var tex := _texs[int(p["variant"])]
		var sc := _effective_scale(p, a)
		var sx := -sc if bool(p["flip"]) else sc
		var col := _snow_tint(0.86 * a)
		canvas.draw_set_transform(p["pos"] as Vector2, float(p["rot"]), Vector2(sx, sc * 0.5))
		canvas.draw_texture(tex, Vector2(-half, -half), col)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _scan_caps_2d(map: VltkMap, center: Vector2, view: Vector2) -> void:
	_cap_targets.clear()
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
				var reg := sp.region_rect if sp.region_enabled else Rect2(Vector2.ZERO, sp.texture.get_size())
				if reg.size.x < 28.0 or reg.size.y < 24.0:
					continue
				var is_tree := is_plant or (not above and kind == "" and absf(sp.global_transform.x.y) <= 0.01 and _is_green_tex(sp.texture))
				if not above and not is_tree:
					## Nhà nguyên khối hoặc cấu trúc cao ở objects_root: cũng cho bám tuyết phần mái trên
					if reg.size.x < 56.0 or reg.size.y < 56.0:
						continue
				var cap := _snow_cap_tex(sp.texture, is_tree)
				if cap == null:
					continue
				var dst := sp.offset - (reg.size * 0.5 if sp.centered else Vector2.ZERO)
				_cap_targets.append({
					"sp": sp,
					"tex": sp.texture,
					"cap": cap,
					"reg": reg,
					"dst": dst,
				})

func _draw_caps_2d(canvas: Node2D) -> void:
	if _cap_targets.is_empty():
		return
	var col := _snow_tint(clampf(amount * 1.15, 0.0, 0.94))
	var inv := canvas.global_transform.affine_inverse()
	for it in _cap_targets:
		var sp: Sprite2D = it["sp"]
		if not is_instance_valid(sp) or not sp.is_visible_in_tree():
			continue
		var tex: Texture2D = it["tex"]
		var cap: Texture2D = it["cap"]
		var reg: Rect2 = it["reg"]
		var ratio := Vector2(cap.get_size()) / Vector2(tex.get_size())
		var sreg := Rect2(reg.position * ratio, reg.size * ratio)
		canvas.draw_set_transform_matrix(inv * sp.global_transform)
		canvas.draw_texture_rect_region(cap, Rect2(it["dst"] as Vector2, reg.size), sreg, col)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## ---------- 3D (World3DView) ----------

func _sync_3d(three: bool) -> void:
	var cur := World3DView.current if three else null
	if cur != _w3d:
		_clear_3d()
		_w3d = cur

func _update_3d_visuals() -> void:
	if not is_instance_valid(_w3d) or _texs.is_empty():
		return
	var root := _w3d.fx_root()
	for i in range(_sprites3d.size() - 1, -1, -1):   ## sprite đã bị free (đổi map) -> bỏ khỏi danh sách
		if not is_instance_valid(_sprites3d[i]):
			_sprites3d.remove_at(i)
	while _sprites3d.size() < _patches.size():
		var s3n := _make_sprite3d("SnowGround3D")
		root.add_child(s3n)
		_sprites3d.append(s3n)
	for i in _sprites3d.size():
		var s3 := _sprites3d[i]
		if i >= _patches.size():
			s3.visible = false
			continue
		var p = _patches[i]
		var a := _patch_alpha(p)
		if a <= 0.01:
			s3.visible = false
			continue
		s3.visible = true
		s3.texture = _texs[int(p["variant"])]
		var sc := _effective_scale(p, a)
		s3.flip_h = bool(p["flip"])
		s3.position = World3DView.to3d(p["pos"] as Vector2) + Vector3(0, 0.013, 0)
		s3.rotation = Vector3(0.0, -float(p["rot"]), 0.0)
		s3.scale = Vector3(sc, 1.0, sc)
		s3.modulate = _snow_tint(0.88 * a)

	_sync_caps_3d()

func _sync_caps_3d() -> void:
	if not is_instance_valid(_w3d):
		return
	for id in _w3d._statics:
		if _patched_statics.has(id):
			continue
		var sroot = _w3d._statics[id]
		if sroot == null or not is_instance_valid(sroot):
			continue
		_patched_statics[id] = true
		var above := bool(sroot.get_meta("above", false))
		var cards: Array = sroot.get_meta("cards", [])
		for c in cards:
			if not (c is MeshInstance3D) or not is_instance_valid(c):
				continue
			var mi := c as MeshInstance3D
			var is_tree := mi.has_meta("wind")
			if not is_tree and not above:
				var h_m := float(mi.get_meta("h", 0.0))
				if mi.has_meta("billboard") or h_m < 0.56:
					continue
			var vsurf := int(mi.get_meta("vsurf", -1))
			if vsurf < 0 or mi.mesh == null:
				continue
			var tex: Texture2D = mi.get_meta("tex", null)
			if tex == null:
				continue
			var cap_tex := _snow_cap_tex(tex, is_tree)
			if cap_tex == null:
				continue
			var cap_mesh := ArrayMesh.new()
			cap_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mi.mesh.surface_get_arrays(vsurf))
			var cap_mi := MeshInstance3D.new()
			cap_mi.name = "SnowCap3D"
			cap_mi.mesh = cap_mesh
			cap_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			cap_mi.position = Vector3(0.0, 0.0, 0.008) if is_tree else Vector3(0.0, 0.008, 0.005)
			var mat: Material
			if is_tree:
				cap_mi.extra_cull_margin = 0.5
				var sm := ShaderMaterial.new()
				sm.shader = TREE_WIND_SNOW_SHADER
				sm.render_priority = 1
				sm.set_shader_parameter("tex", tex)
				sm.set_shader_parameter("snow_tex", cap_tex)
				mat = sm
			else:
				var m := StandardMaterial3D.new()
				m.albedo_texture = cap_tex
				m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				m.cull_mode = BaseMaterial3D.CULL_DISABLED
				m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
				m.render_priority = 1
				mat = m
			cap_mi.material_override = mat
			mi.add_child(cap_mi)
			_caps3d.append({"parent": mi, "cap": cap_mi, "mat": mat, "is_tree": is_tree})

	var snow_a := clampf(amount * 1.15, 0.0, 0.94)
	var base_tint := _snow_tint(snow_a)
	var j := _caps3d.size() - 1
	while j >= 0:
		var e: Dictionary = _caps3d[j]
		## Không gán thẳng vào biến có kiểu: node đã bị free (đổi map / đổi mùa) sẽ báo "assign invalid previously freed instance".
		var parent: Variant = e["parent"]
		var cap_v: Variant = e["cap"]
		if not is_instance_valid(parent) or not is_instance_valid(cap_v):
			_caps3d.remove_at(j)
			j -= 1
			continue
		var cap := cap_v as MeshInstance3D
		cap.visible = snow_a > 0.01
		if cap.visible:
			if bool(e["is_tree"]):
				(e["mat"] as ShaderMaterial).set_shader_parameter("snow_tint", base_tint)
			else:
				(e["mat"] as StandardMaterial3D).albedo_color = base_tint
		j -= 1

func _clear_visuals() -> void:
	if _layer2d != null and is_instance_valid(_layer2d):
		_layer2d.visible = false
	if _cap_layer2d != null and is_instance_valid(_cap_layer2d):
		_cap_layer2d.visible = false
	for s3 in _sprites3d:
		if is_instance_valid(s3):
			s3.visible = false
	for e in _caps3d:
		if is_instance_valid(e["cap"]):
			(e["cap"] as MeshInstance3D).visible = false

func _clear_3d() -> void:
	for s3 in _sprites3d:
		if is_instance_valid(s3):
			s3.queue_free()
	_sprites3d.clear()
	for e in _caps3d:
		if is_instance_valid(e["cap"]):
			(e["cap"] as MeshInstance3D).queue_free()
	_caps3d.clear()
	_patched_statics.clear()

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

## ---------- sinh ảnh bãi tuyết & mũ tuyết (cache 1 lần) ----------

func _ensure_textures() -> void:
	if not _texs.is_empty():
		return
	for v in VARIANT_COUNT:
		_texs.append(_build_snow_patch_tex(v))

static func _hash2(ix: int, iy: int, seed_v: int) -> float:
	var n := (ix * 374761393 + iy * 668265263 + seed_v * 1442695041) & 0x7fffffff
	n = (n ^ (n >> 13)) * 1274126177
	return float((n ^ (n >> 16)) & 0xffff) / 65535.0

static func _vnoise(x: float, y: float, seed_v: int) -> float:
	var ix := floori(x)
	var iy := floori(y)
	var fx := x - float(ix)
	var fy := y - float(iy)
	var ux := fx * fx * (3.0 - 2.0 * fx)
	var uy := fy * fy * (3.0 - 2.0 * fy)
	var a := _hash2(ix, iy, seed_v)
	var b := _hash2(ix + 1, iy, seed_v)
	var c := _hash2(ix, iy + 1, seed_v)
	var d := _hash2(ix + 1, iy + 1, seed_v)
	return lerpf(lerpf(a, b, ux), lerpf(c, d, ux), uy)

static func _fbm2(x: float, y: float, seed_v: int) -> float:
	var v := _vnoise(x, y, seed_v) * 0.55
	v += _vnoise(x * 2.13 + 7.3, y * 2.13 + 3.1, seed_v + 17) * 0.30
	v += _vnoise(x * 4.41 + 19.1, y * 4.41 + 11.7, seed_v + 31) * 0.15
	return v

static func _build_snow_patch_tex(variant: int) -> ImageTexture:
	var img := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8)
	var half := float(TEX_SIZE) * 0.5
	var p1 := float(variant) * 1.37
	var p2 := float(variant) * 2.41 + 0.8
	var p3 := float(variant) * 0.93 + 2.1
	var seed_v := 101 + variant * 53
	for y in TEX_SIZE:
		for x in TEX_SIZE:
			var dx := (float(x) + 0.5 - half) / (half * 0.80)
			var dy := (float(y) + 0.5 - half) / (half * 0.80)
			var ang := atan2(dy, dx)
			var r := sqrt(dx * dx + dy * dy)
			var n := _fbm2(float(x) * 0.085, float(y) * 0.085, seed_v)
			var lobe := 0.88 + 0.18 * sin(ang * 2.0 + p1) + 0.12 * cos(ang * 3.0 - p2) + 0.07 * sin(ang * 5.0 + p3) + (n - 0.5) * 0.32
			var rn := r / maxf(lobe, 0.35)
			if rn >= 1.0:
				continue
			var edge := smoothstep(1.0, 0.48, rn)
			var a := clampf(edge * (0.88 + 0.12 * n), 0.0, 1.0)
			if a <= 0.01:
				continue
			var shade := clampf(smoothstep(0.95, 0.22, rn) * 0.78 + n * 0.22, 0.0, 1.0)
			var cr := lerpf(0.95, 1.0, shade)
			var cg := lerpf(0.965, 1.0, shade)
			var cb := lerpf(0.985, 1.0, shade)
			img.set_pixel(x, y, Color(cr, cg, cb, a))
	return ImageTexture.create_from_image(img)

static func _is_green_tex(tex: Texture2D) -> bool:
	if tex == null:
		return false
	var key := tex.get_rid().get_id()
	if not _green_cache.has(key):
		var img := tex.get_image()
		var ok := false
		if img != null and not img.is_empty():
			if img.is_compressed():
				img.decompress()
			var r_acc := 0.0
			var g_acc := 0.0
			var b_acc := 0.0
			var cnt := 0
			var sx := maxi(1, img.get_width() / 24)
			var sy := maxi(1, img.get_height() / 24)
			for y in range(0, img.get_height(), sy):
				for x in range(0, img.get_width(), sx):
					var c := img.get_pixel(x, y)
					if c.a > 0.5:
						r_acc += c.r
						g_acc += c.g
						b_acc += c.b
						cnt += 1
			ok = cnt > 0 and g_acc > r_acc * 1.04 and g_acc > b_acc * 1.1
		_green_cache[key] = ok
	return bool(_green_cache[key])

static func _snow_cap_tex(tex: Texture2D, is_tree: bool) -> ImageTexture:
	if tex == null:
		return null
	var key := "%d_%s" % [tex.get_rid().get_id(), is_tree]
	if _cap_cache.has(key):
		return _cap_cache[key]
	var img := tex.get_image()
	if img == null or img.is_empty():
		_cap_cache[key] = null
		return null
	if img.is_compressed():
		img.decompress()
	var w := img.get_width()
	var h := img.get_height()
	if w < 16 or h < 16:
		_cap_cache[key] = null
		return null

	var step := 2 if maxi(w, h) > 256 else 1
	var cw := ceili(float(w) / step)
	var ch := ceili(float(h) / step)
	var y_top := PackedInt32Array()
	y_top.resize(cw)
	y_top.fill(-1)
	var y_bot := -1
	for cx in cw:
		var px := mini(w - 1, cx * step)
		for cy in ch:
			var py := mini(h - 1, cy * step)
			if img.get_pixel(px, py).a >= 0.55:
				if y_top[cx] < 0:
					y_top[cx] = cy
				if cy > y_bot:
					y_bot = cy

	if y_bot <= 0:
		_cap_cache[key] = null
		return null

	var out := Image.create(cw, ch, false, Image.FORMAT_RGBA8)
	var drawn := 0
	var max_tree_y := int(float(y_bot) * 0.72)
	var gap_min := maxi(4, ch / 14)

	for cx in cw:
		var yt := y_top[cx]
		if yt < 0:
			continue
		var c0 := maxi(0, cx - 2)
		var c1 := mini(cw - 1, cx + 2)
		var y0 := y_top[c0] if y_top[c0] >= 0 else yt
		var y1 := y_top[c1] if y_top[c1] >= 0 else yt
		var slope := absf(float(y1 - y0)) / maxf(float(c1 - c0), 1.0)
		if not is_tree and slope >= 2.2:
			continue

		var crests: Array[int] = []
		if not is_tree or yt <= max_tree_y:
			crests.append(yt)
		## Với tán cây có nhiều tầng lá hoặc mái 2 tầng: tìm thêm 1 gờ lộ thiên phía dưới
		if is_tree:
			var px := mini(w - 1, cx * step)
			var air := 0
			for cy in range(yt + 2, mini(ch, max_tree_y)):
				var a := img.get_pixel(px, mini(h - 1, cy * step)).a
				if a < 0.25:
					air += 1
				elif a >= 0.55:
					if air >= gap_min:
						crests.append(cy)
						break
					air = 0

		for crest in crests:
			var noise := 0.5 + 0.5 * sin(float(cx) * 0.27 + float(crest) * 0.13) * cos(float(cx) * 0.14)
			var thick: float
			if is_tree:
				thick = clampf((2.6 + 3.8 * noise) / float(step), 1.8, 6.5)
			else:
				thick = clampf((6.8 - slope * 1.9 + 1.4 * noise) / float(step), 2.0, 7.5)
			var iy0 := maxi(0, crest - 1)
			var iy1 := mini(ch - 1, crest + ceili(thick))
			for cy in range(iy0, iy1 + 1):
				var t := clampf(float(cy - crest + 1) / maxf(thick + 1.0, 1.0), 0.0, 1.0)
				var alpha := smoothstep(0.0, 0.28, t) * smoothstep(1.0, 0.55, t) * 0.95
				if alpha <= 0.03:
					continue
				var prev := out.get_pixel(cx, cy)
				if alpha > prev.a:
					var c_snow := Color(
						lerpf(1.0, 0.94, t),
						lerpf(1.0, 0.96, t),
						lerpf(1.0, 0.985, t),
						alpha
					)
					out.set_pixel(cx, cy, c_snow)
					drawn += 1

	if drawn < 12:
		_cap_cache[key] = null
		return null
	var res := ImageTexture.create_from_image(out)
	_cap_cache[key] = res
	return res
