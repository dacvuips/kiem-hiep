"""Ráp các mảnh ảnh cùng mã (<crc32>_0.png, _1.png, _2.png, ...) theo đúng vị trí ghép
thực tế trên map, xuất ra thư mục riêng với tên chính <crc32>.png (không còn _0, _1, _2).

CHỈ ráp công trình kiểu NHÀ CỬA (nhà, lầu, đình, cổng, cầu, lều...). Chỉ dùng dữ liệu sẵn trong repo:
ảnh world/maps/shared_sprites + toạ độ chunk map + nhóm mã trong data/maps/tree_sprites.json.
  - cây cỏ / hoa / mặt nước (tree_sprites.json)                     -> KHÔNG ráp
  - tường / rào / vách đá (cùng mảnh lặp >= 3 lần nối dài)         -> KHÔNG ráp
  - cỏ / lá / đồ lẻ (đa số chỗ đặt chỉ có 1 mảnh đứng riêng)        -> KHÔNG ráp
  - mã ghi trong tools/merge_map_sprites_skip.txt (thêm tay khi thấy ráp sai) -> KHÔNG ráp
Ảnh không ráp được copy nguyên <crc32>_<frame>.png vào cùng thư mục xuất (thêm --no-copy để bỏ).

Cách dùng:
    python tools/merge_map_sprites.py                        # quét tất cả map, xuất ra tools/merged_sprites/
    python tools/merge_map_sprites.py --map map_142          # chỉ quét map_142
    python tools/merge_map_sprites.py --hash de8e0486        # chỉ ráp mã de8e0486
    python tools/merge_map_sprites.py --out duong_dan_khac   # đổi thư mục xuất
    python tools/merge_map_sprites.py --min-frames 2         # chỉ ráp mã có từ 2 mảnh trở lên
"""

import argparse
import gzip
import json
import math
import shutil
from collections import defaultdict
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
MAPS_DIR = ROOT / "world" / "maps"
SHARED_DIR = MAPS_DIR / "shared_sprites"
DEFAULT_OUT = ROOT / "tools" / "merged_sprites"
TREE_SPRITES_JSON = ROOT / "data" / "maps" / "tree_sprites.json"
SKIP_FILE = ROOT / "tools" / "merge_map_sprites_skip.txt"  # mã không ráp (1 mã / dòng, sau # là ghi chú)

MAX_CANVAS_PX = 4096
CLUSTER_MARGIN_PX = 16.0


def load_groups() -> tuple[set[str], set[str]]:
    """Từ data/maps/tree_sprites.json (dữ liệu sẵn trong repo):
    skip      = cây cỏ hoa / mặt nước (+ mã trong merge_map_sprites_skip.txt) -> KHÔNG ráp
    composite = mảnh công trình ghép (nhà, cổng, tường, rào...) -> ứng viên ráp, tường bị loại bằng hình dáng."""
    skip: set[str] = set()
    composite: set[str] = set()
    if TREE_SPRITES_JSON.is_file():
        with open(TREE_SPRITES_JSON, "r", encoding="utf-8") as f:
            ts = json.load(f)
        # chỉ CÂY CỎ HOA + MẶT NƯỚC; nhóm props / cover_prop (đá, cột, đèn, chiêng, đồ đứng riêng...) để hình dáng quyết định
        for key in ("hashes", "clump", "flat", "cover_plant"):
            skip.update(str(x) for x in ts.get(key, []))
        composite.update(str(x) for x in ts.get("composite", []))
    if SKIP_FILE.is_file():
        for line in SKIP_FILE.read_text(encoding="utf-8").splitlines():
            code = line.split("#", 1)[0].strip().lower()
            if code:
                skip.add(code)
    return skip, composite - skip


def classify(hcode: str, skip: set[str], composite: set[str]) -> str:
    """"single" = cây cỏ / đá / nước (không ráp); "composite" = mảnh công trình; "unknown" = chưa phân loại."""
    if hcode in skip:
        return "single"
    if hcode in composite:
        return "composite"
    return "unknown"


