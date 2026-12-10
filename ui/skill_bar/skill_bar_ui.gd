extends Control

class_name SkillBarUI

## Cụm nút thao tác skill góc dưới-phải màn chơi (kiểu VLTK mobile): 1 nút chính lớn, 8 ô phụ xếp quanh (vị trí

## theo ảnh mẫu), nút Auto, 2 nút "1"/"2" đổi TRANG thanh skill (mỗi trang 8 ô — PlayerProfile.hotbar_page). BỐ CỤC dựng sẵn bằng node trong SkillBarUI.tscn

## (chỉnh vị trí/kích thước trực tiếp trong editor) — script chỉ gắn skill vào nút, cập nhật hồi

## chiêu, kéo thả gắn/gỡ skill và bật/tắt Auto. Bấm nút = thi triển skill qua SectSkillController

## của Player (song song với phím tắt, không thay thế).

const GROUP := &"skill_bar_ui"

const SUB_BUTTON_SIZE := 64.0  ## Kích thước ảnh kéo thả (make_drag_preview), khớp nút phụ trong scene.

const COLOR_AUTO_ON := Color(0.3, 0.75, 0.35, 1.0)

const COLOR_AUTO_OFF := Color(0.25, 0.25, 0.25, 0.9)

const AURA_ON_TINT := Color(1.35, 1.2, 0.6)

## Dữ liệu kéo thả skill vào nút chính/4 nút phụ — nguồn kéo là lưới SkillBookScreen

## (from_slot = FROM_BOOK), nút chính (MAIN_SLOT) hoặc 1 nút phụ (from_slot = chỉ số 0-3).

const DRAG_TYPE := "hotbar_skill"

const FROM_BOOK := -1

const MAIN_SLOT := -2

## Mã nguồn kéo/thả của 2 ô thi triển liên tục: LOOP_SLOT_BASE + chỉ số ô (0-1).

const LOOP_SLOT_BASE := 100

@onready var _main_button: SkillButton = %MainButton

## Sub1..Sub8 = ô 0..7 của trang đang chọn (chỉ số hotbar = trang * 8 + ô); 4 ô đầu dùng phím skill_1-4.

@onready var _sub_buttons: Array[SkillButton] = [%Sub1, %Sub2, %Sub3, %Sub4, %Sub5, %Sub6, %Sub7, %Sub8]

@onready var _page_buttons: Array[Button] = [%Page1, %Page2]

## Cùng chức năng với phím tắt "toggle_auto" (mặc định Shift) — chung 1 cờ is_auto_mode.

@onready var _auto_button: Button = %AutoButton

## Nhảy / lên-xuống ngựa nhanh / đi theo — cùng chức năng với phím Space / M / F (xem Player).

@onready var _jump_button: Button = %JumpButton

@onready var _horse_button: Button = %HorseButton

@onready var _sit_button: Button = %SitButton

## Bật/tắt "mở giao dịch" (như nút trong cửa sổ Bày bán) — dựng bằng code, nằm trên nút ngồi.

var _last_weapon_class := -999

var _auto_gear: Button = null

@onready var _loop_buttons: Array[SkillButton] = [%Loop1]

var _player: Node

## Vị trí MẶC ĐỊNH (offset_left/top/right/bottom trong scene) của từng nút skill — cộng độ dời của người chơi (SkillSlotPrefs, lưu trên máy).

var _base_offsets: Dictionary = {}

var _page_swap: Button

var _is_survivor_mode: bool = false
var _survivor_skills_btn: Button = null

## Kéo nút chính để NGẮM HƯỚNG: giữ rồi kéo -> mũi tên dài chỉ hướng đánh trên bản đồ, skill đánh liên tục theo hướng đó tới khi thả.

const AIM_DEAD_ZONE := 14.0

## Kéo xa tới AIM_MAX_DRAG pixel (tính từ chỗ bấm) = điểm thi triển ở tầm TỐI ĐA của skill; kéo ngắn hơn = đánh gần hơn theo tỉ lệ.
const AIM_MAX_DRAG := 130.0

var _aim_fraction := 1.0

var _right_aiming := false

var _aiming := false

var _aim_press_pos := Vector2.ZERO

var _aim_dir := Vector2.ZERO

var _suppress_main_press := false

const HOLD_REPEAT_DELAY := 0.15

var _main_held := false

var _main_hold_time := 0.0

var _main_hold_casted := false

## true khi đang mở bảng Kỹ Năng Võ Công trong trận (main.gd bật/tắt) — chỉ lúc này mới được kéo

## thả gắn/gỡ skill trên 4 nút phụ, và bấm nút KHÔNG thi triển skill (game đang pause).

var editing_hotbar: bool = false

## Nút đang bị kéo đi (MAIN_SLOT hoặc 0-3; NO_DRAG = không kéo từ nút nào) — thả ra ngoài thì gỡ

## skill khỏi nút đó (nút chính thì về đòn chính mặc định của phái).

var _dragged_slot: int = NO_DRAG

const NO_DRAG := -100

static func make_drag_data(skill_id: String, from_slot: int) -> Dictionary:

	return {"type": DRAG_TYPE, "skill_id": skill_id, "from_slot": from_slot}

## Ảnh kéo theo con trỏ: vòng tròn viền trắng chứa ICON skill (cắt tròn, giống hệt nút skill), canh

## giữa con trỏ. Skill chưa có icon (các phái chưa có asset) thì hiện tạm tên skill.

static func make_drag_preview(skill: SkillDefinition) -> Control:

	var size := Vector2(SUB_BUTTON_SIZE, SUB_BUTTON_SIZE)

	var circle := Panel.new()

	circle.size = size

	circle.position = -size * 0.5

	var bg: Color = ElementTypes.ELEMENT_COLOR.get(skill.element, Color.GRAY)

	circle.add_theme_stylebox_override("panel", SkillButton.make_round_style(SUB_BUTTON_SIZE, bg.darkened(0.4)))

	circle.modulate.a = 0.85

	if skill.icon:

		var icon := TextureRect.new()

		icon.texture = skill.icon

		icon.material = SkillButton.make_icon_fit_material(true)

		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE

		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED

		icon.position = Vector2(2, 2)

		icon.size = size - Vector2(4, 4)

		circle.add_child(icon)

	else:

		var label := Label.new()

		label.text = skill.skill_name

		label.size = size

		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

		label.autowrap_mode = TextServer.AUTOWRAP_WORD

		label.add_theme_font_size_override("font_size", 10)

		circle.add_child(label)

	## Bọc trong 1 Control rỗng: Godot đặt gốc preview đúng tại con trỏ, offset âm của vòng tròn bên

	## trong mới kéo được hình về canh giữa con trỏ.

	var holder := Control.new()

	holder.add_child(circle)

	return holder

## Khối Auto nằm NGAY DƯỚI mini map (góc phải-trên), canh sát cạnh phải mini map; kích thước/lề lấy từ MiniMap để đổi cỡ vẫn khớp.
## Gồm 2 phần dính liền: chữ "Auto" bên trái (bấm mở Cấu hình Auto) + công tắc bên phải (bật / tắt tự đánh).

