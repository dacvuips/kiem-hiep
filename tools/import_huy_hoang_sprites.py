"""Xuất hình búp / quả của sự kiện Quả Huy Hoàng (NPC gốc 1110 búp, 1111 quả, 1117 búp vàng, 1118 quả vàng ->
bộ passerby204-207) thành assets/events/huy_hoang/<tên>.png + meta.json (cắt theo ô, offset so với điểm chân)."""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(__file__))
import import_vltk_monsters as mon  # noqa: E402
from import_vltk_avatar import Tables  # noqa: E402

OUT = mon.ROOT / "assets/events/huy_hoang"
RES = {"bud": "passerby204", "fruit": "passerby205", "gold_bud": "passerby206", "gold_fruit": "passerby207"}


def main():
    tables = Tables()
    folders, table = {}, {}
    for line in tables.lines("人物类型.txt")[1:]:
        c = line.split("\t")
        if len(c) > 2:
            folders[c[0].strip()] = c[2].strip()
    for line in tables.lines("普通npc资源.txt")[1:]:
        c = line.split("\t")
        table[c[0].strip()] = c[1:]
    OUT.mkdir(parents=True, exist_ok=True)
    mon.OUT_PNG = OUT
    mon._init_worker()
    meta = {}
    for name, res in RES.items():
        files = [f.strip() for f in table.get(res, []) if f.strip()]
        print(name, res, folders.get(res), files[:3])
        for f in files:
            _, desc = mon.export_sheet((name, "\\" + folders[res] + "\\" + f))
            if desc and "error" not in desc:
                meta[name] = desc
                break
    (OUT / "meta.json").write_text(json.dumps(meta, indent=1), encoding="utf-8", newline="\n")
    print(meta)


if __name__ == "__main__":
    main()
