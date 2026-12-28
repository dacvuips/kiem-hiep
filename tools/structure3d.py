"""SỔ ĐÁNH DẤU ẢNH ĐÃ DỰNG 3D (vật thể / công trình / cây cỏ trên map) + danh sách việc theo map.

Sổ: data/avatar3d/structures/registry.json  - 1 mục / 1 model, khoá = tên model (= tên file .glb, = tên ảnh nguồn):
    "e1469522"   -> ảnh ráp nguyên bộ tools/merged_sprites/e1469522.png, thay cho mọi mảnh e1469522_* trên map
    "0e46cecc_13"-> ảnh đơn, thay đúng mảnh đó
  status: "done" (đã có .glb, dùng lại cho MỌI map, không dựng lại) | "skip" (không dựng 3D, có lý do) | "wip"
  kind: "plant" (cây / cỏ / hoa / lá -> PHẢI có chuyển động) | "building" | "prop" | "effect" (lửa, khói... -> skip)

Mỗi ảnh đã dựng chỉ dựng 1 lần: map khác dùng cùng ảnh tự lấy model đó (World3DView tìm theo tên ảnh).

Cách dùng:
    python tools/structure3d.py status --map map_378           # bảng việc của map: done / todo / skip
    python tools/structure3d.py status --map map_378 --todo    # chỉ ảnh còn phải dựng
    python tools/structure3d.py mark 0e46cecc_13 --status done --kind plant --animated --gate color_match.json
    python tools/structure3d.py mark 9b28d536 --status skip --kind effect --note "lửa: hiệu ứng, không dựng khối"
    python tools/structure3d.py check                          # sổ <-> file .glb có khớp không
    python tools/structure3d.py maps 0e46cecc_13               # ảnh này còn dùng ở map nào
    python tools/structure3d.py ref 0c463014                   # chuẩn bị thư mục dựng tools/structure3d_build/<tên>/
    python tools/structure3d.py clean 82d4c9a3_0               # làm sạch lại tex.png (bóng + vụn rời) rồi xuất lại GLB

CÔNG TRÌNH THEO BỐ CỤC: lệnh `ref` dựng ảnh tham chiếu ĐÚNG NHƯ GAME VẼ (cụm ráp nhiều mảnh / ảnh xô nghiêng theo ma
trận "m") + layout.json (vị trí từng mảnh trong ảnh tham chiếu, pivot = giữa đáy ảnh). Khi `mark ... done`, bố cục chép
vào data/avatar3d/structures/layouts.json -> World3DView đặt 1 model thay cả cụm (_layout_piece).
"""
from __future__ import annotations

import argparse
import datetime
import gzip
import json
import sys
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MAPS = ROOT / "world" / "maps"
MERGED = ROOT / "tools" / "merged_sprites"
STRUCT = ROOT / "data" / "avatar3d" / "structures"
REGISTRY = STRUCT / "registry.json"
TREE_JSON = ROOT / "data" / "maps" / "tree_sprites.json"
LAYOUTS = STRUCT / "layouts.json"
BUILD = ROOT / "tools" / "structure3d_build"
SHADOW_RGB_MAX = 12     ## bóng vẽ sẵn: điểm ảnh gần đen ...
SHADOW_ALPHA_MAX = 235  ## ... và bán trong suốt -> bỏ (quy tắc riêng 3: bóng do engine)
SPECK_MAX_PX = 30       ## cụm điểm ảnh rời < 30 px (vụn viền bóng vẽ sẵn, bụi): bỏ — game vẽ viền bằng alpha trộn nên vụn
                        ## nào còn alpha > 0 cũng hiện thành vệt lem nhem trên khối / tấm phần dư
EXTS = (".glb", ".gltf", ".fbx", ".tscn")


def load_registry() -> dict:
    if REGISTRY.is_file():
        return json.loads(REGISTRY.read_text(encoding="utf-8"))
    return {"note": "Sổ ảnh đã dựng 3D - tools/structure3d.py. Khoá = tên model = tên ảnh nguồn.", "models": {}}


def save_registry(reg: dict) -> None:
    reg["models"] = dict(sorted(reg["models"].items()))
    with open(REGISTRY, "w", encoding="utf-8", newline="\n") as f:
        json.dump(reg, f, ensure_ascii=False, indent=1)
        f.write("\n")


