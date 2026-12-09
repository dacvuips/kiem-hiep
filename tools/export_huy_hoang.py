"""Xuất data/events/huy_hoang.json: map + toạ độ mọc quả của sự kiện Quả Huy Hoàng.

    python tools/export_huy_hoang.py

Nguồn: s3relay/relaysetting/task/hoatdong/great_seed.lua (12:00) + great_seed_20h.lua (20:00): {số map, bậc, số quả};
toạ độ: server settings/maps/great_night/*.txt (lấy `số quả` dòng đầu như Global_GreatSeedExecute), x = nPosX * 32, y = nPosY * 16 (trục dọc của game = nửa toạ độ server).
Map: bản ĐẦY ĐỦ (world/maps/map_<số> thường chỉ là mảnh cắt) — sinh_ton/ có sẵn, huy_hoang/ xuất riêng cho sự kiện,
167 / 333 / 959 xuất đủ thẳng vào world/maps. Không có bản đầy đủ thì bỏ (không có map thì không có quả).
"""
import json
import os
import sys

sys.stdout.reconfigure(encoding="utf-8")

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = "E:/jx15_src/settings/maps/great_night"
OUT = os.path.join(ROOT, "data", "events", "huy_hoang.json")
NOON, NIGHT = 12, 20

## (số map, bậc 1 sơ / 2 trung / 3 cao / 4 Hoàng Kim, số quả tối đa, file toạ độ, tên, giờ mở)
MAPS = [
    (182, 1, 25, "nghietlongdong_mecung", "Nghiệt Long Động", [NOON, NIGHT]),
    (167, 1, 25, "diemthuongson", "Điểm Thương Sơn", [NOON, NIGHT]),
    (200, 1, 25, "coduongdong_mecung", "Cổ Dương Động", [NOON, NIGHT]),
    (92, 1, 25, "thuccuongson", "Thục Cương Sơn", [NOON, NIGHT]),
    (322, 2, 100, "truongbachson_bacloc", "Trường Bạch Sơn Bắc", [NOON, NIGHT]),
    (321, 2, 100, "truongbachson_nam", "Trường Bạch Sơn Nam", [NOON, NIGHT]),
    (225, 2, 30, "samac_sondong1", "Sa Mạc Sơn Động 1", [NOON, NIGHT]),
    (226, 2, 30, "samac_sondong2", "Sa Mạc Sơn Động 2", [NOON, NIGHT]),
    (227, 2, 40, "samac_sondong3", "Sa Mạc Sơn Động 3", [NOON, NIGHT]),
    (340, 3, 100, "mac_cao_quat", "Mạc Cao Quật", [NOON, NIGHT]),
    (336, 3, 100, "phonglangdo", "Phong Lăng Độ", [NOON, NIGHT]),
    (333, 4, 1, "hoasonphai", "Hoa Sơn", [NOON, NIGHT]),
    (319, 4, 1, "lamduquan", "Lâm Du Quan", [NOON, NIGHT]),
    (959, 4, 3, "songlongdong", "Chiến Long Động", [NOON]),
    (181, 4, 1, "luongthuydong", "Lưỡng Thủy Động", [NOON, NIGHT]),
]


FULL_AS_IS = (167, 333, 959)


def full_dir(mid):
    folders = ["sinh_ton/map_%d" % mid, "huy_hoang/map_%d" % mid] + (["map_%d" % mid] if mid in FULL_AS_IS else [])
    for d in folders:
        if os.path.isfile(os.path.join(ROOT, "world", "maps", d, "map.json")):
            return "res://world/maps/" + d
    return ""


def main():
    maps = []
    for mid, tier, count, name_file, name, hours in MAPS:
        folder = full_dir(mid)
        if not folder:
            print("BỎ (chưa có hình map):", mid, name)
            continue
        points = []
        with open(os.path.join(SRC, name_file + ".txt"), "rb") as f:
            for line in f.read().decode("latin-1").splitlines()[1:]:
                cells = line.split("\t")
                if len(cells) >= 3 and cells[1].strip().isdigit():
                    points.append([int(cells[1]) * 32, int(cells[2]) * 16])
        maps.append({"id": mid, "name": name, "dir": folder, "tier": tier, "hours": hours, "points": points[:count]})
        print(mid, name, len(maps[-1]["points"]), "điểm")
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        json.dump({"maps": maps}, f, ensure_ascii=False, separators=(",", ":"))


if __name__ == "__main__":
    main()
