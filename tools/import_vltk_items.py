"""Nhập dữ liệu VẬT PHẨM VLTK (bản 15 phái, tools/vltk_source.py) -> data/items/*.json (đọc bởi ItemDatabase).

    python -X utf8 -I tools/import_vltk_items.py

Nguồn: settings/item của server 15 phái (vltk_source.SETTINGS, mã TCVN5712-1; dòng tiêu đề GBK) — xem
docs/vltk_equipment_reference.md. Cột tra theo TÊN TIÊU ĐỀ (bản 15 phái chèn thêm cột "是否叠放" sau Cấp):
  - meleeweapon/rangeweapon/armor/ring/amulet/boot/belt/helm/cuff/pendant/horse.txt: đồ gốc.
    Cột: Tên | Loại | Loại chi tiết | Loại cụ thể | Ảnh | Vật thể | Rộng | Cao | Mô tả | Ngũ hành | Giá |
         Cấp | (Chồng được) | 7×(mã thuộc tính gốc, min, max) | 6×(mã yêu cầu, giá trị)
  - magicattrib.txt: tiền tố/hậu tố sinh dòng magic ngẫu nhiên (KItemGenerator::Gen_MagicAttrib):
    Tên | Tiền tố? | Ngũ hành (-1 mọi hệ) | Cấp | Mã thuộc tính | 3×(min, max) | Mô tả | 11 tỷ lệ rơi theo
    loại đồ (cận chiến, tầm xa, áo, nhẫn, dây chuyền, giày, thắt lưng, mũ, bao tay, ngọc bội, ngựa).
  - magicattriblevel.txt: chỉ lấy TÊN tiếng Việt cho từng (mã thuộc tính, tiền/hậu tố).
  - goldequip.txt + magicattrib_ge.txt + suite_activate_count.txt / ext_suite_activate_count.txt: hoàng kim.
  - potion/questkey/magicscript/townportal.txt: thuốc, vật phẩm nhiệm vụ / dược liệu, vật phẩm dùng (script),
    Thổ địa phù -> misc_items.json (chưa có hệ thống dùng, chỉ là dữ liệu + ảnh).
Mã thuộc tính số -> tên VLTK (VD 126 -> "addphysicsdamage_p") lấy từ enum MAGIC_ATTRIB trong
KMagicAttrib.h (bản 15 phái không kèm mã nguồn C++; enum cũ phủ đủ mọi mã dùng trong dữ liệu mới, max 302),
để đi thẳng vào MagicAttribTable của game.

CHỈ SỐ ỔN ĐỊNH: save lưu món đồ bằng chỉ số trong equipment.json / gold_equipment.json. Trước khi ghi đè, file cũ được
đối chiếu với dữ liệu mới -> data/items/index_remap.json (chỉ số cũ -> mới, -1 = không còn); ItemInstance.from_dict
đổi chỉ số của save cũ (chưa có "dv") theo bảng này.
"""
import json
import re
import subprocess
import unicodedata
import zlib
from pathlib import Path

import sys
sys.path.insert(0, str(Path(__file__).parent))
from han_viet import to_han_viet  # noqa: E402
import vltk_source  # noqa: E402
import new_sects_gold_sets  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "data" / "items"
MAGIC_ATTRIB_H = Path("D:/game/source_vo-lam-truyen-ky/VS2022/Source-VS2022-20260926T022613Z-1-002/Source-VS2022/"
                      "Source/Source/SwordOnline/Sources/Core/Src/KMagicAttrib.h")
## Bản cũ (server Anh Việt): GoldEquip.txt cũ còn ghi NeedToActive1/2 cho bộ 1-82 — bản 15 phái bỏ 2 cột này và
## suite_activate_count.txt chỉ có từ bộ 83, nên số món kích hoạt của bộ cũ lấy từ đây (không có file thì = 0).
OLD_GOLD_FILE = Path("D:/game/source_vo-lam-truyen-ky/anh-viet/Server + client full-001/server/settings/item/GoldEquip.txt")
CLIENT_SETTINGS_ITEM = Path("D:/game/source_vo-lam-truyen-ky/Client_VLTK/Client_VLTK/settings/item")
## Phiên bản dữ liệu đồ — tăng khi chỉ số món đổi (ItemInstance.DATA_VERSION phải bằng số này).
DATA_VERSION = 3
## file -> EQUIPDETAILTYPE gốc (GameDataDef.h)
EQUIP_FILES = {"meleeweapon": 0, "rangeweapon": 1, "armor": 2, "ring": 3, "amulet": 4, "boot": 5,
               "belt": 6, "helm": 7, "cuff": 8, "pendant": 9, "horse": 10}
## Hoàng kim: vòng chính lấy loại 0-9 + ngựa 10; phi phong (12), ấn (13), trang sức (14) nhập riêng ở cuối danh sách.
GOLD_MAX_DETAIL = 10
## Tiêu đề cột goldequip.txt bản 15 phái (tiếng Trung) -> tên cột bản cũ (tiếng Anh) mà code dùng.
GOLD_HEADER_ALIAS = {"名称": "Name", "动画文件名": "Image", "说明文字": "Descript", "五行属性": "Series", "价格": "Price",
                     "等级": "Level", "基础属性1类型": "Magic1", "需求属性1类型": "Require1", "所在套装": "Group",
                     "扩展套装": "ExtSuite", "扩展套装序号": "SetId", "扩展套装隐藏属性1": "ExpandMagic1",
                     "扩展套装隐藏属性2": "ExpandMagic2",
                     **{"魔法属性索引%d" % k: "DefMagic%d" % k for k in range(1, 7)}}


def read_tcvn(path: Path, gbk_cols: tuple = ()) -> list[list[str]]:
    """Bảng TCVN -> các dòng. `gbk_cols`: cột đọc lại theo GBK từ byte gốc — đường dẫn ảnh có tên thư mục/file chữ Hán
    (tên trong pak mã GBK; giải mã TCVN làm hỏng)."""
    raw = subprocess.run(["iconv", "-f", "TCVN5712-1", "-t", "UTF-8", "-c", str(path)],
                         capture_output=True, check=True).stdout.decode("utf-8", "replace")
    rows = [line.rstrip("\r").split("\t") for line in raw.split("\n")]
    if gbk_cols:
        raw_rows = [line.rstrip(b"\r").split(b"\t") for line in path.read_bytes().split(b"\n")]
        assert len(raw_rows) == len(rows), path
        for r, b in zip(rows, raw_rows):
            for c in gbk_cols:
                if c < len(r) and c < len(b) and re.search(rb"[\x80-\xff]", b[c]):
                    r[c] = b[c].decode("gbk", "replace").strip()
    return rows


def to_int(text: str, default: int = 0) -> int:
    try:
        return int(float(text.strip().rstrip("%")))  # ngựa ghi "10%"
    except (ValueError, AttributeError):
        return default


def parse_attribs(r: list[str], start: int, count: int, enum: dict[int, str]) -> list:
    """count × (mã, min, max) từ cột `start` -> [[tên, min, max], ...]."""
    out = []
    for k in range(count):
        t = to_int(r[start + k * 3], -1)
        if t > 0 and t in enum:
            out.append([enum[t], to_int(r[start + 1 + k * 3]), to_int(r[start + 2 + k * 3])])
    return out


def parse_requires(r: list[str], start: int, enum: dict[int, str]) -> list:
    out = []
    for k in range(6):
        t = to_int(r[start + k * 2], -1)
        if t > 0 and t in enum:
            out.append([enum[t], to_int(r[start + 1 + k * 2])])
    return out


