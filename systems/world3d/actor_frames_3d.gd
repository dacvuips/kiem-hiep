extends Node3D
class_name ActorFrames3D
## Hình nhân vật / quái / NPC trong chế độ 3D DỰNG TỪ CHÍNH FRAME 2D đang vẽ: đứng, chạy, đánh, ra chiêu, trúng đòn,
## chết... — mỗi khung hình chép frame (ảnh, vùng cắt, vị trí, màu nhuộm) của các lớp 2D sang các tấm Sprite3D dựng
## đứng (billboard trục Y). Không nướng ảnh, không logic riêng: 2D đổi động tác / trang bị / ngựa là 3D đổi theo.
##
## Đọc từ đâu:
##   - Người (CharacterAvatar): 11 lớp bộ phận (bỏ bóng — bóng 3D là mảng tròn dưới đất).
##   - Quái / xác quái (MonsterSprite): lớp thân.
##   - Còn lại (NPC đứng, đạn / hiệu ứng chiêu VLTK, đạn kiểu cũ...): các Sprite2D / AnimatedSprite2D con của node.
##     Lớp vẽ CỘNG SÁNG ở 2D (CanvasItemMaterial BLEND_MODE_ADD) cũng cộng sáng trong 3D. Ảnh chiêu gốc cộng sáng đã luma-key
##     (meta VltkEffect.GLOW_META) vẽ alpha thường như 2D nhưng vẫn hắt vầng sáng.
## XOAY CAMERA: hướng vẽ = hướng nhân vật nhìn TỪ camera (như Character3D) -> người / quái vẽ lại hướng đã bù góc xoay.
## Lớp nhiều tấm chồng nhau: mỗi lớp dịch về phía camera 1 chút theo thứ tự vẽ để không nhấp nháy.

const PX := 0.01
const Z_SCREEN := 0.866
const LAYER_GAP := 0.004       ## m giữa 2 lớp (theo hướng về camera)
const RESCAN := 0.5            ## giây: quét lại Sprite2D con (chỉ nguồn chung)
const FLAT_LIFT := 0.012       ## m: tấm nằm đất của người / quái (bóng, vòng, phần chân) — trên mọi tấm nền map

var src: Node2D
var top := 0.9                 ## m: đỉnh hình cao nhất (đặt tên / thanh máu, vùng bấm chọn)
var width := 0.4               ## m: bề ngang hình
var empty := true              ## không có lớp nào để vẽ (World3DView hiện khối dự phòng)
var show_shadow := true        ## bóng tròn dưới chân (tắt cho đạn / hiệu ứng)
var soft := false              ## true = mọi lớp pha TRONG MỜ thật như 2D (đạn / hiệu ứng); false = cắt alpha cứng (thân)
## Chiêu (đạn / hiệu ứng): lớp VẬT ĐẶC (phi tiêu, tên, đao, đá... — không cộng sáng, phần lớn điểm ảnh đặc) đổ BÓNG
## MẶT TRỜI thật; lớp PHÁT SÁNG (cộng sáng: lửa, sét, khí...) hắt VẦNG SÁNG cùng màu xuống đất (bay càng cao càng mờ,
## càng loang). Vật phát sáng không đổ bóng đen.
var skill_light := false

var _avatar: CharacterAvatar
var _msprite: MonsterSprite
var _proxy: MonsterSprite      ## bản riêng ngoài cây để tính frame hướng khác khi xoay camera
var _body_mat: ShaderMaterial  ## vật liệu căn độ dốc thân theo góc nghiêng camera (quái 4 chân ani* / chiêu bay có hướng)
var _body_tex: Texture2D
var _body_add := false
var _last_shear := INF
var _last_sy := -1.0
var _last_center := Vector2(INF, INF)
const MONSTER_BODY_SHADER := preload("res://systems/world3d/monster_body_3d.gdshader")
const SKILL_BODY_SHADER := preload("res://systems/world3d/skill_body_3d.gdshader")
const SKILL_BODY_ADD_SHADER := preload("res://systems/world3d/skill_body_add_3d.gdshader")
var _generic: Array = []       ## Sprite2D của nguồn chung
var _rescan_t := 0.0
var _pool: Array[Sprite3D] = []
var _casters: Array[MeshInstance3D] = []   ## tấm chỉ để đổ bóng (vật đặc), cùng chỉ số với _pool
var _glow: Sprite3D                   ## vầng sáng trên đất (lớp cộng sáng)
var _shadow: MeshInstance3D

func _init(p_src: Node2D = null) -> void:
	src = p_src
	if src == null:
		return
	var av: Variant = src.get("avatar") if "avatar" in src else null
	if av is CharacterAvatar:
		_avatar = av
	elif src is CharacterAvatar:
		_avatar = src
	else:
		_msprite = _find_monster_sprite(src)
	if _avatar != null or _msprite != null:
		src.child_entered_tree.connect(_on_src_child)
		src.child_exiting_tree.connect(_on_src_child)
	_shadow = MeshInstance3D.new()
	_shadow.mesh = Character3D._make_shadow_mesh()
	_shadow.position.y = 0.006
	_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shadow)

## Hình người / quái này đang bị tắt bởi Cài đặt giảm tải (GameSettings.hide_players / hide_monsters).
func body_hidden() -> bool:
	if _avatar != null and is_instance_valid(_avatar):
		return GameSettings.body_hidden(_avatar)
	if _msprite != null and is_instance_valid(_msprite):
		return GameSettings.body_hidden(_msprite)
	return false

## Có nguồn hình thật (người ghép bộ phận / quái MonsterSprite): chưa có frame chỉ là ĐANG NẠP (quái online chờ gói
## trạng thái đầu, ảnh đang tải...) -> World3DView KHÔNG hiện khối dự phòng (tránh khối đỏ nháy lúc mới vào map).
func has_image_source() -> bool:
	return (_avatar != null and is_instance_valid(_avatar)) or (_msprite != null and is_instance_valid(_msprite))

## Quái và chiêu thức dùng BILLBOARD_ENABLED (quay thẳng mặt về camera, không nghiêng xiên theo góc cúi/ngẩng phối cảnh).
func uses_full_billboard() -> bool:
	return _msprite != null or soft

## Quái 4 chân (hổ, báo, sói, heo, mèo, voi, gấu... mã "ani*"): thân dài ngang mặt đất -> cần căn độ dốc
## theo góc nghiêng camera thực tế để không bị chổng mông / ngửa đầu khi di chuyển hoặc đánh ở góc thấp/cao.
func _is_quadruped() -> bool:
	return _msprite != null and _msprite.res_name.begins_with("ani")

## Chiêu / đạn bay nhiều hướng (rồng, phi đao, kiếm khí, thương khí...): ảnh gốc cũng vẽ ở góc 30° -> căn độ dốc theo hướng bay.
func _skill_dirs() -> int:
	if not soft or src == null or not is_instance_valid(src):
		return 1
	if src.has_method("is_ground_fx") and src.is_ground_fx():
		return 1
	if src is VltkMissile:
		return int((src as VltkMissile)._vis_dirs)
	if src is VltkEffect:
		return int((src as VltkEffect)._dirs)
	return 1

func _ray_sin_e() -> float:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		return 0.5
	var ray := cam.global_basis.z
	if cam.projection == Camera3D.PROJECTION_PERSPECTIVE:
		ray = cam.global_position - global_position
	var rl := ray.length()
	return clampf(ray.y / rl, 0.14, 0.85) if rl > 0.001 else 0.5

