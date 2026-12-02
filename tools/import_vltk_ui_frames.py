"""Ảnh KHUNG POPUP dùng chung lấy từ giao diện gốc VLTK (client 15 phái, 1024.pak + ui.pak) -> assets/ui/frame/*.png.

Chỉ xuất KHUNG CỬA SỔ (nút / tiêu đề giữ kiểu vẽ bằng màu — người dùng chốt 2026-12-02):
  window.png      viền ngọc DÀI + 4 góc hoa văn của \\spr\\Ui3\\treasurechest\\百宝箱底板.spr (485x512), mép trên/dưới của
                  \\spr\\Ui3\\npc对话条\\对话条2.spr, lòng đen trong mờ.
Kéo giãn 9 ô (không lặp) để không lộ hoa văn lặp lại.
  brocade.png     nền gấm hoa vàng của \\spr\\Ui3\\游戏提示框\\游戏提示框.spr, lát kín lòng các bảng cố định (docked) trong Hub.
GameUi (ui/common/game_ui.gd) đọc window.png cho GameWindow, brocade.png cho GameUi.draw_brocade().

    python tools/import_vltk_ui_frames.py
"""
import os
import sys
import tempfile

sys.stdout.reconfigure(encoding="utf-8", errors="replace")
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import spr_to_png  # noqa: E402
import vltk_pak  # noqa: E402
import vltk_source  # noqa: E402
from PIL import Image  # noqa: E402

OUT_DIR = os.path.join(os.path.dirname(HERE), "assets", "ui", "frame")
## Lòng khung gốc là đen alpha 160 (~63%) — popup game này nhiều chữ đè lên bản đồ nên đậm thêm cho dễ đọc. Đặt 160 = y hệt gốc.
WINDOW_FILL_ALPHA = 215


def _read(paks, path):
	data = paks.read(path)
	if data is None:
		raise SystemExit("THIẾU " + path)
	tmp = os.path.join(tempfile.mkdtemp(), "x.spr")
	with open(tmp, "wb") as f:
		f.write(data)
	images, _meta = spr_to_png.read_spr(tmp)
	return [im.convert("RGBA") for im in images]


def _save(im, name):
	im.save(os.path.join(OUT_DIR, name), optimize=True)
	print("%s %dx%d" % (name, im.size[0], im.size[1]))


def export_window(paks):
	"""Khung cửa sổ 9 ô: 2 cột viền ngọc DÀI (~480 px, kéo giãn chứ không lặp) + 4 góc hoa văn lấy từ bảng Bách Bảo Rương
	(spr/Ui3/treasurechest/百宝箱底板.spr 485x512); mép trên/dưới (đường viền mảnh) lấy từ 对话条2.spr; lòng đen trong mờ."""
	chest = _read(paks, "spr/Ui3/treasurechest/百宝箱底板.spr")[0]
	dlg = _read(paks, "spr/Ui3/npc对话条/对话条2.spr")[0]
	side = 18
	w, h = 120, chest.height
	out = Image.new("RGBA", (w, h), (0, 0, 0, WINDOW_FILL_ALPHA))
	out.paste(dlg.crop((200, 0, 200 + w, 10)), (0, 0))
	out.paste(dlg.crop((200, dlg.height - 10, 200 + w, dlg.height)), (0, h - 10))
	px = out.load()
	for y in range(h):
		for x in range(w):
			if px[x, y][3] == 160:
				r, g, b, _a = px[x, y]
				px[x, y] = (r, g, b, WINDOW_FILL_ALPHA)
	out.paste(chest.crop((0, 0, side, h)), (0, 0))
	out.paste(chest.crop((chest.width - side, 0, chest.width, h)), (w - side, 0))
	_save(out, "window.png")


def export_brocade(paks):
	"""Nền gấm hoa vàng trên đen của khung gợi ý gốc (spr/Ui3/游戏提示框/游戏提示框.spr 588x150) cho các bảng CỐ ĐỊNH trong Hub.
	Bỏ viền 3 px, ghép thêm bản lật gương bên phải -> lát liền mạch cả 2 chiều (gấm gốc không lặp tròn chu kỳ ngang)."""
	from PIL import ImageOps
	im = _read(paks, "spr/Ui3/游戏提示框/游戏提示框.spr")[0].crop((3, 3, 579, 146))
	out = Image.new("RGBA", (im.width * 2, im.height))
	out.paste(im, (0, 0))
	out.paste(ImageOps.mirror(im), (im.width, 0))
	_save(out, "brocade.png")


def main():
	os.makedirs(OUT_DIR, exist_ok=True)
	paks = vltk_pak.PakList(str(vltk_source.CLIENT), "package1.ini")
	export_window(paks)
	export_brocade(paks)


if __name__ == "__main__":
	main()