def load_attrib_enum() -> dict[int, str]:
    """enum MAGIC_ATTRIB -> {số: tên không tiền tố magic_} (đếm như trình biên dịch C, có `= N`)."""
    text = MAGIC_ATTRIB_H.read_bytes().decode("gbk", "replace")
    body = text[text.index("enum MAGIC_ATTRIB"):]
    body = body[body.index("{") + 1: body.index("}")]
    out, current = {}, -1
    for line in body.splitlines():
        line = line.split("//")[0]
        m = re.search(r"(magic_\w+)\s*(?:=\s*(\d+))?", line)
        if not m:
            continue
        current = int(m.group(2)) if m.group(2) else current + 1
        out[current] = m.group(1)[len("magic_"):]
    return out


def item_file(name: str) -> Path:
    """File trong settings/item: ưu tiên Client_VLTK nếu file lớn hơn (chứa đầy đủ các set 15 phái)."""
    p_client = CLIENT_SETTINGS_ITEM / name
    p_server = vltk_source.settings_file("item/" + name)
    if p_client.exists():
        if not p_server.exists() or p_client.stat().st_size > p_server.stat().st_size:
            return p_client
    return p_server


def attrib_columns(path: Path) -> tuple[int, int]:
    """Cột đầu của 7×thuộc tính gốc và 6×yêu cầu, theo tiêu đề (bản 15 phái lệch 1 cột do "是否叠放")."""
    header = open_header(path)
    return header.index("基础属性1类型"), header.index("需求属性1类型")


## Áo mã loại 14..27 là bản "có phi phong" của áo 0..13 (cùng tên/cấp/giá): ArmorRes trỏ vào hàng áo 21..41, hàng này
## thêm lớp vai = phi phong khi CƯỠI NGỰA (MA_SH_001..003 / FM_SH_001..003). Gắn hậu tố để người chơi phân biệt.
CAPE_ARMOR_PARTICULARS = range(14, 28)
CAPE_SUFFIX = " (có phi phong)"


def import_equipment(enum: dict[int, str]) -> list[dict]:
    items = []
    for stem, detail in EQUIP_FILES.items():
        path = item_file(f"{stem}.txt")
        magic_col, req_col = attrib_columns(path)
        rows = read_tcvn(path, (4,))
        for r in rows[1:]:
            if len(r) < 12 or not r[0].strip():
                continue
            r += [""] * (req_col + 12 - len(r))
            base = parse_attribs(r, magic_col, 7, enum)
            req = parse_requires(r, req_col, enum)
            name = r[0].strip()
            if detail == 2 and to_int(r[3]) in CAPE_ARMOR_PARTICULARS and not name.endswith(CAPE_SUFFIX):
                name += CAPE_SUFFIX
            items.append({
                "name": name, "detail": detail, "particular": to_int(r[3]), "level": to_int(r[11]),
                "series": to_int(r[9], -1), "price": to_int(r[10]), "width": to_int(r[6], 1),
                "height": to_int(r[7], 1), "intro": clean_text(r[8].strip()), "image": r[4].strip(),
                "base": base, "require": req,
            })
    # Giữ lại các món Mặt nạ (detail 11) và Phi phong (detail 12) đã có trong equipment.json
    eq_file = OUT_DIR / "equipment.json"
    if eq_file.exists():
        import json as _json
        for it in _json.loads(eq_file.read_text(encoding="utf-8")):
            if it.get("detail") in (11, 12):
                items.append(it)
    return items


def import_magic(enum: dict[int, str]) -> list[dict]:
    vi_names = {}
    for r in read_tcvn(item_file("magicattriblevel.txt"))[1:]:
        if len(r) > 4 and r[4].strip().lstrip("-").isdigit():
            vi_names.setdefault((to_int(r[4]), to_int(r[1])), r[0].strip())
    out = []
    for r in read_tcvn(item_file("magicattrib.txt"))[1:]:
        if len(r) < 23 or not r[4].strip().lstrip("-").isdigit():
            continue
        attrib_id = to_int(r[4])
        if attrib_id not in enum:
            continue
        prefix = to_int(r[1])
        out.append({
            "attrib": enum[attrib_id], "prefix": prefix, "series": to_int(r[2], -1) if r[2].strip() else -1,
            "level": to_int(r[3], 1),
            "range": [[to_int(r[5]), to_int(r[6])], [to_int(r[7]), to_int(r[8])], [to_int(r[9]), to_int(r[10])]],
            "drop": [to_int(x) for x in r[12:23]],
            "name": vi_names.get((attrib_id, prefix), enum[attrib_id]),
        })
    return out


def read_counts(name: str) -> dict[int, list[int]]:
    """suite_activate_count.txt (SuiteNo, ActivateCount) / ext_suite_activate_count.txt (SuiteNo, Count1, Count2)."""
    out = {}
    for r in read_tcvn(item_file(name))[1:]:
        if r and r[0].strip().isdigit():
            out[int(r[0])] = [to_int(x) for x in r[1:3] if x.strip()]
    return out


def old_gold_needs() -> dict[int, tuple[int, int]]:
    """Bộ (Group) -> (NeedToActive1, NeedToActive2) của GoldEquip.txt bản cũ — chỉ dùng khi bản 15 phái không có số."""
    if not OLD_GOLD_FILE.exists():
        return {}
    col = {h: i for i, h in enumerate(open_header(OLD_GOLD_FILE))}
    out = {}
    for r in read_tcvn(OLD_GOLD_FILE)[1:]:
        if len(r) > col["NeedToActive2"] and r[col["Group"]].strip().isdigit():
            out.setdefault(int(r[col["Group"]]), (to_int(r[col["NeedToActive1"]], 1), to_int(r[col["NeedToActive2"]], 0)))
    return out