## Cập nhật độ dốc thân (shear_y) và nén dọc hướng thẳng vào/ra (scale_y) theo góc tia thực tới camera.
## Chạy nhẹ ngay cả khi frame ảnh không đổi (lúc người chơi chỉ cúi/ngẩng camera dọc).
func _sync_quadruped_tilt(pose: MonsterSprite) -> void:
	if not _is_quadruped():
		return
	if _body_mat == null:
		_body_mat = ShaderMaterial.new()
		_body_mat.shader = MONSTER_BODY_SHADER
	var sin_e := _ray_sin_e()
	var dirs := 8
	if pose.pose_action != "":
		var act := MonsterData.action(pose.res_name, pose.pose_action)
		if not act.is_empty():
			dirs = maxi(1, int(act.get("dirs", 8)))
	var img_dir := VltkMath.image_dir(pose.pose_dir64, dirs)
	var theta := TAU * float(img_dir) / float(dirs)
	## Hướng chéo (1, 5 -> +1; 3, 7 -> -1; 0, 2, 4, 6 -> 0): bù chênh độ dốc mặt đất so với ảnh gốc 30° (sin 30° = 0,5)
	var shear := sin(2.0 * theta) * (sin_e - 0.5)
	## Hướng thẳng vào/ra camera (0, 4): nén nhẹ chiều dài thân khi nhìn góc thấp (< 30°) để không bị dựng ngược
	var front_back := 1.0 if absf(cos(theta)) > 0.92 else 0.0
	var low := clampf((0.5 - sin_e) / (0.5 - 0.208), 0.0, 1.0)
	var sy := lerpf(1.0, 0.74, low * front_back)
	if not is_equal_approx(shear, _last_shear):
		_last_shear = shear
		_body_mat.set_shader_parameter("shear_y", shear)
	if not is_equal_approx(sy, _last_sy):
		_last_sy = sy
		_body_mat.set_shader_parameter("scale_y", sy)

## Căn độ dốc chiêu bay nhiều hướng (VltkMissile / VltkEffect): mũi đạn/rồng bám đúng độ dốc đường bay ở mọi góc camera.
func _sync_skill_tilt(shift: float) -> void:
	if _skill_dirs() <= 1 or not src.has_method("get_dir64"):
		return
	var sin_e := _ray_sin_e()
	var d64_cam := wrapi(int(src.get_dir64()) + roundi(shift * 8.0), 0, VltkMath.MAX_DIR)
	var theta := TAU * float(d64_cam) / float(VltkMath.MAX_DIR)
	var shear := sin(2.0 * theta) * (sin_e - 0.5)
	var c := absf(cos(theta))
	var front_back := c * c * c * c
	var low := clampf((0.5 - sin_e) / (0.5 - 0.208), 0.0, 1.0)
	var sy := lerpf(1.0, 0.72, low * front_back)
	if _body_mat != null:
		if not is_equal_approx(shear, _last_shear):
			_last_shear = shear
			_body_mat.set_shader_parameter("shear_y", shear)
		if not is_equal_approx(sy, _last_sy):
			_last_sy = sy
			_body_mat.set_shader_parameter("scale_y", sy)
	else:
		_last_shear = shear
		_last_sy = sy

static func _find_monster_sprite(n: Node) -> MonsterSprite:
	for c in n.get_children():
		if c is MonsterSprite:
			return c
	return null

func _exit_tree() -> void:
	_glow_owners.erase(self)
	if _proxy != null:
		_proxy.free()
		_proxy = null

static var _npc_anchor_cache := {}   ## "rid_region" -> Vector2(body_cx, body_bot) tâm chân thực của sprite NPC

## Tìm (body_cx, body_bot) = tâm ngang & mép chân dưới cùng của phần pixel ĐỤC thật trong ảnh NPC (cache 1 lần).
## Giúp NPC trong 3D đứng chặt tại đúng 1 vị trí cố định trên mặt đất, xoay quanh trục chân thay vì quay vòng theo camera.
static func _npc_foot_anchor(tex: Texture2D, region: Rect2) -> Vector2:
	var fallback := Vector2(region.size.x * 0.5, region.size.y)
	if tex == null:
		return fallback
	var key := "%d_%d_%d_%d_%d" % [tex.get_rid().get_id(), int(region.position.x), int(region.position.y), int(region.size.x), int(region.size.y)]
	if _npc_anchor_cache.has(key):
		return _npc_anchor_cache[key] as Vector2
	var img := tex.get_image()
	if img == null or img.is_empty():
		_npc_anchor_cache[key] = fallback
		return fallback
	if img.is_compressed():
		img.decompress()
	var x0 := clampi(int(region.position.x), 0, img.get_width() - 1)
	var y0 := clampi(int(region.position.y), 0, img.get_height() - 1)
	var x1 := clampi(int(region.end.x), x0 + 1, img.get_width())
	var y1 := clampi(int(region.end.y), y0 + 1, img.get_height())
	var min_x := x1
	var max_x := x0 - 1
	var max_y := y0 - 1
	var step := 2 if maxi(x1 - x0, y1 - y0) > 128 else 1
	for py in range(y0, y1, step):
		for px in range(x0, x1, step):
			if img.get_pixel(px, py).a >= 0.50:
				if px < min_x:
					min_x = px
				if px > max_x:
					max_x = px
				if py > max_y:
					max_y = py
	var anchor := fallback
	if max_x >= min_x and max_y >= y0:
		anchor = Vector2((float(min_x + max_x) * 0.5) - region.position.x, float(mini(y1, max_y + step)) - region.position.y)
	_npc_anchor_cache[key] = anchor
	return anchor

func _is_static_npc() -> bool:
	return _avatar == null and _msprite == null and not soft and src != null \
		and (src.is_in_group("npc_actor") or src.is_in_group("npc") or src.has_meta("npc"))

## Toạ độ 2D điểm chân THẬT của actor: với NPC bản đồ tĩnh (Sprite2D có thể lệch ix/iy so với holder.position hoặc ảnh thừa
## viền trong suốt), trả đúng điểm giữa 2 bàn chân thật của hình ảnh -> 3D đặt gốc & tên đúng chỗ, xoay camera NPC đứng im 1 chỗ.
func actor_ground() -> Vector2:
	if src == null or not is_instance_valid(src):
		return Vector2.ZERO
	if _is_static_npc():
		if _generic.is_empty():
			_scan_generic(src, 0)
		for s in _generic:
			if not is_instance_valid(s) or not (s as CanvasItem).is_visible_in_tree():
				continue
			var tex: Texture2D = null
			var reg := Rect2()
			if s is Sprite2D:
				var sp := s as Sprite2D
				tex = sp.texture
				if tex != null:
					reg = sp.region_rect if sp.region_enabled else Rect2(Vector2.ZERO, tex.get_size())
			elif s is AnimatedSprite2D:
				var an := s as AnimatedSprite2D
				if an.sprite_frames != null and an.sprite_frames.has_animation(an.animation):
					tex = an.sprite_frames.get_frame_texture(an.animation, an.frame)
					if tex != null:
						reg = Rect2(Vector2.ZERO, tex.get_size())
			if tex == null or reg.size.x <= 0.0 or reg.size.y <= 0.0:
				continue
			var anchor := _npc_foot_anchor(tex, reg)
			if bool(s.get("flip_h")):
				anchor.x = reg.size.x - anchor.x
			var offset: Vector2 = s.get("offset")
			var local_pos := offset - (reg.size * 0.5 if bool(s.get("centered")) else Vector2.ZERO)
			var xf: Transform2D = (s as Node2D).global_transform
			return xf * (local_pos + anchor)
	return VltkMath.ground_of(src)

