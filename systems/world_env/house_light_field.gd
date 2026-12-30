extends Node
class_name HouseLightField
## ÁNH ĐÈN TRONG CÁC NGÔI NHÀ KHI TRỜI TỐI (WorldAmbience):
## - Tắt hoàn toàn ban ngày; sáng ấm dần khi hoàng hôn và rực rỡ vào ban đêm.
## - Tự nhận diện các ngôi nhà 3D (.glb có cả node mái `roof*` và tường `wall*`) để trích đúng:
##   1. Vị trí mặt tiền (`wall_front` / `wall_body` / `wall_1`), hướng rọi ra ngoài (`out_dir`) và cửa tầng 2 nếu nhà cao.
##   2. Đèn `SpotLight3D` đổ bóng thật (`shadow_enabled = true`, tối đa MAX_SPOTS nhà gần nhất) rọi từ cửa nhà ra hiên & sân ->
##      cột hiên, khung cửa, nhân vật, ngựa và quái đi qua đều ĐỔ BÓNG THẬT theo tia đèn hắt ra ngoài!
##   3. Quầng đèn dầu / lồng đèn ấm sáng rực tại cửa chính & cửa sổ (`HouseLamps3D`, 1 draw call) + chùm sáng hắt xiên ra hiên
##      (`HouseBeams3D`, 1 draw call), chập chờn nhẹ như ánh đèn dầu cổ trang.
##   4. Cấp nguồn sáng cho `WorldAmbience._collect_lights()` để xuyên qua màn tối đêm (cả 2D lẫn 3D), giúp nhà ở xa vẫn rực ấm.
## - Hỗ trợ đầy đủ cả chế độ 2D (quầng sáng cửa sổ + vệt sáng hắt xuống sân).

const MAX_SPOTS := 6               ## số đèn SpotLight3D đổ bóng thật đồng thời (6 nhà gần camera nhất -> giữ 60 FPS)
const MAX_LAMPS := 96              ## số quầng đèn cửa sổ/cửa chính 3D (MultiMesh, 1 draw call)
const MAX_BEAMS := 64              ## số chùm sáng hắt xiên ra ngoài sân 3D (MultiMesh, 1 draw call)
const MAX_WORLD_LIGHTS := 16       ## số nón sáng cửa nhà gửi cho WorldLight3D / WorldLight (2D)
const SCAN_SEC := 0.45
const SPOT_RANGE := 8.0            ## tầm chiếu xa của SpotLight3D đổ bóng (m)
const LIGHT_RANGE_M := 22.0        ## tầm quét các ngôi nhà sáng đèn quanh camera (m)
const HOUSE_LIGHT_COLOR := Color(1.0, 0.78, 0.44)

const LAMP_SHADER_3D := preload("res://systems/world_env/house_lamp_3d.gdshader")
const BEAM_SHADER_3D := preload("res://systems/world_env/house_beam_3d.gdshader")

var night_amount := 0.0            ## 0 = ban ngày (tắt), 1 = đêm sâu (sáng rực)

var _w3d: World3DView = null
var _t := 0.0
var _scan_t := 0.0
var _house_cache := {}             ## instance_id -> Dictionary | null (rỗng nếu không phải nhà)
var _houses_3d: Array = []         ## [{src, spot_pos, out_dir, light_pos, lamps: [{pos, size, warmth, phase}], beams: [{pos, out_dir, len, w, warmth, phase}]}]
var _houses_2d: Array = []         ## [{src, pos, spill_pos, w, h, phase, warmth}]
var _spots: Array[SpotLight3D] = []
var _lamp_mm3d: MultiMeshInstance3D = null
var _beam_mm3d: MultiMeshInstance3D = null
var _layer2d: Node2D = null

class _HouseLightCanvas2D extends Node2D:
	var owner_field: HouseLightField
	func _draw() -> void:
		if owner_field != null:
			owner_field._draw_2d(self)

func _ready() -> void:
	name = "HouseLightField"