def model_file(name: str) -> Path | None:
    for e in EXTS:
        p = STRUCT / (name + e)
        if p.is_file():
            return p
    return None


def guess_kind(code: str) -> str:
    if not TREE_JSON.is_file():
        return ""
    ts = json.loads(TREE_JSON.read_text(encoding="utf-8"))
    for key, kind in (("hashes", "plant"), ("clump", "plant"), ("cover_plant", "plant"), ("props", "prop"),
                      ("cover_prop", "prop"), ("flat", "flat"), ("composite", "building")):
        if code in ts.get(key, []):
            return kind
    return ""


def map_usage(map_names: list[str] | None = None) -> dict[str, Counter]:
    """map -> Counter(tên ảnh -> số chỗ đặt)."""
    out: dict[str, Counter] = {}
    dirs = [MAPS / m for m in map_names] if map_names else sorted(MAPS.glob("map_*"))
    for mdir in dirs:
        c: Counter = Counter()
        for f in (mdir / "chunks").glob("*.json.gz"):
            with gzip.open(f, "rt", encoding="utf-8") as fh:
                d = json.load(fh)
            for cell in d.get("r", {}).values():
                for o in cell.get("objects", []):
                    if o.get("img"):
                        c[Path(o["img"]).stem] += 1
        if c:
            out[mdir.name] = c
    return out


def work_items(usage: Counter) -> list[dict]:
    """Ảnh trên map -> việc dựng: mã có ảnh ráp (merged_sprites/<mã>.png + .json) = 1 việc nguyên bộ; còn lại từng ảnh."""
    by_code: dict[str, list[str]] = defaultdict(list)
    for img in usage:
        by_code[img.split("_")[0]].append(img)
    items = []
    for code, imgs in sorted(by_code.items()):
        if (MERGED / f"{code}.png").is_file():
            items.append({"name": code, "covers": sorted(imgs), "uses": sum(usage[i] for i in imgs),
                          "source": f"tools/merged_sprites/{code}.png", "merged": True, "code": code})
        else:
            for img in sorted(imgs):
                items.append({"name": img, "covers": [img], "uses": usage[img],
                              "source": f"tools/merged_sprites/{img}.png", "merged": False, "code": code})
    return items


def item_status(it: dict, reg: dict) -> str:
    m = reg["models"].get(it["name"])
    if m and m.get("status") == "skip":
        return "skip"
    if model_file(it["name"]) is not None:
        return "done" if m and m.get("status") == "done" else "glb-chưa-ghi-sổ"
    if not it["merged"]:
        ## Mảnh đơn của mã đã có model nguyên bộ -> đã xong theo bộ
        mc = reg["models"].get(it["code"])
        if mc and mc.get("status") == "done" and model_file(it["code"]) is not None:
            return "done(bộ)"
    if m and m.get("status") == "skip":
        return "skip"
    return m.get("status", "todo") if m else "todo"


def cmd_status(a) -> int:
    reg = load_registry()
    usage = map_usage([a.map])[a.map] if a.map else Counter()
    if not usage:
        print(f"Không thấy vật thể nào trong {a.map}")
        return 1
    rows = []
    for it in work_items(usage):
        st = item_status(it, reg)
        if a.todo and st not in ("todo", "wip"):
            continue
        m = reg["models"].get(it["name"], {})
        kind = m.get("kind") or guess_kind(it["code"]) or "?"
        rows.append((st, kind, it["name"], it["uses"], len(it["covers"]), it["source"], m.get("note", "")))
    order = {"todo": 0, "wip": 1, "glb-chưa-ghi-sổ": 2, "done": 3, "done(bộ)": 4, "skip": 5}
    rows.sort(key=lambda r: (order.get(r[0], 9), r[1], -r[3]))
    if a.json:
        print(json.dumps([dict(zip(("status", "kind", "name", "uses", "pieces", "source", "note"), r)) for r in rows],
                         ensure_ascii=False, indent=1))
        return 0
    print(f"{'trạng thái':16} {'loại':9} {'model':13} {'chỗ đặt':>7} {'mảnh':>4}  nguồn / ghi chú")
    for r in rows:
        print(f"{r[0]:16} {r[1]:9} {r[2]:13} {r[3]:7} {r[4]:4}  {r[5]}{('  - ' + r[6]) if r[6] else ''}")
    tally = Counter(r[0] for r in rows)
    print("Tổng:", ", ".join(f"{k} {v}" for k, v in sorted(tally.items(), key=lambda kv: order.get(kv[0], 9))))
    return 0