## Gọi mỗi khung hình (World3DView). `ground` = toạ độ 2D chân nhân vật (VltkMath.ground_of).
func refresh(ground: Vector2, delta: float) -> void:
	if src == null or not is_instance_valid(src):
		return
	var shift := _camera_shift()
	var items: Array = []
	var own_shadow := false
	if _avatar != null and is_instance_valid(_avatar):
		own_shadow = _collect_shadow(items)
		_collect_avatar(items, shift)
		_collect_states(items)
	elif _msprite != null and is_instance_valid(_msprite):
		var pose := _monster_pose(shift)
		_sync_quadruped_tilt(pose)
		var sig := _monster_sig(pose, ground)
		if not sig.is_empty() and not _last_sig.is_empty():
			if sig == _last_sig:
				return
			## Quá tải (đám đông cùng đổi frame): hết hạn mức khung này thì con này đổi hình ở khung sau, trễ tối đa MAX_LATE
			## khung (vị trí vẫn đúng từng khung). Camera xoay thì không hoãn.
			if _late < MAX_LATE and sig[-1] == _last_sig[-1] and Time.get_ticks_usec() > rebuild_until:
				_late += 1
				return
		_late = 0
		_last_sig = sig
		own_shadow = _collect_monster_shadow(items, pose)
		_collect_monster(items, pose)
		_collect_states(items)
	else:
		_rescan_t -= delta
		if _rescan_t <= 0.0:
			_rescan_t = RESCAN
			_generic.clear()
			_scan_generic(src, 0)
		for s in _generic:
			if not is_instance_valid(s) or not (s as CanvasItem).is_visible_in_tree():
				continue
			if s is Sprite2D:
				var region := (s as Sprite2D).region_rect
				## Đạn / hiệu ứng chiêu VLTK có nhiều hướng ảnh: xoay camera -> lấy ảnh hướng đã bù góc (như người / quái).
				var shift64 := roundi(shift * 8.0)
				if shift64 != 0 and s.get_parent() == src and src.has_method("sprite_region_for_dir"):
					var r: Rect2 = src.sprite_region_for_dir(int(src.get_dir64()) + shift64)
					if r.has_area():
						region = r
				_add_sprite(items, s, (s as Sprite2D).texture, region, (s as Sprite2D).global_transform)
			else:
				var a := s as AnimatedSprite2D
				var tex: Texture2D = a.sprite_frames.get_frame_texture(a.animation, a.frame) if a.sprite_frames != null \
					and a.sprite_frames.has_animation(a.animation) else null
				if tex != null:
					_add_sprite(items, a, tex, Rect2(Vector2.ZERO, tex.get_size()), a.global_transform)
		## Vòng phép / vòng lửa / vết nổ vẽ trên mặt đất (ground_anims.json): cả ảnh NẰM PHẲNG theo mặt đất, cố định
		## theo trục bản đồ, 2 px đất / 1 px màn hình -> góc mặc định y hệt 2D; xoay / nghiêng camera vòng vẫn nằm trên đất.
		if src.has_method("is_ground_fx") and src.is_ground_fx():
			for it in items:
				it["ground"] = true
		_sync_skill_tilt(shift)
	## Vị trí lớp SO VỚI CHÂN, làm tròn 1/16 px: đi lại không đổi hình thì số này đứng yên (sai số số thực không tính là đổi).
	for it in items:
		it["tl"] = ((Vector2(it["tl"]) - ground) * TL_STEPS).round() / TL_STEPS
	if _shadow != null:   ## đã có bóng gốc 2D -> bỏ vệt tròn dự phòng
		_shadow.visible = show_shadow and not items.is_empty() and not own_shadow
	_apply(items)

## ---------- hướng camera ----------

## Số "nấc 8 hướng" (có lẻ) cần cộng vào hướng 2D để ra hướng nhìn từ camera. Camera không xoay = 0.
## Cả đám nhìn từ cùng 1 camera -> chỉ tính lại khi camera xoay (_cam_toward: hướng ngang về phía camera, làm tròn để
## sai số số thực lúc camera trượt theo người không tính là xoay).
static var _cam_basis := Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)
static var _cam_shift := 0.0
static var _cam_toward := Vector3.ZERO
func _camera_shift() -> float:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		_cam_basis = Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)
		_cam_toward = Vector3.ZERO
		return 0.0
	var basis3 := cam.global_basis
	if basis3 == _cam_basis:
		return _cam_shift
	_cam_basis = basis3
	_cam_shift = 0.0
	var right := basis3.x
	var toward := basis3.z
	right.y = 0.0
	toward.y = 0.0
	_cam_toward = toward.normalized().snappedf(0.0005) if toward.length_squared() > 0.0001 else Vector3.ZERO
	if right.length_squared() < 0.0001 or toward.length_squared() < 0.0001:
		return 0.0
	## Hướng 2D số 0 = quay xuống = +Z thế giới -> nhìn từ camera thành góc nào.
	var f := Vector3(0, 0, 1)
	var rel := Vector2(f.dot(right.normalized()), f.dot(toward.normalized()))
	_cam_shift = wrapf((rad_to_deg(rel.angle()) - 90.0) / 45.0, -4.0, 4.0)
	return _cam_shift

## VÙNG ĐỆM đổi ảnh hướng khi xoay camera: ảnh chỉ có 8 / 16 hướng nên xoay vòng kiểu gì cũng đổi theo nấc, nhưng
## đứng ngay ranh giới 2 nấc thì camera rung nhẹ làm ảnh lật qua lật lại liên tục (nhìn như khựng / giật). Chỉ đổi sang
## ảnh mới khi đã vượt ranh giới thêm 1/4 nấc; còn trong vùng đệm giữ ảnh cũ.
## raw64 = độ lệch camera (đơn vị 1/64 vòng), base64 = hướng 64 của nhân vật / quái, dirs = số hướng ảnh. Trả độ lệch dùng.
var _held64 := 0
func _hold_shift64(raw64: int, base64: int, dirs: int) -> int:
	if dirs <= 1:
		_held64 = raw64
		return raw64
	var cur := VltkMath.image_dir(wrapi(base64 + _held64, 0, VltkMath.MAX_DIR), dirs)
	if VltkMath.image_dir(wrapi(base64 + raw64, 0, VltkMath.MAX_DIR), dirs) == cur:
		_held64 = raw64
		return raw64
	var m := maxi(1, VltkMath.MAX_DIR / dirs / 4)
	var back := raw64 - (m if wrapi(raw64 - _held64, -32, 32) > 0 else -m)
	if VltkMath.image_dir(wrapi(base64 + back, 0, VltkMath.MAX_DIR), dirs) != cur:
		_held64 = raw64
	return _held64

## ---------- thu thập lớp ----------

## BÓNG DƯỚI CHÂN y như 2D, NẰM PHẲNG trên đất (lớp đầu tiên = dưới cùng):
##   - Người: sprite bóng gốc của động tác (CharacterAvatar._shadow — cùng frame / hướng với thân, không nâng khi nhảy).
##   - Quái: sprite bóng RIÊNG của từng bộ hình (MonsterSprite._shadow, file cùng tên thêm "b"); bộ hình không có bóng
##     gốc thì ELIP mờ đúng cỡ / màu của 2D (MonsterSprite._draw: bán kính rx, dẹt 0,4, đen alpha 0,32).
## Bóng giữ hướng của thế giới 2D (không bù góc camera) vì nó là hình in trên mặt đất. true = đã có bóng.
const FALLBACK_SHADOW := MonsterSprite.FALLBACK_SHADOW_COLOR
static var _ellipse_tex: ImageTexture
func _collect_shadow(items: Array) -> bool:
	var sh: Sprite2D = null
	if _avatar != null:
		sh = _avatar._shadow
	if sh != null and sh.visible and sh.texture != null and sh.is_visible_in_tree():
		_add_sprite(items, sh, sh.texture, sh.region_rect, sh.global_transform)
		items[-1]["ground"] = true
		items[-1]["soft"] = true
		return true
	return false

