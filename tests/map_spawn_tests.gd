extends Node
## Điểm thả người chơi (vào map / hồi sinh) của MỌI map trong danh mục + map Quả Huy Hoàng: phải đứng trên ô đi được, cùng vùng
## đi lại được với bãi quái (không rơi ra khoảng trống ngoài tường hang / "ốc đảo"); điểm thả và quái không nằm trên vùng đen
## không có hình của minimap.
##   KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/map_spawn_tests.tscn
##   thêm `-- 79 93` để chỉ kiểm vài map; `-- --report` in cả map đạt.

const MIN_REACH := 0.3   ## ít nhất chừng này số quái phải đi bộ tới được (hoặc là vùng nhiều quái nhất của map)
const SURVIVAL_TRIES := 200
const NEAR_MONSTER := 300.0       ## map có quái: điểm thả phải ngay tại bãi quái
const MAX_VOID_MONSTERS := 0.05   ## tỉ lệ quái được phép đứng trên vùng đen (mép tường)

var _grid: MapGrid
var _min := Vector2i.ZERO
var _w := 0
var _h := 0
var _lab := PackedInt32Array()   ## 0 = chưa gán, -1 = chặn, n = vùng liền thứ n

func _ready() -> void:
	var only: Array[int] = []
	var report := false
	for a in OS.get_cmdline_user_args():
		if a == "--report":
			report = true
		else:
			only.append(int(a))
	var entries: Array = MapCatalog.all().duplicate()
	for m in HuyHoang.maps():
		var e := HuyHoang.map_entry(int(m.get("id", 0)))
		if not e.is_empty():
			entries.append(e)
	var fails := 0
	var total := 0
	for e: Dictionary in entries:
		if not MapCatalog.is_playable(e) or (not only.is_empty() and not int(e["id"]) in only):
			continue
		total += 1
		var res := _check(e)
		if not res.ok:
			fails += 1
		if report or not res.ok or not only.is_empty():
			print("%s map %d %s [%s]: %s" % ["OK " if res.ok else "LỖI", int(e["id"]), e["name"], e["dir"].get_file(), res.msg])
	seed(1)
	for m: Dictionary in SurvivalMaps.MAPS:
		if not only.is_empty() and not int(m.id) in only:
			continue
		total += 1
		var res := _check_survival(int(m.id))
		if not res.ok:
			fails += 1
		if report or not res.ok or not only.is_empty():
			print("%s sinh tồn %d %s: %s" % ["OK " if res.ok else "LỖI", int(m.id), m.name, res.msg])
	print("Điểm thả: %d/%d map đạt" % [total - fails, total])
	get_tree().quit(1 if fails > 0 else 0)

