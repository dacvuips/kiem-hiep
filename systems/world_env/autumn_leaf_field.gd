extends Node
class_name AutumnLeafField
## LÁ RỤNG TRÊN NỀN MÙA THU (WorldAmbience):
## - Khi thời tiết là Mùa Thu (WorldClock.Weather.THU), lá phong rụng nằm rải trên nền đất (kết hợp lá rải theo
##   lưới thế giới + lá rơi từ SeasonParticles chạm đất nằm lại đúng vị trí).
## - Khi nhân vật / quái / NPC bước tới, luồng gió bước chân hất tách lá dưới chân sang hai bên rồi đáp lại xuống nền.
## - Hỗ trợ đầy đủ cả 2D (map.ground_root) và 3D (World3DView).

const LEAF_DIR := "res://assets/weather/autumn/leaves/"
const CELL_X := 180.0
const CELL_Y := 96.0
const MARGIN := 320.0
const MAX_LEAVES := 260
const FADE_IN_SEC := 2.0
const FADE_OUT_SEC := 4.5
const STEP_RADIUS := 42.0
const STEP_IMPULSE := 145.0
const GROUND_DRAG := 4.8

var target := 0.0
var amount := 0.0
var ambient := Color.WHITE

var _texs: Array[Texture2D] = []
var _leaves: Array = []           ## [{pos, vel, z, vz, rot, vrot, sc, tex, life, max_life, cell_key}]
var _seen_cells := {}             ## Vector2i -> true (các ô lưới đã rải lá)
var _prev_actors := {}            ## instance_id -> Vector2
var _layer2d: Node2D = null
var _sprites3d: Array[Sprite3D] = []
var _w3d: World3DView = null
var _rng := RandomNumberGenerator.new()

class _LeafCanvas2D extends Node2D:
	var owner_field: AutumnLeafField
	func _draw() -> void:
		if owner_field != null:
			owner_field._draw_2d(self)

func _ready() -> void:
	name = "AutumnLeafField"
	_rng.randomize()

func update_state(delta: float, want_target: float, p_ambient: Color) -> void:
	target = clampf(want_target, 0.0, 1.0)
	ambient = p_ambient
	var rate := (1.0 / FADE_IN_SEC) if target > amount else (1.0 / FADE_OUT_SEC)
	amount = move_toward(amount, target, delta * rate)

	var map := _map()
	if amount <= 0.001 or map == null:
		if _layer2d != null or not _sprites3d.is_empty():
			_clear_visuals()
		_leaves.clear()
		_seen_cells.clear()
		_prev_actors.clear()
		return

	_ensure_textures()
	if _texs.is_empty():
		return

	var three := World3DView.is_active()
	_ensure_layer2d(map, not three)
	_sync_3d(three)

	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return
	var zoom := maxf(cam.zoom.x, 0.05)
	var view := get_viewport().get_visible_rect().size / zoom
	var center := cam.get_screen_center_position()

	_populate_grid(map, center, view)
	_prune_far(center, view)
	_step_actors(delta)
	_step_leaves(delta)

	if three:
		_update_3d_visuals()
	elif is_instance_valid(_layer2d):
		_layer2d.queue_redraw()

## Thêm 1 chiếc lá vừa rơi từ trên không chạm đất (gọi từ SeasonParticles khi lá chạm đất).
func add_fallen_leaf(pos: Vector2, tex: Texture2D, sc: float, rot: float) -> void:
	if target <= 0.05:
		return
	var map := _map()
	if map == null or map.is_blocked(pos):
		return
	_ensure_textures()
	var use_tex := tex if tex != null else (_texs[_rng.randi() % _texs.size()] if not _texs.is_empty() else null)
	if use_tex == null:
		return
	if _leaves.size() >= MAX_LEAVES:
		## Ưu tiên thay thế lá già nhất nếu đã đầy
		_leaves.pop_front()
	_leaves.append({
		"pos": pos,
		"vel": Vector2.ZERO,
		"z": 0.0,
		"vz": 0.0,
		"rot": rot,
		"vrot": 0.0,
		"sc": clampf(sc, 0.24, 0.52),
		"tex": use_tex,
		"age": 0.0,
		"life": _rng.randf_range(18.0, 32.0),
		"from_air": true,
	})

func _map() -> VltkMap:
	var w := VltkWorld.current
	if w == null or not is_instance_valid(w) or w.map == null or not is_instance_valid(w.map):
		return null
	return w.map

func _ensure_layer2d(map: VltkMap, show_2d: bool) -> void:
	if _layer2d == null or not is_instance_valid(_layer2d) or _layer2d.get_parent() != map.ground_root:
		if _layer2d != null and is_instance_valid(_layer2d):
			_layer2d.queue_free()
		var c := _LeafCanvas2D.new()
		c.name = "AutumnLeafLayer"
		c.owner_field = self
		c.z_index = 2
		map.ground_root.add_child(c)
		_layer2d = c
	_layer2d.visible = show_2d