## BÓNG QUÁI: bóng riêng của bộ hình (file "b") lấy CÙNG HƯỚNG với thân đang vẽ (đã bù góc xoay camera), nằm phẳng và
## QUAY THEO camera quanh điểm chân cùng với thân (face_cam) — thân là tấm đứng quay theo camera, bóng cố định theo trục
## bản đồ thì xoay camera bóng văng sang phía khác, quái như lơ lửng. Không có bóng gốc -> elip mờ như 2D.
func _collect_monster_shadow(items: Array, pose: MonsterSprite) -> bool:
	if not _msprite.is_visible_in_tree():
		return false
	var sh: Sprite2D = pose._shadow
	if sh != null and sh.visible and sh.texture != null:
		_add_sprite(items, _msprite._shadow, sh.texture, sh.region_rect, _msprite.global_transform * sh.transform)
		items[-1]["ground"] = true
		items[-1]["soft"] = true
		items[-1]["face_cam"] = true
		return true
	if pose._fallback_rx > 0.0:
		if _ellipse_tex == null:
			var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
			for y in 64:
				for x in 64:
					var d := Vector2((x + 0.5) / 32.0 - 1.0, (y + 0.5) / 32.0 - 1.0).length()
					img.set_pixel(x, y, Color(1, 1, 1, 1.0 if d <= 1.0 else 0.0))
			_ellipse_tex = ImageTexture.create_from_image(img)
		var rx := pose._fallback_rx
		var gs := _msprite.global_transform.get_scale()
		var c := FALLBACK_SHADOW * _msprite.modulate
		var p := _msprite.get_parent()
		while p != null and p != src.get_parent() and p is CanvasItem:
			c *= (p as CanvasItem).modulate
			p = p.get_parent()
		items.append({"tex": _ellipse_tex, "region": Rect2(0, 0, 64, 64),
			"tl": _msprite.global_position - Vector2(rx, rx * 0.4) * gs, "size": Vector2(64, 64),
			"scale": Vector2(rx * 2.0 / 64.0, rx * 0.8 / 64.0) * gs.abs(), "flip": false, "color": c,
			"add": false, "soft": true, "ground": true, "face_cam": true})
		return true
	return false

func _collect_avatar(items: Array, shift: float) -> void:
	var av := _avatar
	var s64 := _hold_shift64(roundi(shift * 8.0), av.direction * 8, 8)
	var d := VltkMath.image_dir(wrapi(av.direction * 8 + s64, 0, VltkMath.MAX_DIR), 8)
	var frame := maxi(av._frame, 0)
	var ids: Array = []
	if d == av.direction:
		## Đúng thứ tự node trong 2D (đã sắp theo bảng thứ tự vẽ gốc).
		for c in av._body.get_children():
			for id in av._layers:
				if av._layers[id] == c:
					ids.append(id)
	else:
		var fpd := maxi(av._frames_per_dir, 1)
		for raw in av._data.get_draw_order(av._vltk_action, d, d * fpd + frame):
			if av._layers.has(int(raw)) and not ids.has(int(raw)):
				ids.append(int(raw))
		for id in av._layers:
			if not ids.has(id):
				ids.append(id)
	for id in ids:
		var s: Sprite2D = av._layers[id]
		if not s.visible or s.texture == null:
			continue
		var region := s.region_rect
		var file: Dictionary = av._layer_file.get(id, {})
		if d != av.direction and not file.is_empty():
			region = Rect2(AvatarBaker._region(file, d, frame))
		_add_sprite(items, s, s.texture, region, s.global_transform)

## Tư thế để vẽ: chính MonsterSprite (camera không xoay) hoặc bản riêng _proxy đặt hướng đã bù góc camera.
func _monster_pose(shift: float) -> MonsterSprite:
	var ms := _msprite
	var shift64 := roundi(shift * 8.0)
	if ms.pose_action != "":
		var act := MonsterData.action(ms.res_name, ms.pose_action)
		shift64 = _hold_shift64(shift64, ms.pose_dir64, int(act.get("dirs", 8)) if not act.is_empty() else 8)
	if shift64 == 0 or ms.pose_action == "":
		return ms
	if _proxy == null:
		_proxy = MonsterSprite.new()
	if _proxy.res_name != ms.res_name:
		_proxy.set_resource(ms.res_name)
	if not _proxy.set_pose(ms.pose_action, wrapi(ms.pose_dir64 + shift64, 0, VltkMath.MAX_DIR), ms.pose_progress):
		return ms
	return _proxy

func _collect_monster(items: Array, pose: MonsterSprite) -> void:
	var ms := _msprite
	var s: Sprite2D = ms._sprite
	if s == null or not s.visible or s.texture == null:
		return
	if pose == ms:
		_add_sprite(items, s, s.texture, s.region_rect, s.global_transform)
		items[-1]["feet"] = MonsterData.feet_row(ms._shown_key, ms._shown_frame)
		items[-1]["stand_dy"] = _stand_dy(ms, ms._shown_key)
		return
	var ps: Sprite2D = pose._sprite
	## Vị trí lớp của bản riêng tính theo node MonsterSprite thật (cùng chỗ, cùng cỡ).
	_add_sprite(items, s, ps.texture, ps.region_rect, ms.global_transform * ps.transform)
	items[-1]["feet"] = MonsterData.feet_row(pose._shown_key, pose._shown_frame)
	items[-1]["stand_dy"] = _stand_dy(ms, pose._shown_key)

## Chênh offset dọc (px ảnh) giữa animation đang hiện và animation ĐỨNG của quái: đỉnh quái (tên + thanh máu) neo theo
## tư thế đứng như 2D (MonsterSprite.get_height) — bị đánh / tấn công đổi animation thì tên không nhảy lên xuống.
static func _stand_dy(ms: MonsterSprite, shown_key: String) -> float:
	var cur := MonsterData.anim(shown_key)
	var stand := MonsterData.anim(str(MonsterData.action(ms.res_name, "stand").get("anim", "")))
	if cur.is_empty() or stand.is_empty():
		return 0.0
	return float(cur["offset"][1]) - float(stand["offset"][1])

## Hình TRẠNG THÁI gắn trên người (buff / bùa / hào quang — VltkStateSprite, node con của nhân vật / quái): vẽ sau người
## (z_index < 0: vòng dưới chân, khoảng frame "nền") thì xếp TRƯỚC các lớp thân, còn lại xếp sau (đè lên người).
func _collect_states(items: Array) -> void:
	for c in _state_sprites():
		if not is_instance_valid(c) or not (c as Node2D).is_visible_in_tree():
			continue
		var sp: Sprite2D = (c as VltkStateSprite)._sprite
		if sp == null or not sp.visible or sp.texture == null:
			continue
		var tmp: Array = []
		_add_sprite(tmp, sp, sp.texture, sp.region_rect, sp.global_transform)
		if tmp.is_empty():
			continue
		tmp[0]["soft"] = true   ## hào quang / vòng lửa: viền mờ dần như 2D, không cắt cứng
		## Trạng thái loại "Foot" (vòng dưới chân) là hình VẼ TRÊN MẶT ĐẤT: nằm phẳng CẢ VÒNG (không tách đứng / nằm)
		## -> xoay camera vòng vẫn liền; nửa sau bị thân người đứng che như 2D.
		tmp[0]["ground"] = str((c as VltkStateSprite)._state.get("type", "")) == "Foot"
		## Ảnh vòng dưới chân là hình 2D VẼ SẴN góc nhìn nghiêng (vòng + lửa bốc lên): nằm cố định theo trục bản đồ thì
		## xoay camera thấy vòng xô thành hình bình hành, lửa kéo lê dọc đất -> tấm nằm QUAY THEO hướng camera (vòng đối
		## xứng nên vẫn đúng), chỉ dẹt theo độ nghiêng.
		tmp[0]["face_cam"] = tmp[0]["ground"]
		if (c as Node2D).z_index < 0:
			items.insert(0, tmp[0])
		else:
			items.append(tmp[0])