func update_state(delta: float, dark: float, indoor: bool) -> void:
	var target := 0.0 if indoor else smoothstep(0.16, 0.68, dark)
	night_amount = move_toward(night_amount, target, delta * 1.4)
	var map := _map()
	if night_amount <= 0.005 or map == null:
		_hide_visuals()
		return
	_t += delta
	var three := World3DView.is_active()
	_ensure_layer2d(map, not three)
	_sync_3d(three)

	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return
	var zoom := maxf(cam.zoom.x, 0.05)
	var view := get_viewport().get_visible_rect().size / zoom
	var center := cam.get_screen_center_position()

	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = SCAN_SEC
		if three:
			_scan_houses_3d(World3DView.to3d(center))
		else:
			_scan_houses_2d(map, center, view)

	if three:
		_update_3d_visuals(World3DView.to3d(center))
	elif is_instance_valid(_layer2d):
		_layer2d.queue_redraw()

## Trả danh sách nón sáng chiếu ĐỊNH HƯỚNG từ cửa nhà ra ngoài sân (3D) — KHÔNG chiếu tròn từ trên trời xuống mái nhà!
## [{pos: Vector4(x, y, z, range_m), dir: Vector4(out_x, out_z, cos_outer, strength)}]
func get_spot_lights_3d() -> Array:
	var res: Array = []
	if night_amount <= 0.01 or not is_instance_valid(_w3d):
		return res
	var faded: Dictionary = _w3d._faded
	for h in _houses_3d:
		var src: Variant = h.get("src")
		if src == null or not is_instance_valid(src):
			continue
		var sr := src as Node3D
		if not sr.is_visible_in_tree() or faded.has(sr.get_instance_id()):
			continue
		var ph := float(h["phase"])
		var flick := 0.94 + 0.06 * sin(_t * 5.0 + ph)
		var sp: Vector3 = h["spot_pos"]
		var od: Vector3 = h["out_dir"]
		var rng_m := clampf(float(h["r_px"]) * World3DView.PX * 1.45, 4.8, 7.2)
		res.append({
			"pos": Vector4(sp.x, sp.y, sp.z, rng_m),
			"dir": Vector4(od.x, od.z, 0.56, clampf(night_amount * 0.92 * flick, 0.0, 0.96)),
		})
		if res.size() >= MAX_WORLD_LIGHTS:
			break
	return res

## Trả nguồn sáng 2D cho WorldAmbience._collect_lights() (chỉ 2D; 3D dùng nón chiếu định hướng get_spot_lights_3d).
func get_world_lights(use_3d: bool) -> Array:
	var res: Array = []
	if night_amount <= 0.01 or use_3d:
		return res
	for h in _houses_2d:
		var src2: Variant = h.get("src")
		if src2 == null or not is_instance_valid(src2):
			continue
		var n2 := src2 as Node2D
		if not n2.is_visible_in_tree() or n2.modulate.a < 0.35:
			continue
		var ph := float(h["phase"])
		var flick := 0.94 + 0.06 * sin(_t * 5.0 + ph)
		res.append({
			"pos2": h["spill_pos"] as Vector2,
			"r_px": float(h["r_px"]),
			"strength": clampf(night_amount * 0.85 * flick, 0.0, 0.92),
			"color": HOUSE_LIGHT_COLOR,
		})
		if res.size() >= MAX_WORLD_LIGHTS:
			break
	return res

func _map() -> VltkMap:
	var w := VltkWorld.current
	if w == null or not is_instance_valid(w) or w.map == null or not is_instance_valid(w.map):
		return null
	return w.map

func _ensure_layer2d(map: VltkMap, show_2d: bool) -> void:
	var parent := map.above_root if map.above_root != null else map.objects_root
	if _layer2d == null or not is_instance_valid(_layer2d) or _layer2d.get_parent() != parent:
		if _layer2d != null and is_instance_valid(_layer2d):
			_layer2d.queue_free()
		var c := _HouseLightCanvas2D.new()
		c.name = "HouseLights2D"
		c.owner_field = self
		c.z_index = 8
		var mat := CanvasItemMaterial.new()
		mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		c.material = mat
		parent.add_child(c)
		_layer2d = c
	_layer2d.visible = show_2d

func _sync_3d(three: bool) -> void:
	var cur := World3DView.current if three else null
	if cur != _w3d:
		_clear_3d()
		_w3d = cur
		_scan_t = 0.0

## ---------- 3D: trích mặt tiền ngôi nhà .glb + SpotLight đổ bóng + quầng đèn & tia hắt ----------

