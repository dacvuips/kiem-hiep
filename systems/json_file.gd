class_name JsonFile
extends RefCounted
## Đọc file dữ liệu json có thể đã nén gzip lúc đóng gói.
## tools/build_client_update.py tạo `<tên>.json.gz` cho các json lớn (GZ_JSON) ngay trước khi xuất gói core rồi xoá đi;
## preset "Client Core" loại bản .json gốc -> gói người chơi tải chỉ có bản .gz (nhỏ ~8 lần). Trong repo / editor / server
## chỉ có .json thường, nên luôn đọc qua đây: có .gz thì đọc .gz, không thì đọc .json.

static func read_text(path: String) -> String:
	var gz := path + ".gz"
	if FileAccess.file_exists(gz):
		return FileAccess.get_file_as_bytes(gz).decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP).get_string_from_utf8()
	return FileAccess.get_file_as_string(path)

static func exists(path: String) -> bool:
	return FileAccess.file_exists(path + ".gz") or FileAccess.file_exists(path)