## VltkStateSprite con của nguồn (đúng thứ tự node) — chỉ dò lại khi nguồn thêm / bớt con.
var _states: Array = []
var _states_dirty := true
func _on_src_child(_c: Node) -> void:
	_states_dirty = true

## Hình đã đổi nhưng bị hoãn dựng (hết hạn mức của khung).
func waiting() -> bool:
	return _late > 0

func _state_sprites() -> Array:
	if _states_dirty:
		_states_dirty = false
		_states = src.get_children().filter(func(c: Node) -> bool: return c is VltkStateSprite and not c.is_queued_for_deletion())
	return _states

## Mọi thứ quyết định hình 1 con quái KHÔNG có hình trạng thái. Giống lần trước -> khỏi gom lớp, khỏi dựng.
var _last_sig: Array = []
const REBUILD_BUDGET_USEC := 2500   ## hạn mức dựng lại hình quái mỗi khung
const MAX_LATE := 3
static var rebuild_until := 0       ## World3DView đặt đầu mỗi khung (usec)
var _late := 0
func _monster_sig(pose: MonsterSprite, ground: Vector2) -> Array:
	var ms := _msprite
	var body := ms._sprite
	if body == null or not _state_sprites().is_empty():
		return []
	return [pose._shown_key, pose._shown_frame, pose._fallback_rx, pose._sprite.texture, pose._sprite.visible,
		ms.visible, body.visible, body.modulate, ms.modulate, src.modulate, ms.global_scale,
		((ms.global_position - ground) * TL_STEPS).round(), _cam_toward]

func _scan_generic(n: Node, depth: int) -> void:
	for c in n.get_children():
		if (c is Sprite2D or c is AnimatedSprite2D) and not (c as Node2D).top_level \
				and not String(c.name).to_lower().contains("shadow"):
			_generic.append(c)
		if depth < 2 and c is Node2D and not c is CanvasLayer:
			_scan_generic(c, depth + 1)

## 1 lớp: góc trên-trái + cỡ (px thế giới 2D) + màu nhuộm gộp từ nguồn tới lớp + cộng sáng hay không.
## `s` = Sprite2D (region như 2D) hoặc AnimatedSprite2D (cả ảnh của frame đang hiện).
func _add_sprite(items: Array, s: Node2D, tex: Texture2D, region: Rect2, xf: Transform2D) -> void:
	if tex == null:
		return
	var use_region: bool = s is Sprite2D and (s as Sprite2D).region_enabled
	var size := region.size if use_region else tex.get_size()
	var offset: Vector2 = s.get("offset")
	var local_pos := offset - (size * 0.5 if bool(s.get("centered")) else Vector2.ZERO)
	var sc := xf.get_scale()
	var c := s.self_modulate * s.modulate
	var p := s.get_parent()
	while p != null and p != src.get_parent() and p is CanvasItem:
		c *= (p as CanvasItem).modulate
		p = p.get_parent()
	var add := false
	var m := s.material as CanvasItemMaterial
	if m != null and m.blend_mode == CanvasItemMaterial.BLEND_MODE_ADD:
		add = true
	## Ảnh chiêu gốc cộng sáng (đã luma-key, 2D vẽ alpha thường — VltkEffect.apply_blend): vẫn hắt vầng sáng xuống đất.
	var glow: bool = add or bool(s.get_meta(VltkEffect.GLOW_META, false))
	items.append({"tex": tex, "region": region if use_region else Rect2(Vector2.ZERO, size),
		"tl": xf * local_pos, "size": size, "scale": Vector2(absf(sc.x), absf(sc.y)),
		"flip": bool(s.get("flip_h")) != (sc.x < 0.0), "color": c, "add": add, "glow": glow})

## ---------- dựng 3D ----------

