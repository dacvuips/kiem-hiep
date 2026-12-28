extends DraggableWindow
class_name SocialWindow

const TouchScrollHelperScript = preload("res://ui/common/touch_scroll_helper.gd")
## Cửa sổ xã hội theo ảnh mẫu: khung tối bo góc viền mảnh, tiêu đề vàng + phụ đề xám ở giữa, nút ✕ góc phải, kéo được bằng chỗ trống.
## Nội dung đặt vào `body` (VBoxContainer). Đóng: phát `close_requested` (người gọi tự queue_free khung / CanvasLayer cha).

## Màn DỌC: bề ngang tối đa của 1 khung (khung 720 trừ lề) + phần cao dùng được. Khung dựng cho màn ngang (900-1300 rộng) đọc
## các số này lúc dựng để xếp lại nội dung thay vì bị PortraitPopupFit thu nhỏ cả khung (chữ bé không đọc được).
const PORTRAIT_W := 700.0
const PORTRAIT_H := 1180.0

static func portrait_on() -> bool:
	return GameSettings.portrait()

## Bề ngang khung: giữ nguyên ở màn ngang, màn dọc thì không quá PORTRAIT_W.
static func pw(w: float) -> float:
	return minf(w, PORTRAIT_W) if GameSettings.portrait() else w

var subtitle_label: Label
var header_panel: Panel
var title_label: Label
var is_full_width: bool = false
var docked_width: float = 0.0
var _window_title_key: String = ""
var _window_subtitle_key: String = ""

func _init(window_title: String = "", sub: String = "", min_width := 420.0) -> void:
	super._init(window_title, true)             ## frameless: không vẽ thanh tiêu đề mặc định, ta tự vẽ
	custom_minimum_size.x = min_width
	remove_theme_stylebox_override("panel")
	GameUi.style(self, GameUi.WINDOW)

	var root: VBoxContainer = get_child(0) as VBoxContainer
	if root:
		root.add_theme_constant_override("separation", 0)
		header_panel = Panel.new()
		header_panel.custom_minimum_size.y = GameUi.TITLE_BAR_HEIGHT
		header_panel.theme_type_variation = GameUi.TITLE_BAR
		header_panel.mouse_filter = Control.MOUSE_FILTER_STOP
		header_panel.mouse_default_cursor_shape = Control.CURSOR_MOVE
		header_panel.gui_input.connect(_on_header_input)
		root.add_child(header_panel)
		root.move_child(header_panel, 0)

		title_label = GameUi.title(window_title)
		_window_title_key = window_title
		title_label.add_theme_font_size_override("font_size", 15)
		var btn_x := GameUi.close_button()
		btn_x.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn_x.pressed.connect(func() -> void: close_requested.emit())
		close_button = btn_x
		## Biển đá tiêu đề nằm giữa + nút ✕ bên phải (GameUi.title_row).
		var h_box := GameUi.title_row(title_label, btn_x)
		h_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		header_panel.add_child(h_box)

		if get_child_count() > 1:
			var overlay: Control = get_child(1) as Control
			if overlay:
				overlay.visible = false

		root.remove_child(body)
		var body_margin := MarginContainer.new()
		body_margin.name = "BodyMargin"
		body_margin.add_theme_constant_override("margin_left", 4)
		body_margin.add_theme_constant_override("margin_top", 4)
		body_margin.add_theme_constant_override("margin_right", 4)
		body_margin.add_theme_constant_override("margin_bottom", 4)
		body_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		body_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		body.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body_margin.add_child(body)
		root.add_child(body_margin)

	body.add_theme_constant_override("separation", 6)
	_window_subtitle_key = sub
	subtitle_label = SocialUi.subtitle(sub)
	subtitle_label.visible = sub != ""
	body.add_child(subtitle_label)

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		if title_label and not _window_title_key.is_empty():
			title_label.text = TranslationServer.translate(_window_title_key)
		if subtitle_label and not _window_subtitle_key.is_empty():
			subtitle_label.text = TranslationServer.translate(_window_subtitle_key)