def build_duong_gia_bow_set(start_row: int = 7136) -> list[dict]:
    """Bộ trang bị Dương Môn Cung Pháp cấp Anh Hào (Group 674) - 10 món chuẩn hệ Kim."""
    req = [["requirelevel", 120], ["requiremenpai", 13]]
    group = 674
    ext = 724
    need1 = 4
    need2 = 7
    menpai = 13
    return [
        {
            "name": "Anh Hào Xạ Nhật Hạng Liên",
            "detail": 4, "particular": 1, "level": 10, "series": 4, "price": 99999,
            "image": r"\spr\item\equip\nick\obj-neck109.spr",
            "intro": "Bộ trang bị Dương Môn Cung Pháp cấp Anh Hào (1)",
            "base": [], "require": req, "menpai": menpai,
            "magic": [
                {"attrib": "allres_yan_p", "name": "Kháng tất cả", "range": [[15, 20], [-1, -1], [0, 0]]},
                {"attrib": "lightingres_yan_p", "name": "Kháng lôi", "range": [[25, 30], [-1, -1], [0, 0]]},
                {"attrib": "lifemax_v", "name": "Sinh lực tối đa", "range": [[350, 450], [-1, -1], [0, 0]]},
                {"attrib": "pk_punish_enhance", "name": "Cường hóa PK", "range": [[105, 115], [-1, -1], [0, 0]]},
                {"attrib": "anti_physicsres_yan_p", "name": "Bỏ qua kháng vật lý", "range": [[15, 20], [-1, -1], [0, 0]]},
                {"attrib": "damage2mana_p", "name": "Chuyển hóa sát thương thành nội lực", "range": [[10, 15], [-1, -1], [0, 0]]},
                {"attrib": "frozen_action", "name": "Hạn chế động tác", "range": [[13, 13], [-1, -1], [0, 0]]},
                {"attrib": "allskill_v", "name": "Tăng tất cả kỹ năng", "range": [[1, 1], [-1, -1], [0, 0]]}
            ],
            "group": group, "need1": need1, "need2": need2, "set_id": 1, "ext": ext, "row": start_row
        },
        {
            "name": "Anh Hào Xạ Nhật Quán",
            "detail": 7, "particular": 4, "level": 10, "series": 0, "price": 99999,
            "image": r"\spr\item\equip\cap\obj-ma-cap120.spr",
            "intro": "Bộ trang bị Dương Môn Cung Pháp cấp Anh Hào (2)",
            "base": [["armordefense_v", 360, 360], ["durability_v", 85, 85]],
            "require": req, "menpai": menpai,
            "magic": [
                {"attrib": "poisonres_yan_p", "name": "Kháng độc", "range": [[25, 30], [-1, -1], [0, 0]]},
                {"attrib": "lightingres_yan_p", "name": "Kháng lôi", "range": [[25, 30], [-1, -1], [0, 0]]},
                {"attrib": "lifemax_v", "name": "Sinh lực tối đa", "range": [[350, 450], [-1, -1], [0, 0]]},
                {"attrib": "pk_punish_enhance", "name": "Cường hóa PK", "range": [[105, 115], [-1, -1], [0, 0]]},
                {"attrib": "manareplenish_v", "name": "Hồi phục nội lực", "range": [[15, 20], [-1, -1], [0, 0]]},
                {"attrib": "stunduration_p", "name": "Giảm thời gian choáng", "range": [[40, 50], [-1, -1], [0, 0]]},
                {"attrib": "frozen_action", "name": "Hạn chế động tác", "range": [[13, 13], [-1, -1], [0, 0]]},
                {"attrib": "allskill_v", "name": "Tăng tất cả kỹ năng", "range": [[1, 1], [-1, -1], [0, 0]]}
            ],
            "group": group, "need1": need1, "need2": need2, "set_id": 2, "ext": ext, "row": start_row + 1
        },
        {
            "name": "Anh Hào Xạ Nhật Thượng Giới",
            "detail": 3, "particular": 0, "level": 10, "series": 4, "price": 99999,
            "image": r"\spr\item\equip\ring\obj-ring109.spr",
            "intro": "Bộ trang bị Dương Môn Cung Pháp cấp Anh Hào (3)",
            "base": [], "require": req, "menpai": menpai,
            "magic": [
                {"attrib": "allres_yan_p", "name": "Kháng tất cả", "range": [[15, 20], [-1, -1], [0, 0]]},
                {"attrib": "fastwalkrun_p", "name": "Tốc độ di chuyển", "range": [[20, 25], [-1, -1], [0, 0]]},
                {"attrib": "lifemax_v", "name": "Sinh lực tối đa", "range": [[300, 400], [-1, -1], [0, 0]]},
                {"attrib": "pk_punish_enhance", "name": "Cường hóa PK", "range": [[105, 115], [-1, -1], [0, 0]]},
                {"attrib": "attackrating_v", "name": "Độ chính xác", "range": [[350, 450], [-1, -1], [0, 0]]},
                {"attrib": "deadlystrike_p", "name": "Chí mạng", "range": [[10, 15], [-1, -1], [0, 0]]},
                {"attrib": "frozen_action", "name": "Hạn chế động tác", "range": [[13, 13], [-1, -1], [0, 0]]},
                {"attrib": "allskill_v", "name": "Tăng tất cả kỹ năng", "range": [[1, 1], [-1, -1], [0, 0]]}
            ],
            "group": group, "need1": need1, "need2": need2, "set_id": 3, "ext": ext, "row": start_row + 2
        },
        {
            "name": "Anh Hào Xạ Nhật Hộ Oản",
            "detail": 8, "particular": 1, "level": 10, "series": 0, "price": 99999,
            "image": r"\spr\item\equip\bangle\obj-bangle109.spr",
            "intro": "Bộ trang bị Dương Môn Cung Pháp cấp Anh Hào (4)",
            "base": [["armordefense_v", 135, 135], ["durability_v", 80, 80]],
            "require": req, "menpai": menpai,
            "magic": [
                {"attrib": "attackspeed_v", "name": "Tốc độ xuất chiêu", "range": [[20, 30], [-1, -1], [0, 0]]},
                {"attrib": "fireres_yan_p", "name": "Kháng hỏa", "range": [[25, 30], [-1, -1], [0, 0]]},
                {"attrib": "lifemax_v", "name": "Sinh lực tối đa", "range": [[300, 400], [-1, -1], [0, 0]]},
                {"attrib": "pk_punish_enhance", "name": "Cường hóa PK", "range": [[105, 115], [-1, -1], [0, 0]]},
                {"attrib": "anti_physicsres_yan_p", "name": "Bỏ qua kháng vật lý", "range": [[15, 20], [-1, -1], [0, 0]]},
                {"attrib": "block_rate", "name": "Tỷ lệ né tránh", "range": [[10, 15], [-1, -1], [0, 0]]},
                {"attrib": "frozen_action", "name": "Hạn chế động tác", "range": [[13, 13], [-1, -1], [0, 0]]},
                {"attrib": "allskill_v", "name": "Tăng tất cả kỹ năng", "range": [[1, 1], [-1, -1], [0, 0]]}
            ],
            "group": group, "need1": need1, "need2": need2, "set_id": 4, "ext": ext, "row": start_row + 3
        },
        {
            "name": "Anh Hào Xạ Nhật Yêu Đới",
            "detail": 6, "particular": 0, "level": 10, "series": 4, "price": 99999,
            "image": r"\spr\item\equip\sash\obj-sash109.spr",
            "intro": "Bộ trang bị Dương Môn Cung Pháp cấp Anh Hào (5)",
            "base": [["armordefense_v", 160, 160], ["durability_v", 80, 80]],
            "require": req, "menpai": menpai,
            "magic": [
                {"attrib": "allres_yan_p", "name": "Kháng tất cả", "range": [[15, 20], [-1, -1], [0, 0]]},
                {"attrib": "lightingres_yan_p", "name": "Kháng lôi", "range": [[25, 30], [-1, -1], [0, 0]]},
                {"attrib": "lifemax_v", "name": "Sinh lực tối đa", "range": [[350, 450], [-1, -1], [0, 0]]},
                {"attrib": "pk_punish_enhance", "name": "Cường hóa PK", "range": [[105, 115], [-1, -1], [0, 0]]},
                {"attrib": "stunduration_p", "name": "Giảm thời gian choáng", "range": [[40, 50], [-1, -1], [0, 0]]},
                {"attrib": "block_rate", "name": "Tỷ lệ né tránh", "range": [[10, 15], [-1, -1], [0, 0]]},
                {"attrib": "frozen_action", "name": "Hạn chế động tác", "range": [[13, 13], [-1, -1], [0, 0]]},
                {"attrib": "allskill_v", "name": "Tăng tất cả kỹ năng", "range": [[1, 1], [-1, -1], [0, 0]]}
            ],
            "group": group, "need1": need1, "need2": need2, "set_id": 5, "ext": ext, "row": start_row + 4
        },
        {
            "name": "Anh Hào Xạ Nhật Giáp Y",
            "detail": 2, "particular": 4, "level": 10, "series": 0, "price": 99999,
            "image": r"\spr\item\equip\armor\obj-ma-cloth120.spr",
            "intro": "Bộ trang bị Dương Môn Cung Pháp cấp Anh Hào (6)",
            "base": [["armordefense_v", 720, 720], ["durability_v", 90, 90]],
            "require": req, "menpai": menpai,
            "magic": [
                {"attrib": "physicsres_p", "name": "Kháng vật lý", "range": [[25, 30], [-1, -1], [0, 0]]},
                {"attrib": "fireres_yan_p", "name": "Kháng hỏa", "range": [[25, 30], [-1, -1], [0, 0]]},
                {"attrib": "lifemax_v", "name": "Sinh lực tối đa", "range": [[600, 800], [-1, -1], [0, 0]]},
                {"attrib": "pk_punish_enhance", "name": "Cường hóa PK", "range": [[105, 115], [-1, -1], [0, 0]]},
                {"attrib": "fastrecovery_v", "name": "Thời gian phục hồi", "range": [[40, 50], [-1, -1], [0, 0]]},
                {"attrib": "block_rate", "name": "Tỷ lệ né tránh", "range": [[15, 20], [-1, -1], [0, 0]]},
                {"attrib": "frozen_action", "name": "Hạn chế động tác", "range": [[13, 13], [-1, -1], [0, 0]]},
                {"attrib": "allskill_v", "name": "Tăng tất cả kỹ năng", "range": [[1, 1], [-1, -1], [0, 0]]}
            ],
            "group": group, "need1": need1, "need2": need2, "set_id": 6, "ext": ext, "row": start_row + 5
        },
        {
            "name": "Anh Hào Xạ Nhật Cung",
            "detail": 1, "particular": 4, "level": 10, "series": 0, "price": 99999,
            "image": r"\spr\item\equip\weapon\obj-bow01.spr",
            "intro": "Bộ trang bị Dương Môn Cung Pháp cấp Anh Hào (7)",
            "base": [
                ["weapondamagemin_v", 46, 46],
                ["weapondamagemax_v", 86, 86],
                ["attackratingenhance_p", 30, 30],
                ["durability_v", 99, 99]
            ],
            "require": req, "menpai": menpai,
            "magic": [
                {"attrib": "attackspeed_v", "name": "Tốc độ xuất chiêu", "range": [[30, 30], [-1, -1], [0, 0]]},
                {"attrib": "lightingres_yan_p", "name": "Kháng lôi", "range": [[105, 110], [-1, -1], [0, 0]]},
                {"attrib": "addphysicsdamage_v", "name": "Tăng sát thương Vật lý", "range": [[180, 190], [-1, -1], [0, 0]]},
                {"attrib": "pk_punish_enhance", "name": "Cường hóa PK", "range": [[105, 115], [-1, -1], [0, 0]]},
                {"attrib": "addphysicsdamage_p", "name": "Tăng sát thương vật lý %", "range": [[80, 95], [-1, -1], [0, 0]]},
                {"attrib": "anti_block_rate", "name": "Bỏ qua né tránh", "range": [[80, 90], [-1, -1], [0, 0]]},
                {"attrib": "frozen_action", "name": "Hạn chế động tác", "range": [[13, 13], [-1, -1], [0, 0]]},
                {"attrib": "allskill_v", "name": "Tăng tất cả kỹ năng", "range": [[1, 1], [-1, -1], [0, 0]]}
            ],
            "group": group, "need1": need1, "need2": need2, "set_id": 7, "ext": ext, "row": start_row + 6
        },
        {
            "name": "Anh Hào Xạ Nhật Ngoa",
            "detail": 5, "particular": 0, "level": 10, "series": 0, "price": 99999,
            "image": r"\spr\item\equip\boots\obj-shoes120.spr",
            "intro": "Bộ trang bị Dương Môn Cung Pháp cấp Anh Hào (8)",
            "base": [["armordefense_v", 160, 160], ["durability_v", 80, 80]],
            "require": req, "menpai": menpai,
            "magic": [
                {"attrib": "fastwalkrun_p", "name": "Tốc độ di chuyển", "range": [[40, 50], [-1, -1], [0, 0]]},
                {"attrib": "lightingres_yan_p", "name": "Kháng lôi", "range": [[25, 30], [-1, -1], [0, 0]]},
                {"attrib": "lifemax_v", "name": "Sinh lực tối đa", "range": [[350, 450], [-1, -1], [0, 0]]},
                {"attrib": "pk_punish_enhance", "name": "Cường hóa PK", "range": [[105, 115], [-1, -1], [0, 0]]},
                {"attrib": "stunduration_p", "name": "Giảm thời gian choáng", "range": [[40, 50], [-1, -1], [0, 0]]},
                {"attrib": "block_rate", "name": "Tỷ lệ né tránh", "range": [[10, 15], [-1, -1], [0, 0]]},
                {"attrib": "frozen_action", "name": "Hạn chế động tác", "range": [[13, 13], [-1, -1], [0, 0]]},
                {"attrib": "allskill_v", "name": "Tăng tất cả kỹ năng", "range": [[1, 1], [-1, -1], [0, 0]]}
            ],
            "group": group, "need1": need1, "need2": need2, "set_id": 8, "ext": ext, "row": start_row + 7
        },
        {
            "name": "Anh Hào Xạ Nhật Yêu Trụy",
            "detail": 9, "particular": 1, "level": 10, "series": 4, "price": 99999,
            "image": r"\spr\item\equip\waist\obj-waist109.spr",
            "intro": "Bộ trang bị Dương Môn Cung Pháp cấp Anh Hào (9)",
            "base": [], "require": req, "menpai": menpai,
            "magic": [
                {"attrib": "allres_yan_p", "name": "Kháng tất cả", "range": [[15, 20], [-1, -1], [0, 0]]},
                {"attrib": "lightingres_yan_p", "name": "Kháng lôi", "range": [[25, 30], [-1, -1], [0, 0]]},
                {"attrib": "lifemax_v", "name": "Sinh lực tối đa", "range": [[350, 450], [-1, -1], [0, 0]]},
                {"attrib": "pk_punish_enhance", "name": "Cường hóa PK", "range": [[105, 115], [-1, -1], [0, 0]]},
                {"attrib": "deadlystrike_p", "name": "Chí mạng", "range": [[10, 15], [-1, -1], [0, 0]]},
                {"attrib": "anti_physicsres_yan_p", "name": "Bỏ qua kháng vật lý", "range": [[15, 20], [-1, -1], [0, 0]]},
                {"attrib": "frozen_action", "name": "Hạn chế động tác", "range": [[13, 13], [-1, -1], [0, 0]]},
                {"attrib": "allskill_v", "name": "Tăng tất cả kỹ năng", "range": [[1, 1], [-1, -1], [0, 0]]}
            ],
            "group": group, "need1": need1, "need2": need2, "set_id": 9, "ext": ext, "row": start_row + 8
        },
        {
            "name": "Anh Hào Xạ Nhật Hạ Giới",
            "detail": 3, "particular": 0, "level": 10, "series": 4, "price": 99999,
            "image": r"\spr\item\equip\ring\obj-ring109.spr",
            "intro": "Bộ trang bị Dương Môn Cung Pháp cấp Anh Hào (10)",
            "base": [], "require": req, "menpai": menpai,
            "magic": [
                {"attrib": "allres_yan_p", "name": "Kháng tất cả", "range": [[15, 20], [-1, -1], [0, 0]]},
                {"attrib": "fastwalkrun_p", "name": "Tốc độ di chuyển", "range": [[20, 25], [-1, -1], [0, 0]]},
                {"attrib": "lifemax_v", "name": "Sinh lực tối đa", "range": [[300, 400], [-1, -1], [0, 0]]},
                {"attrib": "pk_punish_enhance", "name": "Cường hóa PK", "range": [[105, 115], [-1, -1], [0, 0]]},
                {"attrib": "attackrating_v", "name": "Độ chính xác", "range": [[350, 450], [-1, -1], [0, 0]]},
                {"attrib": "damage2mana_p", "name": "Chuyển hóa sát thương thành nội lực", "range": [[10, 15], [-1, -1], [0, 0]]},
                {"attrib": "frozen_action", "name": "Hạn chế động tác", "range": [[13, 13], [-1, -1], [0, 0]]},
                {"attrib": "allskill_v", "name": "Tăng tất cả kỹ năng", "range": [[1, 1], [-1, -1], [0, 0]]}
            ],
            "group": group, "need1": need1, "need2": need2, "set_id": 10, "ext": ext, "row": start_row + 9
        }
    ]

