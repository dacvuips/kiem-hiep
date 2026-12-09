"""Sửa map hang "vượt ải thu gọn" có VÙNG ĐEN ngoài tường đi được: quái + người chơi bị thả ra ngoài đường hang.

    python tools/fix_vuotai_void.py                  # các map đã biết bị lỗi
    python tools/fix_vuotai_void.py 142 194          # chỉ vài map

Chạy lại sau mỗi lần xuất lại các map này (tools/export_vuotai_maps.py), rồi kiểm tra bằng tests/map_spawn_tests.tscn.
Việc làm (chạy nhiều lần không đổi thêm):
  1. Ô đi được mà ảnh minimap đen hoàn toàn (mảng đủ lớn) -> chắn.
  2. Quái không đứng trong đường hang chính (mảng đi được lớn nhất) -> dời tới ô trống gần nhất trong đó.
  3. Ghi "arena_center" (điểm thả) trong đường hang chính vào map.json + data/maps/map_catalog.json; dựng lại nav_graph.
Cần Pillow.
"""
import gzip
import json
import os
import re
import subprocess
import sys

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
CATALOG = os.path.join(ROOT, "data", "maps", "map_catalog.json")
DEFAULT_IDS = [118, 120, 142, 143, 194, 196, 200]
BLOCKED = 0x10
BLACK = 12            # điểm ảnh minimap tối hơn chừng này = không có hình
MIN_VOID_CELLS = 100  # mảng đen nhỏ hơn là bóng tối trên nền, giữ nguyên
SPREAD = 3            # quái dời tới cách nhau ít nhất chừng này ô


def read_gz(path):
	with gzip.open(path, "rt", encoding="utf-8") as f:
		return json.load(f)


