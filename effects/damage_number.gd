extends Node2D

@onready var text: Label = $Text

var _tween: Tween = null

## GIỚI HẠN SỐ TRÊN QUÁI hiện cùng lúc: đông quái dính đòn liên tục sinh cả trăm số chồng nhau, không đọc được và rất nặng.
## Hết chỗ thì quái cộng dồn đòn, có chỗ mới hiện 1 số TỔNG (VltkMonster._flush_damage_number). Chỉ đổi phần HIỆN SỐ.
const MAX_ON_MONSTERS := 30
const MIN_SHOWN_TICKS := 12     ## bước vật lý (~0,2 giây): số đã hiện đủ lâu mới được thu lại nhường chỗ
static var _shown: Array = []   ## đang hiện, cũ nhất đứng đầu
static var _pending := 0        ## đã giữ chỗ, node chưa vào cảnh (acquire_deferred)
static var _pending_tick := -1
var _shown_tick := 0

## Xin 1 chỗ; `limit` thấp hơn MAX = ưu tiên thấp hơn. true thì phải gọi use_slot() trên số vừa lấy.
## `first` = đòn ĐẦU lên 1 con quái: phải thấy ngay -> hết chỗ thì thu số cũ nhất để nhường.
static func take_slot(limit := MAX_ON_MONSTERS, first := false) -> bool:
	var tick := Engine.get_physics_frames()
	if tick != _pending_tick:
		_pending_tick = tick
		_pending = 0
	if _shown.size() + _pending >= limit:
		if not first or _shown.is_empty() or tick - _shown[0]._shown_tick < MIN_SHOWN_TICKS:
			return false
		ObjectPool.release(_shown[0])   ## rời cây -> _exit_tree bỏ khỏi _shown
	_pending += 1
	return true

func use_slot() -> void:
	_pending = maxi(0, _pending - 1)
	_shown_tick = Engine.get_physics_frames()
	if not _shown.has(self):
		_shown.append(self)

## Trả pool, đổi map hay bị xoá đều đi qua đây -> không bao giờ kẹt chỗ.
func _exit_tree() -> void:
	_shown.erase(self)

func _ready() -> void:
	## Số sát thương luôn nằm TRÊN quái/người (bản đồ y-sort nên quái đứng thấp hơn sẽ vẽ đè lên số).
	z_as_relative = false
	z_index = 100
	_setup_label()

func _ensure_label() -> Label:
	if text == null:
		text = get_node_or_null("Text") as Label
	return text

func _setup_label() -> void:
	var lbl := _ensure_label()
	if not lbl:
		return
	# Căn giữa label quanh gốc tọa độ (0, 0) để khi giật scale không bị lệch góc
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.custom_minimum_size = Vector2(160, 32)
	lbl.size = Vector2(160, 32)
	lbl.position = Vector2(-80, -16)

func _on_pool_acquire() -> void:
	_reset_state()

func _on_pool_release() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
		_tween = null

func _reset_state() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
		_tween = null
	modulate.a = 1.0
	scale = Vector2.ONE
	_setup_label()

## Hiệu ứng bay bổng dạng cánh cung êm dịu (Gentle Arc Float) chuẩn phong cách Võ Lâm:
## - Bay lên chậm rãi, giảm tốc dần đều (Decelerate với EASE_OUT) trong 0.8s giúp người chơi dễ nhìn rõ số.
## - Giữ nguyên độ rõ nét trong 0.4s đầu, sau đó mờ dần nhẹ nhàng trong 0.4s còn lại.
func _start_float(initial_scale: float = 1.0, jump_height: float = 24.0) -> void:
	_reset_state()

	# Hướng dạt ngang nhẹ (-16 đến +16px) tránh các số đè khít lên nhau
	var drift_x := randf_range(-16.0, 16.0)
	jump_height += randf_range(-3.0, 3.0)

	var start_y := position.y
	var start_x := position.x

	# Giật nhẹ khi xuất hiện (Scale Punch)
	scale = Vector2(initial_scale * 1.25, initial_scale * 1.25)

	_tween = create_tween()

	# Bay lên chậm rãi, êm dịu (EASE_OUT) trong 0.8s
	_tween.parallel().tween_property(self, "position:y", start_y - jump_height, 0.8)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.parallel().tween_property(self, "position:x", start_x + drift_x, 0.8)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tween.parallel().tween_property(self, "scale", Vector2(initial_scale, initial_scale), 0.2)\
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	# Giữ rõ nét trong 0.4s đầu rồi mờ dần êm ái trong 0.4s còn lại
	_tween.parallel().tween_property(self, "modulate:a", 0.0, 0.4)\
		.set_delay(0.4)

	_tween.chain().tween_callback(func(): ObjectPool.release(self))