func _extract_house_3d(sr: Node3D) -> Variant:
	var id := sr.get_instance_id()
	if _house_cache.has(id):
		return _house_cache[id]
	var has_roof := false
	var wall_meshes: Array = []   ## [{mi, nm, is_front}]
	var min_x := 1e9
	var max_x := -1e9
	var min_y := 1e9
	var max_y := -1e9
	var min_z := 1e9
	var max_z := -1e9
	var stack: Array[Node] = [sr]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			var nm := str(mi.name).to_lower()
			if mi.visible and mi.mesh != null \
					and mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY \
					and nm != "snowcap3d" and not nm.ends_with("_bong") \
					and not ("leftover" in nm):
				if ("roof" in nm) or ("eave" in nm) or ("awning" in nm):
					has_roof = true
				var wb := mi.global_transform * mi.mesh.get_aabb()
				min_x = minf(min_x, wb.position.x)
				max_x = maxf(max_x, wb.end.x)
				min_y = minf(min_y, wb.position.y)
				max_y = maxf(max_y, wb.end.y)
				min_z = minf(min_z, wb.position.z)
				max_z = maxf(max_z, wb.end.z)
				if ("wall" in nm) and not ("hidden" in nm) and not ("back" in nm):
					wall_meshes.append({"mi": mi, "nm": nm, "is_front": ("front" in nm)})
		for ch in cur.get_children():
			stack.append(ch)
	var span_y := max_y - min_y
	var span_xz := maxf(max_x - min_x, max_z - min_z)
	## Chỉ gắn đèn cho NGÔI NHÀ thật (có cả mái `roof*` lẫn tường `wall*`, đủ cao/rộng — loại vách đá, cổng trống, hàng rào)
	if not has_roof or wall_meshes.is_empty() or span_y < 1.35 or span_xz < 1.4:
		_house_cache[id] = null
		return null

	var hcx := (min_x + max_x) * 0.5
	var hcz := (min_z + max_z) * 0.5
	var front_only := wall_meshes.filter(func(e: Dictionary) -> bool: return bool(e["is_front"]))
	var use_walls: Array = front_only if not front_only.is_empty() else wall_meshes

	## Tính tâm mặt tiền, bề rộng mặt tiền và pháp tuyến hướng thẳng từ trong nhà ra ngoài sân
	var tot_a := 0.0
	var sx := 0.0
	var sy := 0.0
	var sz := 0.0
	var onx := 0.0
	var onz := 0.0
	var face_pts: Array[Vector3] = []
	for e in use_walls:
		var mi: MeshInstance3D = e["mi"]
		var xf := mi.global_transform
		var m := mi.mesh
		for si in m.get_surface_count():
			var arr := m.surface_get_arrays(si)
			if arr.is_empty() or not (arr[Mesh.ARRAY_VERTEX] is PackedVector3Array):
				continue
			var va := arr[Mesh.ARRAY_VERTEX] as PackedVector3Array
			var idx_v: Variant = arr[Mesh.ARRAY_INDEX]
			var has_idx := (idx_v is PackedInt32Array) and not (idx_v as PackedInt32Array).is_empty()
			var ia: PackedInt32Array = idx_v if has_idx else PackedInt32Array()
			var tcnt := (ia.size() / 3) if has_idx else (va.size() / 3)
			var step := maxi(1, tcnt / 300)
			for ti in range(0, tcnt, step):
				var i0 := ia[ti * 3] if has_idx else (ti * 3)
				var i1 := ia[ti * 3 + 1] if has_idx else (ti * 3 + 1)
				var i2 := ia[ti * 3 + 2] if has_idx else (ti * 3 + 2)
				var wa := xf * va[i0]
				var wb := xf * va[i1]
				var wc := xf * va[i2]
				var n := (wb - wa).cross(wc - wa)
				var area := n.length()
				if area < 1e-4 or absf(n.y / area) > 0.35:
					continue
				var hl := sqrt(n.x * n.x + n.z * n.z)
				if hl < 1e-5:
					continue
				var ox := n.x / hl
				var oz := n.z / hl
				var ctr := (wa + wb + wc) / 3.0
				if (ctr.x - hcx) * ox + (ctr.z - hcz) * oz < 0.0:
					ox = -ox
					oz = -oz
				if front_only.is_empty() and oz < 0.05:
					continue
				tot_a += area
				sx += ctr.x * area
				sy += ctr.y * area
				sz += ctr.z * area
				onx += ox * area
				onz += oz * area
				face_pts.append(ctr)
	if tot_a < 1e-3:
		_house_cache[id] = null
		return null

	var fx := sx / tot_a
	var fz := sz / tot_a
	var out_dir := Vector3(onx, 0.0, onz)
	if out_dir.length_squared() < 1e-4:
		out_dir = Vector3(0.0, 0.0, 1.0)
	else:
		out_dir = out_dir.normalized()
	var tangent := Vector3(-out_dir.z, 0.0, out_dir.x)

	## Đo bề rộng mặt tiền dọc theo hướng tiếp tuyến để rải cửa chính + cửa sổ cân đối
	var u_min := 1e9
	var u_max := -1e9
	for fp in face_pts:
		var u := (fp.x - fx) * tangent.x + (fp.z - fz) * tangent.z
		if u < u_min:
			u_min = u
		if u > u_max:
			u_max = u
	var wall_w := clampf(u_max - u_min, 0.8, 7.5)
	var base_y := maxf(0.0, min_y)
	var door_y := clampf(base_y + 1.25, base_y + 0.95, max_y - 0.55)

	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2i(roundi(fx * 10.0), roundi(fz * 10.0))) ^ 0x1A3B
	var base_phase := rng.randf() * TAU
	var warmth := rng.randf_range(0.35, 0.85)

	var lamps: Array = []
	var beams: Array = []
	## Cửa chính + cửa sổ tầng 1
	var win_count := 1 if wall_w < 2.5 else (2 if wall_w < 4.4 else 3)
	for wi in win_count:
		var off_u := 0.0 if win_count == 1 else lerpf(-wall_w * 0.28, wall_w * 0.28, float(wi) / float(win_count - 1))
		var is_main := (win_count == 1) or (win_count == 3 and wi == 1) or (win_count == 2 and wi == 0)
		var ly := door_y + (0.0 if is_main else 0.16)
		var lpos := Vector3(fx, ly, fz) + tangent * off_u + out_dir * 0.14
		lamps.append({
			"pos": lpos,
			"size": 0.62 if is_main else 0.44,
			"warmth": warmth,
			"phase": base_phase + float(wi) * 1.31,
		})
		if is_main or win_count == 2:
			beams.append({
				"pos": Vector3(lpos.x, ly - 0.12, lpos.z),
				"out_dir": out_dir,
				"len": clampf(2.6 + wall_w * 0.28, 2.6, 4.4),
				"w": clampf(1.4 + wall_w * 0.22, 1.4, 2.8),
				"warmth": warmth,
				"phase": base_phase + float(wi) * 0.9,
			})

	## Nhà nhiều tầng (lầu / khách sạn / tháp >= 4.4m): thêm ánh đèn ấm trên cửa sổ tầng 2
	if span_y >= 4.4:
		var y2 := clampf(base_y + 3.25, door_y + 1.5, max_y - 0.9)
		var cnt2 := 1 if wall_w < 3.2 else 2
		for w2 in cnt2:
			var off2 := 0.0 if cnt2 == 1 else lerpf(-wall_w * 0.22, wall_w * 0.22, float(w2))
			var lpos2 := Vector3(fx, y2, fz) + tangent * off2 + out_dir * 0.14
			lamps.append({
				"pos": lpos2,
				"size": 0.44,
				"warmth": clampf(warmth + 0.1, 0.0, 1.0),
				"phase": base_phase + 2.7 + float(w2) * 1.4,
			})

	## Vị trí đặt SpotLight3D (đổ bóng thật): đặt ngay trước khung cửa/cửa sổ 0.36m để cột hiên, nhân vật, ngựa đều đổ bóng rõ
	var spot_pos := Vector3(fx, clampf(door_y + 0.45, base_y + 1.35, max_y - 0.35), fz) + out_dir * 0.36
	## Tâm vòng phá tối đêm (WorldLight3D): đẩy nhẹ ra phía trước hiên để sáng cả mặt tiền nhà lẫn mảnh sân trước cửa
	var light_pos := Vector3(fx, base_y, fz) + out_dir * 1.35
	var r_px := clampf(310.0 + wall_w * 35.0, 320.0, 460.0)
	var entry := {
		"src": sr,
		"spot_pos": spot_pos,
		"out_dir": out_dir,
		"light_pos": light_pos,
		"r_px": r_px,
		"phase": base_phase,
		"warmth": warmth,
		"lamps": lamps,
		"beams": beams,
	}
	_house_cache[id] = entry
	return entry