## Mỗi lớp TÁCH Ở ĐƯỜNG CHÂN (như tấm nhà / tường): phần ảnh trên điểm chân = tấm ĐỨNG (billboard trục Y); phần dưới
## điểm chân (vòng lửa / hào quang dưới chân, vòng nổ, bóng vẽ sẵn...) = tấm NẰM PHẲNG trên mặt đất. Camera chiếu thẳng
## nghiêng 30°: 1 px màn hình = PX/0,866 cao (tấm đứng) = 2·PX sâu (tấm nằm) -> góc mặc định thấy y hệt 2D, không bị
## mặt đất cắt ngang, ai đứng trước vẫn đè lên vòng dưới chân như 2D; xoay camera thì vòng nằm trên đất thật.
##
## CHỈ DỰNG LẠI KHI CÓ GÌ ĐỔI: các lớp (ảnh, vùng cắt, vị trí so với chân, màu...) và góc camera y như lần trước thì giữ
## nguyên các tấm — đặt lại Sprite3D mỗi khung cho cả đám quái là phần tốn CPU nhất của chế độ 3D.
const TL_STEPS := 16.0
var _last_items: Array = []
var _last_toward := Vector3.INF
var _last_depth_k := -1.0
var _uses_depth := false       ## có phần chân nằm đất kéo dài theo góc nhìn (chỉ người)
var _glow_acc := Color(0, 0, 0, 0)
var _glow_area := 0.0
var _glow_h := 0.0
func _apply(items: Array) -> void:
	empty = items.is_empty()
	while _pool.size() < items.size():
		_pool.append(_new_sprite(false))
		_flat.append(_new_sprite(true))
	## Hướng ngang về phía camera: lớp sau trong thứ tự vẽ nhích lên trước 1 chút (không nhấp nháy khi chồng nhau).
	var toward := Vector3.ZERO
	var cam_yaw := 0.0
	var depth_k := 2.0
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam != null:
		toward = cam.global_basis.z
		toward.y = 0.0
		toward = toward.normalized().snappedf(0.0005) if toward.length_squared() > 0.0001 else Vector3.ZERO
		if toward != Vector3.ZERO:
			cam_yaw = atan2(toward.x, toward.z)
		## Phần chân nằm đất phải ra ĐÚNG số px màn hình như khi nó đứng nối tiếp thân: 1 hàng ảnh đứng cao PX/Z_SCREEN m
		## -> trên màn hình PX/Z_SCREEN·cos(e); 1 hàng nằm sâu L -> L·sin(e), e = góc ngẩng của TIA từ chân tới camera
		## (phối cảnh: quái ở xa / gần trên màn hình có e khác góc camera — lấy góc camera thì chân bị nén / kéo méo).
		## => L = PX · cos(e) / (Z_SCREEN · sin(e)); 30° = 2 px đất / 1 px như 2D. Chặn dưới để nhìn ngang không dài vô hạn.
		var ray := cam.global_basis.z
		if cam.projection == Camera3D.PROJECTION_PERSPECTIVE and is_inside_tree():
			ray = cam.global_position - global_position
		ray = ray.normalized()
		var sin_e := maxf(ray.y, 0.34)
		depth_k = snappedf(minf(sqrt(maxf(0.0, 1.0 - sin_e * sin_e)) / (Z_SCREEN * sin_e), 2.8), 0.005)
	if toward == _last_toward and (not _uses_depth or depth_k == _last_depth_k) and items == _last_items:
		if skill_light:   ## vầng sáng còn chia theo số vầng ở gần -> vẫn cập nhật
			_update_glow(_glow_acc, _glow_area, _glow_h)
		return
	_last_toward = toward
	_last_depth_k = depth_k
	_last_items = items
	_uses_depth = false
	var hi := 0.0
	var lo_x := INF
	var hi_x := -INF
	## Đỉnh / bề ngang CHỈ theo lớp THÂN: hình trạng thái (bùa / buff — VD lửa Hỏa Liên Phần Hoa), bóng / vòng dưới
	## chân là ảnh động cao thấp khác nhau mỗi frame -> tính vào thì tên + thanh máu nhảy lên xuống theo hiệu ứng.
	var body_hi := 0.0
	var body_lo_x := INF
	var body_hi_x := -INF
	var glow_acc := Color(0, 0, 0, 0)
	var glow_area := 0.0
	var glow_h := 0.0
	for i in _pool.size():
		var sp := _pool[i]
		var fl := _flat[i]
		## Ẩn / hiện đặt 1 lần ở cuối (_show_layer): tắt rồi bật lại mỗi khung tốn hơn cả vẽ.
		if i >= items.size():
			_show_layer(i, false, false, false)
			continue
		var it: Dictionary = items[i]
		var sc: Vector2 = it["scale"]
		if sc.x < 0.0001 or sc.y < 0.0001:
			_show_layer(i, false, false, false)
			continue
		var show_up := false
		var show_flat := false
		var show_caster := false
		var tl: Vector2 = it["tl"]
		var size: Vector2 = it["size"]
		var region: Rect2 = it["region"]
		var bottom := tl.y + size.y * sc.y          ## mép dưới ảnh (px màn hình, dương = dưới điểm chân)
		## Số hàng ảnh nằm TRÊN điểm chân (phần đứng); còn lại nằm phẳng.
		var rows_up := clampf(-tl.y / sc.y, 0.0, region.size.y)
		if it.get("ground", false):
			rows_up = 0.0
		elif bottom <= 0.0 or soft:
			## Đạn / hiệu ứng chiêu (soft): KHÔNG tách — đạn đang bay trên không; cả tấm đứng và vẽ đè mọi thứ như 2D
			## (2D đặt z_index = 1 cho đạn / hiệu ứng: luôn trên người, nhà, cây).
			rows_up = region.size.y
		## THÂN QUÁI (không phải bóng / hình trạng thái): KHÔNG tách chân nằm đất — phần chân nằm phải kéo dài theo độ
		## nghiêng camera, hạ thấp / xoay là chân xoè dài, méo. Phần ảnh tới BÀN CHÂN THẬT (hàng điểm đặc thấp nhất của
		## frame — MonsterData.feet_row) DỰNG ĐỨNG, bàn chân chạm đất, đẩy về phía camera đúng `push` (số px bàn chân
		## dưới điểm chân · 2 px đất / 1 px màn hình): góc 30° y hệt 2D, góc khác chân vẫn nguyên hình. Neo theo MÉP DƯỚI
		## khung thì phần trống / bóng mờ dưới bàn chân thành khe hở -> nhìn ngang quái lơ lửng. Phần dưới bàn chân (chỉ
		## còn bóng mờ vẽ sẵn) nằm phẳng như hình in trên đất. Bàn chân CAO hơn điểm chân (frame vồ / nhảy) -> lơ lửng
		## đúng độ cao đó như 2D.
		var push := 0.0
		var stand_bottom := bottom
		## NPC tĩnh: luôn dựng đứng trọn thân tới gót chân (không bao giờ cắt ngang hông trải dẹt xuống đất khi hạ camera thấp!).
		var static_npc: bool = _is_static_npc() and not bool(it.get("ground", false))
		if static_npc:
			var anc := _npc_foot_anchor(it["tex"] as Texture2D, region)
			rows_up = clampf(anc.y, 1.0, region.size.y)
			stand_bottom = 0.0
		var monster_body: bool = _msprite != null and not it.get("ground", false) and not it.get("soft", false) and not soft
		if monster_body:
			var fr := int(it.get("feet", -1))
			if fr <= 0 or fr > int(region.size.y):
				fr = int(region.size.y)
			rows_up = float(fr)
			stand_bottom = tl.y + fr * sc.y
			push = maxf(stand_bottom, 0.0) * 2.0 * PX
		var col: Color = it["color"]
		var add: bool = it.get("add", false)
		## Thân người / quái: cắt alpha cứng (ghi chiều sâu -> che khuất đúng). Hình trạng thái, đạn, hiệu ứng, đang mờ:
		## pha trong mờ thật (viền mềm, nhìn xuyên thấy quái / tên phía sau như 2D).
		var blend: bool = add or soft or it.get("soft", false) or col.a <= 0.99
		if rows_up >= 0.5:
			var full_bill := uses_full_billboard()
			var quad_body := monster_body and _is_quadruped()
			var dir_skill: bool = soft and not it.get("ground", false) and _skill_dirs() > 1
			var off := Vector2(tl.x / sc.x, -(minf(stand_bottom, 0.0) if not soft else bottom) / sc.y)
			var center_xy := Vector2((off.x + region.size.x * 0.5) * PX, (off.y + rows_up * 0.5) * PX)
			_setup_layer(sp, it, Rect2(region.position, Vector2(region.size.x, rows_up)), add, blend, false, full_bill, quad_body, dir_skill, center_xy)
			## Gốc Sprite3D (centered = false) ở góc DƯỚI-trái, trục y lên; đáy phần đứng = min(mép dưới, điểm chân).
			## Quái & chiêu dùng BILLBOARD_ENABLED (quay thẳng mặt về camera): pixel_size = PX, không bù Z_SCREEN nên khi
			## xoay camera theo chiều dọc (ngẩng/cúi) ở phối cảnh không bị xiên nghiêng (ngửa đầu / chổng mông).
			sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED if full_bill else BaseMaterial3D.BILLBOARD_FIXED_Y
			sp.pixel_size = PX if full_bill else PX / Z_SCREEN
			sp.scale = Vector3(sc.x, sc.y, 1.0) if full_bill else Vector3(sc.x * Z_SCREEN, sc.y, 1.0)
			sp.offset = off
			sp.no_depth_test = soft
			sp.position = toward * (LAYER_GAP * i + push)
			show_up = true
			if skill_light and not it.get("glow", add) and _is_solid(it["tex"]):
				_copy_to_caster(sp, _caster_at(i))
				show_caster = sp.texture != null
			if skill_light and it.get("glow", add):
				## gom sáng: màu trung bình phần sáng của ảnh · màu nhuộm, theo diện tích (px màn hình)
				var area := size.x * sc.x * size.y * sc.y
				var gc := _glow_color(it["tex"])
				glow_acc += Color(gc.r * col.r * col.a, gc.g * col.g * col.a, gc.b * col.b * col.a, 0.0) * area
				glow_area += area
				glow_h += -(bottom - size.y * sc.y * 0.5) * PX / Z_SCREEN * area
		var rows_down := region.size.y - rows_up
		## NPC tĩnh (không _avatar/_msprite): đã dựng đứng trọn thân tới bàn chân -> không bao giờ vẽ tấm nằm đất bị kéo dãn.
		if rows_down >= 0.5 and not static_npc:
			_setup_layer(fl, it, Rect2(region.position + Vector2(0, rows_up), Vector2(region.size.x, rows_down)), add, blend, true)
			## Tấm nằm (xoay -90° quanh X: trục y của ảnh = hướng -Z, ra xa camera): hàng trên cùng của phần nằm ở đúng
			## độ sâu của nó trên màn hình (điểm chân khi tách; mép trên ảnh khi cả ảnh nằm / cả ảnh ở dưới chân).
			## PHẦN CHÂN của thân người / quái (ảnh vẽ chân thấp hơn điểm chân): không phải hình in trên đất mà là một
			## phần của thân -> bám theo camera: quay theo hướng camera và kéo dài theo độ nghiêng (1 / sin góc nghiêng:
			## góc nào cũng ra đúng số px như 2D, liền với phần đứng). Nằm cố định theo trục bản đồ thì xoay camera phần
			## chân trượt khỏi người / nhìn thấp bị dẹt mất -> như lún xuống đất.
			## Bóng / vòng dưới chân ("ground") là hình in trên đất thật: giữ 2 px đất / 1 px màn hình như cũ.
			var body_foot: bool = not it.get("ground", false) and not monster_body
			_uses_depth = _uses_depth or body_foot
			fl.scale = Vector3(sc.x, sc.y * (depth_k if body_foot else 2.0), 1.0)
			fl.offset = Vector2(tl.x / sc.x, -(tl.y + rows_up * sc.y) / sc.y - rows_down)
			## Nâng trên các tấm nền / lớp phủ / vật nằm đất của map (cao tới ~0,008 m) để không bị chúng che.
			fl.position = Vector3(0.0, FLAT_LIFT + 0.0015 * i, 0.0)
			fl.rotation = Vector3(-PI * 0.5, cam_yaw if body_foot or monster_body or it.get("face_cam", false) else 0.0, 0.0)
			show_flat = true
		_show_layer(i, show_up, show_flat, show_caster)
		hi = maxf(hi, -tl.y * PX / Z_SCREEN)
		lo_x = minf(lo_x, tl.x * PX)
		hi_x = maxf(hi_x, (tl.x + size.x * sc.x) * PX)
		if is_body_layer(it):
			body_hi = maxf(body_hi, (-tl.y + float(it.get("stand_dy", 0.0)) * sc.y) * PX / Z_SCREEN)
			body_lo_x = minf(body_lo_x, tl.x * PX)
			body_hi_x = maxf(body_hi_x, (tl.x + size.x * sc.x) * PX)
	_glow_acc = glow_acc
	_glow_area = glow_area
	_glow_h = glow_h
	if skill_light:
		_update_glow(glow_acc, glow_area, glow_h)
	if not empty:
		## Đạn / hiệu ứng (soft cả nguồn) hoặc không có lớp thân nào: giữ cách tính theo mọi lớp.
		if not soft and body_hi_x > body_lo_x:
			hi = body_hi
			lo_x = body_lo_x
			hi_x = body_hi_x
		top = clampf(hi, 0.2, 6.0)
		width = clampf(hi_x - lo_x, 0.2, 4.0)
		if _shadow != null:
			_shadow.scale = Vector3.ONE * clampf(width / 0.6, 0.6, 3.0)