## PHI PHONG HOÀNG KIM bản 15 phái (goldequip.txt dòng 3465-3490, ảnh \spr\item\equip\pifengtubiao\pifeng_NN.spr):
## 11 bậc Lăng Vân .. Cao Cấp Vô Cực, đổi ở NPC Long nhi theo hạng Tài Phú (activitysys/config/24). Đeo ô Phi phong,
## hình mặc theo GoldEquipRes (giá trị - 2 = hàng bảng phi phong, lớp 16).
## Mã thuộc tính các dòng này theo bảng KMagicDesc CỦA SERVER 15 PHÁI (jx_linux_y) — khác enum MAGIC_ATTRIB của mã C++ dùng
## cho đồ khác ở vùng 227-243 (đã đối chiếu tên Hán trong magicattriblevel.txt: 233 新生命, 234 经脉生命%, 235 新内力,
## 236 内力%, 243 对攻击技能加成, 227 重击).
JX15_MANTLE_ATTRIBS = {227: "enhancehit_rate", 233: "lifemax_yan_v", 234: "lifemax_yan_p", 235: "manamax_yan_v",
                       236: "manamax_yan_p", 243: "skill_enhance", 47: "require_fortune_value"}
## Kỹ năng kèm theo (dòng DefMagic trỏ magicattrib_ge.txt, tên Hán "<kỹ năng>N级") — game chưa có 3 kỹ năng này nên KHÔNG
## đưa vào dòng magic (tránh tính nhầm thành thuộc tính khác), chỉ ghi lại để làm sau.
MANTLE_SKILLS = {"无限瞬移能力": "blink", "完全格挡": "block", "绝对重击": "heavy_hit"}