const AUTO_BUTTON_SIZE := Vector2(46, 28)   ## cỡ MỖI phần (chữ / công tắc)

const AUTO_BUTTON_GAP := 10.0

const AUTO_BLOCK_BG := Color(0.05, 0.05, 0.05, 0.5)   ## nền hơi trong suốt

func _auto_half_style(left: bool) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = AUTO_BLOCK_BG
	## Viền vàng bao quanh cả khối: không vẽ cạnh giữa chỗ 2 nửa dính nhau.
	st.border_color = GameUi.GOLD
	st.border_width_top = 2
	st.border_width_bottom = 2
	st.border_width_left = 2 if left else 0
	st.border_width_right = 0 if left else 2
	st.corner_radius_top_left = 8 if left else 0
	st.corner_radius_bottom_left = 8 if left else 0
	st.corner_radius_top_right = 0 if left else 8
	st.corner_radius_bottom_right = 0 if left else 8
	return st

func _place_auto_button() -> void:

	var auto_elem: Dictionary = HudLayout.get_element("auto_button")

	var auto_sc: float = float(auto_elem.get("scale", 1.0))

	var auto_ox: float = float(auto_elem.get("offset_x", 0.0))

	var auto_oy: float = float(auto_elem.get("offset_y", 0.0))

	var mm_elem: Dictionary = HudLayout.get_element("minimap")

	var mm_sc: float = float(mm_elem.get("scale", 1.0))

	var mm_ox: float = float(mm_elem.get("offset_x", 0.0))

	var mm_oy: float = float(mm_elem.get("offset_y", 0.0))

	var right := MiniMap.SCREEN_MARGIN - mm_ox - auto_ox

	var top := MiniMap.SCREEN_MARGIN + MiniMap.BASE_SIZE.y * MiniMap.UI_SCALE * mm_sc + AUTO_BUTTON_GAP + mm_oy + auto_oy

	var w := AUTO_BUTTON_SIZE.x * auto_sc

	var h := AUTO_BUTTON_SIZE.y * auto_sc

	## Công tắc (AutoButton) ở bên phải.
	_auto_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)

	_auto_button.offset_right = -right

	_auto_button.offset_left = -right - w

	_auto_button.offset_top = top

	_auto_button.offset_bottom = top + h

	if _auto_gear == null or not is_instance_valid(_auto_gear):
		_auto_gear = Button.new()
		_auto_gear.name = "AutoGearButton"
		_auto_gear.text = "Auto"
		_auto_gear.tooltip_text = "Thiết lập auto đánh (Cấu hình Auto)"
		_auto_gear.focus_mode = Control.FOCUS_NONE
		_auto_gear.add_theme_font_size_override("font_size", 12)
		var bold := FontVariation.new()
		bold.base_font = _auto_gear.get_theme_font("font")
		bold.variation_embolden = 0.9
		_auto_gear.add_theme_font_override("font", bold)
		var gear_style := _auto_half_style(true)
		var gear_hover := _auto_half_style(true)
		gear_hover.bg_color = Color(0.2, 0.18, 0.1, 0.65)
		for st in ["normal", "focus"]:
			_auto_gear.add_theme_stylebox_override(st, gear_style)
		_auto_gear.add_theme_stylebox_override("hover", gear_hover)
		_auto_gear.add_theme_stylebox_override("pressed", gear_hover)
		_auto_gear.add_to_group("tutorial_auto_gear")
		_auto_gear.pressed.connect(func() -> void:
			if GameManager.local_profile != null:
				var auto_win := AutoSettingsWindow.open(get_tree().current_scene, GameManager.local_profile)
				var tm_intro: Node = get_node_or_null("/root/TutorialManager")
				if auto_win != null and tm_intro and tm_intro.has_method("is_in_intro_flow") and tm_intro.is_in_intro_flow():
					auto_win._set_page(1)
		)
		_auto_button.add_sibling(_auto_gear)

	## Chữ "Auto" dính liền bên trái công tắc: cùng hàng, cùng cỡ, kéo Auto trong bảng chỉnh HUD thì đi theo.
	_auto_gear.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_auto_gear.offset_right = -right - w
	_auto_gear.offset_left = -right - w - w
	_auto_gear.offset_top = top
	_auto_gear.offset_bottom = top + h
	_auto_gear.scale = Vector2.ONE
	_auto_button.scale = Vector2.ONE

func _ready() -> void:

	add_to_group(GROUP)

	_main_button.pressed.connect(_on_main_pressed)
	_main_button.button_down.connect(_on_main_button_down)
	_main_button.button_up.connect(_on_main_button_up)

	_main_button.set_drag_forwarding(_get_slot_drag_data.bind(MAIN_SLOT), _can_drop_on_slot.bind(MAIN_SLOT), _drop_on_slot.bind(MAIN_SLOT))

	for i in _sub_buttons.size():

		_sub_buttons[i].pressed.connect(_on_sub_pressed.bind(i))

		_sub_buttons[i].set_drag_forwarding(_get_slot_drag_data.bind(i), _can_drop_on_slot.bind(i), _drop_on_slot.bind(i))

	_auto_button.pressed.connect(_on_auto_pressed)

	_place_auto_button()

	for i in _loop_buttons.size():

		var slot := LOOP_SLOT_BASE + i

		_loop_buttons[i].pressed.connect(_on_loop_pressed.bind(i))

		_loop_buttons[i].set_drag_forwarding(_get_slot_drag_data.bind(slot), _can_drop_on_slot.bind(slot), _drop_on_slot.bind(slot))

	_jump_button.pressed.connect(_on_jump_pressed)
	_jump_button.tooltip_text = "Khinh công / Nhảy (phím Space)"

	_horse_button.pressed.connect(_on_horse_pressed)
	_horse_button.tooltip_text = "Lên / Xuống ngựa (phím M)"

	_sit_button.pressed.connect(_on_sit_pressed)
	_sit_button.tooltip_text = "Ngồi thiền / Đứng dậy (phím V)"

	_auto_button.tooltip_text = "Bật / Tắt Tự động đánh (phím Ctrl / Shift)"

	_style_slot_button(_jump_button, "jump", true, 3.0)   ## icon nhảy gốc (MiTom_Pak_SPR ID_C950DFE5.spr, 1 khung, ảnh vuông)

	_style_slot_button(_horse_button, "horse", false, 9.0)   ## icon đầu ngựa trắng nền trong suốt

	_style_round_button(_sit_button, "sit", 0, 2)

	for p in _page_buttons.size():

		_page_buttons[p].pressed.connect(_set_page.bind(p))

	_main_button.gui_input.connect(_on_main_gui_input)

	_build_page_swap()

	_capture_base_offsets()

	HudLayout.add_listener(apply_layout)

	HudLayout.add_listener(_place_auto_button)

	apply_layout()

func _exit_tree() -> void:

	HudLayout.remove_listener(apply_layout)

	HudLayout.remove_listener(_place_auto_button)