def cmd_mark(a) -> int:
    reg = load_registry()
    m = reg["models"].setdefault(a.name, {})
    m["status"] = a.status
    if a.kind:
        m["kind"] = a.kind
    if a.status == "done" and model_file(a.name) is None:
        print(f"LỖI: chưa có file {a.name}.glb trong {STRUCT}", file=sys.stderr)
        return 1
    code = a.name.split("_")[0]
    merged = "_" not in a.name and (MERGED / f"{a.name}.png").is_file()
    m["source"] = f"tools/merged_sprites/{a.name}.png"
    if merged:
        meta = json.loads((MERGED / f"{a.name}.json").read_text(encoding="utf-8")) if (MERGED / f"{a.name}.json").is_file() else {}
        m["covers"] = sorted({p["img"] for p in meta.get("pieces", [])})
    if a.animated is not None:
        m["animated"] = a.animated
    if (m.get("kind") == "plant") and a.status == "done" and not m.get("animated"):
        print("LỖI: cây / cỏ / hoa / lá phải có chuyển động (--animated)", file=sys.stderr)
        return 1
    if a.gate:
        g = json.loads(Path(a.gate).read_text(encoding="utf-8"))
        m["color_gate"] = {k: g.get(k) for k in ("pass", "meanDeltaE00", "p95DeltaE00", "silhouetteIoU")}
    if a.note is not None:
        m["note"] = a.note
    if a.by:
        m["by"] = a.by
    m["date"] = datetime.date.today().isoformat()
    m["maps"] = sorted(mp for mp, c in map_usage().items() if any(k == a.name or k.split("_")[0] == code and merged for k in c))
    save_registry(reg)
    if a.status == "done":
        _write_layout(a.name)
    print(f"Đã ghi sổ: {a.name} -> {a.status} (dùng ở {len(m['maps'])} map)")
    return 0


def cmd_check(_a) -> int:
    reg = load_registry()
    bad = 0
    files = {p.stem for p in STRUCT.iterdir() if p.suffix in EXTS}
    for name, m in reg["models"].items():
        if m.get("status") == "done" and name not in files:
            print(f"Sổ ghi done nhưng thiếu file: {name}")
            bad += 1
        if m.get("kind") == "plant" and m.get("status") == "done" and not m.get("animated"):
            print(f"Cây cỏ chưa có chuyển động: {name}")
            bad += 1
    for name in sorted(files - set(reg["models"])):
        print(f"Có file nhưng chưa ghi sổ: {name}")
        bad += 1
    print("Sổ khớp file." if bad == 0 else f"{bad} chỗ lệch.")
    return 0 if bad == 0 else 1


def _placements(img: str) -> list[dict]:
    out = []
    for mdir in [MAPS / "map_378"] + sorted(MAPS.glob("map_*")):
        for f in (mdir / "chunks").glob("*.json.gz"):
            with gzip.open(f, "rt", encoding="utf-8") as fh:
                d = json.load(fh)
            for cell in d.get("r", {}).values():
                for o in cell.get("objects", []):
                    if Path(o.get("img", "")).stem == img:
                        out.append(o)
        if out:
            return out
    return out


def _components(mask):
    """Gán nhãn cụm 8-liền (không cần scipy). Trả (nhãn HxW, mảng diện tích theo nhãn, nhãn 0 = nền)."""
    import numpy as np
    from collections import deque
    H, W = mask.shape
    lab = np.zeros((H, W), np.int32)
    sizes = [0]
    ys, xs = np.nonzero(mask)
    for y0, x0 in zip(ys.tolist(), xs.tolist()):
        if lab[y0, x0]:
            continue
        k = len(sizes)
        lab[y0, x0] = k
        q = deque([(y0, x0)])
        n = 0
        while q:
            y, x = q.popleft()
            n += 1
            for ny in (y - 1, y, y + 1):
                if 0 <= ny < H:
                    for nx in (x - 1, x, x + 1):
                        if 0 <= nx < W and mask[ny, nx] and not lab[ny, nx]:
                            lab[ny, nx] = k
                            q.append((ny, nx))
        sizes.append(n)
    return lab, np.array(sizes)