def build_gold_mantles(start_index: int = 0) -> list[dict]:
    path = item_file("goldequip.txt")
    rows = read_tcvn(path, (4,))
    ge = [line.split(b"\t") for line in item_file("magicattrib_ge.txt").read_bytes().split(b"\n")]
    out = []
    for row, r in enumerate(rows[1:]):
        if len(r) < 52 or to_int(r[2], -1) != 12 or "pifengtubiao" not in r[4].lower():
            continue
        r = r + [""] * 70
        base = []
        for i in range(13, 34, 3):
            aid = to_int(r[i], -1)
            if aid > 0:
                base.append([JX15_MANTLE_ATTRIBS[aid], to_int(r[i + 1]), to_int(r[i + 2])])
        req = [[JX15_MANTLE_ATTRIBS[to_int(r[i])], to_int(r[i + 1])] for i in range(34, 46, 2) if to_int(r[i], -1) > 0]
        skill = None
        for c in range(46, 52):
            k = to_int(r[c], 0)
            if 0 < k < len(ge):
                cn = ge[k][0].strip().decode("gbk", "replace")
                kind = next((v for key, v in MANTLE_SKILLS.items() if cn.startswith(key)), None)
                m = re.search(r"(\d+)级", cn)
                if kind and m and "被动" not in cn:
                    skill = {"kind": kind, "level": int(m.group(1))}
        out.append({
            "name": r[0].strip(), "detail": 12, "particular": to_int(r[3]), "level": to_int(r[11]),
            "series": to_int(r[9], -1), "price": to_int(r[10]), "image": r[4].strip(), "intro": clean_text(r[8].strip()),
            "base": base, "require": req, "menpai": -1, "magic": [], "group": 0, "need1": 1, "need2": 0, "set_id": 0,
            "ext": 0, "row": row, "mantle_skill": skill,
        })
    return out


## ẤN (detail 13, equip_signet / itempart_signet gốc) và TRANG SỨC (detail 14, equip_shipin) — goldequip.txt bản 15 phái.
## Mã thuộc tính theo THỨ TỰ BẢNG CỦA CLIENT 15 PHÁI: winmm.dll (bản vá tooltip của client) chứa danh sách tên thuộc tính
## đúng thứ tự server; neo "five_elements_enhance_v" = 246 (magicattrib_ge.txt dòng 1384 "五行强化值" mã 246). Bảng này
## khớp các mã Phi phong đã đối chiếu tên Hán (227 trọng kích, 233-236 sinh lực/nội lực, 243 skill_enhance) — enum C++
## bản cũ lệch 1 từ khoảng mã 190 trở đi nên KHÔNG dùng cho 2 loại này.
JX15_ATTRIB_ANCHOR = ("five_elements_enhance_v", 246)
## Chỉ tin bảng tới mã 247: đã đối chiếu 36 requirelevel, 97-100 4 chỉ số, 150, 166, 176, 226-227, 233-236, 243, 246-247
## (tên món / mô tả / tên Hán). Mã >= 248 (VD Cuồng Lan 249, Xuyên Y 268, Hạ Phong 271) không có trong bảng của jx_linux_y
## và tên trong dll không khớp mô tả món -> bỏ các món đó cho tới khi rõ.
JX15_MAX_VERIFIED_ATTRIB = 247
## Dòng gắn KỸ NĂNG (tự kích khi bị đánh / kỹ năng chủ động của trang sức) — game chưa có các kỹ năng này.
SKILL_LINK_ATTRIBS = ("autoreplyskill", "allskill_v")


def load_jx15_attrib_enum() -> dict[int, str]:
    data = (vltk_source.CLIENT / "winmm.dll").read_bytes()
    pos = data.find(JX15_ATTRIB_ANCHOR[0].encode() + b"\x00")
    names = [m.group().decode() for m in re.finditer(rb"[a-z][a-z_0-9]+(?=\x00)", data[pos - 20000: pos + 4000])]
    base = JX15_ATTRIB_ANCHOR[1] - names.index(JX15_ATTRIB_ANCHOR[0])
    table = {base + i: n for i, n in enumerate(names)}
    assert table[233] == "lifemax_yan_v" and table[243] == "skill_enhance" and table[247] == "five_elements_resist_v"
    return table


