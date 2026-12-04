class_name SurvivalMaps
extends RefCounted
## BẢN ĐỒ CHO PUBG (Chiến Trường Sinh Tồn) + LỘN XỘN — mỗi trận / host chọn NGẪU NHIÊN 1 map trong danh sách.
## Map luyện công 8x trở lên NGOÀI TRỜI của VLTK gốc (không lấy map trong động), xuất ĐỦ CẢ MAP từ source gốc kèm quái + vị trí
## quái theo script server gốc (tools/export_survival_maps.py -> world/maps/sinh_ton/map_<số>/). Nguyệt Ca Đảo dùng lại bản đủ
## đã có ở world/maps/map_1041. Khung chơi = cả map (vùng rect trong map.json), quái = toàn bộ quái của map.
## Quái rớt đồ theo luật của chế độ (PubgServer.roll_drops / LonXonRules.roll_drops — GameServer chọn theo phòng của quái).

const MAPS := [
	{"id": 319, "name": "Lâm Du Quan", "dir": "res://world/maps/sinh_ton/map_319"},
	{"id": 224, "name": "Sa Mạc Địa Biểu", "dir": "res://world/maps/sinh_ton/map_224"},
	{"id": 320, "name": "Chân Núi Trường Bạch", "dir": "res://world/maps/sinh_ton/map_320"},
	{"id": 321, "name": "Trường Bạch Sơn Nam", "dir": "res://world/maps/sinh_ton/map_321"},
	{"id": 322, "name": "Trường Bạch Sơn Bắc", "dir": "res://world/maps/sinh_ton/map_322"},
	{"id": 336, "name": "Phong Lăng Độ", "dir": "res://world/maps/sinh_ton/map_336"},
	{"id": 340, "name": "Mạc Cao Quật", "dir": "res://world/maps/sinh_ton/map_340"},
	{"id": 1041, "name": "Nguyệt Ca Đảo", "dir": "res://world/maps/map_1041"},
]
const REGION_PX := 512.0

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