func _populate_grid(map: VltkMap, center: Vector2, view: Vector2) -> void:
	var half := view * 0.5 + Vector2(MARGIN, MARGIN)
	var x0 := floori((center.x - half.x) / CELL_X)
	var x1 := floori((center.x + half.x) / CELL_X)
	var y0 := floori((center.y - half.y) / CELL_Y)
	var y1 := floori((center.y + half.y) / CELL_Y)
	for cy in range(y0, y1 + 1):
		for cx in range(x0, x1 + 1):
			var cell := Vector2i(cx, cy)
			if _seen_cells.has(cell):
				continue
			_seen_cells[cell] = true
			if _leaves.size() >= MAX_LEAVES:
				continue
			var r := RandomNumberGenerator.new()
			r.seed = hash(cell) ^ 0xA7741
			var count := 0
			var roll := r.randf()
			if roll < 0.72:
				count = 1 + (r.randi() % 3)
			for k in count:
				if _leaves.size() >= MAX_LEAVES:
					break
				var pos := Vector2(
					(float(cx) + 0.5 + r.randf_range(-0.42, 0.42)) * CELL_X,
					(float(cy) + 0.5 + r.randf_range(-0.42, 0.42)) * CELL_Y
				)
				if map.is_blocked(pos):
					continue
				_leaves.append({
					"pos": pos,
					"vel": Vector2.ZERO,
					"z": 0.0,
					"vz": 0.0,
					"rot": r.randf() * TAU,
					"vrot": 0.0,
					"sc": r.randf_range(0.24, 0.46),
					"tex": _texs[r.randi() % _texs.size()],
					"age": 0.0,
					"life": -1.0,
					"from_air": false,
					"cell": cell,
				})

func _prune_far(center: Vector2, view: Vector2) -> void:
	var rx := view.x * 0.5 + MARGIN + 180.0
	var ry := view.y * 0.5 + MARGIN + 180.0
	var i := _leaves.size() - 1
	while i >= 0:
		var lf: Dictionary = _leaves[i]
		var p: Vector2 = lf["pos"]
		if absf(p.x - center.x) > rx or absf(p.y - center.y) > ry:
			if lf.has("cell"):
				_seen_cells.erase(lf["cell"])
			_leaves.remove_at(i)
		i -= 1
	for cell in _seen_cells.keys():
		var c: Vector2i = cell
		var cp := Vector2((float(c.x) + 0.5) * CELL_X, (float(c.y) + 0.5) * CELL_Y)
		if absf(cp.x - center.x) > rx + CELL_X or absf(cp.y - center.y) > ry + CELL_Y:
			_seen_cells.erase(cell)

func _step_actors(delta: float) -> void:
	if delta <= 0.0001 or _leaves.is_empty():
		return
	var seen := {}
	var movers: Array = []   ## [{pos: Vector2, dir: Vector2, speed: float}]
	for g in ["player", "other_players", "allies", "enemies", "npc_actor"]:
		for n in get_tree().get_nodes_in_group(g):
			if not (n is Node2D) or not (n as Node2D).is_visible_in_tree():
				continue
			var id := n.get_instance_id()
			if seen.has(id):
				continue
			seen[id] = true
			var pos := VltkMath.ground_of(n)
			var prev: Vector2 = _prev_actors.get(id, pos)
			var diff := pos - prev
			_prev_actors[id] = pos
			var dist := diff.length()
			if dist > 1.2 and dist < 320.0:
				movers.append({
					"pos": pos,
					"dir": diff / dist,
					"speed": clampf(dist / maxf(delta, 0.016), 40.0, 420.0),
				})
	for id in _prev_actors.keys():
		if not seen.has(id):
			_prev_actors.erase(id)

	if movers.is_empty():
		return

	var r2 := STEP_RADIUS * STEP_RADIUS
	for lf in _leaves:
		var lpos: Vector2 = lf["pos"]
		for mv in movers:
			var mpos: Vector2 = mv["pos"]
			var d := lpos - mpos
			## Quy đổi về vòng tròn trên mặt đất isometric (y nén 0.5 -> nhân 1.8)
			var iso_d2 := d.x * d.x + (d.y * 1.8) * (d.y * 1.8)
			if iso_d2 > r2:
				continue
			var k := 1.0 - sqrt(iso_d2) / STEP_RADIUS
			var mdir: Vector2 = mv["dir"]
			var side := Vector2(-mdir.y, mdir.x)
			## Tách sang trái hoặc phải theo vị trí tương đối so với hướng bước
			var side_sign := signf(d.dot(side))
			if absf(side_sign) < 0.01:
				side_sign = 1.0 if (_rng.randf() < 0.5) else -1.0
			var away := (d.normalized() if d.length_squared() > 4.0 else side * side_sign)
			var push_dir := (away * 0.65 + side * side_sign * 0.55 + mdir * 0.15).normalized()
			var spd_fac := clampf(float(mv["speed"]) / 220.0, 0.6, 1.6)
			var imp := STEP_IMPULSE * (0.45 + 0.75 * k) * spd_fac
			var vel: Vector2 = lf["vel"]
			vel += push_dir * imp * clampf(delta * 14.0, 0.25, 1.0)
			## Giới hạn tốc độ tối đa để lá không văng quá xa
			if vel.length() > 190.0:
				vel = vel.normalized() * 190.0
			lf["vel"] = vel
			if float(lf["z"]) <= 0.5:
				lf["vz"] = maxf(float(lf["vz"]), _rng.randf_range(26.0, 56.0) * (0.5 + 0.5 * k))
			lf["vrot"] = clampf(float(lf["vrot"]) + side_sign * _rng.randf_range(3.0, 7.5) * delta * 12.0, -9.0, 9.0)

