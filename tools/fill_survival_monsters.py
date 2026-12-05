"""Điền thêm quái (lấy đúng các loại quái gốc của chính map đó) vào các vùng đi được đang trống
trong các map sinh tồn (`world/maps/sinh_ton/map_*/`) cho PUBG và Lộn Xộn.

Chạy:
    python tools/fill_survival_monsters.py
"""
import copy
import glob
import gzip
import json
import os
import random

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SURVIVAL_DIR = os.path.join(ROOT, "world", "maps", "sinh_ton")
CELL_W = 32
CELL_H = 16
COLS = 16
ROWS = 32
REGION_PX = 512


def _decode_ob(runs: list) -> list[int]:
	cells: list[int] = []
	for i in range(0, len(runs) - 1, 2):
		cells.extend([int(runs[i])] * int(runs[i + 1]))
	if len(cells) < COLS * ROWS:
		cells.extend([0] * (COLS * ROWS - len(cells)))
	return cells[: COLS * ROWS]


def _clear_cells(cells: list[int]) -> list[tuple[int, int]]:
	clear: list[tuple[int, int]] = []
	for cx in range(2, COLS - 2):
		for cy in range(2, ROWS - 2):
			ok = True
			for dx in range(-2, 3):
				for dy in range(-2, 3):
					if (cells[(cx + dx) * ROWS + (cy + dy)] >> 4) != 0:
						ok = False
						break
				if not ok:
					break
			if ok:
				clear.append((cx, cy))
	return clear


def fill_map(map_dir: str) -> None:
	map_id = int(os.path.basename(map_dir).split("_")[-1])
	rng = random.Random(map_id)
	map_json_path = os.path.join(map_dir, "map.json")
	spawns_path = os.path.join(map_dir, "spawns.json.gz")
	with open(map_json_path, "r", encoding="utf-8") as f:
		map_data = json.load(f)
	with gzip.open(spawns_path, "rt", encoding="utf-8") as f:
		spawns = json.load(f)

	templates = [n for n in spawns if n.get("role") == "monster"]
	if not templates:
		print(f"map_{map_id}: không có quái mẫu, bỏ qua")
		return

	rect = map_data.get("rect", [0, 0, 0, 0])
	r_min_x, r_min_y, r_max_x, r_max_y = int(rect[0]), int(rect[1]), int(rect[2]), int(rect[3])
	mon_regs = {(int(n["rx"]), int(n["ry"])) for n in templates}
	existing_uids = {str(n.get("uid", "")) for n in spawns}

	added_total = 0
	for ck in sorted(map_data.get("chunks", {}).keys()):
		cx_s, cy_s = ck.split(",")
		chunk_path = os.path.join(map_dir, "chunks", f"{cx_s}_{cy_s}.json.gz")
		with gzip.open(chunk_path, "rt", encoding="utf-8") as f:
			chunk_doc = json.load(f)

		regs = chunk_doc.get("r", {})
		chunk_dirty = False
		for rk, rv in regs.items():
			rx, ry = map(int, rk.split(","))
			if not (r_min_x <= rx <= r_max_x and r_min_y <= ry <= r_max_y):
				continue
			if (rx, ry) in mon_regs:
				continue
			cells = _decode_ob(rv.get("ob", []))
			clear = _clear_cells(cells)
			if len(clear) < 40:
				continue

			target_count = rng.randint(2, 3)
			rng.shuffle(clear)
			chosen: list[tuple[int, int]] = []
			for c in clear:
				if all(abs(c[0] - o[0]) >= 4 or abs(c[1] - o[1]) >= 4 for o in chosen):
					chosen.append(c)
					if len(chosen) >= target_count:
						break

			reg_npcs = rv.setdefault("npcs", [])
			for cx, cy in chosen:
				tmpl = rng.choice(templates)
				px = rx * REGION_PX + cx * CELL_W + CELL_W // 2
				py = ry * REGION_PX + cy * CELL_H + CELL_H // 2
				y_logic = py * 2
				uid = f"{tmpl['t']},{px},{y_logic}"
				if uid in existing_uids:
					continue
				existing_uids.add(uid)
				entry = copy.deepcopy(tmpl)
				entry["px"] = px
				entry["py"] = py
				entry["x"] = px
				entry["y"] = y_logic
				entry["rx"] = rx
				entry["ry"] = ry
				entry["ix"] = px
				entry["iy"] = py
				entry["uid"] = uid
				spawns.append(entry)
				reg_npcs.append(entry)
				added_total += 1
				chunk_dirty = True

		if chunk_dirty:
			with gzip.open(chunk_path, "wt", encoding="utf-8") as f:
				json.dump(chunk_doc, f, ensure_ascii=False, separators=(",", ":"))

	if added_total > 0 or map_data.get("npc_count") != len(spawns):
		if added_total > 0:
			with gzip.open(spawns_path, "wt", encoding="utf-8") as f:
				json.dump(spawns, f, ensure_ascii=False, separators=(",", ":"))
		map_data["npc_count"] = len(spawns)
		if isinstance(map_data.get("minimap"), dict):
			map_data["minimap"]["npc_count"] = len(spawns)
		tmp_path = map_json_path + ".tmp"
		with open(tmp_path, "w", encoding="utf-8") as f:
			json.dump(map_data, f, ensure_ascii=False, separators=(",", ":"))
		os.replace(tmp_path, map_json_path)

	print(f"map_{map_id}: +{added_total} quái (tổng {len(spawns)})")


def main() -> None:
	for map_dir in sorted(glob.glob(os.path.join(SURVIVAL_DIR, "map_*"))):
		if os.path.isdir(map_dir):
			fill_map(map_dir)


if __name__ == "__main__":
	main()