def placement_kind(clusters: list[list[dict]]) -> str:
    """Xem cách mã ảnh được ĐẶT trên mọi map (không cần tên spr gốc):
    "wall"    - trong 1 cụm có mảnh lặp lại >= 3 lần nối dài: đoạn tường, hàng rào, vách núi
    "scatter" - đa số chỗ đặt chỉ có 1 mảnh đứng riêng: cỏ, lá, đồ lẻ nhiều kiểu (frame = biến thể, không phải mảnh ghép)
    "ok"      - nhà cửa / công trình: các mảnh luôn đặt cùng nhau thành bộ."""
    if not clusters:
        return "scatter"
    max_rep = 0
    for cl in clusters:
        cnt: dict[str, int] = defaultdict(int)
        for it in cl:
            cnt[it["img"]] += 1
        max_rep = max(max_rep, max(cnt.values()))
    if max_rep >= 3:
        return "wall"
    if sum(1 for cl in clusters if len(cl) == 1) * 2 >= len(clusters):
        return "scatter"
    return "ok"


def load_image_size(img_name: str, cache: dict[str, tuple[int, int] | None]) -> tuple[int, int] | None:
    if img_name not in cache:
        p = SHARED_DIR / img_name
        if not p.exists():
            cache[img_name] = None
        else:
            with Image.open(p) as im:
                cache[img_name] = im.size
    return cache[img_name]


def object_bbox(o: dict, w: int, h: int) -> tuple[float, float, float, float]:
    ox, oy = float(o["x"]), float(o["y"])
    m = o.get("m")
    if not m:
        return (ox, oy, ox + w, oy + h)
    xx, xy, yx, yy = float(m[0]), float(m[1]), float(m[2]), float(m[3])
    corners = [
        (ox, oy),
        (ox + w * xx, oy + w * xy),
        (ox + h * yx, oy + h * yy),
        (ox + w * xx + h * yx, oy + w * xy + h * yy),
    ]
    xs = [c[0] for c in corners]
    ys = [c[1] for c in corners]
    return (min(xs), min(ys), max(xs), max(ys))


def cluster_objects(items: list[dict], margin: float = CLUSTER_MARGIN_PX) -> list[list[dict]]:
    """Gom các mảnh chạm/gần nhau thành từng cụm công trình bằng Union-Find + sweep theo X."""
    n = len(items)
    if n == 0:
        return []
    order = sorted(range(n), key=lambda i: items[i]["bbox"][0])
    parent = list(range(n))

    def find(a: int) -> int:
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    def union(a: int, b: int) -> None:
        ra, rb = find(a), find(b)
        if ra != rb:
            parent[rb] = ra

    for pos_i, i in enumerate(order):
        ax0, ay0, ax1, ay1 = items[i]["bbox"]
        for pos_j in range(pos_i + 1, n):
            j = order[pos_j]
            bx0, by0, bx1, by1 = items[j]["bbox"]
            if bx0 > ax1 + margin:
                break
            if not (ay1 + margin < by0 or by1 + margin < ay0):
                union(i, j)

    groups: dict[int, list[dict]] = defaultdict(list)
    for i in range(n):
        groups[find(i)].append(items[i])
    return list(groups.values())


def pick_best_cluster(clusters: list[list[dict]], prefer_largest: bool = False) -> list[dict] | None:
    valid = []
    for cl in clusters:
        x0 = min(it["bbox"][0] for it in cl)
        y0 = min(it["bbox"][1] for it in cl)
        x1 = max(it["bbox"][2] for it in cl)
        y1 = max(it["bbox"][3] for it in cl)
        bw, bh = x1 - x0, y1 - y0
        if bw <= 0 or bh <= 0 or bw > MAX_CANVAS_PX or bh > MAX_CANVAS_PX:
            continue
        uniq_frames = len({it["img"] for it in cl})
        clean = 1 if len(cl) == uniq_frames else 0  # mỗi frame đúng 1 lần = 1 căn trọn vẹn, không dính căn giống hệt bên cạnh
        valid.append((uniq_frames, clean, -len(cl), -(bw * bh) if not prefer_largest else (bw * bh), cl))
    if not valid:
        return None
    valid.sort(key=lambda t: t[:4], reverse=True)
    return valid[0][4]