func _show_layer(i: int, up: bool, flat: bool, caster: bool) -> void:
	_pool[i].visible = up
	_flat[i].visible = flat
	if i < _casters.size():
		_casters[i].visible = caster

## Lớp THÂN người / quái (không phải hình trạng thái, bóng / vòng dưới chân hay hiệu ứng mờ) — dùng đặt tên + thanh máu.
static func is_body_layer(it: Dictionary) -> bool:
	return not it.get("soft", false) and not it.get("ground", false)

var _flat: Array[Sprite3D] = []

func _new_sprite(flat: bool) -> Sprite3D:
	var sp := Sprite3D.new()
	sp.centered = false
	sp.region_enabled = true
	sp.shaded = false
	sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR   ## lọc mịn như 2D (NEAREST ở tỉ lệ lẻ nhân đôi hàng / cột điểm ảnh -> chân mảnh của quái vặn méo)
	sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sp.visible = false
	if flat:
		sp.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		sp.rotation_degrees.x = -90.0
		sp.pixel_size = PX
	else:
		var fb := uses_full_billboard()
		sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED if fb else BaseMaterial3D.BILLBOARD_FIXED_Y
		sp.pixel_size = PX if fb else PX / Z_SCREEN
	add_child(sp)
	return sp

func _setup_layer(sp: Sprite3D, it: Dictionary, region: Rect2, add: bool, blend: bool, flat: bool, full_bill: bool = false, quad_body: bool = false, dir_skill: bool = false, center_xy: Vector2 = Vector2.ZERO) -> void:
	if sp.texture != it["tex"]:
		sp.texture = it["tex"]
	sp.region_rect = region
	sp.flip_h = it["flip"]
	sp.modulate = it["color"]
	if dir_skill:
		if _body_mat == null or _body_add != add:
			_body_add = add
			_body_mat = ShaderMaterial.new()
			_body_mat.shader = SKILL_BODY_ADD_SHADER if add else SKILL_BODY_SHADER
			_body_tex = null
			_last_center = Vector2(INF, INF)
			if not is_inf(_last_shear):
				_body_mat.set_shader_parameter("shear_y", _last_shear)
			if _last_sy > 0.0:
				_body_mat.set_shader_parameter("scale_y", _last_sy)
		if _body_tex != it["tex"]:
			_body_tex = it["tex"]
			_body_mat.set_shader_parameter("tex", _body_tex)
		if _last_center != center_xy:
			_last_center = center_xy
			_body_mat.set_shader_parameter("center_xy", center_xy)
		sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
		sp.material_override = _body_mat
	elif add:
		sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
		sp.material_override = _add_material(it["tex"], flat, full_bill)
	elif quad_body and _body_mat != null:
		if _body_tex != it["tex"]:
			_body_tex = it["tex"]
			_body_mat.set_shader_parameter("tex", _body_tex)
		sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
		sp.material_override = _body_mat
	else:
		sp.material_override = null
		## Thân: OPAQUE_PREPASS — điểm đặc ghi chiều sâu (che khuất đúng), điểm NỬA TRONG SUỐT vẫn pha mờ như 2D. Nhiều
		## bộ hình quái vẽ sẵn bóng mờ ngay trong ảnh thân (VD Heo trắng): cắt alpha cứng (DISCARD) biến bóng đó thành
		## khối đen đặc / mất từng mảng và che mất chân.
		sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED if blend else SpriteBase3D.ALPHA_CUT_OPAQUE_PREPASS

## Vật liệu CỘNG SÁNG cho 1 ảnh (dùng chung theo ảnh): Sprite3D vẫn tự dựng lưới + uv theo vùng cắt, vật liệu này
## thay vật liệu riêng của nó -> phải tự quay mặt về camera và lấy màu nhuộm từ màu đỉnh.
static var _add_mats := {}
static func _add_material(tex: Texture2D, flat: bool = false, full_bill: bool = false) -> StandardMaterial3D:
	var key := "%d_%s_%s" % [tex.get_rid().get_id(), flat, full_bill]
	if not _add_mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_texture = tex
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.vertex_color_use_as_albedo = true
		if not flat:   ## tấm nằm phẳng trên đất thì không quay theo camera
			m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED if full_bill else BaseMaterial3D.BILLBOARD_FIXED_Y
			m.billboard_keep_scale = true
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
		## Ánh sáng chiêu vẽ ĐÈ như 2D (không bị mái / tường / người cắt mất).
		m.no_depth_test = true
		_add_mats[key] = m
	return _add_mats[key]

## ---------- bóng vật đặc / vầng sáng của chiêu ----------

const SOLID_RATIO := 0.55      ## tỉ lệ điểm ảnh đặc (alpha >= 0,9) trong phần có hình -> coi là vật đặc
const GLOW_MAX := 0.28         ## độ sáng tối đa của vầng sáng (cộng màu lên đất — đất sáng như cát dễ loá)
const GLOW_REF_AREA := 9000.0  ## px² màn hình: hiệu ứng cỡ này trở lên = sáng đủ