func _check(e: Dictionary) -> Dictionary:
	_grid = MapGrid.load_from(str(e["dir"]))
	if _grid == null:
		return {"ok": false, "msg": "không nạp được map"}
	_build_labels()
	var center := _grid.default_center()
	var ac: Variant = e.get("arena_center")
	if ac is Array and ac.size() >= 2:
		center = Vector2(float(ac[0]), float(ac[1]))
	var spawn := _grid.open_spawn_near(center)

	var monsters: Array[Vector2] = []
	var labels: Array[int] = []
	var count := {}
	for p in _targets(e):
		var l := _label_near(_grid.world_to_cell(p))
		if l <= 0:
			continue
		monsters.append(p)
		labels.append(l)
		count[l] = int(count.get(l, 0)) + 1

	var sl := _label(_grid.world_to_cell(spawn))
	var c := _grid.world_to_cell(spawn)
	var where := "thả %d/%d" % [floori(spawn.x / 256.0), floori(spawn.y / 256.0)]
	if sl <= 0:
		return {"ok": false, "msg": where + " nằm trên ô chắn " + str(c)}
	if monsters.is_empty():
		return {"ok": _grid.is_open_area(spawn), "msg": where + ", map không có quái"}
	var best := 0
	for l in count:
		if best == 0 or count[l] > count[best]:
			best = l
	var reach := float(count.get(sl, 0)) / monsters.size()
	var near := INF
	var best_pos := Vector2.ZERO
	var best_near := INF
	for i in monsters.size():
		if labels[i] == sl:
			near = minf(near, monsters[i].distance_to(spawn))
		if labels[i] == best and monsters[i].distance_to(center) < best_near:
			best_near = monsters[i].distance_to(center)
			best_pos = monsters[i]
	var ok := reach >= MIN_REACH or sl == best
	var msg := "%s, tới được %d%% quái (vùng lớn nhất %d%%), quái gần nhất %s px" % [where, roundi(reach * 100),
		roundi(100.0 * count[best] / monsters.size()), "-" if near == INF else str(roundi(near))]
	if not ok:
		var fix := _grid.open_spawn_near(best_pos)
		msg += " | gợi ý arena_center [%d, %d] (vùng %s)" % [int(fix.x), int(fix.y), "đúng" if _label(_grid.world_to_cell(fix)) == best else "SAI"]
	var mm := _minimap()
	if mm != null:
		if _is_void(mm, spawn):
			ok = false
			msg += " | điểm thả trên vùng đen ngoài đường đi"
		var dark := 0
		for p in monsters:
			if _is_void(mm, p):
				dark += 1
		if dark > MAX_VOID_MONSTERS * monsters.size():
			ok = false
			msg += " | %d%% quái đứng trên vùng đen (xem tools/fix_vuotai_void.py)" % roundi(100.0 * dark / monsters.size())
	if not e.get("huy_hoang", false) and near > NEAR_MONSTER:
		ok = false
		msg += " | không thả tại bãi quái"
		var l := sl if reach >= MIN_REACH else best
		var order: Array[int] = []
		for i in monsters.size():
			if labels[i] == l:
				order.append(i)
		order.sort_custom(func(a: int, b: int) -> bool: return monsters[a].distance_squared_to(center) < monsters[b].distance_squared_to(center))
		for i in order:
			var q := _grid.open_spawn_near(monsters[i])
			if _label(_grid.world_to_cell(q)) == l and q.distance_to(monsters[i]) <= 160.0 and (mm == null or not _is_void(mm, q)):
				print("FIX %d %d %d" % [int(e["id"]), int(q.x), int(q.y)])
				break
	var bad := _check_boss(e, best)
	if bad != "":
		msg += " | Boss: " + bad
	return {"ok": ok and bad == "", "msg": msg}

func _minimap() -> Image:
	var info: Dictionary = _grid.data.get("minimap", {})
	if info.is_empty():
		return null
	var bytes := FileAccess.get_file_as_bytes(_grid.map_dir().path_join(str(info["file"])))
	var img := Image.new()
	return img if img.load_jpg_from_buffer(bytes) == OK else null

## Cả khoảng 24x24 px quanh `p` đen trên minimap = không có nền.
func _is_void(img: Image, p: Vector2) -> bool:
	var info: Dictionary = _grid.data["minimap"]
	var k := float(info["px_per_region"]) * img.get_width() / float(info["width"]) / 512.0
	var at := Vector2i(((p - Vector2(float(info["min_x"]), float(info["min_y"])) * 512.0) * k).floor())
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var q := at + Vector2i(dx, dy)
			if Rect2i(Vector2i.ZERO, img.get_size()).has_point(q) and img.get_pixelv(q).v >= 12.0 / 255.0:
				return false
	return true

## Đích cần đi tới được: bãi quái gốc; map Quả Huy Hoàng (không quái) là các gốc cây quả.
func _targets(e: Dictionary) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if e.get("huy_hoang", false):
		for v in HuyHoang.map_info(int(e["id"])).get("points", []):
			out.append(Vector2(float(v[0]), float(v[1])))
		return out
	for n in _grid.data.get("npcs", []):
		if str(n.get("role", "")) == "monster":
			out.append(Vector2(float(n.get("px", 0)), float(n.get("py", 0))))
	return out