def render_cluster(cluster: list[dict], out_path: Path) -> tuple[int, int]:
    x0 = math.floor(min(it["bbox"][0] for it in cluster))
    y0 = math.floor(min(it["bbox"][1] for it in cluster))
    x1 = math.ceil(max(it["bbox"][2] for it in cluster))
    y1 = math.ceil(max(it["bbox"][3] for it in cluster))
    cw, ch = max(1, x1 - x0), max(1, y1 - y0)
    canvas = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))

    # Sắp xếp độ sâu theo sy giống VltkMap.gd (y_sort)
    sorted_items = sorted(cluster, key=lambda it: (it["sy"], it["y"], it["x"]))
    img_cache: dict[str, Image.Image] = {}

    for it in sorted_items:
        img_name = it["img"]
        if img_name not in img_cache:
            img_cache[img_name] = Image.open(SHARED_DIR / img_name).convert("RGBA")
        src = img_cache[img_name]
        w, h = src.size
        m = it.get("m")
        bx0, by0, bx1, by1 = it["bbox"]
        px0 = math.floor(bx0)
        py0 = math.floor(by0)
        pw = max(1, math.ceil(bx1) - px0)
        ph = max(1, math.ceil(by1) - py0)

        if not m:
            canvas.alpha_composite(src, (round(it["x"]) - x0, round(it["y"]) - y0))
            continue

        xx, xy, yx, yy = float(m[0]), float(m[1]), float(m[2]), float(m[3])
        det = xx * yy - xy * yx
        if abs(det) < 1e-6:
            continue
        # Nghịch đảo ma trận affine từ tọa độ đích (px - ox, py - oy) -> tọa độ ảnh gốc (u, v)
        inv_a = yy / det
        inv_b = -yx / det
        inv_d = -xy / det
        inv_e = xx / det
        dx = px0 - it["x"]
        dy = py0 - it["y"]
        inv_c = inv_a * dx + inv_b * dy
        inv_f = inv_d * dx + inv_e * dy
        warped = src.transform(
            (pw, ph),
            Image.Transform.AFFINE,
            (inv_a, inv_b, inv_c, inv_d, inv_e, inv_f),
            resample=Image.Resampling.BILINEAR,
        )
        canvas.alpha_composite(warped, (px0 - x0, py0 - y0))

    for im in img_cache.values():
        im.close()
    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_path)
    ## Kèm <mã>.json: vị trí từng mảnh trong ảnh ráp (gốc = góc trên trái ảnh ráp). Game dùng để đặt 1 model 3D
    ## nguyên bộ (<mã>.glb) thay cho cả cụm mảnh: World3DView tính gốc cụm = vị trí mảnh - (x, y) của mảnh đó.
    pieces = [{"img": Path(it["img"]).stem, "x": round(it["x"] - x0, 2), "y": round(it["y"] - y0, 2),
               "sy": round(it["sy"] - y0, 2), "m": it.get("m")} for it in sorted_items]
    meta = {"code": out_path.stem, "size": [cw, ch], "pieces": pieces}
    with open(out_path.with_suffix(".json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(meta, f, ensure_ascii=False, indent=1)
    return cw, ch


def main() -> None:
    import sys
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")   # console Windows (cp1252) không in được tiếng Việt
    parser = argparse.ArgumentParser(description="Ráp công trình nhiều mảnh kiểu nhà cửa thành <crc32>.png, ảnh còn lại copy nguyên")
    parser.add_argument("--map", help="Chỉ quét 1 thư mục map (VD: map_142)")
    parser.add_argument("--hash", help="Chỉ ráp 1 mã crc32 (VD: de8e0486), bỏ qua phân loại")
    parser.add_argument("--out", default=str(DEFAULT_OUT), help="Thư mục xuất ảnh (mặc định: tools/merged_sprites)")
    parser.add_argument("--min-frames", type=int, default=2, help="Chỉ ráp mã có ít nhất N frame khác nhau (mặc định: 2)")
    parser.add_argument("--largest", action="store_true", help="Ưu tiên cụm có diện tích lớn nhất thay vì gọn nhất")
    parser.add_argument("--no-copy", action="store_true", help="Không copy ảnh đơn, chỉ xuất ảnh đã ráp")
    parser.add_argument("--no-unknown", action="store_true",
                        help="Mã chưa phân loại trong tree_sprites.json giữ ảnh đơn luôn (mặc định: ráp nếu hình dáng chắc là nhà)")
    args = parser.parse_args()

    out_dir = Path(args.out)
    if not args.hash and not args.map and out_dir.exists():
        shutil.rmtree(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    skip, composite = load_groups()
    map_dirs = [MAPS_DIR / args.map] if args.map else sorted(MAPS_DIR.glob("map_*"))
    size_cache: dict[str, tuple[int, int] | None] = {}

    # Gom toàn bộ object theo (crc32, map_name) để tránh lẫn tọa độ giữa các map khác nhau
    by_hash_map: dict[str, dict[str, list[dict]]] = defaultdict(lambda: defaultdict(list))
    used_files: dict[str, set[str]] = defaultdict(set)  # crc32 -> tên file ảnh đơn dùng trên map

    for mdir in map_dirs:
        chunks_dir = mdir / "chunks"
        if not chunks_dir.is_dir():
            continue
        for cpath in chunks_dir.glob("*.json.gz"):
            with gzip.open(cpath, "rt", encoding="utf-8") as f:
                data = json.load(f)
            for cell in data.get("r", {}).values():
                for o in cell.get("objects", []):
                    img_rel = str(o.get("img", ""))
                    if not img_rel:
                        continue
                    fname = Path(img_rel).name
                    hcode = Path(fname).stem.split("_")[0]
                    if args.hash and hcode != args.hash:
                        continue
                    sz = load_image_size(fname, size_cache)
                    if sz is None:
                        continue
                    used_files[hcode].add(fname)
                    w, h = sz
                    by_hash_map[hcode][mdir.name].append({
                        "img": fname,
                        "x": float(o["x"]),
                        "y": float(o["y"]),
                        "sy": float(o.get("sy", o["y"])),
                        "m": o.get("m"),
                        "bbox": object_bbox(o, w, h),
                    })

    merged = copied = 0
    stats: dict[str, int] = defaultdict(int)
    for hcode in sorted(by_hash_map.keys()):
        kind = "composite" if args.hash else classify(hcode, skip, composite)
        do_merge = kind == "composite" or (kind == "unknown" and not args.no_unknown)
        place = ""
        if do_merge and len(used_files[hcode]) >= args.min_frames:
            all_clusters: list[list[dict]] = []
            for items in by_hash_map[hcode].values():
                all_clusters.extend(cluster_objects(items))
            best = pick_best_cluster(all_clusters, prefer_largest=args.largest)
            uniq_frames = len({it["img"] for it in best}) if best else 0
            place = "ok" if args.hash else placement_kind(all_clusters)
            ok = bool(best) and uniq_frames >= args.min_frames and place == "ok"
            if ok:
                cw, ch = render_cluster(best, out_dir / f"{hcode}.png")
                merged += 1
                print(f"[GHÉP] {hcode}.png ({cw}x{ch} px, {len(best)} mảnh, {uniq_frames} frame) [{kind}]")
                continue
            stats[{"wall": "tường / rào / vách (mảnh lặp nối dài)", "scatter": "cỏ / lá / đồ lẻ (mảnh đứng riêng)"}
                  .get(place, "không có chỗ đặt nguyên bộ")] += 1
        else:
            stats[{"composite": "mảnh công trình 1 frame", "single": "cây cỏ / nước / danh sách skip", "unknown": "ảnh 1 frame / chưa phân loại"}[kind]] += 1
        if not args.no_copy:
            for fname in sorted(used_files[hcode]):
                shutil.copy2(SHARED_DIR / fname, out_dir / fname)
                copied += 1

    print(f"Hoàn tất: ghép {merged} ảnh nhà cửa, copy {copied} ảnh đơn vào {out_dir}")
    for k, v in stats.items():
        print(f"  giữ ảnh đơn - {k}: {v} mã")


if __name__ == "__main__":
    main()