func _step_leaves(delta: float) -> void:
	var damp := exp(-GROUND_DRAG * delta)
	var i := _leaves.size() - 1
	while i >= 0:
		var lf: Dictionary = _leaves[i]
		lf["age"] = float(lf["age"]) + delta
		var life := float(lf["life"])
		if life > 0.0 and float(lf["age"]) >= life:
			_leaves.remove_at(i)
			i -= 1
			continue
		var vel: Vector2 = lf["vel"]
		if vel.length_squared() > 0.25:
			lf["pos"] = (lf["pos"] as Vector2) + vel * delta
			lf["vel"] = vel * damp
		else:
			lf["vel"] = Vector2.ZERO
		var z := float(lf["z"])
		var vz := float(lf["vz"])
		if z > 0.0 or vz > 0.0:
			vz -= 210.0 * delta
			z += vz * delta
			if z <= 0.0:
				z = 0.0
				vz = 0.0
			lf["z"] = z
			lf["vz"] = vz
		var vrot := float(lf["vrot"])
		if absf(vrot) > 0.02:
			lf["rot"] = float(lf["rot"]) + vrot * delta
			lf["vrot"] = vrot * damp
		else:
			lf["vrot"] = 0.0
		i -= 1

func _leaf_alpha(lf: Dictionary) -> float:
	var a := amount
	var age := float(lf["age"])
	var life := float(lf["life"])
	if bool(lf.get("from_air", false)):
		if life > 0.0 and age > life - 2.5:
			a *= clampf((life - age) / 2.5, 0.0, 1.0)
	else:
		a *= clampf(age / 0.8, 0.0, 1.0)
	return a

## ---------- 2D ----------

func _draw_2d(canvas: Node2D) -> void:
	for lf in _leaves:
		var a := _leaf_alpha(lf)
		if a <= 0.01:
			continue
		var tex: Texture2D = lf["tex"]
		if tex == null:
			continue
		var p: Vector2 = (lf["pos"] as Vector2) - Vector2(0.0, float(lf["z"]) * 0.866)
		var sc := float(lf["sc"])
		var sz := tex.get_size()
		var col := Color(ambient.r, ambient.g, ambient.b, 0.92 * a)
		canvas.draw_set_transform(p, float(lf["rot"]), Vector2(sc, sc * 0.52))
		canvas.draw_texture_rect(tex, Rect2(-sz * 0.5, sz), false, col)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## ---------- 3D (World3DView) ----------

func _sync_3d(three: bool) -> void:
	var cur := World3DView.current if three else null
	if cur != _w3d:
		_clear_3d()
		_w3d = cur

func _update_3d_visuals() -> void:
	if _w3d == null:
		return
	var root := _w3d.fx_root()
	while _sprites3d.size() < _leaves.size():
		var s3 := _make_sprite3d("AutumnLeaf3D")
		root.add_child(s3)
		_sprites3d.append(s3)
	for i in _sprites3d.size():
		var s3 := _sprites3d[i]
		if i >= _leaves.size():
			s3.visible = false
			continue
		var lf: Dictionary = _leaves[i]
		var a := _leaf_alpha(lf)
		if a <= 0.01:
			s3.visible = false
			continue
		var tex: Texture2D = lf["tex"]
		if tex == null:
			s3.visible = false
			continue
		s3.visible = true
		s3.texture = tex
		var sc := float(lf["sc"])
		var z := float(lf["z"])
		s3.position = World3DView.to3d(lf["pos"] as Vector2) + Vector3(0.0, 0.013 + z * World3DView.PX, 0.0)
		s3.rotation = Vector3(0.0, -float(lf["rot"]), 0.0)
		s3.scale = Vector3(sc, 1.0, sc)
		s3.modulate = Color(ambient.r, ambient.g, ambient.b, 0.92 * a)

func _clear_visuals() -> void:
	if _layer2d != null and is_instance_valid(_layer2d):
		_layer2d.visible = false
	for s3 in _sprites3d:
		if is_instance_valid(s3):
			s3.visible = false

func _clear_3d() -> void:
	for s3 in _sprites3d:
		if is_instance_valid(s3):
			s3.queue_free()
	_sprites3d.clear()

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

func _ensure_textures() -> void:
	if not _texs.is_empty():
		return
	var d := DirAccess.open(LEAF_DIR)
	if d == null:
		return
	for f in d.get_files():
		var fn := f.trim_suffix(".import").trim_suffix(".remap")
		if not fn.ends_with(".png"):
			continue
		var t := load(LEAF_DIR + fn) as Texture2D
		if t != null and not _texs.has(t):
			_texs.append(t)
		if _texs.size() >= 24:
			break