def build_gold_signets_shipins(magic_desc: dict) -> list[dict]:
    """Hoàng Kim Ấn (Cường hóa / Nhược hóa) cấp 1-10, Ngũ Hành Ấn cấp 1-10 và các Trang sức có chỉ số rõ ràng.
    Bỏ: dòng tên còn chữ Hán (bản trùng), "[Không thể gia hạn]" (bản trùng có hạn dùng), món trùng hẳn chỉ số, trang
    sức chỉ có kỹ năng gắn kèm (dòng mã 139/195 trỏ kỹ năng 1021/1178.. — game chưa có các kỹ năng này) hoặc chỉ có
    thuộc tính giữ chỗ."""
    path = item_file("goldequip.txt")
    rows = read_tcvn(path, (4,))
    raw_names = [line.split(b"\t")[0].strip() for line in path.read_bytes().split(b"\n")]
    ge_rows = read_tcvn(item_file("magicattrib_ge.txt"))[1:]
    col = {GOLD_HEADER_ALIAS.get(h, h): i for i, h in enumerate(open_header(path))}
    enum = load_jx15_attrib_enum()

    def usable(aid: int) -> bool:
        attrib = enum.get(aid, "")
        return 0 < aid <= JX15_MAX_VERIFIED_ATTRIB and attrib in magic_desc and attrib not in SKILL_LINK_ATTRIBS

    out, seen, family_level = [], set(), {}
    for row, r in enumerate(rows[1:]):
        if len(r) < 52 or to_int(r[2], -1) not in (13, 14):
            continue
        r = r + [""] * 80
        detail = to_int(r[2])
        raw = raw_names[row + 1] if row + 1 < len(raw_names) else b""
        name = r[0].strip()
        if not re.search(rb"[A-Za-z]", raw) or name.startswith("[") or name == "Trang sức":
            continue
        base, ok = [], True
        for k in range(7):
            aid = to_int(r[col["Magic1"] + k * 3], -1)
            if aid > 0:
                attrib = enum.get(aid, "")
                ok = ok and usable(aid)
                base.append([attrib, to_int(r[col["Magic1"] + 1 + k * 3]), to_int(r[col["Magic1"] + 2 + k * 3])])
        magic = []
        for k in range(1, 7):
            idx = to_int(r[col["DefMagic%d" % k]], 0)
            line = None
            if 0 < idx <= len(ge_rows):
                g = ge_rows[idx - 1] + [""] * 12
                aid = to_int(g[4], -1)
                attrib = enum.get(aid, "")
                ok = ok and usable(aid)
                line = {"attrib": attrib, "name": attrib,
                        "range": [[to_int(g[5]), to_int(g[6])], [to_int(g[7]), to_int(g[8])], [to_int(g[9]), to_int(g[10])]]}
            magic.append(line)
        while magic and magic[-1] is None:
            magic.pop()
        if not ok or (not base and not magic):
            continue
        key = (name, json.dumps(base), json.dumps(magic))
        if key in seen:
            continue
        seen.add(key)
        level = to_int(r[col["Level"]])
        if detail == 13 and name.startswith("Ngũ Hành"):
            ## Ngũ Hành Ấn gốc ghi Cấp 10 cho cả 10 bậc — bậc thật = thứ tự dòng (giá trị 100..1000).
            family_level[name] = family_level.get(name, 0) + 1
            level = family_level[name]
        if detail == 13:
            name = "%s cấp %d" % (name.replace(" ấn", " Ấn"), level)
        out.append({
            "name": name, "detail": detail, "particular": to_int(r[3]), "level": level,
            "series": to_int(r[col["Series"]], -1), "price": to_int(r[col["Price"]]), "image": r[col["Image"]].strip(),
            "intro": clean_text(re.sub(r"<[^>]+>", " ", r[col["Descript"]]).strip()),
            "base": base, "require": parse_requires(r, col["Require1"], enum), "menpai": -1, "magic": magic,
            "group": 0, "need1": 1, "need2": 0, "set_id": 0, "ext": 0, "row": row,
        })
    return out


def import_gold(enum: dict[int, str], vi_names: dict) -> list[dict]:
    """goldequip.txt (KItemGenerator::Gen_GoldEquipment): 6 chỉ số dòng magic (DefMagic1-6) + 2 dòng ẩn của bộ mở
    rộng (ExpandMagic1-2) trỏ vào magicattrib_ge.txt — chỉ số k = dòng dữ liệu thứ k (KTabFile dòng k+1, dòng 1 là
    tiêu đề). Giá trị dòng = min + (max - min) × độ_hoàn_mỹ / 10 (lưu min/max, game tính lúc sinh).
    Số món kích hoạt (bản 15 phái tách ra file riêng):
      need2 (đủ bộ, mở hết dòng ẩn) = suite_activate_count[Group] -> ext_suite_activate_count[ExtSuite][1] -> bản cũ;
      need1 (mỗi dòng mở rộng)      = ext_suite_activate_count[ExtSuite][0] -> bản cũ -> 1."""
    path = item_file("goldequip.txt")
    ge_rows = read_tcvn(item_file("magicattrib_ge.txt"))[1:]
    gold_rows = read_tcvn(path, (4,))
    suite = read_counts("suite_activate_count.txt")
    ext_suite = read_counts("ext_suite_activate_count.txt")
    old_needs = old_gold_needs()
    ## Tên gốc dạng byte — vài dòng gốc chưa Việt hoá, tên còn chữ Hán (GBK): giải mã TCVN ra chữ lạ -> đọc lại GBK
    ## rồi chuyển âm Hán-Việt (tools/han_viet.py).
    raw_names = [line.split(b"\t")[0].strip() for line in path.read_bytes().split(b"\n")]
    col = {GOLD_HEADER_ALIAS.get(h, h): i for i, h in enumerate(open_header(path))}
    out = []
    for row, r in enumerate(gold_rows[1:]):
        if len(r) < 52 or not r[0].strip():
            continue
        r += [""] * (col["ExpandMagic2"] + 2 - len(r))
        detail = to_int(r[2], -1)
        if detail < 0 or detail > GOLD_MAX_DETAIL:
            continue
        magic = []
        for key in ["DefMagic1", "DefMagic2", "DefMagic3", "DefMagic4", "DefMagic5", "DefMagic6",
                    "ExpandMagic1", "ExpandMagic2"]:
            idx = to_int(r[col[key]], 0) if key in col else 0
            line = None
            if 0 < idx <= len(ge_rows):
                g = ge_rows[idx - 1] + [""] * 12
                attrib_id = to_int(g[4], -1)
                if attrib_id in enum:
                    line = {"attrib": enum[attrib_id], "name": vi_names.get(attrib_id, enum[attrib_id]),
                            "range": [[to_int(g[5]), to_int(g[6])], [to_int(g[7]), to_int(g[8])],
                                      [to_int(g[9]), to_int(g[10])]]}
            magic.append(line)
        req = parse_requires(r, col["Require1"], enum)
        menpai = next((v for n, v in req if n == "requiremenpai"), -1)
        name = r[0].strip()
        raw = raw_names[row + 1] if row + 1 < len(raw_names) else b""
        ## Không có chữ Latin nào nhưng có byte > 0x7F = tên chữ Hán (tên tiếng Việt TCVN luôn có chữ Latin).
        if not re.search(rb"[A-Za-z]", raw.replace(b"[", b"").replace(b"]", b"")) and re.search(rb"[\x80-\xff]", raw):
            name = to_han_viet(raw.decode("gbk", "replace"))
        group = to_int(r[col["Group"]])
        ext = to_int(r[col["ExtSuite"]])
        old1, old2 = old_needs.get(group, (1, 0))
        ext_counts = ext_suite.get(ext, [])
        need1 = ext_counts[0] if ext_counts else old1
        need2 = suite[group][0] if suite.get(group) else (ext_counts[1] if len(ext_counts) > 1 else old2)
        out.append({
            "name": name, "detail": detail, "particular": to_int(r[3]),
            "level": to_int(r[col["Level"]]), "series": to_int(r[col["Series"]], -1),
            "price": to_int(r[col["Price"]]), "image": r[col["Image"]].strip(), "intro": clean_text(r[col["Descript"]].strip()),
            "base": parse_attribs(r, col["Magic1"], 7, enum), "require": req, "menpai": menpai,
            "magic": magic, "group": group, "need1": need1, "need2": need2, "set_id": to_int(r[col["SetId"]]),
            ## Bộ MỞ RỘNG (ExtSuite gốc, 0 = không) — có thể gồm 2 Group (bộ thường + bản nâng cấp).
            "ext": ext,
            ## Số hàng dữ liệu gốc trong goldequip.txt (Item.GetRow) — bảng hình GoldEquipRes tra theo row + 1.
            "row": row,
        })
    # Bổ sung các bộ Hoàng Kim cho các phái mới (Dương Môn, Vũ Hồn, Tiêu Dao)
    start_r = len(gold_rows) + 1
    if not any(g.get("group") == 674 for g in out):
        out.extend(build_duong_gia_bow_set(start_r))
        start_r += 10
    if not any(g.get("group") == 675 for g in out):
        out.extend(new_sects_gold_sets.build_duong_gia_spear_set(start_r))
        start_r += 10
    if not any(g.get("group") == 676 for g in out):
        out.extend(new_sects_gold_sets.build_vu_hon_blade_set(start_r))
        start_r += 10
    if not any(g.get("group") == 677 for g in out):
        out.extend(new_sects_gold_sets.build_vu_hon_shield_set(start_r))
        start_r += 10
    if not any(g.get("group") == 678 for g in out):
        out.extend(new_sects_gold_sets.build_tieu_dao_sword_set(start_r))
        start_r += 10
    if not any(g.get("group") == 679 for g in out):
        out.extend(new_sects_gold_sets.build_tieu_dao_qin_set(start_r))
        start_r += 10
    if not any(g.get("group") == 680 for g in out):
        out.extend(new_sects_gold_sets.build_vu_hon_van_loc_the_thu_set(start_r))
        start_r += 10
    if not any(g.get("group") == 681 for g in out):
        out.extend(new_sects_gold_sets.build_vu_hon_van_loc_pha_tran_set(start_r))
        start_r += 10
    ## Vũ Hồn thuẫn cực phẩm "Trấn Nhạc" — 2 bộ 6 món; luôn thêm SAU CÙNG để chỉ số mảng các bộ cũ không đổi.
    if not any(g.get("group") == 682 for g in out):
        set1 = new_sects_gold_sets.build_vu_hon_tran_nhac_set1(start_r)
        out.extend(set1)
        start_r += len(set1)
    if not any(g.get("group") == 683 for g in out):
        set2 = new_sects_gold_sets.build_vu_hon_tran_nhac_set2(start_r)
        out.extend(set2)
        start_r += len(set2)
    ## Vũ Hồn đao cực phẩm "Khai Sơn" — 2 bộ 6 món, nối sau Trấn Nhạc.
    ## Tiêu Dao cầm cực phẩm "Huyền Âm" (686: 6 món, 687: 5 món) nối sau Khai Sơn.
    for group, build in ((684, new_sects_gold_sets.build_vu_hon_khai_son_set1),
                         (685, new_sects_gold_sets.build_vu_hon_khai_son_set2),
                         (686, new_sects_gold_sets.build_tieu_dao_huyen_am_set1),
                         (687, new_sects_gold_sets.build_tieu_dao_huyen_am_set2),
                         ## Hoa Sơn kiếm cực phẩm "Lăng Vân" (688: 6 món, 689: 5 món).
                         (688, new_sects_gold_sets.build_hoa_son_lang_van_set1),
                         (689, new_sects_gold_sets.build_hoa_son_lang_van_set2),
                         ## Hoa Sơn khí cực phẩm "Tử Tiêu" (690: 6 món, 691: 5 món).
                         (690, new_sects_gold_sets.build_hoa_son_tu_tieu_set1),
                         (691, new_sects_gold_sets.build_hoa_son_tu_tieu_set2),
                         ## Dương Môn cung cực phẩm "Truy Phong" (692/693) + thương cực phẩm "Hạo Thiên" (694/695).
                         (692, new_sects_gold_sets.build_duong_mon_truy_phong_set1),
                         (693, new_sects_gold_sets.build_duong_mon_truy_phong_set2),
                         (694, new_sects_gold_sets.build_duong_mon_hao_thien_set),
                         (695, new_sects_gold_sets.build_duong_mon_hao_thien_set2)):
        if not any(g.get("group") == group for g in out):
            items = build(start_r)
            out.extend(items)
            start_r += len(items)
    ## Phi phong hoàng kim: nối SAU CÙNG (sau mọi bộ tự thêm) để chỉ số mảng các món cũ không đổi.
    out.extend(build_gold_mantles())
    ## Ấn + Trang sức: nối sau phi phong (thêm 2026-12-03) — giữ nguyên chỉ số các món trước.
    out.extend(build_gold_signets_shipins(import_magic_desc()))
    return out