## Nút tròn đổi nhóm skill 1 <-> 2 (thay chỗ 2 nút "1"/"2" — hai nút đó ẩn đi, chỉ giữ logic trang).

func _build_page_swap() -> void:

	for b in _page_buttons:

		b.visible = false

	const SIZE := 52.0

	_page_swap = Button.new()

	_page_swap.name = "PageSwap"

	_page_swap.text = "⇄"

	_page_swap.focus_mode = Control.FOCUS_NONE

	_page_swap.tooltip_text = "Đổi nhóm kỹ năng 1 <-> 2"

	_page_swap.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)

	## Sát góc dưới phải màn hình (cách mép MARGIN).

	const MARGIN := 8.0

	_page_swap.offset_right = -MARGIN

	_page_swap.offset_left = -MARGIN - SIZE

	_page_swap.offset_bottom = -MARGIN

	_page_swap.offset_top = -MARGIN - SIZE

	_page_swap.grow_horizontal = Control.GROW_DIRECTION_BEGIN

	_page_swap.grow_vertical = Control.GROW_DIRECTION_BEGIN

	_page_swap.add_theme_font_size_override("font_size", 26)

	_page_swap.add_theme_color_override("font_color", Color(1, 0.9, 0.55))

	_page_swap.add_theme_color_override("font_hover_color", Color(1, 0.95, 0.7))

	_page_swap.add_theme_color_override("font_pressed_color", Color.WHITE)

	_page_swap.add_theme_color_override("font_outline_color", Color.BLACK)

	_page_swap.add_theme_constant_override("outline_size", 4)

	var circle := func(bg: Color, border: Color) -> StyleBoxFlat:

		var s := StyleBoxFlat.new()

		s.bg_color = bg

		s.border_color = border

		s.set_border_width_all(2)

		s.set_corner_radius_all(int(SIZE * 0.5))

		s.anti_aliasing = true

		return s

	_page_swap.add_theme_stylebox_override("normal", circle.call(Color(0.08, 0.07, 0.05, 0.85), Color(0.95, 0.95, 0.95)))

	_page_swap.add_theme_stylebox_override("hover", circle.call(Color(0.2, 0.17, 0.1, 0.9), Color(1, 0.85, 0.35)))

	_page_swap.add_theme_stylebox_override("pressed", circle.call(Color(0.38, 0.3, 0.12, 0.95), Color(1, 0.85, 0.35)))

	_page_swap.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

	_page_swap.pressed.connect(func() -> void:

		var profile := GameManager.local_profile

		if profile != null:

			_set_page(1 - profile.hotbar_page))

	add_child(_page_swap)

## Khoá bố cục của từng nút skill: main, s0..s7, loop0.

func _layout_nodes() -> Dictionary:

	var out := {"main": _main_button}

	for i in _sub_buttons.size():

		out["s%d" % i] = _sub_buttons[i]

	for i in _loop_buttons.size():

		out["loop%d" % i] = _loop_buttons[i]

	## Nút tiện ích (Ngồi / Nhảy / Ngựa) cũng sắp xếp được trong bảng Kỹ năng.

	out["sit"] = _sit_button

	out["jump"] = _jump_button

	out["horse"] = _horse_button

	return out

## Dời cả cụm nút skill sang trái so với vị trí trong SkillBarUI.tscn (chừa góc phải cho nút đổi trang).
const CLUSTER_SHIFT_X := -60.0

func _capture_base_offsets() -> void:

	var nodes := _layout_nodes()

	for key in nodes:

		var c: Control = nodes[key]

		_base_offsets[key] = [c.offset_left, c.offset_top, c.offset_right, c.offset_bottom]

## Áp bố cục tự sắp xếp của người chơi: độ dời so với vị trí mặc định, bật / tắt ô (SkillSlotPrefs) và cỡ ô

## (scale quanh tâm — vùng bấm to / nhỏ theo).

## true = nút Ngồi nằm trong cụm thao tác của Main (Giao dịch / Ngồi / Tổ đội / PK): đi theo vị trí + cỡ của cụm đó.
var sit_follows_bar := false

## Đặt nút Ngồi vào đúng ô (toạ độ màn hình) — Main gọi sau khi cụm thao tác xếp xong.
func place_sit_at(rect: Rect2) -> void:
	if _sit_button == null:
		return
	_sit_button.scale = Vector2.ONE
	_sit_button.pivot_offset = Vector2.ZERO
	_sit_button.size = rect.size
	_sit_button.global_position = rect.position

## Phát sau mỗi lần sắp lại nút (Main dùng để canh hàng nút tiện ích theo nút Ngồi / Ngựa thật).
signal layout_applied

## ---------- Màn DỌC (khung 720 rộng) ----------
## Mọi ô skill nằm trên 1 HÀNG ngang sát trên hàng nút tiện ích (user chốt 2026-12-08): nút đánh chính TO luôn ở CHÍNH GIỮA,
## các ô s0..s7 đang bật chia đôi 2 bên (nửa đầu bên trái, nửa sau bên phải, xếp từ giữa ra), ∞ (lặp ô 1) ở mép trái,
## nút đổi trang ở mép phải. Ô phụ thu đều cho vừa bề ngang 720 dù bật đủ 8 ô. Nhảy / Ngựa nằm góc phải ngay trên hàng.
## Toạ độ neo GIỮA-ĐÁY màn (x so với giữa, y so với đáy). Độ dời / cỡ riêng theo nhân vật chỉnh cho màn ngang nên ở dọc
## bỏ qua; chỉnh dọc qua HudLayout.
## Tâm hàng skill: mép dưới nút đánh chính (to nhất) cách mép trên hàng icon tiện ích (main.gd PORTRAIT_MENU_TOP = -126) 10 px.
const PORTRAIT_ROW_Y := -126.0 - 10.0 - 54.0
const PORTRAIT_HALF_W := 360.0      ## nửa bề ngang khung dọc
const PORTRAIT_EDGE := 6.0          ## lề 2 mép màn
const PORTRAIT_GAP := 2.0           ## khe giữa các ô (hẹp lại cho ô phụ to hơn)
const PORTRAIT_SIDE_BTN := 44.0     ## chỗ dành cho ∞ (trái) / đổi trang (phải) ở 2 đầu hàng
const PORTRAIT_SLOTS_PER_SIDE := 4  ## 8 ô phụ chia đôi
const PORTRAIT_MAIN_SIZE := 108.0   ## nút đánh chính (cỡ gốc trong SkillBarUI.tscn)
const PORTRAIT_TOP_Y := PORTRAIT_ROW_Y - PORTRAIT_MAIN_SIZE * 0.5 - 4.0   ## mép trên hàng (Main xếp khung chat / joystick)
## Bề ngang 1 ô phụ (đã thu) để 4 ô + khe vừa nửa hàng giữa nút chính và nút 2 đầu.
const PORTRAIT_CELL := (PORTRAIT_HALF_W - PORTRAIT_EDGE - PORTRAIT_SIDE_BTN - PORTRAIT_GAP - PORTRAIT_MAIN_SIZE * 0.5) / PORTRAIT_SLOTS_PER_SIDE
const PORTRAIT_SWAP_CENTER := Vector2(PORTRAIT_HALF_W - PORTRAIT_EDGE - PORTRAIT_SIDE_BTN * 0.5, PORTRAIT_ROW_Y)
const PORTRAIT_FIXED := {
	"main": Vector2(0, PORTRAIT_ROW_Y),
	"loop0": Vector2(-PORTRAIT_HALF_W + PORTRAIT_EDGE + PORTRAIT_SIDE_BTN * 0.5, PORTRAIT_ROW_Y),
	"jump": Vector2(316, PORTRAIT_ROW_Y - 100.0), "horse": Vector2(240, PORTRAIT_ROW_Y - 100.0),
	"sit": Vector2(-272, PORTRAIT_ROW_Y - 97.0),
}

