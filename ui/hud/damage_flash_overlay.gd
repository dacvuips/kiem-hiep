extends CanvasLayer
class_name DamageFlashOverlay
## Hiệu ứng chớp đỏ màn hình khi nhân vật bị sát thương:
## Đậm dần ở 4 góc màn hình, mờ dần vào tâm màn hình, chớp nhanh 1 lần rồi tắt.

const SHADER_CODE := """
shader_type canvas_item;

uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform vec3 flash_color = vec3(0.88, 0.04, 0.04);

void fragment() {
	vec2 d = (SCREEN_UV - vec2(0.5)) * 2.0;
	float dist = length(d);
	float vignette = smoothstep(0.20, 1.25, dist);
	vignette = pow(vignette, 1.25);
	COLOR = vec4(flash_color, vignette * intensity);
}
"""

const PEAK_INTENSITY := 0.45
const FLASH_IN_SEC := 0.04
const FLASH_OUT_SEC := 0.35
const MIN_FLASH_INTERVAL_MS := 100

var _rect: ColorRect
var _mat: ShaderMaterial
var _tween: Tween
var _current_intensity: float = 0.0
var _last_health: float = -1.0
var _last_max_health: float = -1.0
var _last_flash_ms: int = 0

func _init() -> void:
	name = "DamageFlashOverlay"
	layer = 20

func _ready() -> void:
	_rect = ColorRect.new()
	_rect.name = "FlashRect"
	_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.color = Color.WHITE
	var sh := Shader.new()
	sh.code = SHADER_CODE
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	_mat.set_shader_parameter("intensity", 0.0)
	_rect.material = _mat
	_rect.visible = false
	add_child(_rect)

func setup(player: Node) -> void:
	if player == null or not is_instance_valid(player):
		return
	if "health" in player:
		_last_health = float(player.health)
	if "max_health" in player:
		_last_max_health = float(player.max_health)
	if player.has_signal("health_changed") and not player.health_changed.is_connected(_on_health_changed):
		player.health_changed.connect(_on_health_changed)

func _on_health_changed(new_health: float, new_max_health: float) -> void:
	if _last_health >= 0.0 and new_health < _last_health and new_max_health >= _last_max_health:
		trigger_flash()
	_last_health = new_health
	_last_max_health = new_max_health

func trigger_flash() -> void:
	if _rect == null or not is_instance_valid(_rect):
		return
	var now := Time.get_ticks_msec()
	if _rect.visible and (now - _last_flash_ms) < MIN_FLASH_INTERVAL_MS:
		return
	_last_flash_ms = now
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_rect.visible = true
	_tween = create_tween()
	_tween.tween_method(_set_intensity, _current_intensity, PEAK_INTENSITY, FLASH_IN_SEC) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.tween_method(_set_intensity, PEAK_INTENSITY, 0.0, FLASH_OUT_SEC) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.tween_callback(_on_flash_finished)

func _set_intensity(val: float) -> void:
	_current_intensity = val
	if _mat != null:
		_mat.set_shader_parameter("intensity", val)

func _on_flash_finished() -> void:
	_current_intensity = 0.0
	if _rect != null and is_instance_valid(_rect):
		_rect.visible = false