def import_magic_desc() -> dict:
    """settings/MagicDesc.ini [Descript]: mẫu câu hiển thị từng thuộc tính (KMagicDesc::GetDesc), VD
    lifemax_v -> "Sinh lực tối đa: #d1+ điểm"."""
    path = vltk_source.settings_file("MagicDesc.ini")
    raw = subprocess.run(["iconv", "-f", "TCVN5712-1", "-t", "UTF-8", "-c", str(path)],
                         capture_output=True, check=True).stdout.decode("utf-8", "replace")
    out = {}
    for line in raw.splitlines():
        line = line.strip()
        if not line or line.startswith(("//", "[")) or "=" not in line:
            continue
        key, value = line.split("=", 1)
        if value.strip():
            out[key.strip()] = value.strip()
    return out


def clean_text(text: str) -> str:
    """Bỏ chuỗi lỗi mã: vài ô gốc ghi tiếng Trung (GBK) nên giải mã TCVN ra dấu kết hợp rời
    (U+0300-U+036F) — tiếng Việt TCVN chuẩn luôn ra chữ dựng sẵn, không có dấu rời."""
    return "" if any("̀" <= ch <= "ͯ" for ch in text) else text


def import_skill_names() -> dict:
    """Skills.txt: SkillId -> tên (cho dòng "Kỹ năng [ <tên> ]: +N cấp" của allskill_v). Bản 15 phái thiếu vài
    trăm mã (VD 1220-1300, 1440-1470 — hoàng kim vẫn dùng) -> mã nào không có thì lấy tên ở Skills.txt bản cũ."""
    out = {}
    for path in (vltk_source.settings_file("Skills.txt"), OLD_GOLD_FILE.parent.parent / "Skills.txt"):
        if not path.exists():
            continue
        for r in read_tcvn(path)[1:]:
            if len(r) > 2 and r[2].strip().isdigit():
                name = clean_text(r[0].strip())
                if name:
                    out.setdefault(r[2].strip(), name)
    return out


## Vật phẩm KHÔNG phải trang bị: file -> cột (chỉ số 0-based) của từng trường. None = file không có cột đó.
## genre gốc: 1 thuốc (potion), 4 nhiệm vụ / dược liệu (questkey), 5 Thổ địa phù, 6 vật phẩm dùng có script.
## Thuốc phân biệt theo (loại chi tiết, CẤP) — VD Kim Sáng Dược tiểu/trung/đại cùng 1_0_0, cấp 1/2/3 — nên id thêm "_cấp".
MISC_FILES = {
    "potion.txt": {"genre": 1, "detail": 2, "particular": 3, "image": 4, "width": 6, "height": 7, "intro": 8,
                   "price": 10, "level": 11, "stack": None, "effects": 13},
    "questkey.txt": {"genre": 1, "detail": 2, "particular": 8, "image": 3, "width": 5, "height": 6, "intro": 7,
                     "price": None, "level": None, "stack": 9},
    "magicscript.txt": {"genre": 1, "detail": 2, "particular": 3, "image": 4, "width": 6, "height": 7, "intro": 8,
                        "price": 10, "level": 11, "stack": 20, "script": 13, "skill_id": 14},
    "townportal.txt": {"genre": 1, "detail": None, "particular": None, "image": 2, "width": 4, "height": 5,
                       "intro": 7, "price": 6, "level": None, "stack": None},
}


## Tên gốc ghi nhầm trong bảng (mô tả + script nói khác) — sửa theo mô tả.
MISC_NAME_FIX = {
    "4_399_1": "Thịt bò",   ## questkey 399: tên "Thịt heo" trùng 398, mô tả + ban_banh_u.lua (Đoan Ngọ) là thịt bò
}