func _scan_houses_3d(focus3: Vector3) -> void:
	_houses_3d.clear()
	if _w3d == null or not is_instance_valid(_w3d):
		return
	if _house_cache.size() > 512:
		_house_cache.clear()
	var max_d2 := LIGHT_RANGE_M * LIGHT_RANGE_M
	var cands: Array = []
	for id in _w3d._statics:
		var sroot: Variant = _w3d._statics[id]
		if sroot == null or not is_instance_valid(sroot) or not (sroot is Node3D):
			continue
		var sr := sroot as Node3D
		if not sr.is_inside_tree():
			continue
		if not sr.has_meta("layout_owner") and (sr.has_meta("cards") or sr.get_child_count() == 0):
			continue
		var entry: Variant = _extract_house_3d(sr)
		if entry == null:
			continue
		var lp: Vector3 = (entry as Dictionary)["light_pos"]
		var dx := lp.x - focus3.x
		var dz := lp.z - focus3.z
		var d2 := dx * dx + dz * dz
		if d2 > max_d2:
			continue
		cands.append({"d2": d2, "h": entry})
	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["d2"]) < float(b["d2"]))
	for item in cands:
		_houses_3d.append(item["h"])

func _ensure_3d_nodes(root: Node3D) -> void:
	if _lamp_mm3d == null or not is_instance_valid(_lamp_mm3d) or _lamp_mm3d.get_parent() != root:
		if _lamp_mm3d != null and is_instance_valid(_lamp_mm3d):
			_lamp_mm3d.queue_free()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		var q := QuadMesh.new()
		q.size = Vector2(1.0, 1.0)
		mm.mesh = q
		mm.instance_count = MAX_LAMPS
		mm.visible_instance_count = 0
		var mat := ShaderMaterial.new()
		mat.shader = LAMP_SHADER_3D
		mat.render_priority = 4   ## sau WorldLight3D (3) để bóng đèn trong nhà luôn rực sáng ấm áp giữa đêm
		_lamp_mm3d = MultiMeshInstance3D.new()
		_lamp_mm3d.name = "HouseLamps3D"
		_lamp_mm3d.multimesh = mm
		_lamp_mm3d.material_override = mat
		_lamp_mm3d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_lamp_mm3d.custom_aabb = AABB(Vector3(-100000.0, -100.0, -100000.0), Vector3(200000.0, 200.0, 200000.0))
		root.add_child(_lamp_mm3d)
	if _beam_mm3d == null or not is_instance_valid(_beam_mm3d) or _beam_mm3d.get_parent() != root:
		if _beam_mm3d != null and is_instance_valid(_beam_mm3d):
			_beam_mm3d.queue_free()
		var bmm := MultiMesh.new()
		bmm.transform_format = MultiMesh.TRANSFORM_3D
		bmm.use_custom_data = true
		var pm := PlaneMesh.new()
		pm.size = Vector2(1.0, 1.0)
		bmm.mesh = pm
		bmm.instance_count = MAX_BEAMS
		bmm.visible_instance_count = 0
		var bmat := ShaderMaterial.new()
		bmat.shader = BEAM_SHADER_3D
		bmat.render_priority = 4
		_beam_mm3d = MultiMeshInstance3D.new()
		_beam_mm3d.name = "HouseBeams3D"
		_beam_mm3d.multimesh = bmm
		_beam_mm3d.material_override = bmat
		_beam_mm3d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_beam_mm3d.custom_aabb = AABB(Vector3(-100000.0, -100.0, -100000.0), Vector3(200000.0, 200.0, 200000.0))
		root.add_child(_beam_mm3d)
	for i in range(_spots.size() - 1, -1, -1):
		if not is_instance_valid(_spots[i]) or _spots[i].get_parent() != root:
			if is_instance_valid(_spots[i]):
				_spots[i].queue_free()
			_spots.remove_at(i)
	while _spots.size() < MAX_SPOTS:
		var sp := SpotLight3D.new()
		sp.name = "HouseSpotLight3D_%d" % _spots.size()
		sp.light_color = Color(1.0, 0.72, 0.34)
		sp.light_energy = 0.0
		sp.spot_range = SPOT_RANGE
		sp.spot_attenuation = 1.25
		sp.spot_angle = 60.0
		sp.spot_angle_attenuation = 1.15
		sp.shadow_enabled = true
		sp.shadow_bias = 0.06
		sp.shadow_normal_bias = 0.8
		sp.shadow_blur = 1.6
		sp.visible = false
		root.add_child(sp)
		_spots.append(sp)