## Tâm từng ô ở màn dọc: ô phụ đang bật xếp từ giữa ra 2 bên theo thứ tự s0..s7.
func _portrait_centers(nodes: Dictionary) -> Dictionary:
	var on: Array[String] = []
	for i in 8:
		var key := "s%d" % i
		if not nodes.has(key):
			continue
		if _slot_on(key):   ## ô đã tắt trong bảng Kỹ năng không chiếm chỗ trên hàng
			on.append(key)
	return portrait_centers(on)

static func portrait_centers(on: Array[String]) -> Dictionary:
	var out := PORTRAIT_FIXED.duplicate()
	var n_left := int(ceil(on.size() / 2.0))
	var first := PORTRAIT_MAIN_SIZE * 0.5 + PORTRAIT_GAP + PORTRAIT_CELL * 0.5
	for j in on.size():
		if j < n_left:
			## bên trái: ô cuối nửa trái sát nút chính, ô đầu xa nhất
			out[on[j]] = Vector2(-(first + PORTRAIT_CELL * (n_left - 1 - j)), PORTRAIT_ROW_Y)
		else:
			out[on[j]] = Vector2(first + PORTRAIT_CELL * (j - n_left), PORTRAIT_ROW_Y)
	return out

## ---- Bảng Kỹ năng ở màn dọc vẽ lại đúng hàng skill ngoài trận, thu nhỏ cho vừa khung bảng ----
const PREVIEW_SCALE := 0.86
const PREVIEW_ROW_Y := 120.0        ## tâm hàng tính từ mép trên khung xem trước (chừa chỗ Nhảy / Ngựa phía trên)
const PREVIEW_HEIGHT := 176.0

## Vị trí trong khung xem trước rộng `width` của 1 tâm theo toạ độ HUD dọc.
static func preview_pos(hud_center: Vector2, width: float) -> Vector2:
	return Vector2(width * 0.5, PREVIEW_ROW_Y) + (hud_center - Vector2(0, PORTRAIT_ROW_Y)) * PREVIEW_SCALE

## Đường kính ô `key` trong khung xem trước (cỡ như HUD dọc).
static func preview_diameter(key: String) -> float:
	var d: float = {"main": PORTRAIT_MAIN_SIZE, "loop0": PORTRAIT_SIDE_BTN, "jump": 72.8, "horse": 83.2, "sit": 52.0}.get(
			key, PORTRAIT_CELL - PORTRAIT_GAP)
	return d * PREVIEW_SCALE

var _p_centers: Dictionary = {}

func _apply_portrait_offsets(c: Control, key: String, b: Array, hud_ox: float, hud_oy: float) -> void:
	var w: float = b[2] - b[0]
	var h: float = b[3] - b[1]
	var ctr: Vector2 = _p_centers.get(key, Vector2(0, PORTRAIT_ROW_Y)) + Vector2(hud_ox, hud_oy)
	c.anchor_left = 0.5
	c.anchor_right = 0.5
	c.anchor_top = 1.0
	c.anchor_bottom = 1.0
	c.offset_left = ctr.x - w * 0.5
	c.offset_right = ctr.x + w * 0.5
	c.offset_top = ctr.y - h * 0.5
	c.offset_bottom = ctr.y + h * 0.5

func _set_anchor_bottom_right(c: Control) -> void:
	c.anchor_left = 1.0
	c.anchor_right = 1.0
	c.anchor_top = 1.0
	c.anchor_bottom = 1.0

func apply_layout() -> void:
	var profile := GameManager.local_profile
	var nodes := _layout_nodes()
	var portrait := GameSettings.portrait()
	if portrait:
		_p_centers = _portrait_centers(nodes)

	for key in nodes:
		if not _base_offsets.has(key):
			continue
		var c: Control = nodes[key]
		if key == "sit" and sit_follows_bar:
			## Nút Ngồi thuộc cụm Giao dịch / Tổ đội / PK: Main đặt vị trí qua place_sit_at(); ở đây chỉ bật / tắt.
			c.visible = profile.is_skill_slot_on(key) if profile != null else true
			continue
		var b: Array = _base_offsets[key]
		var d := profile.get_layout_offset(key) if profile != null and not portrait else Vector2.ZERO

		# Tùy chỉnh vị trí theo máy (HudLayout) cho từng nút skill đánh
		var machine_id: String = "skill_" + str(key)
		var hud_elem: Dictionary = HudLayout.get_element(machine_id)
		var hud_ox: float = float(hud_elem.get("offset_x", 0.0))
		var hud_oy: float = float(hud_elem.get("offset_y", 0.0))
		var hud_sc: float = float(hud_elem.get("scale", 1.0))

		## Cỡ (hud_sc) phóng quanh TÂM nút (pivot), không dời vị trí.
		if portrait:
			_apply_portrait_offsets(c, key, b, hud_ox, hud_oy)
		else:
			_set_anchor_bottom_right(c)
			c.offset_left = b[0] + d.x + hud_ox + CLUSTER_SHIFT_X
			c.offset_right = b[2] + d.x + hud_ox + CLUSTER_SHIFT_X
			c.offset_top = b[1] + d.y + hud_oy
			c.offset_bottom = b[3] + d.y + hud_oy
		var k := float(profile.get_skill_slot_size(key)) if profile != null else 1.0
		if portrait and key.begins_with("s"):
			## Ô phụ ở hàng dọc: thu cho vừa 1 ô của hàng (cỡ riêng theo nhân vật là của màn ngang)
			k = (PORTRAIT_CELL - PORTRAIT_GAP) / maxf(b[2] - b[0], 1.0)
		elif portrait and key == "main":
			k = minf(k, 1.0)
		elif portrait and (key == "jump" or key == "horse"):
			k = 1.3   ## Nhảy / Lên-xuống ngựa to hơn cho dễ bấm
		k *= hud_sc
		c.pivot_offset = Vector2(b[2] - b[0], b[3] - b[1]) * 0.5
		c.scale = Vector2(k, k)
		if key != "main":
			c.visible = profile.is_skill_slot_on(key) if profile != null else (not PlayerProfile.DEFAULT_HIDDEN_SLOTS.has(key))

	if _page_swap != null and is_instance_valid(_page_swap):
		const SWAP_MARGIN := 8.0
		const SWAP_SIZE := 52.0
		if portrait:
			_apply_portrait_offsets(_page_swap, "", [0.0, 0.0, SWAP_SIZE, SWAP_SIZE], PORTRAIT_SWAP_CENTER.x, PORTRAIT_SWAP_CENTER.y - PORTRAIT_ROW_Y)
		else:
			_set_anchor_bottom_right(_page_swap)
			_page_swap.offset_right = -SWAP_MARGIN
			_page_swap.offset_left = -SWAP_MARGIN - SWAP_SIZE
			_page_swap.offset_bottom = -SWAP_MARGIN
			_page_swap.offset_top = -SWAP_MARGIN - SWAP_SIZE
		_page_swap.scale = Vector2.ONE

	_apply_survivor_mode_visibility()
	_apply_web_mode()
	layout_applied.emit()

