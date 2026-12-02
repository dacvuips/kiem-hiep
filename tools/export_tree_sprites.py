"""Danh sách ảnh CÂY CỎ của map (cho chế độ 3D: cây quay theo camera + lắc theo gió, xem World3DView).

Ảnh vật thể map xuất ra tên băm: sprites/<crc32(tên spr gốc, chữ thường)>_<frame>.png (editor_map/exporter.py sprite_file),
không còn biết là cây hay nhà. Công cụ này đọc danh mục tên spr gốc của editor_map (export/_catalog.pkl), lọc theo từ khoá
cây cỏ trong ĐƯỜNG DẪN gốc, loại đồ vật trùng chữ (ghế/kệ/chậu tre, gốc cây, cửa...) rồi ghi các mã băm ra
data/maps/tree_sprites.json. Từ khoá phải viết bằng chữ gốc của đường dẫn spr (không dịch được) — chú thích tiếng Việt bên cạnh.

Chạy lại khi xuất thêm map mới:  python tools/export_tree_sprites.py [đường dẫn _catalog.pkl]
"""
import json
import os
import pickle
import sys
import zlib

CATALOG = r"D:\game\tool\editor_map\export\_catalog.pkl"
OUT = os.path.join(os.path.dirname(__file__), "..", "data", "maps", "tree_sprites.json")

# Có 1 trong các chữ này trong đường dẫn -> cây cỏ
INCLUDE = [
    "\u6811",            # cây (thụ)
    "\u82b1\u8349",      # hoa cỏ
    "\u8349\u4e1b",      # bụi cỏ
    "\u82b1\u4e1b",      # bụi hoa
    "\u53f6\u4e1b",      # bụi lá
    "\u704c\u6728",      # bụi cây
    "\u82a6\u82c7",      # lau sậy
    "\u7af9\u5b50.spr",  # cây tre (ảnh đơn)
    "\u7af9\u4e1b",      # bụi tre
    "\u7af9\u6797",      # rừng tre
    "\u677e",            # tùng / thông
    "\u67f3",            # liễu
    "\u67ab",            # phong
    "\u4ed9\u4eba\u638c",  # xương rồng
    "\u6930",            # dừa
    "\u68d5\u6988",      # cọ
    "\u8377\u82b1",      # hoa sen
    "\u690d\u7269",      # thực vật
    "grass_", "flower_",
]
# ... trừ khi là đồ vật / phần cây không lắc
EXCLUDE = [
    "\u6811\u6869",      # gốc cây
    "\u6811\u5e72",      # thân cây (hang động)
    "\u5012\u6811",      # cây đổ
    "\u6905", "\u67dc", "\u684c", "\u51f3", "\u8336\u51e0",  # ghế, tủ, bàn, ghế đẩu, bàn trà
    "\u67b6",            # kệ / giá
    "\u7b3c",            # lồng
    "门头", "左门", "右门",  # cổng, cửa trái, cửa phải (không lọc chữ "môn" đơn: trùng "môn phái")
    "\u76c6", "\u74f6",  # chậu, bình
    "\u5899",            # tường
    "\u5ba4\u5185",      # trong nhà
    "house",
]


def is_plant(name: str) -> bool:
    n = name.lower()
    return any(k in n for k in INCLUDE) and not any(k in n for k in EXCLUDE)


def main() -> None:
    path = sys.argv[1] if len(sys.argv) > 1 else CATALOG
    with open(path, "rb") as f:
        cat = pickle.load(f)
    names = sorted({v["name"] for v in cat["bio"] if is_plant(v["name"])})
    hashes = sorted({"%08x" % (zlib.crc32(n.lower().encode("utf-8")) & 0xFFFFFFFF) for n in names})
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        json.dump({"note": "ma bam anh cay co cua map (tools/export_tree_sprites.py)", "hashes": hashes}, f)
        f.write("\n")
    print("cay co: %d ten spr -> %d ma" % (len(names), len(hashes)))
    if "-v" in sys.argv:
        for n in names:
            print(n)


if __name__ == "__main__":
    main()
