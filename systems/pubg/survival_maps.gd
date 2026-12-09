class_name SurvivalMaps
extends RefCounted
## BẢN ĐỒ CHO PUBG (Chiến Trường Sinh Tồn) + LỘN XỘN — mỗi trận / host chọn NGẪU NHIÊN 1 map trong danh sách.
## Map luyện công 8x trở lên NGOÀI TRỜI của VLTK gốc (không lấy map trong động), xuất ĐỦ CẢ MAP từ source gốc kèm quái + vị trí
## quái theo script server gốc (tools/export_survival_maps.py -> world/maps/sinh_ton/map_<số>/).
## Nguyệt Ca Đảo (1041) ĐÃ BỎ: đảo giữa biển, điểm thả rơi ra ngoài đảo không đi vào được. Khung chơi = cả map (vùng rect trong map.json), quái = toàn bộ quái của map.
## Quái rớt đồ theo luật của chế độ (PubgServer.roll_drops / LonXonRules.roll_drops — GameServer chọn theo phòng của quái).

const MAPS := [
	{"id": 319, "name": "Lâm Du Quan", "dir": "res://world/maps/sinh_ton/map_319"},
	{"id": 224, "name": "Sa Mạc Địa Biểu", "dir": "res://world/maps/sinh_ton/map_224"},
	{"id": 320, "name": "Chân Núi Trường Bạch", "dir": "res://world/maps/sinh_ton/map_320"},
	{"id": 321, "name": "Trường Bạch Sơn Nam", "dir": "res://world/maps/sinh_ton/map_321"},
	{"id": 322, "name": "Trường Bạch Sơn Bắc", "dir": "res://world/maps/sinh_ton/map_322"},
	{"id": 336, "name": "Phong Lăng Độ", "dir": "res://world/maps/sinh_ton/map_336"},
	{"id": 340, "name": "Mạc Cao Quật", "dir": "res://world/maps/sinh_ton/map_340"},
]
const REGION_PX := 512.0
const SPAWN_MARGIN := 0.25   ## Thụt vào 25% mỗi cạnh (giữ 50% giữa khung) để không thả người chơi quá sát rìa bản đồ.

static var _box_cache := {}      ## id -> Rect2
static var _grid_cache := {}     ## id -> MapGrid (server: nạp 1 lần, dùng chung PUBG + Lộn Xộn)

static func ids() -> Array:
	return MAPS.map(func(m): return int(m.id))

static func has_map(id: int) -> bool:
	return ids().has(id)

static func get_map(id: int) -> Dictionary:
	for m in MAPS:
		if int(m.id) == id:
			return m
	return {}

static func random_id() -> int:
	return int((MAPS.pick_random() as Dictionary).id)

## Chỉ giữ id map hợp lệ, không trùng (thứ tự theo MAPS). Rỗng / không hợp lệ -> mọi map.
static func sanitize(list: Variant) -> Array:
	var out: Array = []
	if list is Array:
		for id in ids():
			for v in list:
				if (v is int or v is float or (v is String and (v as String).is_valid_int())) and int(v) == id:
					out.append(id)
					break
	return out if not out.is_empty() else ids()

## Bốc ngẫu nhiên trong các map đã chọn (rỗng = mọi map).
static func pick_from(list: Variant) -> int:
	return int(sanitize(list).pick_random())

## Lựa chọn map của người chơi (cửa sổ PUBG / Lộn Xộn — ô tích nhiều map), lưu trên máy. Mặc định: chọn hết.
const SELECTION_PATH := "user://survival_maps_selected.json"
static var _selection: Array = []

static func selection() -> Array:
	if _selection.is_empty():
		var parsed: Variant = null
		if FileAccess.file_exists(SELECTION_PATH):
			parsed = JSON.parse_string(FileAccess.get_file_as_string(SELECTION_PATH))
		_selection = sanitize(parsed)
	return _selection.duplicate()

static func set_selection(list: Array) -> void:
	_selection = sanitize(list)
	if OS.get_environment("KIEMHIEP_NO_SAVE") == "1":
		return
	var f := FileAccess.open(SELECTION_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_selection))