var docked_pos: Vector2 = Vector2(18, 68)

func set_draggable(can_drag: bool) -> void:
	super.set_draggable(can_drag)
	if header_panel:
		header_panel.mouse_default_cursor_shape = Control.CURSOR_MOVE if draggable else Control.CURSOR_ARROW

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		bring_to_front()
	elif event is InputEventScreenTouch and event.pressed:
		bring_to_front()

func setup_touch_scroll() -> void:
	var scrolls: Array[ScrollContainer] = []
	_collect_scrolls(self, scrolls)
	if scrolls.size() == 1:
		TouchScrollHelperScript.attach(scrolls[0], self)
	else:
		for s in scrolls:
			var parent_control := s.get_parent() as Control
			if parent_control != null and parent_control.get_parent() is Control and not (parent_control.get_parent() is DraggableWindow):
				parent_control = parent_control.get_parent() as Control
			TouchScrollHelperScript.attach(s, parent_control if parent_control != null else s)

func _collect_scrolls(node: Node, out: Array[ScrollContainer]) -> void:
	if node is ScrollContainer:
		out.append(node)
	for c in node.get_children():
		if not (c is DraggableWindow and c != self):
			_collect_scrolls(c, out)

func _enter_tree() -> void:
	if is_docked:
		set_draggable(false)

func _ready() -> void:
	if is_docked:
		set_draggable(false)
	setup_touch_scroll.call_deferred()
	if is_docked:
		var target_width: float = docked_width if docked_width > 0.0 else (1000.0 if is_full_width else 500.0)
		position = docked_pos
		size = Vector2(target_width, 585)
		custom_minimum_size = Vector2(target_width, 585)
		clip_contents = true
		if close_button:
			close_button.visible = false
		set_deferred("size", Vector2(target_width, 585))
		set_deferred("position", docked_pos)
		return
	super._ready()

func _unhandled_input(event: InputEvent) -> void:
	if not is_docked and event.is_action_pressed("ui_cancel"):
		close_requested.emit()
		if get_viewport():
			get_viewport().set_input_as_handled()

func set_docked(docked: bool, full_width: bool = false, custom_width: float = 0.0, custom_pos: Vector2 = Vector2(-1, -1)) -> void:
	is_docked = docked
	queue_redraw()
	set_draggable(not is_docked)
	is_full_width = full_width
	if custom_width > 0.0:
		docked_width = custom_width
	if custom_pos != Vector2(-1, -1):
		docked_pos = custom_pos
	else:
		docked_pos = Vector2(18, 68)
	if is_docked:
		var target_width: float = docked_width if docked_width > 0.0 else (1000.0 if is_full_width else 500.0)
		custom_minimum_size = Vector2(target_width, 585)
		size = Vector2(target_width, 585)
		position = docked_pos
		clip_contents = true
		if header_panel:
			header_panel.mouse_default_cursor_shape = Control.CURSOR_ARROW
		if close_button:
			close_button.visible = false
		set_deferred("size", Vector2(target_width, 585))
		set_deferred("position", docked_pos)

func _on_header_input(event: InputEvent) -> void:
	if is_docked:
		return
	_on_bar_input(event)

func set_title(text: String) -> void:
	title = text
	if title_label:
		title_label.text = text

func set_subtitle(text: String) -> void:
	subtitle_label.text = text
	subtitle_label.visible = text != ""

## Hàng nút "đá" xếp đều ở đáy khung — trả về HBox để người gọi add_child từng nút.
func add_button_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	body.add_child(row)
	return row

## Đưa cửa sổ lên màn hình: bọc trong CanvasLayer (DraggableWindow đổi `layer` để nổi lên trên) gắn vào `host`. Mỗi loại cửa sổ (`kind`)
## chỉ mở 1 cái — mở lại thì đưa cái đang mở lên trên và trả về nó.
var kind: StringName = &""