func is_survivor_mode() -> bool:
	if _is_survivor_mode:
		return true
	if GameManager != null:
		if GameManager.field_map is Dictionary and bool(GameManager.field_map.get("survivor_mode", false)):
			return true
		if GameModeManager != null and GameModeManager.is_offline() and GameManager.game_mode == GameManager.GameMode.STAGE:
			return true
	if is_inside_tree():
		var tree := get_tree()
		if tree != null:
			if tree.get_first_node_in_group("survivor_challenge") != null or (tree.current_scene != null and tree.current_scene.has_node("SurvivorWaveChallenge")):
				return true
	return false

func enable_survivor_mode(enabled: bool) -> void:
	_is_survivor_mode = enabled
	_apply_survivor_mode_visibility()
	_apply_web_mode()

func _slot_on(key: String) -> bool:
	var profile := GameManager.local_profile
	return profile.is_skill_slot_on(key) if profile != null else (not PlayerProfile.DEFAULT_HIDDEN_SLOTS.has(key))

func _apply_survivor_mode_visibility() -> void:
	if not is_inside_tree():
		return
	var in_survivor := is_survivor_mode()
	if _main_button:
		_main_button.visible = not in_survivor
	## Ô phụ / ô lặp: còn phải ĐANG BẬT trong bảng Kỹ năng (trước đây bật lại mọi ô -> ô đã tắt vẫn hiện).
	for i in _sub_buttons.size():
		if _sub_buttons[i]:
			_sub_buttons[i].visible = not in_survivor and _slot_on("s%d" % i)
	for i in _loop_buttons.size():
		if _loop_buttons[i]:
			_loop_buttons[i].visible = not in_survivor and _slot_on("loop%d" % i)
	## Nút số 1/2 chọn nhóm skill luôn ẩn; chỉ giữ nút ⇄ để đổi nhóm.
	for btn in _page_buttons:
		if btn:
			btn.visible = false
	if _page_swap:
		_page_swap.visible = not in_survivor
	if _auto_button:
		_auto_button.visible = not in_survivor
	if _auto_gear:
		_auto_gear.visible = not in_survivor

	_apply_web_mode()

	if in_survivor:
		_ensure_survivor_skills_button()
		if _survivor_skills_btn:
			_survivor_skills_btn.visible = true
	else:
		if _survivor_skills_btn:
			_survivor_skills_btn.visible = false

## ---- Bản web: thanh dưới kiểu PC (WebHudBar) thay cụm nút tròn ----

## true (Main bật khi WebHudBar.enabled()) = ẩn mọi nút skill / nhảy / ngựa / ngồi / đổi nhóm của cụm này; vẫn giữ logic
## (chuột phải đánh, hồi chiêu, phím tắt) và nút Auto góc trên phải. WebHudBar đọc skill + bấm ô qua slot_skill / press_slot.
var web_mode := false:
	set(v):
		web_mode = v
		_apply_web_mode()

func _apply_web_mode() -> void:
	if not web_mode or not is_inside_tree():
		return
	var hide: Array = [_main_button, _jump_button, _horse_button, _sit_button, _page_swap]
	hide.append_array(_sub_buttons)
	hide.append_array(_loop_buttons)
	hide.append_array(_page_buttons)
	for c in hide:
		if c != null and is_instance_valid(c):
			(c as Control).visible = false

## Skill đang gắn ở ô `slot` (MAIN_SLOT, LOOP_SLOT_BASE + i, hoặc 0-7 = ô của trang đang chọn); null = ô trống.
func slot_skill(slot: int) -> SkillDefinition:
	if slot >= 0 and slot >= _sub_buttons.size() and slot < LOOP_SLOT_BASE:
		return null
	return _slot_button(slot).skill

## Bấm ô `slot` như bấm nút tương ứng của cụm (thi triển / bật-tắt ô liên tục).
func press_slot(slot: int) -> void:
	if _player == null:
		return
	if slot == MAIN_SLOT:
		_on_main_pressed()
	elif slot >= LOOP_SLOT_BASE:
		_on_loop_pressed(slot - LOOP_SLOT_BASE)
	elif slot >= 0 and slot < _sub_buttons.size() and _sub_buttons[slot].skill != null:
		_on_sub_pressed(slot)

func _ensure_survivor_skills_button() -> void:
	if _survivor_skills_btn != null and is_instance_valid(_survivor_skills_btn):
		return

	_survivor_skills_btn = Button.new()
	_survivor_skills_btn.name = "SurvivorSelectedSkillsButton"
	_survivor_skills_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_survivor_skills_btn.focus_mode = Control.FOCUS_NONE
	_survivor_skills_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	var btn_w := 126.0
	var btn_h := 44.0
	_survivor_skills_btn.custom_minimum_size = Vector2(btn_w, btn_h)
	_survivor_skills_btn.offset_left = -140.0
	_survivor_skills_btn.offset_top = -148.0
	_survivor_skills_btn.offset_right = -14.0
	_survivor_skills_btn.offset_bottom = -104.0

	# Nút hình chữ nhật phong cách kiếm hiệp, viền vàng kim tương đồng các nút khác
	var normal_sb := StyleBoxFlat.new()
	normal_sb.bg_color = Color(0.08, 0.1, 0.14, 0.95)
	normal_sb.border_color = Color(0.85, 0.68, 0.28, 0.95)
	normal_sb.set_border_width_all(2)
	normal_sb.set_corner_radius_all(5)
	_survivor_skills_btn.add_theme_stylebox_override("normal", normal_sb)
	_survivor_skills_btn.add_theme_stylebox_override("focus", normal_sb)

	var hover_sb := normal_sb.duplicate() as StyleBoxFlat
	hover_sb.bg_color = Color(0.16, 0.2, 0.28, 0.98)
	hover_sb.border_color = Color(1.0, 0.92, 0.45)
	hover_sb.set_border_width_all(2)
	_survivor_skills_btn.add_theme_stylebox_override("hover", hover_sb)
	_survivor_skills_btn.add_theme_stylebox_override("pressed", hover_sb)

	var hbox := HBoxContainer.new()
	hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_theme_constant_override("separation", 6)
	_survivor_skills_btn.add_child(hbox)

	var icon_lbl := Label.new()
	icon_lbl.text = "⚡"
	icon_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	icon_lbl.add_theme_font_size_override("font_size", 18)
	icon_lbl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.25))
	hbox.add_child(icon_lbl)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_theme_constant_override("separation", 0)
	hbox.add_child(vbox)

	var text_lbl := Label.new()
	text_lbl.text = "Võ Công Đã Chọn"
	text_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text_lbl.add_theme_font_size_override("font_size", 11)
	text_lbl.add_theme_color_override("font_color", Color(1.0, 0.95, 0.85))
	text_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	text_lbl.add_theme_constant_override("outline_size", 2)
	vbox.add_child(text_lbl)

	var hotkey_lbl := Label.new()
	hotkey_lbl.text = "(phím V)"
	hotkey_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hotkey_lbl.add_theme_font_size_override("font_size", 9)
	hotkey_lbl.add_theme_color_override("font_color", Color(0.65, 0.80, 0.95))
	vbox.add_child(hotkey_lbl)

	_survivor_skills_btn.tooltip_text = "Xem toàn bộ chiêu thức tấn công & kỹ năng bổ trợ đã chọn (Phím V)"
	_survivor_skills_btn.pressed.connect(func() -> void:
		var sel_win_cls: GDScript = load("res://ui/hud/selected_skills_window.gd")
		if sel_win_cls != null and sel_win_cls.has_method("toggle_window"):
			sel_win_cls.toggle_window(self)
	)

	add_child(_survivor_skills_btn)