def import_misc(enum: dict[int, str]) -> list[dict]:
    """Thuốc / vật phẩm nhiệm vụ / vật phẩm dùng -> [{id "genre_detail_particular", name, ..., effects?, script?}].
    effects (thuốc): [[thuộc tính magic gốc, giá trị, số frame]] — 5×(mã, giá trị, thời gian) của potion.txt."""
    out, seen = [], set()
    for name, cols in MISC_FILES.items():
        for r in read_tcvn(item_file(name), (cols["image"],))[1:]:
            if len(r) < 6 or not r[0].strip() or not r[1].strip().isdigit():
                continue
            r += [""] * 40

            def get(key, default=0):
                c = cols.get(key)
                return to_int(r[c], default) if c is not None else default
            item_id = "%d_%d_%d" % (get("genre"), get("detail"), get("particular"))
            if "effects" in cols:
                item_id += "_%d" % get("level")
            item = {"id": item_id, "name": MISC_NAME_FIX.get(item_id, clean_text(r[0].strip())),
                    "genre": get("genre"), "detail": get("detail"), "particular": get("particular"),
                    "image": r[cols["image"]].strip(), "width": get("width", 1), "height": get("height", 1),
                    "intro": clean_text(r[cols["intro"]].strip()), "price": get("price"), "level": get("level"),
                    "stack": get("stack"), "source": name[:-4]}
            if item["id"] in seen or not item["name"]:
                continue
            seen.add(item["id"])
            if "effects" in cols:
                item["effects"] = [[enum[to_int(r[c])], to_int(r[c + 1]), to_int(r[c + 2])]
                                   for c in range(cols["effects"], cols["effects"] + 15, 3) if to_int(r[c], -1) in enum]
            if "script" in cols:
                script = r[cols["script"]].strip()
                item["script"] = script if script.lower().endswith(".lua") else ""
                item["skill_id"] = get("skill_id")
            out.append(item)
    return out


def assign_misc_icons(misc: list, equipment: list, gold: list) -> None:
    """Trường "icon" (tên file ảnh trong assets/items/icons) cho vật phẩm khác: tên file ảnh gốc viết thường; nếu tên
    có chữ Hán (pak mã GBK) hoặc trùng tên với ảnh KHÁC đường dẫn -> âm Hán-Việt không dấu + mã crc32 của đường dẫn."""
    def base_name(path):
        return path.replace("\\", "/").rsplit("/", 1)[-1].rsplit(".", 1)[0].lower()
    owners = {}
    for it in equipment + gold + misc:
        if it.get("image"):
            owners.setdefault(base_name(it["image"]), set()).add(it["image"].lower().lstrip("\\"))
    for it in misc:
        if not it["image"]:
            it["icon"] = ""
            continue
        name = base_name(it["image"])
        if name.isascii() and len(owners[name]) == 1:
            it["icon"] = name
            continue
        plain = unicodedata.normalize("NFD", to_han_viet(name).replace("đ", "d").replace("Đ", "D"))
        slug = re.sub(r"[^a-z0-9]+", "_", "".join(ch for ch in plain if ch.isascii()).lower()).strip("_")
        it["icon"] = "%s_%08x" % (slug or "item", zlib.crc32(it["image"].lower().lstrip("\\").encode("utf-8")))


def match_indices(old: list, new: list, keys) -> list[int]:
    """Chỉ số cũ -> mới: thử lần lượt từng hàm khoá (khoá chặt trước), mỗi món mới chỉ ghép 1 lần; -1 = không còn."""
    result = [-1] * len(old)
    used = set()
    for key in keys:
        lookup = {}
        for i, it in enumerate(new):
            if i not in used:
                lookup.setdefault(key(it), []).append(i)
        for j, it in enumerate(old):
            if result[j] >= 0:
                continue
            for i in lookup.get(key(it), []):
                if i not in used:
                    result[j] = i
                    used.add(i)
                    break
    return result


def build_remap(equipment: list, gold: list) -> dict:
    """Bảng đổi chỉ số save cũ (DATA_VERSION trước) -> mới. Chạy lại importer: ghép bảng sẵn có với bước đổi mới."""
    def load(name):
        path = OUT_DIR / name
        return json.loads(path.read_text(encoding="utf-8")) if path.exists() else []
    lower = lambda s: str(s).lower().strip()  # noqa: E731
    base_map = match_indices(load("equipment.json"), equipment, [
        lambda e: (e["detail"], e["particular"], e["level"], lower(e["name"])),
        lambda e: (e["detail"], e["particular"], e["level"])])
    gold_map = match_indices(load("gold_equipment.json"), gold, [
        lambda g: (g["row"], lower(g["name"])),
        lambda g: (lower(g["name"]), g["detail"], g["particular"], g["level"], g["menpai"]),
        lambda g: (g["detail"], g["particular"], g["level"], lower(g["image"]), g["group"], g["set_id"]),
        lambda g: (g["detail"], g["particular"], g["level"], lower(g["image"]), g["group"])])
    path = OUT_DIR / "index_remap.json"
    prev = json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}
    if prev.get("version") == DATA_VERSION:
        ## Bảng đã có cho phiên bản này: chỉ số "cũ" của nó trỏ vào dữ liệu lần chạy trước -> ghép tiếp.
        base_map = [base_map[i] if 0 <= i < len(base_map) else -1 for i in prev["base"]]
        gold_map = [gold_map[i] if 0 <= i < len(gold_map) else -1 for i in prev["gold"]]
    return {"version": DATA_VERSION, "base": base_map, "gold": gold_map}


def open_header(path: Path) -> list[str]:
    return path.read_bytes().split(b"\n", 1)[0].decode("gbk", "replace").rstrip("\r").split("\t")


def main():
    enum = load_attrib_enum()
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    equipment = import_equipment(enum)
    magic = import_magic(enum)
    vi_by_attrib = {}
    for r in read_tcvn(item_file("magicattriblevel.txt"))[1:]:
        if len(r) > 4 and r[4].strip().lstrip("-").isdigit():
            vi_by_attrib.setdefault(to_int(r[4]), r[0].strip())
    gold = import_gold(enum, vi_by_attrib)
    remap = build_remap(equipment, gold)
    (OUT_DIR / "index_remap.json").write_text(json.dumps(remap, separators=(",", ":")), encoding="utf-8")
    print("Đổi chỉ số save cũ: đồ gốc mất %d/%d, hoàng kim mất %d/%d" % (
        remap["base"].count(-1), len(remap["base"]), remap["gold"].count(-1), len(remap["gold"])))
    misc = import_misc(enum)
    assign_misc_icons(misc, equipment, gold)
    (OUT_DIR / "misc_items.json").write_text(json.dumps(misc, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    by_source = {}
    for it in misc:
        by_source[it["source"]] = by_source.get(it["source"], 0) + 1
    print(f"Vật phẩm khác: {len(misc)} món {by_source}")
    (OUT_DIR / "equipment.json").write_text(json.dumps(equipment, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    (OUT_DIR / "magic_attribs.json").write_text(json.dumps(magic, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    (OUT_DIR / "gold_equipment.json").write_text(json.dumps(gold, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    skills = import_skill_names()
    (OUT_DIR / "skill_names.json").write_text(json.dumps(skills, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"Tên kỹ năng theo mã: {len(skills)} (VD 271 = {skills.get('271')})")
    desc = import_magic_desc()
    (OUT_DIR / "magic_desc.json").write_text(json.dumps(desc, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"Mẫu câu thuộc tính: {len(desc)} (VD lifemax_v = {desc.get('lifemax_v')})")
    print(f"Hoàng kim: {len(gold)} món (có môn phái: {sum(1 for g in gold if g['menpai'] >= 0)})")
    print("Mẫu hoàng kim:", gold[0]["name"], gold[0]["menpai"], gold[0]["group"], gold[0]["magic"][:2])
    by_detail = {}
    for it in equipment:
        by_detail[it["detail"]] = by_detail.get(it["detail"], 0) + 1
    print(f"Đồ gốc: {len(equipment)} món theo loại chi tiết {by_detail}")
    print(f"Thuộc tính magic: {len(magic)} dòng")
    print("Mẫu:", equipment[0]["name"], equipment[0]["base"], equipment[0]["require"])
    print("Mẫu magic:", magic[0])


if __name__ == "__main__":
    main()