## Ảnh bản đồ (minimap.jpg của map). null nếu chưa có.
static func minimap_texture(id: int) -> Texture2D:
	var path := dir_of(id).path_join("minimap.jpg")
	return load(path) as Texture2D if ResourceLoader.exists(path) else null

static func dir_of(id: int) -> String:
	return str(get_map(id).get("dir", ""))

static func name_of(id: int) -> String:
	return str(get_map(id).get("name", ""))

## Khung chơi = CẢ MAP: rect [min_x, min_y, max_x, max_y] (vùng, tính cả 2 đầu) trong map.json -> mọi quái gốc đều nằm trong khung.
static func arena_box(id: int) -> Rect2:
	if _box_cache.has(id):
		return _box_cache[id]
	var box := Rect2()
	var path := dir_of(id).path_join("map.json")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	if parsed is Dictionary:
		var r: Array = (parsed as Dictionary).get("rect", [])
		if r.size() >= 4:
			box = Rect2(float(r[0]) * REGION_PX, float(r[1]) * REGION_PX,
				(float(r[2]) - float(r[0]) + 1.0) * REGION_PX, (float(r[3]) - float(r[1]) + 1.0) * REGION_PX)
	if not box.has_area():
		push_error("SurvivalMaps: map %d thiếu %s" % [id, path])
	_box_cache[id] = box
	return box

## Vùng thả người chơi an toàn bên trong `box` (thụt vào `margin_ratio` ở cả 4 cạnh).
static func spawn_rect(box: Rect2, margin_ratio: float = SPAWN_MARGIN) -> Rect2:
	if not box.has_area():
		return box
	var mx := box.size.x * clampf(margin_ratio, 0.0, 0.45)
	var my := box.size.y * clampf(margin_ratio, 0.0, 0.45)
	return Rect2(box.position + Vector2(mx, my), box.size - Vector2(mx * 2.0, my * 2.0))

## Chọn 1 điểm đứng ngẫu nhiên bên trong `spawn_rect(box)`; nếu có `grid` thì ưu tiên vùng có quái của map và tìm ô đi được nằm trong vùng an toàn.
static func pick_spawn_pos(box: Rect2, grid: MapGrid = null, use_open_area: bool = true) -> Vector2:
	var inner := spawn_rect(box)
	if not inner.has_area():
		return box.get_center()
	var anchors: Array[Vector2] = []
	if grid != null:
		for n in grid.data.get("npcs", []):
			if str(n.get("role", "")) != "monster":
				continue
			var mp := Vector2(float(n.get("px", 0)), float(n.get("py", 0)))
			if inner.has_point(mp):
				anchors.append(mp)
	for _i in 12:
		var p: Vector2 = (anchors.pick_random() + Vector2(randf_range(-160.0, 160.0), randf_range(-160.0, 160.0))) if not anchors.is_empty() else (inner.position + Vector2(randf() * inner.size.x, randf() * inner.size.y))
		if grid == null:
			return p
		var s: Vector2 = grid.open_spawn_near(p) if use_open_area else grid.free_near(p)
		if s != Vector2.ZERO and inner.has_point(s) and _reaches_monsters(grid, s):
			return s
	var center := box.get_center()
	if grid != null:
		var fallback := grid.open_spawn_near(center)
		if fallback != Vector2.ZERO and box.has_point(fallback) and _reaches_monsters(grid, fallback):
			return fallback
		if grid.hunting_point() != Vector2.INF:
			return grid.open_spawn_near(grid.hunting_point())
	return center

## Không thả vào "ốc đảo" / khoảng trống bị vật cản cắt khỏi bãi quái.
static func _reaches_monsters(grid: MapGrid, p: Vector2) -> bool:
	return grid.hunting_point() == Vector2.INF or grid.connected(p, grid.hunting_point())

## Lưới vật cản + danh sách quái của map (server headless). Nạp lần đầu cần, giữ lại cho mọi trận sau.
static func grid(id: int) -> MapGrid:
	if not _grid_cache.has(id):
		_grid_cache[id] = MapGrid.load_from(dir_of(id))
	return _grid_cache[id]

## Nạp sẵn mọi map lúc server khởi động (nạp giữa chừng làm cả server khựng khi người đầu tiên vào trận).
static func preload_all() -> int:
	var n := 0
	for id in ids():
		if grid(id) != null:
			n += 1
	return n
