"""Thu nhỏ 3 font Noto CJK làm fallback (assets/fonts/NotoSans{JP,KR,SC}.ttf) — gói core nhẹ đi ~23 MB.

Font gốc Noto là font biến thiên (trục wght 100..900, mặc định 100). Godot không đặt trục nào nên đang vẽ ở 100 ->
cố định đúng wght=100 (hình chữ y như trước) và bỏ dữ liệu biến thiên. Chuỗi fallback (ui/common/game_ui.gd) là
JP -> KR -> SC, nên:
  - JP chỉ giữ kana + dấu câu (chữ Hán để SC vẽ),
  - KR chỉ giữ Hangul + jamo + dấu câu,
  - SC giữ nguyên bộ chữ (Hán giản/phồn thể).
Chỉ mất các chữ Hán tương thích / mở rộng hiếm có ở JP/KR mà SC không có (không có trong dữ liệu game).

Chạy với font GỐC (lấy lại từ git trước commit thu nhỏ, hoặc tải Noto Sans JP/KR/SC variable):
    python tools/subset_cjk_fonts.py <thư_mục_font_gốc>
"""
from __future__ import annotations

import sys
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "fonts"
WEIGHT = 100  # = giá trị mặc định của trục wght trong font gốc
PUNCT = [(0x20, 0x7E), (0x3000, 0x303F), (0xFF00, 0xFFEF), (0x2000, 0x206F)]
KEEP: dict[str, list[tuple[int, int]] | None] = {
    "NotoSansJP": PUNCT + [(0x3040, 0x30FF), (0x31F0, 0x31FF), (0x3190, 0x319F)],
    "NotoSansKR": PUNCT + [(0xAC00, 0xD7A3), (0x1100, 0x11FF), (0x3130, 0x318F), (0xA960, 0xA97F),
                           (0xD7B0, 0xD7FF), (0x3200, 0x321E), (0x3260, 0x327E)],
    "NotoSansSC": None,  # giữ đủ chữ
}


def main() -> None:
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    src_dir = Path(sys.argv[1])
    for name, ranges in KEEP.items():
        src = src_dir / f"{name}.ttf"
        font = TTFont(src)
        if "fvar" not in font:
            sys.exit(f"{src} không phải font gốc (đã thu nhỏ rồi?)")
        font = instancer.instantiateVariableFont(font, {"wght": WEIGHT})
        if ranges:
            opt = subset.Options()
            opt.layout_features = ["*"]
            opt.name_IDs = ["*"]
            opt.notdef_outline = True
            sub = subset.Subsetter(opt)
            sub.populate(unicodes=[c for a, b in ranges for c in range(a, b + 1)])
            sub.subset(font)
        dst = OUT / f"{name}.ttf"
        font.save(dst)
        print(f"{name}: {src.stat().st_size / 1048576:.1f} MB -> {dst.stat().st_size / 1048576:.2f} MB")


if __name__ == "__main__":
    main()
