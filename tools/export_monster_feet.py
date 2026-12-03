#!/usr/bin/env python3
"""Xuất HÀNG CHÂN THẬT của từng frame quái -> data/monsters/feet.json (chế độ 3D dùng, ActorFrames3D).

Mỗi frame trong sheet (assets/monster/<key>.png, lưới theo data/monsters/anims.json) có thể chừa khoảng trống /
bóng mờ vẽ sẵn dưới bàn chân. 3D dựng thân quái đứng và neo BÀN CHÂN THẬT xuống đất -> cần biết hàng điểm ảnh ĐẶC
(alpha >= 230) thấp nhất của frame. Giá trị = chỉ số hàng đó + 1 (tính từ mép trên frame); 0 = frame không có điểm đặc.

Chạy lại khi thêm / đổi hình quái:  python tools/export_monster_feet.py
"""
import json
import pathlib

import numpy as np
from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parent.parent
ANIMS = ROOT / "data" / "monsters" / "anims.json"
PNG_DIR = ROOT / "assets" / "monster"
OUT = ROOT / "data" / "monsters" / "feet.json"
SOLID = 230


def main() -> None:
    anims = json.loads(ANIMS.read_text(encoding="utf-8"))
    out = {}
    missing = 0
    for key, a in sorted(anims.items()):
        png = PNG_DIR / f"{key}.png"
        if not png.exists():
            missing += 1
            continue
        im = Image.open(png)
        if im.mode != "RGBA":
            im = im.convert("RGBA")
        alpha = np.asarray(im)[:, :, 3]
        w, h = int(a["size"][0]), int(a["size"][1])
        cols = max(1, int(a["cols"]))
        rows = []
        for f in range(int(a["frames"])):
            x0, y0 = (f % cols) * w, (f // cols) * h
            cell = alpha[y0:y0 + h, x0:x0 + w]
            solid = np.nonzero((cell >= SOLID).any(axis=1))[0]
            rows.append(int(solid[-1]) + 1 if solid.size else 0)
        out[key] = rows
    OUT.write_text(json.dumps(out, separators=(",", ":")), encoding="utf-8", newline="\n")
    print(f"feet.json: {len(out)} anim, thiếu png {missing}, {OUT.stat().st_size // 1024} KB")


if __name__ == "__main__":
    main()