func _update_3d_visuals(focus3: Vector3) -> void:
	if _w3d == null or not is_instance_valid(_w3d):
		return
	var root := _w3d.fx_root()
	_ensure_3d_nodes(root)
	var faded: Dictionary = _w3d._faded
	var mm := _lamp_mm3d.multimesh
	var bmm := _beam_mm3d.multimesh
	var lamp_i := 0
	var beam_i := 0
	var spot_i := 0
	var spot_max_d2 := 16.0 * 16.0

	for h in _houses_3d:
		var src: Variant = h.get("src")
		if src == null or not is_instance_valid(src):
			continue
		var sr := src as Node3D
		if not sr.is_visible_in_tree() or faded.has(sr.get_instance_id()):
			continue
		var lp: Vector3 = h["light_pos"]
		var d2 := (lp.x - focus3.x) * (lp.x - focus3.x) + (lp.z - focus3.z) * (lp.z - focus3.z)
		var ph := float(h["phase"])
		var flick := 0.94 + 0.06 * sin(_t * 5.2 + ph)

		## 1) SpotLight3D thật đổ bóng cột hiên / người / ngựa / quái cho các ngôi nhà gần nhất
		if spot_i < _spots.size() and d2 <= spot_max_d2:
			var sp := _spots[spot_i]
			var spos: Vector3 = h["spot_pos"]
			var odir: Vector3 = h["out_dir"]
			var aim := spos + odir * 3.0 + Vector3(0.0, -1.45, 0.0)
			sp.visible = true
			sp.position = spos
			sp.basis = Basis.looking_at((aim - spos).normalized(), Vector3.UP)
			sp.light_energy = 2.6 * night_amount * flick
			spot_i += 1

		## 2) Quầng đèn cửa chính & cửa sổ (MultiMesh, 1 draw call)
		for lm in h["lamps"]:
			if lamp_i >= MAX_LAMPS:
				break
			var sz := float(lm["size"]) * lerpf(0.75, 1.05, night_amount)
			mm.set_instance_transform(lamp_i, Transform3D(Basis.from_scale(Vector3(sz, sz, sz)), lm["pos"] as Vector3))
			mm.set_instance_custom_data(lamp_i, Color(float(lm["phase"]), night_amount, float(lm["warmth"]), 1.0))
			lamp_i += 1

		## 3) Chùm tia sáng hắt xiên từ cửa ra hiên & sân (MultiMesh, 1 draw call)
		for bm in h["beams"]:
			if beam_i >= MAX_BEAMS:
				break
			var bpos: Vector3 = bm["pos"]
			var odir2: Vector3 = bm["out_dir"]
			var blen: float = float(bm["len"])
			var bw: float = float(bm["w"])
			var center_p := bpos + odir2 * (blen * 0.5) + Vector3(0.0, -bpos.y * 0.45, 0.0)
			## PlaneMesh nằm trên XZ, UV.y chạy dọc +Z -> xoay +Z trùng với hướng hắt ra ngoài & dốc xuống sân
			var fwd := (odir2 * blen + Vector3(0.0, -(bpos.y - 0.06), 0.0)).normalized()
			var right := Vector3.UP.cross(fwd).normalized()
			if right.length_squared() < 0.01:
				right = Vector3.RIGHT
			var up_v := fwd.cross(right).normalized()
			var basis := Basis(right * bw, up_v, fwd * blen)
			bmm.set_instance_transform(beam_i, Transform3D(basis, center_p))
			bmm.set_instance_custom_data(beam_i, Color(float(bm["phase"]), night_amount, float(bm["warmth"]), 1.0))
			beam_i += 1

	for j in range(spot_i, _spots.size()):
		_spots[j].visible = false
		_spots[j].light_energy = 0.0
	_lamp_mm3d.visible = lamp_i > 0
	mm.visible_instance_count = lamp_i
	_beam_mm3d.visible = beam_i > 0
	bmm.visible_instance_count = beam_i

