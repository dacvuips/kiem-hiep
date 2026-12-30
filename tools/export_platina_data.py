r"""Xuất dữ liệu TRANG BỊ BẠCH KIM từ source VLTK gốc (E:\jx15_src) -> data/items/platina_equipment.json.

    python -X utf8 tools/export_platina_data.py

Nguồn:
  - settings/item/004/platinaequip.txt (140 món [Thiên Tứ], dòng 1..140 ứng với goldequip.txt row 0..139)
  - settings/item/004/magicattrib_ge.txt (khoảng chỉ số cấp 0 và cấp 10 của 6 dòng thuộc tính)
  - settings/task/equipex/platina_def.txt (hệ số TASKRATE nâng cấp chuẩn của 39 món gốc)
"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from import_vltk_items import load_attrib_enum, to_int  # noqa: E402
import vltk_source  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "data" / "items" / "platina_equipment.json"

TCVN_MAP = {
    0xA1: "Ă", 0xA2: "Â", 0xA3: "Ê", 0xA4: "Ô", 0xA5: "Ơ", 0xA6: "Ư", 0xA7: "Đ",
    0xA8: "ă", 0xA9: "â", 0xAA: "ê", 0xAB: "ô", 0xAC: "ơ", 0xAD: "ư", 0xAE: "đ",
    0xB5: "à", 0xB6: "ả", 0xB7: "ã", 0xB8: "á", 0xB9: "ạ",
    0xBB: "ằ", 0xBC: "ẳ", 0xBD: "ẵ", 0xBE: "ắ", 0xC6: "ặ",
    0xC7: "ầ", 0xC8: "ẩ", 0xC9: "ẫ", 0xCA: "ấ", 0xCB: "ậ",
    0xCC: "è", 0xCE: "ẻ", 0xCF: "ẽ", 0xD0: "é", 0xD1: "ẹ",
    0xD2: "ề", 0xD3: "ể", 0xD4: "ễ", 0xD5: "ế", 0xD6: "ệ",
    0xD7: "ì", 0xD8: "ỉ", 0xDC: "ĩ", 0xDD: "í", 0xDE: "ị",
    0xDF: "ò", 0xE1: "ỏ", 0xE2: "õ", 0xE3: "ó", 0xE4: "ọ",
    0xE5: "ồ", 0xE6: "ổ", 0xE7: "ỗ", 0xE8: "ố", 0xE9: "ộ",
    0xEA: "ờ", 0xEB: "ở", 0xEC: "ỡ", 0xED: "ớ", 0xEE: "ợ",
    0xEF: "ù", 0xF1: "ủ", 0xF2: "ũ", 0xF3: "ú", 0xF4: "ụ",
    0xF5: "ừ", 0xF6: "ử", 0xF7: "ữ", 0xF8: "ứ", 0xF9: "ự",
    0xFA: "ỳ", 0xFB: "ỷ", 0xFC: "ỹ", 0xFD: "ý", 0xFE: "ỵ",
}


def read_tcvn_pure(path: Path) -> list[list[str]]:
    b = path.read_bytes()
    text = "".join(TCVN_MAP.get(x, chr(x)) if x >= 0x80 else chr(x) for x in b)
    return [line.rstrip("\r").split("\t") for line in text.split("\n")]


def to_float(text: str, default: float = 0.0) -> float:
    try:
        return float(text.strip())
    except (ValueError, AttributeError):
        return default


def default_taskrate(detail: int) -> float:
    if detail in (0, 1):
        return 5.0
    if detail == 2:
        return 4.0
    return 3.0


def main() -> None:
    enum = load_attrib_enum()
    p_eq = read_tcvn_pure(vltk_source.settings_file("item/004/platinaequip.txt"))
    m_ge = read_tcvn_pure(vltk_source.settings_file("item/004/magicattrib_ge.txt"))
    p_def = read_tcvn_pure(vltk_source.settings_file("task/equipex/platina_def.txt"))

    def_rates: dict[int, float] = {}
    for r in p_def[1:]:
        if len(r) >= 4 and r[1].strip().isdigit():
            def_rates[to_int(r[1])] = to_float(r[3], 4.0)

    def parse_ge(idx: int) -> dict | None:
        if idx <= 0 or idx >= len(m_ge):
            return None
        mr = m_ge[idx]
        if len(mr) < 11:
            return None
        aid = to_int(mr[4], -1)
        if aid not in enum:
            return None
        return {
            "attrib": enum[aid],
            "range": [
                [to_int(mr[5]), to_int(mr[6])],
                [to_int(mr[7]), to_int(mr[8])],
                [to_int(mr[9]), to_int(mr[10])],
            ],
        }

    out: dict[str, dict] = {}
    for pid in range(1, 141):
        r = p_eq[pid]
        if len(r) < 59 or not r[0].strip():
            continue
        detail = to_int(r[2])
        base = []
        for k in range(7):
            col = 13 + k * 3
            aid = to_int(r[col], -1)
            if aid > 0 and aid in enum:
                base.append([enum[aid], to_int(r[col + 1]), to_int(r[col + 2])])

        magic = []
        for k in range(6):
            m0 = parse_ge(to_int(r[46 + k * 2]))
            m10 = parse_ge(to_int(r[47 + k * 2]))
            if m0 is None and m10 is None:
                magic.append(None)
                continue
            if m0 is None:
                m0 = m10
            if m10 is None:
                m10 = m0
            entry = {
                "attrib": m0["attrib"],
                "r0": m0["range"],
                "r10": m10["range"],
            }
            if m10["attrib"] != m0["attrib"]:
                entry["attrib10"] = m10["attrib"]
            magic.append(entry)

        gold_row = pid - 1
        out[str(gold_row)] = {
            "pid": pid,
            "gold_row": gold_row,
            "name": r[0].strip(),
            "detail": detail,
            "group": to_int(r[58]),
            "taskrate": def_rates.get(pid, default_taskrate(detail)),
            "in_def": pid in def_rates,
            "base": base,
            "magic": magic,
        }

    OUT.write_text(json.dumps(out, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"platina_equipment.json: {len(out)} món ({sum(1 for v in out.values() if v['in_def'])} món có trong platina_def.txt)")


if __name__ == "__main__":
    main()