def clean_texture(im):
    """Bỏ bóng vẽ sẵn (gần đen + bán trong suốt) và cụm vụn rời < SPECK_MAX_PX. Trả (ảnh mới, số px bóng, số px vụn)."""
    import numpy as np
    tex = im.copy()
    shadow = (tex[..., :3].max(-1) <= SHADOW_RGB_MAX) & (tex[..., 3] > 0) & (tex[..., 3] < SHADOW_ALPHA_MAX)
    tex[shadow, 3] = 0
    lab, sizes = _components(tex[..., 3] > 0)
    speck = (sizes[lab] < SPECK_MAX_PX) & (lab > 0)
    tex[speck, 3] = 0
    return tex, int(shadow.sum()), int(speck.sum())


def cmd_clean(a) -> int:
    """Làm sạch lại tex.png của thư mục dựng đã có (từ ref.png) — sau đó phải xuất lại GLB."""
    from PIL import Image
    import numpy as np
    for n in a.names:
        out = BUILD / n
        if not (out / "ref.png").is_file():
            print(f"không có {out / 'ref.png'}", file=sys.stderr)
            return 1
        tex, sh, sp = clean_texture(np.array(Image.open(out / "ref.png").convert("RGBA")))
        Image.fromarray(tex).save(out / "tex.png")
        print(f"{n}: bỏ {sh} px bóng vẽ sẵn, {sp} px vụn rời")
    return 0


def cmd_ref(a) -> int:
    """Thư mục dựng: ref.png (như game vẽ), tex.png (bỏ bóng vẽ sẵn), layout.json, frame.json."""
    from PIL import Image
    import numpy as np
    sys.path.insert(0, str(ROOT / "tools"))
    import merge_map_sprites as mms
    out = BUILD / a.name
    out.mkdir(parents=True, exist_ok=True)
    merged_json = MERGED / f"{a.name}.json"
    if "_" not in a.name and merged_json.is_file():
        Image.open(MERGED / f"{a.name}.png").convert("RGBA").save(out / "ref.png")
        meta = json.loads(merged_json.read_text(encoding="utf-8"))
    else:
        ps = _placements(a.name)
        if not ps:
            print(f"LỖI: không thấy ảnh {a.name} trên map nào", file=sys.stderr)
            return 1
        o = ps[0]
        w, h = Image.open(mms.SHARED_DIR / f"{a.name}.png").size
        item = {"img": f"{a.name}.png", "x": float(o["x"]), "y": float(o["y"]), "sy": float(o.get("sy", o["y"])),
                "m": o.get("m"), "bbox": mms.object_bbox(o, w, h)}
        mms.render_cluster([item], out / "ref.png")
        meta = json.loads((out / "ref.json").read_text(encoding="utf-8"))
        (out / "ref.json").unlink()
    im = np.array(Image.open(out / "ref.png").convert("RGBA"))
    H, W = im.shape[:2]
    tex, n_shadow, n_speck = clean_texture(im)
    Image.fromarray(tex).save(out / "tex.png")
    layout = {"pivot": [W / 2, H], "size": [W, H],
              "pieces": [{"img": p["img"], "x": p["x"], "y": p["y"]} for p in meta["pieces"]]}
    with open(out / "layout.json", "w", encoding="utf-8", newline="\n") as f:
        json.dump(layout, f, ensure_ascii=False, indent=1)
    with open(out / "frame.json", "w", encoding="utf-8", newline="\n") as f:
        json.dump({"width": W, "height": H, "pivotU": W / 2, "pivotV": H}, f)
    print(f"{out}: {W}x{H}, {len(layout['pieces'])} mảnh, bỏ {n_shadow} điểm ảnh bóng vẽ sẵn, {n_speck} vụn rời")
    return 0