## Map có Boss Hoàng Kim: chỗ thả Boss + chỗ thả người (offline và phòng server)
## đều phải cùng vùng với bãi quái.
func _check_boss(e: Dictionary, best: int) -> String:
	var bad: Array[String] = []
	var center := _grid.default_center()
	for b: Dictionary in MapSelectWindow.BOSS_LIST:
		if int(b["map_id"]) != int(e["id"]) or e.get("huy_hoang", false):
			continue
		var target := center
		var sc: Variant = b.get("spawn_coord")
		if sc is Array:
			target = (Vector2(float(sc[0]), float(sc[1])) + Vector2(0.5, 0.5)) * 256.0
		var boss_pos := _grid.open_spawn_near(target)
		var spots := {"Boss": boss_pos, "người chơi": FieldServer.boss_player_spawn(_grid, target)}
		for k in spots:
			if _label(_grid.world_to_cell(spots[k])) != best:
				bad.append("%s %s ở %d/%d ngoài vùng quái" % [b["name"], k, floori(spots[k].x / 256.0), floori(spots[k].y / 256.0)])
	return ", ".join(bad)

## Map PUBG / Lộn Xộn: thử nhiều lần chọn điểm thả ngẫu nhiên như server.
func _check_survival(id: int) -> Dictionary:
	_grid = SurvivalMaps.grid(id)
	_build_labels()
	var count := {}
	var total := 0
	for p in _targets({}):
		var l := _label_near(_grid.world_to_cell(p))
		if l > 0:
			total += 1
			count[l] = int(count.get(l, 0)) + 1
	var wrong := 0
	var box := SurvivalMaps.arena_box(id)
	for i in SURVIVAL_TRIES:
		var at := SurvivalMaps.pick_spawn_pos(box, _grid)
		if float(count.get(_label(_grid.world_to_cell(at)), 0)) < MIN_REACH * total:
			wrong += 1
	return {"ok": wrong == 0, "msg": "%d/%d lần thả ngoài vùng quái" % [wrong, SURVIVAL_TRIES]}

func _label(c: Vector2i) -> int:
	var p := c - _min
	if p.x < 0 or p.y < 0 or p.x >= _w or p.y >= _h:
		return -1
	return _lab[p.y * _w + p.x]

## Quái đứng sát / trong vật cản: lấy ô đi được gần nhất trong 3 ô.
func _label_near(c: Vector2i) -> int:
	for r in 4:
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				var l := _label(c + Vector2i(dx, dy))
				if l > 0:
					return l
	return -1

## Gán nhãn vùng liền (4 hướng, như MapGrid._flood) cho cả map.
func _build_labels() -> void:
	var lo := _grid.origin
	var hi := _grid.origin + Vector2i(_grid.cols, _grid.rows)
	_min = lo - Vector2i.ONE
	_w = hi.x - lo.x + 2        ## viền chắn 1 ô để khỏi kiểm tra biên khi loang
	_h = hi.y - lo.y + 2
	_lab = PackedInt32Array()
	_lab.resize(_w * _h)
	_lab.fill(-1)
	for y in range(1, _h - 1):
		for x in range(1, _w - 1):
			if (_grid._value(_min + Vector2i(x, y)) >> 4) == 0:
				_lab[y * _w + x] = 0
	var next := 0
	var stack := PackedInt32Array()
	for i in _lab.size():
		if _lab[i] != 0:
			continue
		next += 1
		_lab[i] = next
		stack.append(i)
		while not stack.is_empty():
			var cur := stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			for nb in [cur - 1, cur + 1, cur - _w, cur + _w]:
				if _lab[nb] == 0:
					_lab[nb] = next
					stack.append(nb)
