extends RefCounted
class_name MapIndoor
## Map TRONG NHÀ / TRONG ĐỘNG theo dữ liệu VLTK gốc ([MAIN] IsInDoor=1 trong .wor — server gốc không tạo thời tiết ở đó).
## data/maps/indoor_maps.json do tools/export_indoor_maps.py xuất: id map -> "cave" | "hall".
## Cả 2 loại: không mưa / tuyết / sương (WorldAmbience); mép bản đồ chìm vào BÓNG TỐI như ban đêm thay cho biển mây
## (MapEdge2D), 3D không có trời mà là nền tối (World3DView). Ánh sáng ngày đêm trong map giữ như ngoài trời.
##   cave = hang, động, mê cung, địa đạo, lăng mộ; hall = điện, tháp, trại trong nhà.

const PATH := "res://data/maps/indoor_maps.json"
const CAVE := "cave"
const HALL := "hall"
static var _data: Dictionary = {}
static var _loaded := false
static var _cache_dir := ""
static var _cache_kind := ""

static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	if JsonFile.exists(PATH):
		var d = JSON.parse_string(JsonFile.read_text(PATH))
		if d is Dictionary:
			_data = d

## Loại của map đang đứng ("" = ngoài trời).
static func kind() -> String:
	var w := VltkWorld.current
	if w == null or not is_instance_valid(w) or w.map == null or not is_instance_valid(w.map):
		return ""
	var dir: String = w.map.map_dir
	if dir == _cache_dir:
		return _cache_kind
	_load()
	_cache_dir = dir
	_cache_kind = kind_of_dir(dir)
	return _cache_kind

static func kind_of_dir(dir: String) -> String:
	_load()
	var base := dir.trim_suffix("/").get_file()
	if not base.begins_with("map_"):
		return ""
	return str(_data.get(base.substr(4), ""))

static func is_cave() -> bool:
	return kind() == CAVE