func get_host() -> Node:
	var tree := get_tree() if is_inside_tree() else Engine.get_main_loop() as SceneTree
	return tree.current_scene if tree != null else null

const MAJOR_HUBS: Array[StringName] = [&"pk", &"map_select", &"ranking", &"events", &"guild", &"storage", &"ky_tran_cac", &"settings", &"sect_choice", &"tien_trang", &"compound", &"pubg"]

static func present(host: Node, win: SocialWindow, window_kind: StringName = &"", with_backdrop: bool = false) -> SocialWindow:
	var tree := host.get_tree() if host != null and host.is_inside_tree() else Engine.get_main_loop() as SceneTree
	if window_kind != &"" and tree != null:
		for w in tree.get_nodes_in_group("social_windows"):
			if w is SocialWindow and w.kind == window_kind and is_instance_valid(w):
				(w as SocialWindow).bring_to_front()
				if w.has_method("on_presented"):
					w.call("on_presented")
				win.queue_free()
				return w
		if window_kind in MAJOR_HUBS:
			for w in tree.get_nodes_in_group("social_windows"):
				if w is SocialWindow and is_instance_valid(w) and w != win and not w.is_docked and w.kind in MAJOR_HUBS:
					w.close_requested.emit()
	win.kind = window_kind
	win.add_to_group("social_windows")
	var layer := CanvasLayer.new()
	layer.layer = DraggableWindow.WINDOW_LAYER + 1
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	if with_backdrop:
		var backdrop := ColorRect.new()
		backdrop.color = GameUi.DIM
		backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
		backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
		backdrop.gui_input.connect(func(e: InputEvent) -> void:
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
				win.close_requested.emit()
		)
		layer.add_child(backdrop)
	layer.add_child(win)
	if host != null and is_instance_valid(host):
		host.add_child(layer)
	elif tree != null and tree.current_scene != null:
		tree.current_scene.add_child(layer)
	win.close_requested.connect(func() -> void: layer.queue_free())
	return win

## Hộp nhập 1 dòng chữ (đặt giá, nhập số tiền, mật khẩu...). on_ok(text) được gọi khi bấm Đồng ý.
## Nếu max_value > 0 thì chỉ cho phép nhập số và tự động khống chế tối đa bằng max_value.
static func prompt(host: Node, window_title: String, hint: String, on_ok: Callable, default_text := "", secret := false, max_value: int = -1) -> void:
	var win := SocialWindow.new(window_title, "", 340.0)
	var edit := SocialUi.line_edit(hint, secret)
	if max_value > 0:
		edit.max_length = str(max_value).length()
		edit.text_changed.connect(func(t: String) -> void:
			var filtered := "".join(Array(t.split("")).filter(func(ch: String) -> bool: return ch.is_valid_int()))
			if filtered != t:
				edit.text = filtered
				edit.caret_column = edit.text.length()
			if filtered.is_valid_int() and int(filtered) > max_value:
				edit.text = str(max_value)
				edit.caret_column = edit.text.length()
		)
	edit.text = default_text
	win.body.add_child(edit)
	var row := win.add_button_row()
	var ok := SocialUi.stone_button(TranslationServer.translate("Đồng ý"))
	ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var cancel := SocialUi.stone_button(TranslationServer.translate("Huỷ"))
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(ok)
	row.add_child(cancel)
	var layer := present(host, win, &"")
	var submit := func() -> void:
		var text := edit.text
		win.close_requested.emit()
		on_ok.call(text)
	ok.pressed.connect(submit)
	edit.text_submitted.connect(func(_t: String) -> void: submit.call())
	cancel.pressed.connect(func() -> void: win.close_requested.emit())
	edit.call_deferred("grab_focus")

