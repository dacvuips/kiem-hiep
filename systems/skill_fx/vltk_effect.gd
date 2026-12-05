extends Node2D
class_name VltkEffect
## Phép chia nguyên trong file này là CỐ Ý — chép đúng số học số nguyên của bản gốc C++ (g_DirCos, ô logic 32...).
@warning_ignore_start("integer_division")
## Hiệu ứng 1 lần của đạn VLTK (KSkillSpecial gốc): ảnh chờ khi sinh đạn, nổ/biến mất, trúng đòn trên người mục tiêu.
## Chạy hết số frame của 1 hướng rồi tự trả về ObjectPool. Bám theo nhân vật nếu có `follow`.

const SCENE := preload("res://systems/skill_fx/VltkEffect.tscn")
## Đè lên nhân vật/đạn cùng hàng y (gốc vẽ hiệu ứng sau nhân vật).
const DRAW_Z := 1

## Trời tối thì chiêu soi sáng quanh nó; sương mù bị chiêu đẩy ra (WorldAmbience / FogField đọc nhóm này).
func _enter_tree() -> void:
	add_to_group("fx_light")

var end_tick := 0          ## số nhịp (18/giây) — ngoài dùng để biết hiệu ứng đã hết chưa (SpecialMovieIsAllEnd)
var follow: Node2D = null
var _speed_scale: float = 1.0   ## > 1 = hoạt ảnh chạy nhanh hơn (skill hỗ trợ)

var _anim: Dictionary = {}
var _ground_fx := false   ## hình vẽ trên mặt đất (ground_anims.json)

## Chế độ 3D: hình VẼ TRÊN MẶT ĐẤT đang sát đất -> nằm phẳng theo mặt đất thay vì dựng đứng.
func is_ground_fx() -> bool:
	return _ground_fx and _z < VltkMissile.GROUND_FX_Z
var _interval := 1
var _image_dir := 0
var _frames_per_dir := 1
var _tick := 0
var _acc := 0.0
var _logic := Vector2.ZERO
var _z := 0.0
var _dir64 := 0
var _dirs := 1

## Ảnh "additive" trong anims.json (SPR gốc nền đen vẽ cho cộng sáng) ĐÃ luma-key lúc nhập (alpha = độ sáng, màu chia
## lại — tools/import_vltk_skill_fx.py luma_key_if_additive): vẽ alpha THƯỜNG ra màu gốc + nền × (1 - độ sáng), nền tối
## giống hệt cộng sáng. Không bật thêm BLEND_MODE_ADD: cộng 2 lần làm nền sáng (sa mạc, tuyết) cháy trắng (Hoa Sơn).
## Gốc KMissleRes vẽ đạn bằng IMAGE_RENDER_STYLE_ALPHA_NOT_BE_LIT (alpha thường).
## Ảnh vẫn được đánh dấu meta GLOW_META để chế độ 3D (ActorFrames3D) hắt vầng sáng xuống đất như trước.
const GLOW_META := &"vltk_glow"
static func apply_blend(sprite: CanvasItem, anim_data: Dictionary) -> void:
	if sprite.material != null:
		sprite.material = null
	sprite.set_meta(GLOW_META, bool(anim_data.get("additive", false)))

@onready var _sprite: Sprite2D = $Sprite

## phase = {anim, frames, dirs, interval} (Missles.txt AnimFileN + AnimFileInfoN). null nếu giai đoạn đó không có ảnh.
static func spawn(parent: Node, phase: Variant, logic_pos: Vector2, z: float, dir_index: int, follow_node: Node2D = null, speed: float = 1.0) -> VltkEffect:
	if not (phase is Dictionary) or parent == null:
		return null
	if GameSettings.hide_skill_fx():
		return null   ## Cài đặt "Tắt hiệu ứng skill": hiệu ứng thuần hình ảnh -> không sinh (giảm tải)
	var anim := VltkSkillData.anim(str(phase.get("anim", "")))
	if anim.is_empty():
		return null
	var e: VltkEffect = ObjectPool.acquire(SCENE, parent)
	e._speed_scale = speed
	e._setup(phase, anim, logic_pos, z, dir_index, follow_node)
	return e

func _setup(phase: Dictionary, anim: Dictionary, logic_pos: Vector2, z: float, dir_index: int, follow_node: Node2D) -> void:
	_anim = anim
	_ground_fx = VltkSkillData.is_ground_anim(str(phase.get("anim", "")))
	var dirs := maxi(1, int(phase.get("dirs", 1)))
	var frames := maxi(1, int(phase.get("frames", 1)))
	_interval = maxi(1, int(phase.get("interval", 1)))
	_frames_per_dir = maxi(1, frames / dirs)
	## Nguyên văn gốc: m_nCurDir = g_DirIndex2Dir(chỉ số hướng 64, số hướng ảnh), rồi Draw lại chia như hướng 64.
	_image_dir = VltkMath.image_dir((dirs * dir_index) >> 6, dirs)
	_dir64 = dir_index
	_dirs = dirs
	end_tick = _interval * frames / dirs
	_tick = 0
	_acc = 0.0
	_logic = logic_pos
	_z = z
	follow = follow_node
	z_index = DRAW_Z
	if _sprite == null:
		_sprite = $Sprite
	apply_blend(_sprite, anim)
	_sprite.texture = VltkSkillData.texture(str(phase.get("anim", "")))
	_sprite.centered = false
	_sprite.region_enabled = true
	_sprite.visible = true
	_update()

func is_finished() -> bool:
	return _tick > end_tick

func _process(delta: float) -> void:
	_acc += delta * _speed_scale
	while _acc >= VltkMath.TICK:
		_acc -= VltkMath.TICK
		_tick += 1
	if _tick > end_tick:
		ObjectPool.release(self)
		return
	_update()

func _update() -> void:
	if follow != null and is_instance_valid(follow) and follow.is_inside_tree():
		_logic = VltkMath.logic_of(follow) + Vector2(0, 1)
		_z = 0.0
	global_position = VltkMath.to_world(_logic)
	var frame := _tick / _interval + _image_dir * _frames_per_dir
	var total := int(_anim.get("frames", 1))
	if frame >= total or _sprite.texture == null:
		_sprite.visible = false
		return
	var size: Array = _anim["size"]
	var offset: Array = _anim["offset"]
	var cols := int(_anim.get("cols", 1))
	_sprite.visible = true
	_sprite.region_rect = Rect2((frame % cols) * size[0], (frame / cols) * size[1], size[0], size[1])
	_sprite.position = Vector2(offset[0], offset[1] - _z * VltkMath.Z_SCREEN)

## Chế độ 3D xoay camera: vùng ảnh của frame đang hiện nhưng ở hướng 64 `d64` (cùng công thức với _setup/_update).
func get_dir64() -> int:
	return _dir64

func sprite_region_for_dir(d64: int) -> Rect2:
	if _anim.is_empty():
		return Rect2()
	var img_dir := VltkMath.image_dir((_dirs * wrapi(d64, 0, VltkMath.MAX_DIR)) >> 6, _dirs)
	var frame := _tick / _interval + img_dir * _frames_per_dir
	if frame >= int(_anim.get("frames", 1)):
		return Rect2()
	var size: Array = _anim["size"]
	var cols := int(_anim.get("cols", 1))
	return Rect2((frame % cols) * size[0], (frame / cols) * size[1], size[0], size[1])

func _on_pool_release() -> void:
	follow = null
	if _sprite != null:
		_sprite.material = null

@warning_ignore_restore("integer_division")