func set_damage(amount: float, is_crit: bool = false) -> void:
	var lbl := _ensure_label()
	if not lbl:
		return
	var val := int(amount)
	# Tự động nhận diện bạo kích nếu sát thương đột biến hoặc có cờ is_crit
	if is_crit:
		lbl.text = str(val) + "!"
		lbl.add_theme_color_override("font_color", Color(1.0, 0.88, 0.15)) # Vàng kim rực
		lbl.add_theme_color_override("font_outline_color", Color(0.5, 0.05, 0.05)) # Viền đỏ đậm
		lbl.add_theme_constant_override("outline_size", 7)
		lbl.add_theme_font_size_override("font_size", 24)
		_start_float(1.25, 32.0)
	else:
		lbl.text = str(val)
		lbl.add_theme_color_override("font_color", Color(1.0, 0.2, 0.2)) # Đỏ chuẩn VLTK
		lbl.add_theme_color_override("font_outline_color", Color.BLACK)
		lbl.add_theme_constant_override("outline_size", 5)
		lbl.add_theme_font_size_override("font_size", 20)
		_start_float(1.0, 24.0)

## Hiện "Miss" khi đòn tấn công bị né (CombatFormulas.roll_hit trả false)
func set_miss() -> void:
	var lbl := _ensure_label()
	if not lbl:
		return
	lbl.text = "Miss"
	lbl.add_theme_color_override("font_color", Color(0.9, 0.9, 0.9))
	lbl.add_theme_color_override("font_outline_color", Color(0.2, 0.2, 0.2))
	lbl.add_theme_constant_override("outline_size", 4)
	lbl.add_theme_font_size_override("font_size", 18)
	_start_float(0.9, 20.0)

## Hỗ trợ sát thương độc sát (xanh lá cây ngọc đặc trưng Ngũ Độc / Đường Môn)
func set_poison(amount: float) -> void:
	var lbl := _ensure_label()
	if not lbl:
		return
	lbl.text = str(int(amount))
	lbl.add_theme_color_override("font_color", Color(0.2, 0.95, 0.3))
	lbl.add_theme_color_override("font_outline_color", Color(0.0, 0.25, 0.05))
	lbl.add_theme_constant_override("outline_size", 5)
	lbl.add_theme_font_size_override("font_size", 18)
	_start_float(0.9, 18.0)

func set_text(msg: String, color: Color = Color.GOLD) -> void:
	var lbl := _ensure_label()
	if not lbl:
		return
	lbl.text = msg
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	lbl.add_theme_constant_override("outline_size", 5)
	lbl.add_theme_font_size_override("font_size", 20)
	_start_float(1.0, 24.0)

## Tương thích các hệ thống gọi theo dạng setup(amount, is_crit) hoặc setup(amount, pos, color)
func setup(amount: Variant, arg2: Variant = false, arg3: Variant = null) -> void:
	var lbl := _ensure_label()
	if not lbl:
		return
	if arg2 is Vector2:
		global_position = arg2
	elif arg2 is bool and bool(arg2):
		set_damage(float(amount), true)
		return

	if arg3 is Color:
		lbl.text = str(int(amount))
		lbl.add_theme_color_override("font_color", arg3)
		lbl.add_theme_color_override("font_outline_color", Color.BLACK)
		lbl.add_theme_constant_override("outline_size", 5)
		lbl.add_theme_font_size_override("font_size", 20)
		_start_float(1.0, 24.0)
		return

	set_damage(float(amount), bool(arg2) if arg2 is bool else false)