func setup(player: Node) -> void:

	_player = player

	refresh_sub_skills()

	_refresh_auto_button_style()
	if SaveManager != null and SaveManager.has_signal("profile_changed") and not SaveManager.profile_changed.is_connected(_on_profile_changed):
		SaveManager.profile_changed.connect(_on_profile_changed)

func _on_profile_changed(_p: PlayerProfile) -> void:
	if is_instance_valid(self) and _player != null:
		refresh_sub_skills()

## Gắn lại skill vào nút chính + 4 nút phụ theo PlayerProfile (main_skill_id, hotbar_skill_ids) hiện

## tại — ô phụ trống hiện "+".

func refresh_sub_skills() -> void:

	if _player == null:

		return

	apply_layout()

	var main_skill: SkillDefinition = _player.skill_controller.get_right_skill()

	var in_survivor := is_survivor_mode()
	_main_button.visible = (main_skill != null and not in_survivor)

	if main_skill:
		_main_button.setup(main_skill, true)

	for i in _loop_buttons.size():
		var loop_skill: SkillDefinition = _player.skill_controller.get_loop_skill(i)
		_loop_buttons[i].setup(loop_skill, false)
		if loop_skill == null:
			_loop_buttons[i].text = "∞"  ## ô thi triển liên tục còn trống
			_loop_buttons[i].add_theme_font_size_override("font_size", 20)

	var skills: Array[SkillDefinition] = _player.skill_controller.get_sub_skills()
	var start := _page_start()
	for i in _sub_buttons.size():
		_sub_buttons[i].setup(skills[start + i] if start + i < skills.size() else null, false)

	var page := GameManager.local_profile.hotbar_page if GameManager.local_profile else 0
	## "Chạm nhả": ra chiêu khi nhả tay; tắt = ra chiêu ngay lúc chạm.
	var on_release := GameManager.local_profile != null and GameManager.local_profile.get_skill_setting("tap_release")
	for b in [_main_button] + _sub_buttons:
		(b as BaseButton).action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE if on_release \
				else BaseButton.ACTION_MODE_BUTTON_PRESS

	for p in _page_buttons.size():
		_page_buttons[p].set_pressed_no_signal(p == page)

	_apply_survivor_mode_visibility()
	_apply_web_mode()

## Chỉ số hotbar của ô đầu trang đang chọn.

func _page_start() -> int:

	var profile := GameManager.local_profile

	return profile.hotbar_page * PlayerProfile.HOTBAR_SLOTS_PER_PAGE if profile else 0

func _set_page(page: int) -> void:

	var profile := GameManager.local_profile

	if profile == null:

		return

	profile.hotbar_page = page

	SaveManager.save_profile(profile)

	refresh_sub_skills()

## ---- Kéo thả gắn/gỡ skill (chỉ khi editing_hotbar) ----

## Thả skill từ bảng Kỹ Năng Võ Công lên 1 nút = gắn (skill đang ở nút khác thì rời nút đó). Kéo

## nút này thả lên nút khác = đổi chỗ (kể cả giữa nút chính và nút phụ). Kéo nút THẢ RA NGOÀI = gỡ

## (nút phụ thành ô trống, nút chính về đòn chính mặc định) — xem _notification.

func _slot_button(slot: int) -> SkillButton:

	if slot >= LOOP_SLOT_BASE:

		return _loop_buttons[slot - LOOP_SLOT_BASE]

	return _main_button if slot == MAIN_SLOT else _sub_buttons[slot]

func _get_slot_drag_data(_at_position: Vector2, slot: int) -> Variant:

	var button := _slot_button(slot)

	if not editing_hotbar or button.skill == null:

		return null

	_dragged_slot = slot

	button.set_drag_preview(make_drag_preview(button.skill))

	return make_drag_data(button.skill.id, slot)

func _can_drop_on_slot(_at_position: Vector2, data: Variant, _slot: int) -> bool:

	if _slot >= LOOP_SLOT_BASE and data is Dictionary and data.get("skill_id") == SectRegistry.jump_skill().id:
		return false   ## khinh công không tự lặp được

	return editing_hotbar and data is Dictionary and data.get("type") == DRAG_TYPE

func _drop_on_slot(_at_position: Vector2, data: Variant, slot: int) -> void:

	var skill_id: String = data["skill_id"]

	var from_slot: int = data["from_slot"]

	if from_slot == slot:

		return

	## Skill đang nằm ở nút đích TRƯỚC khi thả — dùng để đổi chỗ về nút nguồn khi kéo giữa 2 nút.

	var target_skill := _slot_button(slot).skill

	var previous_id := target_skill.id if target_skill else ""

	_assign(slot, skill_id)

	if from_slot != FROM_BOOK and previous_id != "" and previous_id != skill_id:

		_assign(from_slot, previous_id)

	_save_hotbar()

func _assign(slot: int, skill_id: String) -> void:

	var profile := GameManager.local_profile

	if slot >= LOOP_SLOT_BASE:

		profile.set_loop_slot(slot - LOOP_SLOT_BASE, skill_id)

		if _player and _player.has_method("on_loop_slot_updated"):

			_player.on_loop_slot_updated(slot - LOOP_SLOT_BASE, skill_id)

	elif slot == MAIN_SLOT:

		profile.set_main_skill(skill_id)

	else:

		profile.set_hotbar_slot(_page_start() + slot, skill_id)