## ---------- 2D: quầng đèn cửa nhà & vệt sáng hắt xuống sân ----------

func _scan_houses_2d(map: VltkMap, center: Vector2, view: Vector2) -> void:
	_houses_2d.clear()
	if map == null:
		return
	var pad := 380.0
	var rect := Rect2(center - view * 0.5 - Vector2(pad, pad), view + Vector2(pad * 2.0, pad * 2.0))
	for root in [map.objects_root, map.above_root]:
		if root == null or not is_instance_valid(root):
			continue
		for h in root.get_children():
			if not (h is Node2D) or not (h as Node2D).is_visible_in_tree():
				continue
			if h.get_script() != null or h.is_in_group("npc_actor"):
				continue
			var h2 := h as Node2D
			if not rect.has_point(h2.global_position):
				continue
			var kind := World3DView.image_kind(str(h.get_meta("img", "")))
			if kind == "flat" or kind == "plant":
				continue
			for c in h2.get_children():
				if not (c is Sprite2D):
					continue
				var sp := c as Sprite2D
				if not sp.visible or sp.texture == null:
					continue
				var sz := sp.region_rect.size if sp.region_enabled else sp.texture.get_size()
				if sz.x < 120.0 or sz.y < 100.0:
					continue
				var pos := h2.global_position
				var rng := RandomNumberGenerator.new()
				rng.seed = hash(Vector2i(roundi(pos.x), roundi(pos.y))) ^ 0x1A3B
				_houses_2d.append({
					"src": h2,
					"pos": pos + Vector2(0.0, -sz.y * 0.28),
					"spill_pos": pos + Vector2(0.0, 56.0),
					"w": sz.x,
					"h": sz.y,
					"r_px": clampf(150.0 + sz.x * 0.18, 150.0, 220.0),
					"phase": rng.randf() * TAU,
					"warmth": rng.randf_range(0.4, 0.85),
				})
				break

