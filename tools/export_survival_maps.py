"""Xuất ĐỦ CẢ MAP (kèm toàn bộ quái + vị trí quái theo script server gốc) cho PUBG / Lộn Xộn -> world/maps/sinh_ton/map_<số>/.
Danh sách map: systems/pubg/survival_maps.gd (SurvivalMaps.MAPS) — map luyện công 8x+ ngoài trời, không lấy map trong động.

    python tools/export_survival_maps.py                # xuất cả 7 map
    python tools/export_survival_maps.py 319 320        # chỉ vài map

Khác tools/export_training_maps.py (Vượt Ải): bản ở world/maps/map_<số> là bản CẮT NHỎ (vuotai/..., ~10x6 vùng, ~100 quái);
ở đây lấy map nguồn "server" của tool map (đủ mọi vùng) rồi nhập NPC/quái từ script/startgame. Nguyệt Ca Đảo (1041) dùng lại
world/maps/map_1041 (đã là bản đủ), không xuất ở đây. Cần tool map D:/game/tool/editor_map (script tự bật server nếu chưa chạy).
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import export_training_maps as E  # noqa: E402

MAPS = [319, 224, 320, 321, 322, 336, 340]
OUT_DIR = os.path.join(E.ROOT, "world", "maps", "sinh_ton")


def main():
	want = [int(x) for x in sys.argv[1:]] or MAPS
	proc = E.ensure_server()
	try:
		maps = E.http("/api/maps")
		for num in want:
			tm = next((m for m in maps if m.get("num") == num and m.get("source") == "server"), None)
			if tm is None:
				print("map %d: tool map không có bản nguồn server" % num)
				continue
			print("== map %d %s (%d vùng)" % (num, tm.get("name_vi"), tm.get("regions", 0)), flush=True)
			E.export_one(tm, os.path.join(OUT_DIR, "map_%d" % num))
	finally:
		if proc is not None:
			proc.terminate()


if __name__ == "__main__":
	main()
