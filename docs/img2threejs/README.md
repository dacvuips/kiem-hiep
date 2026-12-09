# img2threejs — quy tắc riêng của dự án

Skill img2threejs cài ở `~/.claude/skills/img2threejs` (trỏ vào bản phát hành trong `~/.img2threejs/releases/`).
Dự án đã thêm vào skill:

- Mục **LOCAL HARD RULE** trong `SKILL.md`: model phải giống ảnh tham chiếu 100% về màu (lấy chính điểm ảnh
  của ảnh, không tự pha màu, không khử sáng ảnh game), bỏ bóng vẽ sẵn dưới chân.
- Đổ bóng do ENGINE lo (mặt trời 3D trong game). Model chỉ là vật đổ bóng được: không bóng vẽ sẵn,
  khối đặc có độ dày, lá / rào thưa dùng alpha cắt (glTF `alphaMode: MASK`) — Godot không đổ bóng cho
  vật liệu trong suốt mờ dần (BLEND).
- Công cụ đo `forge/stage4_review/color_match_gate.py`: ΔE2000 trung bình ≤ 2, p95 ≤ 5, IoU ≥ 0.90.
- **Ảnh model 3D phải có độ nét** (không mờ hơn ảnh gốc): texture ≥ 1 texel / 1 điểm ảnh gốc (nâng
  `--texture-size` lên 2048 / 4096 khi cần, không nướng nhỏ rồi phóng to), không lọc làm mờ, texture
  không nén mất dữ liệu (PNG), Godot bật mipmap + anisotropic. Công cụ đo
  `forge/stage4_review/sharpness_gate.py` (render ≥ cỡ ảnh gốc): tỉ lệ Laplacian ≥ 0.70, gradient ≥ 0.90.
- **Không có phần lem nhem thừa** (quy tắc 8): xoay / zoom camera không được thấy chấm vụn, vệt mép rời khối.
  Nguyên nhân gốc: viền bóng vẽ sẵn sót thành vụn nhỏ + tấm phần dư chứa vệt mép 1-2 px; game vẽ alpha trộn nên
  điểm alpha > 0 nào cũng hiện. Đã chặn trong `tools/structure3d.py` (`clean_texture`: bỏ vụn < 30 px; lệnh `clean`)
  và `tools/structure3d_build/src/main.ts` (`pruneLeftover`: bỏ cụm < 40 px và vệt mỏng).

Cập nhật skill (`npx img2threejs install` / bản mới) sẽ MẤT phần này. Áp lại:

```bash
cd ~/.claude/skills/img2threejs && git apply /d/game/lam-game/kiem-hiep/docs/img2threejs/local-rules.patch
```