func _notification(what: int) -> void:

	if what != NOTIFICATION_DRAG_END:

		return

	if _dragged_slot != NO_DRAG and not get_viewport().gui_is_drag_successful():

		if _dragged_slot >= LOOP_SLOT_BASE:

			GameManager.local_profile.set_loop_slot(_dragged_slot - LOOP_SLOT_BASE, "")

			if _player and _player.has_method("on_loop_slot_updated"):

				_player.on_loop_slot_updated(_dragged_slot - LOOP_SLOT_BASE, "")

		elif _dragged_slot == MAIN_SLOT:

			GameManager.local_profile.set_main_skill("")

		else:

			GameManager.local_profile.hotbar_skill_ids[_page_start() + _dragged_slot] = ""

		_save_hotbar()

	_dragged_slot = NO_DRAG

func _save_hotbar() -> void:

	SaveManager.save_profile(GameManager.local_profile)

	refresh_sub_skills()

## Bấm ô liên tục = tạm dừng/tiếp tục tự ra chiêu skill đó (trừ lúc đang chỉnh thanh skill).

func _on_loop_pressed(index: int) -> void:

	if editing_hotbar or _player.skill_controller.get_loop_skill(index) == null:

		return

	_player.skill_controller.loop_enabled[index] = not _player.skill_controller.loop_enabled[index]

	var loop_skill: SkillDefinition = _player.skill_controller.get_loop_skill(index)

	if loop_skill != null and loop_skill.is_aura:

		if _player.skill_controller.loop_enabled[index]:

			GameManager.local_profile.active_aura_id = loop_skill.id

		else:

			if GameManager.local_profile.active_aura_id == loop_skill.id:

				GameManager.local_profile.active_aura_id = ""

		SaveManager.save_profile(GameManager.local_profile)

		_player.refresh_combat_stats()

		_player._refresh_aura_sprite()

	elif loop_skill != null and SectSkillController.is_self_buff(loop_skill):

		if _player.skill_controller.loop_enabled[index]:

			_player.skill_controller.try_cast_loop(loop_skill, _player, null)

	refresh_sub_skills()

func _on_jump_pressed() -> void:

	if not editing_hotbar:

		_player.start_jump()

func _on_horse_pressed() -> void:

	if not editing_hotbar:

		_player.toggle_ride()

func _on_sit_pressed() -> void:

	if not editing_hotbar:

		_player.toggle_sit()

func _on_auto_pressed() -> void:

	_player.is_auto_mode = not _player.is_auto_mode

	_refresh_auto_button_style()

func _refresh_auto_button_style() -> void:

	var is_on: bool = _player.is_auto_mode

	_auto_button.button_pressed = is_on

	## Công tắc: nền giữ màu tối liền với chữ "Auto"; bật thì chữ "Auto" chuyển xanh.
	var style := _auto_half_style(false)

	for st in ["normal", "pressed", "hover", "hover_pressed", "focus"]:
		_auto_button.add_theme_stylebox_override(st, style)

	_auto_button.alignment = HORIZONTAL_ALIGNMENT_CENTER

	if _auto_gear != null and is_instance_valid(_auto_gear):
		var c := COLOR_AUTO_ON.lightened(0.25) if is_on else Color.WHITE
		for k in ["font_color", "font_hover_color", "font_pressed_color"]:
			_auto_gear.add_theme_color_override(k, c)

func _process(delta: float) -> void:

	if _player == null or not is_instance_valid(_player) or GameManager.local_profile == null:

		return

	## Đang ngắm: mũi tên chỉ hướng + đánh liên tục theo hướng đó (hồi chiêu của skill vẫn áp dụng).

	var main_jump := _main_button.skill != null and _main_button.skill.is_jump

	if _aiming and _aim_dir != Vector2.ZERO and not editing_hotbar and not main_jump:

		_player.set_aim(_aim_dir, _aim_fraction)

		if _player.skill_controller.try_cast_main(_player, _player.make_aim_target(_main_button.skill)):

			_player.play_cast()

	## Giữ đè nút chính (không kéo ngắm): đánh liên tục theo hồi chiêu của skill.
	elif _main_held and not editing_hotbar and _main_button.visible and not main_jump:

		_main_hold_time += delta

		if _main_hold_time >= HOLD_REPEAT_DELAY:

			_main_hold_casted = true

			if _player.has_method("use_main_skill"):

				_player.use_main_skill()

	## Chuột phải giữ trên bản đồ (PC/Web): thi triển skill nút chính về phía con trỏ, gần/xa theo vị trí chuột (tối đa tầm skill).
	## Bản web: skill chuột phải (ô P) là hào quang -> hào quang đã bật khi chọn, bấm phải không ra chiêu (KPlayer::ProcessMouse
	## gốc: IsAura -> return).
	elif _player.right_cast_held:
		var right_sk: SkillDefinition = WebMouseSkills.right_skill(_player.skill_controller) if web_mode else _main_button.skill
		if web_mode and right_sk != null and right_sk.is_aura:
			_player.right_cast_held = false
		elif not editing_hotbar and right_sk != null and right_sk.is_jump:
			_player.right_cast_held = false   ## mỗi lần bấm phải bay 1 lần về phía con trỏ
			if not _player.is_dead():
				_player.start_jump(_player.JUMP_DEFAULT_FRAMES, World3DView.mouse_world(_player))
		elif not editing_hotbar and right_sk != null:
			## Ngắm + đánh ÍT NHẤT 1 lần kể cả khi nhấp nhanh (nhấn và nhả trong cùng khung hình) — cờ chỉ tắt ở đây, Player không tự tắt.
			if not _player.is_dead():
				_right_aiming = true
				var aim: Array = _player.aim_toward(World3DView.mouse_world(_player), right_sk)
				_player.set_aim(aim[0], aim[1], false)   ## chuột phải: không hiện mũi tên xanh
				if aim[0] != Vector2.ZERO and _player.skill_controller.try_cast_main(_player, _player.make_aim_target(right_sk)):
					_player.play_cast()
			if not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or _player.is_dead():
				_player.right_cast_held = false
				_stop_aim()
		else:
			_player.right_cast_held = false

	elif _right_aiming:

		_stop_aim()

	var controller: SectSkillController = _player.skill_controller

	## Đổi vũ khí (cận chiến <-> phi tiêu/phi đao/tụ tiễn) khi nút chính đang đánh thường: đổi icon bàn tay <-> phi đao.

	var weapon_class := Equipment.get_weapon_class(GameManager.local_profile.equipment)

	if weapon_class != _last_weapon_class:

		_last_weapon_class = weapon_class

		refresh_sub_skills()

	## Hào quang đang bật: nút sáng vàng.

	for b in [_main_button] + _sub_buttons:

		(b as Control).modulate = AURA_ON_TINT if controller.is_aura_active(b.skill) else Color.WHITE

	## Ô liên tục: hiện hồi chiêu; mờ đi khi đang tạm dừng.

	for i in _loop_buttons.size():

		var loop_button := _loop_buttons[i]

		if loop_button.skill != null:

			loop_button.refresh(controller.get_cooldown_ratio(loop_button.skill.id), true)

		loop_button.modulate = Color.WHITE if controller.loop_enabled[i] or loop_button.skill == null \

				else Color(1, 1, 1, 0.4)

	if _main_button.skill:

		_main_button.refresh(controller.get_cooldown_ratio(_main_button.skill.id), true)

	for button in _sub_buttons:

		if button.skill == null:

			button.refresh(0.0, true)

			continue

		var profile: PlayerProfile = GameManager.local_profile

		if profile == null and _player != null and "profile" in _player:

			profile = _player.get("profile") as PlayerProfile

		var learned := SectSkillController.DEBUG_UNLOCK_ALL_SKILLS or SectRegistry.is_common(button.skill) or (profile != null and profile.get_skill_level(button.skill.id) > 0)

		button.refresh(controller.get_cooldown_ratio(button.skill.id), learned)

	## Đồng bộ hiển thị nút Auto với is_auto_mode — cần refresh mỗi frame vì phím tắt "toggle_auto"

	## (Shift) đổi cờ này TRỰC TIẾP trong player.gd, không đi qua _on_auto_pressed() ở trên.

	if _auto_button.button_pressed != _player.is_auto_mode:

		_refresh_auto_button_style()

	## Nút ngựa: mờ đi khi chưa có ngựa. Nút đi theo sáng lên khi đang theo.

	var has_horse: bool = _player.can_toggle_ride()

	## Toggle: sáng = đang cưỡi. Đồng bộ lại mỗi frame vì bấm lúc đang chờ đổi ngựa không đổi được trạng thái.

	_horse_button.set_pressed_no_signal(_player.is_riding())

	_horse_button.modulate = Color.WHITE if has_horse else Color(1, 1, 1, 0.45)

	## Ngồi/nhảy không dùng được khi cưỡi ngựa -> mờ đi; nút ngồi sáng khi đang ngồi.

	_sit_button.set_pressed_no_signal(_player.is_sitting())

	_sit_button.modulate = Color(1, 1, 1, 0.45) if _player.is_riding() else Color.WHITE

	_jump_button.modulate = Color(1, 1, 1, 0.45) if _player.is_riding() else Color.WHITE

