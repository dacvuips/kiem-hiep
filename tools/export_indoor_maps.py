"""Xuất danh sách map TRONG NHÀ / TRONG ĐỘNG theo dữ liệu VLTK gốc -> data/maps/indoor_maps.json.

Nguồn (gốc, không đoán):
  - settings/MapList.ini: "N=<đường dẫn map>", "N_MapType=Cave" (bản đồ hang động).
  - maps/<đường dẫn>.wor: [MAIN] IsInDoor=1 -> server gốc KHÔNG tạo thời tiết cho map này (KSubWorld.cpp).
Phân loại:
  (MapType=Cave trong MapList KHÔNG dùng: nó là nhóm "map luyện công" — cả Phong Lăng Độ, Trường Giang Nguyên Đầu.)
  "cave" = trong nhà mà tên đường dẫn có chữ hang / động / huyệt / mê cung / dưới đất / mộ
           -> trong game: luôn tối như đêm, không mưa / tuyết / sương / mây, không ngày đêm.
  "hall" = trong nhà còn lại (điện, sảnh, trại...) -> không thời tiết, ánh sáng trong nhà cố định (hơi tối).
Chạy: python tools/export_indoor_maps.py
"""
import json
import os
import re
import sys

SRC = r"D:\game\source_vo-lam-truyen-ky"
OUT = os.path.join(os.path.dirname(__file__), "..", "data", "maps", "indoor_maps.json")
MAPS_DIR = os.path.join(os.path.dirname(__file__), "..", "world", "maps")
# hang 洞, huyệt 穴, mê cung 迷宫, dưới đất 地下, hang 窟, mộ 墓, địa đạo 地道, mật đạo 秘道 密道
CAVE_WORDS = ["洞", "穴", "迷宫", "地下", "窟", "墓", "地道", "秘道", "密道"]


def read_gbk(path):
	with open(path, "rb") as f:
		return f.read().decode("gbk", errors="ignore")


def main():
	paths, types = {}, {}
	wor_dirs = []
	for root, dirs, files in os.walk(SRC):
		for fn in files:
			if fn.lower() == "maplist.ini":
				for line in read_gbk(os.path.join(root, fn)).splitlines():
					m = re.match(r"^(\d+)=(.+)$", line.strip())
					if m:
						paths.setdefault(int(m.group(1)), m.group(2).strip().replace("/", "\\"))
					m = re.match(r"^(\d+)_MapType=(\w+)", line.strip())
					if m:
						types.setdefault(int(m.group(1)), m.group(2))
		for d in dirs:
			if d.lower() == "maps":
				wor_dirs.append(os.path.join(root, d))
	indoor_cache = {}

	def is_indoor(rel):
		if rel in indoor_cache:
			return indoor_cache[rel]
		val = None
		# tên thư mục gốc trên đĩa có khi là byte GBK đọc lệch thành cp1252 / latin-1
		names = [rel]
		for enc in ("cp1252", "latin-1"):
			try:
				names.append(rel.encode("gbk").decode(enc))
			except (UnicodeDecodeError, UnicodeEncodeError):
				pass
		for wd in wor_dirs:
			p = next((os.path.join(wd, n + ".wor") for n in names if os.path.isfile(os.path.join(wd, n + ".wor"))), None)
			if p:
				m = re.search(r"(?im)^\s*IsInDoor\s*=\s*(\d+)", read_gbk(p))
				val = bool(m and int(m.group(1)) != 0)
				break
		indoor_cache[rel] = val
		return val

	# map trong game không có trong MapList (map thêm sau: 985, 853...): lấy đường dẫn ở "name" của map.json
	for d in os.listdir(MAPS_DIR):
		m = re.match(r"^map_(\d+)$", d)
		mj = os.path.join(MAPS_DIR, d, "map.json")
		if m and int(m.group(1)) not in paths and os.path.isfile(mj):
			with open(mj, encoding="utf-8") as f:
				name = str(json.load(f).get("name", ""))
			if name and not name.startswith("vuotai/"):
				paths[int(m.group(1))] = name.replace("/", "\\")
	out = {}
	for mid, rel in sorted(paths.items()):
		cave_name = any(w in rel for w in CAVE_WORDS)
		indoor = is_indoor(rel)
		if indoor and cave_name:
			out[str(mid)] = "cave"
		elif indoor:
			out[str(mid)] = "hall"
	with open(OUT, "w", encoding="utf-8", newline="\n") as f:
		json.dump(out, f, ensure_ascii=False, indent=0, sort_keys=True)
		f.write("\n")
	# báo các map đang có trong game
	have = sorted(int(d[4:]) for d in os.listdir(MAPS_DIR) if re.match(r"^map_\d+$", d))
	sys.stdout.reconfigure(encoding="utf-8")
	print("không tìm thấy .wor:", sum(1 for v in indoor_cache.values() if v is None))
	print(f"MapList {len(paths)} map, trong nhà {len(out)} (cave {sum(1 for v in out.values() if v == 'cave')})")
	for mid in have:
		if str(mid) in out:
			print(f"  map_{mid}: {out[str(mid)]}  {paths.get(mid, '')}")


if __name__ == "__main__":
	main()