func _draw_2d(canvas: Node2D) -> void:
	if _houses_2d.is_empty() or night_amount <= 0.01:
		return
	for h in _houses_2d:
		var src: Variant = h.get("src")
		if src == null or not is_instance_valid(src):
			continue
		var n2 := src as Node2D
		if not n2.is_visible_in_tree() or n2.modulate.a < 0.35:
			continue
		var p: Vector2 = h["pos"]
		var sp: Vector2 = h["spill_pos"]
		var ph := float(h["phase"])
		var flick := 0.93 + 0.07 * sin(_t * 5.0 + ph)
		var k := night_amount * flick
		## Quầng sáng cửa nhà ấm áp
		canvas.draw_circle(p, 48.0, Color(1.0, 0.66, 0.24, 0.16 * k))
		canvas.draw_circle(p, 24.0, Color(1.0, 0.82, 0.46, 0.30 * k))
		canvas.draw_circle(p, 10.0, Color(1.0, 0.96, 0.80, 0.55 * k))
		## Vệt sáng hắt ra ngoài sân phía trước cửa
		canvas.draw_set_transform(sp, 0.0, Vector2(1.0, 0.5))
		canvas.draw_circle(Vector2.ZERO, 92.0, Color(1.0, 0.70, 0.28, 0.12 * k))
		canvas.draw_circle(Vector2.ZERO, 48.0, Color(1.0, 0.82, 0.44, 0.18 * k))
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _hide_visuals() -> void:
	if _layer2d != null and is_instance_valid(_layer2d):
		_layer2d.visible = false
	if _lamp_mm3d != null and is_instance_valid(_lamp_mm3d):
		_lamp_mm3d.visible = false
	if _beam_mm3d != null and is_instance_valid(_beam_mm3d):
		_beam_mm3d.visible = false
	for sp in _spots:
		if is_instance_valid(sp):
			sp.visible = false
			sp.light_energy = 0.0

func _clear_3d() -> void:
	if _lamp_mm3d != null and is_instance_valid(_lamp_mm3d):
		_lamp_mm3d.queue_free()
	_lamp_mm3d = null
	if _beam_mm3d != null and is_instance_valid(_beam_mm3d):
		_beam_mm3d.queue_free()
	_beam_mm3d = null
	for sp in _spots:
		if is_instance_valid(sp):
			sp.queue_free()
	_spots.clear()
	_houses_3d.clear()
	_house_cache.clear()
	_w3d = null

func _exit_tree() -> void:
	if _layer2d != null and is_instance_valid(_layer2d):
		_layer2d.queue_free()
	_layer2d = null
	_clear_3d()
	_houses_2d.clear()