def _write_layout(name: str) -> None:
    lf = BUILD / name / "layout.json"
    if not lf.is_file():
        return
    d = json.loads(LAYOUTS.read_text(encoding="utf-8")) if LAYOUTS.is_file() else {
        "note": "Bố cục cụm mảnh ảnh -> 1 model (tools/structure3d.py, World3DView._layout_piece)", "models": {}}
    prev = d["models"].get(name, {})
    d["models"][name] = json.loads(lf.read_text(encoding="utf-8"))
    d["models"][name]["attached"] = bool(prev.get("attached", False))   ## chưa gắn map cho tới lệnh attach
    for k in ("maps", "tol", "cuts", "cut_of", "lift"):   ## giữ map được gắn thử, tầm gom mảnh, bản cắt theo chỗ đặt
        if k in prev:
            d["models"][name][k] = prev[k]
    d["models"] = dict(sorted(d["models"].items()))
    with open(LAYOUTS, "w", encoding="utf-8", newline="\n") as f:
        json.dump(d, f, ensure_ascii=False, indent=1)
        f.write("\n")


def cmd_attach(a) -> int:
    """Gắn / gỡ model theo bố cục vào map (World3DView chỉ dùng mục attached = true)."""
    d = json.loads(LAYOUTS.read_text(encoding="utf-8"))
    names = list(d["models"]) if a.all else a.names
    for n in names:
        if n not in d["models"]:
            print(f"không có trong layouts.json: {n}", file=sys.stderr)
            return 1
        d["models"][n]["attached"] = not a.off
        if a.map and not a.off:
            d["models"][n]["maps"] = sorted(a.map)   ## chỉ gắn ở các map này
        else:
            d["models"][n].pop("maps", None)
    with open(LAYOUTS, "w", encoding="utf-8", newline="\n") as f:
        json.dump(d, f, ensure_ascii=False, indent=1)
        f.write("\n")
    print(("Gỡ" if a.off else "Gắn") + f" {len(names)} model. Nhớ: godot --headless --import, rồi đặt detect_3d/compress_to=0 cho ảnh <tên>_*.png.import")
    return 0


JOIN_PX = 8.0   ## = World3DView.LAYOUT_JOIN_PX


def map_clusters(mp: str, models: dict) -> dict[str, list[dict]]:
    """Các cụm mảnh ảnh trên 1 map, gom đúng luật World3DView._find_layout_cluster: tên model -> [{x, y, imgs, objs}]."""
    by = {p["img"]: (n, p["x"], p["y"]) for n, v in models.items() if not v.get("cut_of") for p in v["pieces"]}
    out: dict[str, list[dict]] = {}
    for f in sorted((MAPS / mp / "chunks").glob("*.json.gz")):
        with gzip.open(f, "rt", encoding="utf-8") as fh:
            d = json.load(fh)
        for cell in d.get("r", {}).values():
            for o in cell.get("objects", []):
                img = Path(o.get("img") or "").stem
                if img not in by:
                    continue
                n, px, py = by[img]
                x, y = float(o["x"]) - px, float(o["y"]) - py
                best, bd = None, float(models[n].get("tol", JOIN_PX))
                for c in out.setdefault(n, []):
                    dist = max(abs(c["x"] - x), abs(c["y"] - y))
                    if dist <= bd and not (dist >= 1 and img in c["imgs"]):
                        best, bd = c, dist
                if best is None:
                    best = {"x": x, "y": y, "imgs": [], "objs": []}
                    out[n].append(best)
                best["imgs"].append(img)
                best["objs"].append(o)
    return out


def cut_name(name: str, imgs) -> str:
    """Tên bản cắt: chỉ gồm các mảnh map đang dùng, VD 27e83786 + mảnh 2, 3 -> 27e83786_c23."""
    return name + "_c" + "".join(sorted({i.split("_")[-1] for i in imgs}, key=int))