## Tấm đổ bóng: lưới vuông (MeshInstance3D — Sprite3D không đổ bóng ở bộ dựng hình Compatibility) cắt alpha cứng, chỉ
## đổ bóng, QUAY MẶT VỀ PHÍA MẶT TRỜI (bóng đủ hình, không đổi khi xoay camera), cùng chỗ / cỡ / vùng ảnh với tấm thấy.
static var _quad: QuadMesh
func _caster_at(i: int) -> MeshInstance3D:
	while _casters.size() <= i:
		if _quad == null:
			_quad = QuadMesh.new()
			_quad.size = Vector2.ONE
			_quad.center_offset = Vector3(0.5, 0.5, 0.0)   ## gốc ở góc dưới-trái như Sprite3D (centered = false)
		var c := MeshInstance3D.new()
		c.mesh = _quad
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.5
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
		c.material_override = m
		c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		c.rotation.y = atan2(-World3DView.SUN_H.x, -World3DView.SUN_H.z)
		c.visible = false
		add_child(c)
		_casters.append(c)
	return _casters[i]

## Chép tấm thấy (Sprite3D: gốc góc dưới-trái, offset theo px ảnh, cỡ px = pixel_size · scale) sang tấm đổ bóng.
func _copy_to_caster(sp: Sprite3D, c: MeshInstance3D) -> void:
	var tex := sp.texture
	if tex == null:
		return
	var r := sp.region_rect
	var px := Vector2(sp.pixel_size * sp.scale.x, sp.pixel_size * sp.scale.y)
	var m := c.material_override as StandardMaterial3D
	if m.albedo_texture != tex:
		m.albedo_texture = tex
	var ts := Vector2(tex.get_size())
	## lật ngang: uv chạy ngược. QuadMesh: uv (0,0) ở góc TRÊN-trái.
	var u0 := r.position.x / ts.x
	var uw := r.size.x / ts.x
	m.uv1_offset = Vector3(u0 + uw if sp.flip_h else u0, r.position.y / ts.y, 0.0)
	m.uv1_scale = Vector3(-uw if sp.flip_h else uw, r.size.y / ts.y, 1.0)
	var w := r.size.x * px.x
	var h := r.size.y * px.y
	var x0 := sp.offset.x * px.x
	var y0 := sp.offset.y * px.y
	## quay về mặt trời quanh trục đứng qua GIỮA tấm (không phải góc trái) -> bóng nằm đúng dưới vật
	c.scale = Vector3(w, h, 1.0)
	c.position = sp.position + Vector3(0.0, y0, 0.0) + c.basis.x.normalized() * (-w * 0.5) 		+ Vector3.RIGHT * (x0 + w * 0.5)

## Ảnh là VẬT ĐẶC? (cache theo ảnh) — đếm điểm ảnh có hình (alpha > 0,1) và điểm đặc (alpha >= 0,9).
static var _solid_cache := {}
static func _is_solid(tex: Texture2D) -> bool:
	if tex == null:
		return false
	var key := tex.get_rid().get_id()
	if not _solid_cache.has(key):
		var ok := false
		var img := tex.get_image()
		if img != null and not img.is_empty():
			if img.is_compressed():
				img.decompress()
			var step := maxi(1, maxi(img.get_width(), img.get_height()) / 96)
			var seen := 0
			var solid := 0
			for y in range(0, img.get_height(), step):
				for x in range(0, img.get_width(), step):
					var a := img.get_pixel(x, y).a
					if a > 0.1:
						seen += 1
						if a >= 0.9:
							solid += 1
			ok = seen >= 12 and float(solid) / seen >= SOLID_RATIO
		_solid_cache[key] = ok
	return _solid_cache[key]

## Màu trung bình PHẦN SÁNG của ảnh cộng sáng (nền đen không tính), chuẩn hoá về độ sáng lớn nhất = 1.
static var _glow_cache := {}
static func _glow_color(tex: Texture2D) -> Color:
	if tex == null:
		return Color.BLACK
	var key := tex.get_rid().get_id()
	if not _glow_cache.has(key):
		var c := Color(1, 0.85, 0.6)
		var img := tex.get_image()
		if img != null and not img.is_empty():
			if img.is_compressed():
				img.decompress()
			var step := maxi(1, maxi(img.get_width(), img.get_height()) / 64)
			var sum := Vector3.ZERO
			var w := 0.0
			for y in range(0, img.get_height(), step):
				for x in range(0, img.get_width(), step):
					var p := img.get_pixel(x, y)
					var b := maxf(p.r, maxf(p.g, p.b)) * p.a
					if b > 0.2:
						sum += Vector3(p.r, p.g, p.b) * b
						w += b
			if w > 0.0:
				sum /= w
				var m := maxf(sum.x, maxf(sum.y, sum.z))
				if m > 0.001:
					c = Color(sum.x / m, sum.y / m, sum.z / m)
		_glow_cache[key] = c
	return _glow_cache[key]

static var _glow_tex: ImageTexture
static var _glow_mat: StandardMaterial3D
## Các hình đang hắt vầng sáng (để chia sáng khi nhiều vầng chồng lên nhau).
static var _glow_owners: Array = []
func _update_glow(acc: Color, area: float, h_acc: float) -> void:
	if area <= 1.0:
		if _glow != null:
			_glow.visible = false
		_glow_owners.erase(self)
		return
	if _glow == null:
		if _glow_tex == null:
			var n := 64
			var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
			for y in n:
				for x in n:
					var d := Vector2(x + 0.5 - n * 0.5, y + 0.5 - n * 0.5).length() / (n * 0.5)
					var f := clampf(1.0 - d, 0.0, 1.0)
					f = f * f * (3.0 - 2.0 * f)   ## mềm dần ra mép
					img.set_pixel(x, y, Color(f, f, f, 1.0))
			_glow_tex = ImageTexture.create_from_image(img)
			_glow_mat = StandardMaterial3D.new()
			_glow_mat.albedo_texture = _glow_tex
			_glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			_glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_glow_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			_glow_mat.vertex_color_use_as_albedo = true
			_glow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			_glow_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_glow = Sprite3D.new()
		_glow.texture = _glow_tex
		_glow.material_override = _glow_mat
		_glow.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		_glow.rotation_degrees.x = -90.0
		_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_glow.position.y = FLAT_LIFT - 0.002   ## trên mọi tấm nền / lớp phủ map, dưới vòng chân người
		add_child(_glow)
	var col := acc / area                                   ## màu trung bình (đã nhân độ mờ lớp)
	var h := maxf(0.0, h_acc / area)                        ## độ cao giữa hiệu ứng (m)
	var size_m := sqrt(area) * PX / Z_SCREEN                ## cỡ hiệu ứng (m)
	var fade := clampf(1.0 - h / 3.0, 0.15, 1.0)           ## bay càng cao càng mờ
	var k := GLOW_MAX * fade * clampf(area / GLOW_REF_AREA, 0.25, 1.0)
	var radius := clampf(size_m * 0.9 + h * 0.4, 0.5, 3.0)  ## cao thì loang rộng
	## Vầng sáng là cộng sáng: chiêu nhiều đạn chụm 1 chỗ (Thiên Thân Đảo Huyền 4x4 = 16 đạn) cộng 16 vầng thành elip trắng
	## loá trên đất. Chia độ sáng cho số vầng đang sáng trong bán kính -> cả cụm chỉ sáng ~ 1 vầng.
	if not _glow_owners.has(self):
		_glow_owners.append(self)
	var near := 1
	for o in _glow_owners:
		if o != self and is_instance_valid(o) and o.is_inside_tree() and o._glow != null and o._glow.visible \
				and (o as Node3D).global_position.distance_to(global_position) < radius:
			near += 1
	k /= float(near)
	_glow.modulate = Color(col.r * k, col.g * k, col.b * k, 1.0)
	_glow.pixel_size = radius * 2.0 / 64.0
	_glow.visible = true
