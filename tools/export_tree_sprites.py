"""Danh sách ảnh CÂY CỎ của map (cho chế độ 3D: cây quay theo camera + lắc theo gió, xem World3DView).

Ảnh vật thể map xuất ra tên băm: sprites/<crc32(tên spr gốc, chữ thường)>_<frame>.png (editor_map/exporter.py sprite_file),
không còn biết là cây hay nhà. Công cụ này đọc danh mục tên spr gốc của editor_map (export/_catalog.pkl), lọc theo từ khoá
trong ĐƯỜNG DẪN gốc rồi ghi các mã băm ra data/maps/tree_sprites.json, 3 nhóm:
  hashes  CÂY CỎ HOA (loại đồ vật trùng chữ: ghế/kệ/chậu tre, gốc cây, cửa...) -> quay theo camera + lắc gió
  props   ĐÁ / GỐC CÂY đứng lẻ ngoài trời                                       -> quay theo camera, đứng yên
  flat    trên MẶT NƯỚC: gợn sóng, sóng biển, cá                                 -> nằm phẳng trên mặt nước
Từ khoá phải viết bằng chữ gốc của đường dẫn spr (không dịch được) — chú thích tiếng Việt bên cạnh.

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


# Đá / gốc cây đứng lẻ: ảnh tròn trịa, nhìn từ hướng nào cũng giống nhau -> quay theo camera (tấm đứng cố định xoay camera
# thành "vây cá" mỏng / thấy mặt sau lật ngược). Không gồm tường đá, bia, sư tử đá, bàn đá (có mặt trước / sau rõ).
# Viết "/" cho dễ đọc, đổi sang "\" của đường dẫn spr gốc.
PROPS = [k.replace("/", "\\") for k in [
    "/野外/山石", "/野外/红山石", "/野外/青山石", "/野外/无阴影山石",  # đá núi ngoài trời
    "/野外/岩石/",          # đá tảng (lớn / vừa / đá nước / giả sơn / đá rêu...)
    "/野外/小物件/stone_",  # đá nhỏ
    "/野外/树桩",           # gốc cây
    "/f附件/s石头",         # đá trong mê cung hang
    "/山洞小石/",           # đá nhỏ trong hang
    "/野外/小物件/坟",      # mộ đất
    "/野外/小物件/桶",      # thùng gỗ
    "/草垛",                # đống rơm
]]
# LỚP PHỦ MẶT ĐẤT (cover — 2D vẽ dưới chân nhân vật): mặc định nằm phẳng (đường, gạch, sườn núi, lá rụng...). Lớp phủ là
# CỎ / HOA / CÂY (is_plant) hoặc ĐÁ (is_prop + COVER_PROPS) thì DỰNG ĐỨNG như vật thể (cỏ 地面grass, hoa 地面flower có
# hàng chục nghìn chỗ trên map — nằm phẳng thì xoay camera thấy như vẽ dán trên đất).
COVER_PROPS = [k.replace("/", "\\") for k in [
    "/城市/通用/室外/小石块",  # đá vụn
    "/华山/雪地小石头",        # đá nhỏ trên tuyết
    "/华山/雪石",              # tảng đá tuyết
    "/沙漠区/石头",            # đá sa mạc
    "/熔洞/熔岩石",            # đá nham thạch
    "/野外/山石",
]]
COVER_INCLUDE = ["\\花草\\"]          # bụi hoa cỏ trong thành (花草\草.spr, 花草\大叶丛.spr...)
COVER_EXCLUDE = [k.replace("/", "\\") for k in [
    "树叶",          # lá rụng (rải trên đất)
    "荷花",          # sen trên mặt nước
    "/s水石头/",     # đá kê bước qua suối (phẳng)
    "雪草",          # cỏ tuyết (mảng phẳng)
    "stone_1022",    # mảng đá lát nền
]]
# Vật trên MẶT NƯỚC (gợn sóng, sóng biển, cá bơi): nằm phẳng như mặt nước. Không gồm thác, vòi phun (đứng thật).
FLAT = [k.replace("/", "\\") for k in [
    "/水波/水",   # gợn sóng (水波/水_*, 水波/水波_*, 水波/水1...) — không gồm 喷水 (vòi phun)
    "/海浪",      # sóng biển
    "/y鱼/",      # cá
]]


# Cây MỌC THÀNH CỤM nhiều thân (1 ảnh vẽ cả cụm: thân sau gốc cao hơn trong ảnh): 3D cho mỗi cột ảnh đứng ở gốc của
# chính nó (thân sau lùi ra sau) thay vì 1 chân chung — không thì thân sau treo lơ lửng khi hạ camera.
CLUMP = [
    "仙人掌",  # xương rồng
    "芦苇",        # lau sậy
    "竹丛",        # bụi tre
    "竹林",        # rừng tre
]


def is_plant(name: str) -> bool:
    n = name.lower()
    return any(k in n for k in INCLUDE) and not any(k in n for k in EXCLUDE)


# Công trình ĐỨNG RIÊNG 1 mình (cột, cờ, tượng, sư tử đá, bia, biển chỉ đường, đèn, giếng, chum, thùng hàng, xe đẩy, lồng,
# lửa trại...): 1 ảnh tự đủ hình -> quay theo camera như đá. Công trình GHÉP nhiều mảnh (nhà, tường, cổng, lều, cổng chào,
# đình, cầu, hàng rào cọc, máy công thành) giữ tấm đứng cố định — quay từng mảnh sẽ vỡ hình.
STANDALONE = [k.replace("/", "\\") for k in [
    "柱", "旗", "/兵营/moc", "雕塑", "/st_0", "石狮", "狮子", "碑", "路标", "告示", "灯", "井", "罐", "缸", "箱",
    "推车", "轮车", "架子车", "笼", "篝火", "火盆", "练武场用品", "石碾", "佛像", "草架", "犁", "筛子", "武器架",
    "兵器架", "鼎", "香炉", "破船",
]]
COMPOSITE = [k.replace("/", "\\") for k in [
    "house", "房屋", "墙", "门", "palace",   # không dùng chữ "thành" đơn: trùng "城市" (thành thị) -> đồ trong thành bị coi là mảnh nhà "帐篷", "牌坊", "亭", "桥", "building066", "building070",
    "building073", "building074", "building069", "栅栏", "篱笆", "室内",
    "拱柱", "壁灯", "文武官雕塑",  # cột vòm 2 mảnh trái/phải, đèn gắn tường, tượng ghép 2 mảnh A/B
    "照壁", "院墙",                # bình phong, sư tử gắn tường viện (2 mảnh)
]]


def _composite_name(n: str) -> str:
    """Tên để dò COMPOSITE: bỏ chữ "nha môn" (衙门 — thư mục cả khu nha môn, không phải cái cửa)."""
    return n.lower().replace("衙门", "")


def is_standalone(name: str) -> bool:
    n = name.lower()
    ## đồ đứng riêng trong nhà (chum, thùng gỗ...) cũng hay đặt ngoài sân -> chữ "trong nhà" không chặn
    return any(k in n for k in STANDALONE) and not any(k.lower() in _composite_name(n).replace("室内", "")
                                                        for k in COMPOSITE)


def is_prop(name: str) -> bool:
    return not is_plant(name) and (any(k in name for k in PROPS) or is_standalone(name))


def is_flat(name: str) -> bool:
    return any(k in name for k in FLAT)


def cover_kind(name: str) -> str:
    """Lớp phủ mặt đất: "plant" / "prop" = dựng đứng, "" = nằm phẳng."""
    if any(k in name for k in COVER_EXCLUDE):
        return ""
    if is_plant(name) or any(k in name for k in COVER_INCLUDE):
        return "plant"
    if is_prop(name) or any(k in name for k in COVER_PROPS):
        return "prop"
    return ""


def _hashes(names) -> list:
    return sorted({"%08x" % (zlib.crc32(n.lower().encode("utf-8")) & 0xFFFFFFFF) for n in names})


def main() -> None:
    args = [a for a in sys.argv[1:] if not a.startswith("-")]
    path = args[0] if args else CATALOG
    with open(path, "rb") as f:
        cat = pickle.load(f)
    all_names = sorted({v["name"] for v in cat["bio"]})
    names = [n for n in all_names if is_plant(n)]
    props = [n for n in all_names if is_prop(n)]
    flats = [n for n in all_names if is_flat(n)]
    cover_names = sorted({v["name"] for v in cat["cover"]})
    c_plants = [n for n in cover_names if cover_kind(n) == "plant"]
    c_props = [n for n in cover_names if cover_kind(n) == "prop"]
    out = {"note": "ma bam anh cay co / da / mat nuoc cua map (tools/export_tree_sprites.py)",
           "hashes": _hashes(names), "clump": _hashes([n for n in names if any(k in n for k in CLUMP)]),
           "props": _hashes(props), "flat": _hashes(flats),
           "cover_plant": _hashes(c_plants), "cover_prop": _hashes(c_props),
           # mảnh công trình ghép (nhà, tường, cổng...): game KHÔNG đoán "cột / cờ đứng riêng" theo hình dáng cho các ảnh này
           "composite": _hashes([n for n in all_names if not is_plant(n) and not is_prop(n)
                                 and any(k.lower() in _composite_name(n) for k in COMPOSITE)])}
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        json.dump(out, f)
        f.write("\n")
    print("cay co: %d ten spr -> %d ma; da / goc cay: %d; mat nuoc: %d; lop phu dung: co %d, da %d"
          % (len(names), len(out["hashes"]), len(props), len(flats), len(c_plants), len(c_props)))
    if "-v" in sys.argv:
        for tag, lst in (("cay", names), ("da", props), ("nuoc", flats), ("phu-co", c_plants), ("phu-da", c_props)):
            for n in lst:
                print(tag, n)


if __name__ == "__main__":
    main()
