"""Xuất ĐỦ CẢ MAP (kèm toàn bộ quái + vị trí quái theo script server gốc) cho PUBG / Lộn Xộn -> world/maps/sinh_ton/map_<số>/.
Danh sách map: systems/pubg/survival_maps.gd (SurvivalMaps.MAPS) — map luyện công 8x+ ngoài trời, không lấy map trong động.

    python tools/export_survival_maps.py                # xuất cả 7 map
    python tools/export_survival_maps.py 319 320        # chỉ vài map

Khác tools/export_training_maps.py (Vượt Ải): bản ở world/maps/map_<số> là bản CẮT NHỎ (vuotai/..., ~10x6 vùng, ~100 quái);
ở đây lấy map nguồn "server" của tool map (đủ mọi vùng) rồi nhập NPC/quái từ script/startgame.
Riêng Lâm Du Quan (319) + Trường Bạch Sơn Nam (321): bản "server" (bộ Việt hoá) BỊ CHẮP THÊM vùng copy (319: 614 -> 1583 vùng,
321: dính mảnh Lâm Du Quan ở mép trái) -> lấy bản pak client VNG gốc (khớp ảnh minimap gốc đi kèm map). 5 map còn lại 2 bản bằng nhau. 
Nguyệt Ca Đảo (1041) đã bỏ khỏi PUBG / Lộn Xộn (điểm thả rơi ra ngoài đảo). Cần tool map D:/game/tool/editor_map (script tự bật server nếu chưa chạy).
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import export_training_maps as E  # noqa: E402

MAPS = [319, 224, 320, 321, 322, 336, 340]
## Nguồn map trong tool map theo số map (mặc định "server").
SOURCE = {319: "vng", 321: "vng"}
OUT_DIR = os.path.join(E.ROOT, "world", "maps", "sinh_ton")


def main():
	want = [int(x) for x in sys.argv[1:]] or MAPS
	proc = E.ensure_server()
	try:
		maps = E.http("/api/maps")
		for num in want:
			src = SOURCE.get(num, "server")
			tm = next((m for m in maps if m.get("num") == num and m.get("source") == src), None)
			if tm is None:
				print("map %d: tool map không có bản nguồn %s" % (num, src))
				continue
			print("== map %d %s (%s, %d vùng)" % (num, tm.get("name_vi"), src, tm.get("regions", 0)), flush=True)
			E.export_one(tm, os.path.join(OUT_DIR, "map_%d" % num))
	finally:
		if proc is not None:
			proc.terminate()


if __name__ == "__main__":
	main()