## ---- Ngắm hướng bằng nút chính ----

func _on_main_button_down() -> void:

	if editing_hotbar or _player == null:

		return

	_main_held = true

	_main_hold_time = 0.0

	_main_hold_casted = false

func _on_main_button_up() -> void:

	if _main_hold_casted:

		_suppress_main_press = true

	_main_held = false

	_main_hold_time = 0.0

func _on_main_gui_input(event: InputEvent) -> void:

	if editing_hotbar or _player == null:

		return

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:

		if event.pressed:

			_aiming = false

			_aim_press_pos = event.global_position

		else:

			if _aiming or _main_hold_casted:

				_suppress_main_press = true   ## đã ngắm / đã đánh liên tục khi đè: lúc thả không bắn thêm 1 phát

			_main_held = false

			_main_hold_time = 0.0

			_stop_aim()

	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:

		var v: Vector2 = event.global_position - _aim_press_pos

		if v.length() >= AIM_DEAD_ZONE:

			_aiming = true

			_aim_dir = v.normalized()

			_aim_fraction = clampf(v.length() / AIM_MAX_DRAG, 0.0, 1.0)

func _stop_aim() -> void:

	_aiming = false

	_right_aiming = false

	_aim_fraction = 1.0

	_aim_dir = Vector2.ZERO

	if _player != null and is_instance_valid(_player) and _player.has_method("set_aim"):

		_player.set_aim(Vector2.ZERO)

func _on_main_pressed() -> void:

	if editing_hotbar:

		return

	if _suppress_main_press:

		_suppress_main_press = false

		return

	if _player != null and _player.has_method("use_main_skill"):

		_player.use_main_skill()

	elif _player != null:

		var target: Node2D = _player.get_cast_target(_main_button.skill)

		if _player.skill_controller.try_cast_main(_player, target):

			_player.play_cast()

func _on_sub_pressed(index: int) -> void:

	if editing_hotbar:

		return

	var target: Node2D = _player.get_cast_target(_sub_buttons[index].skill)

	if _player.skill_controller.try_cast_skill(_page_start() + index, _player, target):

		_player.play_cast()

## Nút tiện ích kiểu ô TRÒN viền trắng như nút skill (SkillButton): Nhảy, Ngựa. Icon = khung đầu của assets/ui/toolbar/<sheet>.png,

## cách viền `inset`; `mask` = cắt icon vuông thành tròn (cùng shader với icon skill). Nút bật/tắt (Ngựa: đang cưỡi) lúc bật giữ

## nền tối như ô skill, chỉ đổi viền sang vàng. Vị trí / cỡ mặc định đặt trong SkillBarUI.tscn.

func _style_slot_button(button: Button, sheet_name: String, mask: bool, inset: float) -> void:

	var diameter := button.custom_minimum_size.x if button.custom_minimum_size.x > 0.0 else button.size.x

	SkillButton.apply_round_style(button, diameter)

	if button.toggle_mode:

		var on := SkillButton.make_round_style(diameter, SkillButton.SLOT_BG, Color(1.0, 0.82, 0.30), 3)

		button.add_theme_stylebox_override("pressed", on)

		button.add_theme_stylebox_override("hover_pressed", on)

	var frames := SideMenu._frames(sheet_name)

	if frames.is_empty():

		return   ## thiếu ảnh -> giữ chữ trong scene

	button.text = ""

	var icon := TextureRect.new()

	icon.name = "Icon"

	icon.texture = frames[0]

	if mask:

		icon.material = SkillButton.make_icon_fit_material(true)

	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE

	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED

	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE

	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	for side in [SIDE_LEFT, SIDE_TOP]:

		icon.set_offset(side, inset)

	for side in [SIDE_RIGHT, SIDE_BOTTOM]:

		icon.set_offset(side, -inset)

	button.add_child(icon)

## Nút tròn kiểu VLTK: ảnh gốc trong assets/ui/toolbar (tools: spr_to_png từ Spr/Ui3/UiToolsControlBar), các frame ghép ngang —

## `normal_frame` lúc thường, `active_frame` lúc rê chuột/đang bật. Bỏ chữ; vị trí / cỡ nút đặt trong SkillBarUI.tscn.

func _style_round_button(button: Button, sheet_name: String, normal_frame: int, active_frame: int) -> void:

	var sheet: Texture2D = load("res://assets/ui/toolbar/%s.png" % sheet_name)

	if sheet == null:

		return

	var frames := maxi(1, sheet.get_width() / sheet.get_height())  ## các frame đều vuông, ghép ngang

	var frame_w := sheet.get_width() / frames

	var make := func(frame: int) -> StyleBoxTexture:

		var box := StyleBoxTexture.new()

		var atlas := AtlasTexture.new()

		atlas.atlas = sheet

		atlas.region = Rect2(minf(frame, frames - 1) * frame_w, 0, frame_w, sheet.get_height())

		box.texture = atlas

		return box

	button.text = ""

	button.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

	button.add_theme_stylebox_override("normal", make.call(normal_frame))

	button.add_theme_stylebox_override("hover", make.call(active_frame if button.toggle_mode == false else normal_frame))

	button.add_theme_stylebox_override("pressed", make.call(active_frame))

	button.add_theme_stylebox_override("hover_pressed", make.call(active_frame))

	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