def cmd_cuts(a) -> int:
    """Chỗ nào map chỉ dùng một phần số mảnh của model: ghi bản cắt (<tên>_c<mảnh>, đã có GLB) vào đúng chỗ đó.
    Dòng đặt tay (model không theo tên <tên>_c<mảnh>, VD tường cắt ngắn chỗ đâm nhau) được giữ nguyên."""
    d = json.loads(LAYOUTS.read_text(encoding="utf-8"))
    ms = d["models"]
    maps = sorted(p.name for p in MAPS.glob("map_*") if (p / "chunks").is_dir()) if a.all else (a.map or [])
    missing, n_put = {}, 0
    for mp in maps:
        for n, cl in map_clusters(mp, {k: v for k, v in ms.items() if v.get("attached") and mp in v.get("maps", [mp])}).items():
            full = {p["img"] for p in ms[n]["pieces"]}
            cuts = ms[n].setdefault("cuts", {})
            rows = [r for r in cuts.get(mp, []) if r[2] != "-" and not r[2].startswith(n + "_c")]
            for c in cl:
                if set(c["imgs"]) == full or any(max(abs(r[0] - c["x"]), abs(r[1] - c["y"])) <= JOIN_PX for r in rows):   ## đủ mảnh, hoặc đã có dòng đặt tay (VD nguyên nhà lấn ra ngoài mép map)
                    continue
                cn = cut_name(n, c["imgs"])
                if cn not in ms or model_file(cn) is None:
                    missing.setdefault(cn, []).append(mp)
                    rows.append([c["x"], c["y"], "-"])   ## chưa có bản cắt: chỗ này giữ ảnh 2D
                    continue
                ms[cn].update(attached=True, cut_of=n, maps=sorted(set(ms[cn].get("maps", [])) | {mp}))
                rows.append([c["x"], c["y"], cn])
            n_put += len(rows)
            cuts[mp] = rows
            if not rows:
                del cuts[mp]
            if not cuts:
                del ms[n]["cuts"]
    with open(LAYOUTS, "w", encoding="utf-8", newline="\n") as f:
        json.dump(d, f, ensure_ascii=False, indent=1)
        f.write("\n")
    print(f"{len(maps)} map: {n_put} chỗ dùng bản cắt")
    for cn, m in sorted(missing.items()):
        print(f"  CHƯA có bản cắt {cn} (chỗ đó giữ ảnh 2D): {len(m)} chỗ, {sorted(set(m))}")
    return 1 if missing else 0


def cmd_maps(a) -> int:
    code = a.name.split("_")[0]
    merged = "_" not in a.name
    for mp, c in map_usage().items():
        n = sum(v for k, v in c.items() if k == a.name or (merged and k.split("_")[0] == code))
        if n:
            print(f"{mp}: {n} chỗ")
    return 0


def main() -> int:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("status")
    s.add_argument("--map", required=True)
    s.add_argument("--todo", action="store_true")
    s.add_argument("--json", action="store_true")
    m = sub.add_parser("mark")
    m.add_argument("name")
    m.add_argument("--status", required=True, choices=["done", "skip", "wip", "todo"])
    m.add_argument("--kind", choices=["plant", "building", "prop", "effect", "flat"])
    m.add_argument("--animated", action=argparse.BooleanOptionalAction, default=None)
    m.add_argument("--gate", help="color_match.json của color_match_gate.py")
    m.add_argument("--note")
    m.add_argument("--by")
    sub.add_parser("check")
    mp = sub.add_parser("maps")
    mp.add_argument("name")
    rf = sub.add_parser("ref")
    rf.add_argument("name")
    cl = sub.add_parser("clean")
    cl.add_argument("names", nargs="+")
    at = sub.add_parser("attach")
    at.add_argument("names", nargs="*")
    at.add_argument("--all", action="store_true")
    at.add_argument("--off", action="store_true")
    at.add_argument("--map", action="append", help="chỉ gắn ở map này, VD map_202 (lặp lại được); bỏ trống = mọi map")
    cu = sub.add_parser("cuts", help="đặt bản cắt vào chỗ map chỉ dùng một phần số mảnh")
    cu.add_argument("--map", action="append")
    cu.add_argument("--all", action="store_true", help="mọi map")
    a = ap.parse_args()
    return {"status": cmd_status, "mark": cmd_mark, "check": cmd_check, "maps": cmd_maps, "ref": cmd_ref, "clean": cmd_clean, "attach": cmd_attach, "cuts": cmd_cuts}[a.cmd](a)


if __name__ == "__main__":
    sys.exit(main())