## Như prompt() nhưng kiểm trước khi đóng: check(text) (có thể await) trả "" = hợp lệ -> đóng hộp và gọi on_ok(text);
## trả lý do -> hiện chữ đỏ ngay trong hộp, giữ hộp mở để nhập lại (VD sai mật khẩu phòng).
static func prompt_checked(host: Node, window_title: String, hint: String, check: Callable, on_ok: Callable, secret := false) -> void:
	var win := SocialWindow.new(window_title, "", 340.0)
	var edit := SocialUi.line_edit(hint, secret)
	win.body.add_child(edit)
	var err := SocialUi.label("", SocialUi.LABEL_RED, 13)
	err.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	err.visible = false
	win.body.add_child(err)
	var row := win.add_button_row()
	var ok := SocialUi.stone_button(TranslationServer.translate("Đồng ý"))
	ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var cancel := SocialUi.stone_button(TranslationServer.translate("Huỷ"))
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(ok)
	row.add_child(cancel)
	present(host, win, &"")
	var submit := func() -> void:
		if ok.disabled:
			return
		var text := edit.text
		ok.disabled = true
		err.visible = true
		err.text = TranslationServer.translate("Đang kiểm tra…")
		var reason: String = str(await check.call(text))
		if not is_instance_valid(win) or not win.is_inside_tree():
			return
		ok.disabled = false
		if reason != "":
			err.text = reason
			edit.select_all()
			edit.grab_focus()
			return
		win.close_requested.emit()
		on_ok.call(text)
	ok.pressed.connect(submit)
	edit.text_submitted.connect(func(_t: String) -> void: submit.call())
	cancel.pressed.connect(func() -> void: win.close_requested.emit())
	edit.call_deferred("grab_focus")

## Hộp hỏi Có/Không.
static func confirm(host: Node, window_title: String, question: String, on_yes: Callable) -> void:
	ask_yes_no(host, window_title, question, func(yes: bool) -> void:
		if yes:
			on_yes.call(), "Đồng ý", "Huỷ")

## Hộp hỏi 2 lựa chọn (lời mời giao dịch / tổ đội / bang...): on_answer(true|false) gọi đúng 1 lần — bấm ✕ cũng tính là "không".
static func ask_yes_no(host: Node, window_title: String, question: String, on_answer: Callable, yes_text := "Đồng ý", no_text := "Từ chối") -> SocialWindow:
	var win := SocialWindow.new(window_title, "", 360.0)
	var l := SocialUi.label(question, SocialUi.TEXT, 14, HORIZONTAL_ALIGNMENT_CENTER)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	win.body.add_child(l)
	var row := win.add_button_row()
	var yes := SocialUi.stone_button(TranslationServer.translate(yes_text))
	yes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var no := SocialUi.stone_button(TranslationServer.translate(no_text))
	no.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(yes)
	row.add_child(no)
	present(host, win, &"")
	var answered := [false]
	var answer := func(v: bool) -> void:
		if answered[0]:
			return
		answered[0] = true
		win.close_requested.emit()
		on_answer.call(v)
	yes.pressed.connect(answer.bind(true))
	no.pressed.connect(answer.bind(false))
	win.close_requested.connect(func() -> void: answer.call(false))
	return win

## Hộp thông báo 1 nút Đồng ý.
static func info(host: Node, window_title: String, message: String, on_ok: Callable = Callable()) -> SocialWindow:
	var win := SocialWindow.new(window_title, "", 380.0)
	var l := SocialUi.label(message, SocialUi.TEXT, 14, HORIZONTAL_ALIGNMENT_CENTER)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	win.body.add_child(l)
	var row := win.add_button_row()
	var ok := SocialUi.stone_button(TranslationServer.translate("Đồng ý"))
	ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(ok)
	present(host, win, &"")
	ok.pressed.connect(func() -> void:
		win.close_requested.emit()
		if on_ok.is_valid():
			on_ok.call()
	)
	return win