def write_gz(path, doc):
	raw = json.dumps(doc, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
	with open(path, "wb") as f:
		f.write(gzip.compress(raw, mtime=0))


def components(cells):
	left = set(cells)
	while left:
		start = left.pop()
		comp, stack = [start], [start]
		while stack:
			x, y = stack.pop()
			for n in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
				if n in left:
					left.remove(n)
					comp.append(n)
					stack.append(n)
		yield comp


def clear5(c, floor):
	return all((c[0] + dx, c[1] + dy) in floor for dx in range(-2, 3) for dy in range(-2, 3))


def dist2(a, b):
	"""khoảng cách theo pixel (ô 32x16) bình phương, đơn vị ô ngang"""
	return (a[0] - b[0]) ** 2 + ((a[1] - b[1]) * 0.5) ** 2


def fix(num):
	d = os.path.join(ROOT, "world", "maps", "map_%d" % num)
	map_path = os.path.join(d, "map.json")
	with open(map_path, "rb") as f:
		text = f.read().decode("utf-8")
	data = json.loads(text)
	mm = data["minimap"]
	img = Image.open(os.path.join(d, mm["file"])).convert("L")
	sx = mm["px_per_region"] * img.width / mm["width"] / 512.0
	sy = mm["px_per_region"] * img.height / mm["height"] / 512.0

	def black(c):
		box = (int((c[0] * 32 - mm["min_x"] * 512) * sx), int((c[1] * 16 - mm["min_y"] * 512) * sy))
		box += (box[0] + max(1, round(32 * sx)), box[1] + max(1, round(16 * sy)))
		if box[0] < 0 or box[1] < 0 or box[2] > img.width or box[3] > img.height:
			return True
		return img.crop(box).getextrema()[1] < BLACK

	chunks, cells = {}, {}
	for key in data["chunks"]:
		path = os.path.join(d, "chunks", "%s.json.gz" % key.replace(",", "_"))
		chunks[path] = read_gz(path)
		for rk, reg in chunks[path]["r"].items():
			arr = []
			runs = reg.get("ob", [])
			for j in range(0, len(runs) - 1, 2):
				arr += [runs[j]] * runs[j + 1]
			arr += [0] * (512 - len(arr))
			rx, ry = map(int, rk.split(","))
			for i, v in enumerate(arr):
				cells[(rx * 16 + i // 32, ry * 32 + i % 32)] = v

	void = set()
	for comp in components(c for c, v in cells.items() if (v & 0xff) >> 4 == 0 and black(c)):
		if len(comp) >= MIN_VOID_CELLS:
			void.update(comp)
	for c in void:
		cells[c] = BLOCKED
	for path, doc in chunks.items():
		for rk, reg in doc["r"].items():
			rx, ry = map(int, rk.split(","))
			runs = []
			for i in range(512):
				v = cells[(rx * 16 + i // 32, ry * 32 + i % 32)]
				if runs and runs[-2] == v:
					runs[-1] += 1
				else:
					runs += [v, 1]
			reg["ob"] = runs
		write_gz(path, doc)

	floor = set(max(components(c for c, v in cells.items() if (v & 0xff) >> 4 == 0), key=len))
	roomy = [c for c in floor if clear5(c, floor)]

	spawn_path = os.path.join(d, data.get("spawns", "spawns.json.gz"))
	npcs = read_gz(spawn_path)
	monsters = [n for n in npcs if n.get("role") == "monster"]
	cell_of = lambda n: (n["px"] // 32, n["py"] // 16)
	taken = [cell_of(n) for n in monsters if cell_of(n) in floor]
	moved = 0
	for n in monsters:
		c = cell_of(n)
		if c in floor:
			continue
		free = (r for r in sorted(roomy, key=lambda r: (dist2(r, c), r)) if all(dist2(r, t) >= SPREAD ** 2 for t in taken))
		to = next(free)
		taken.append(to)
		dx, dy = to[0] * 32 + 16 - n["px"], to[1] * 16 + 8 - n["py"]
		for key, delta in (("px", dx), ("ix", dx), ("x", dx), ("py", dy), ("iy", dy), ("y", dy * 2)):
			if key in n:
				n[key] += delta
		n["rx"], n["ry"] = n["px"] // 512, n["py"] // 512
		n["uid"] = "%d,%d,%d" % (n["t"], n["x"], n["y"])
		moved += 1
	write_gz(spawn_path, npcs)

	rect = data["rect"]
	mid = ((rect[0] + rect[2] + 1) * 8, (rect[1] + rect[3] + 1) * 16)
	spots = [cell_of(n) for n in monsters]
	near = [r for r in roomy if any(dist2(r, t) <= SPREAD ** 2 for t in spots)]   # thả ngay tại bãi quái
	at = min(near or roomy, key=lambda r: (dist2(r, mid), r))
	center = [at[0] * 32 + 16, at[1] * 16 + 8]
	value = '"arena_center":[%d,%d]' % tuple(center)
	if '"arena_center"' in text:
		text = re.sub(r'"arena_center"\s*:\s*\[[^\]]*\]', value, text)
	else:
		end = text.rstrip().rfind("}")
		text = text[:end].rstrip() + "," + value + text[end:]
	json.loads(text)
	with open(map_path, "wb") as f:
		f.write(text.encode("utf-8"))
	subprocess.run([sys.executable, os.path.join(HERE, "build_nav_graph.py"), d], check=True, stdout=subprocess.DEVNULL)
	print("map %d: chắn %d ô đen, dời %d/%d quái, đường hang %d ô, thả %s" % (num, len(void), moved, len(monsters), len(floor), center))
	return center


def main():
	sys.stdout.reconfigure(encoding="utf-8", errors="replace")
	centers = {num: fix(num) for num in ([int(a) for a in sys.argv[1:]] or DEFAULT_IDS)}
	with open(CATALOG, "rb") as f:
		old = f.read().decode("utf-8")
	catalog = json.loads(old)
	for e in catalog["maps"]:
		if int(e["id"]) in centers:
			e["arena_center"] = centers[int(e["id"])]
	with open(CATALOG, "wb") as f:
		indent = 2 if '\n  "maps"' in old.replace("\r\n", "\n") else 1
		f.write(json.dumps(catalog, ensure_ascii=False, indent=indent).encode("utf-8"))


if __name__ == "__main__":
	main()
