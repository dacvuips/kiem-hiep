extends VBoxContainer
class_name AuctionPanel
## TAB ĐẤU GIÁ trong Chợ (ngay sau Giao Thương) — CHỈ ONLINE, thao tác chỉ từ Hub nhân vật. Luật: AuctionBook (server quyết định).
## 4 tab con: Sàn Đấu Giá · Tôi Đang Trả · Tôi Rao Bán · Hòm Nhận.
## Nút nào bị khoá đều có lý do; bấm xong nút thành "Đang xử lý…" tới khi server trả lời (8 giây không thấy -> mở lại, bấm lại
## gửi CÙNG req_id nên server không làm 2 lần). Server luôn kiểm tra lại mọi điều kiện.

enum Sub { FLOOR, BIDDING, SELLING, INBOX }

const TouchScrollHelperScript = preload("res://ui/common/touch_scroll_helper.gd")

const PREFS_PATH := "user://auction_prefs.cfg"
const REPLY_TIMEOUT := 8.0
const SORT_NAMES := [["soon", "Sắp hết giờ"], ["new", "Mới rao"], ["low", "Giá thấp"], ["high", "Giá cao"], ["bids", "Nhiều lượt"]]

var _profile: PlayerProfile
var _say: Callable          ## (text, good)
var _sub: int = Sub.FLOOR
var _sub_buttons: Array[Button] = []
var _pages: Array[Control] = []
var _offline_note: Label
## Sàn
var _f_cat: OptionButton
var _f_series: OptionButton
var _f_cur: OptionButton
var _f_sort: OptionButton
var _f_name: LineEdit
var _q_buyout: CheckBox
var _q_soon: CheckBox
var _q_nobid: CheckBox
var _floor_box: VBoxContainer
var _page := 0
var _pages_n := 1
var _pager: Label
var _prev: Button
var _next: Button
## Của tôi
var _bidding_box: VBoxContainer
var _selling_box: VBoxContainer
var _selling_head: Label
var _inbox_box: VBoxContainer
var _inbox_head: Label
var _claim_all: Button
var _auto_claim: CheckBox
var _bag_view: ItemRoomView
var _bag_tabs: Array[Button] = []
var _mine: Dictionary = {}
var _hub := true
## Đồng hồ: giờ server = giờ máy + _offset (server gửi "now" mỗi lần trả lời)
var _offset := 0
var _timers: Array = []     ## [[Label, until]]
var _tick_acc := 0.0
## Thao tác đang chờ server
var _busy := false
var _busy_since := 0.0
var _busy_btn: Button
var _busy_text := ""
var _last_key := ""
var _last_req := ""
var _quiet := false         ## thao tác tự động (Tự nhận): lỗi không hiện banner
var _hint_label: Label
var _hint_uid := ""
var _prefs := ConfigFile.new()

func _init(profile: PlayerProfile, say: Callable) -> void:
	_profile = profile
	_say = say
	add_theme_constant_override("separation", 8)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_prefs.load(PREFS_PATH)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	add_child(tabs)
	for t in [["Sàn Đấu Giá", Sub.FLOOR], ["Tôi Đang Trả", Sub.BIDDING], ["Tôi Rao Bán", Sub.SELLING], ["Hòm Nhận", Sub.INBOX]]:
		var b := GameUi.button(tr(str(t[0])), GameUi.TAB)
		b.custom_minimum_size = Vector2(0, 30)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(show_sub.bind(int(t[1])))
		tabs.add_child(b)
		_sub_buttons.append(b)
	_offline_note = SocialUi.label(tr("Đấu Giá chỉ có khi chơi Online."), SocialUi.MUTED, 14)
	add_child(_offline_note)
	_pages = [_build_floor(), _build_bidding(), _build_selling(), _build_inbox()]
	for p in _pages:
		add_child(p)
	NetClient.auction_received.connect(_on_msg)

func _exit_tree() -> void:
	if NetClient.auction_received.is_connected(_on_msg):
		NetClient.auction_received.disconnect(_on_msg)

func _host() -> Node:
	var tree := get_tree() if is_inside_tree() else Engine.get_main_loop() as SceneTree
	return tree.current_scene if tree != null else null

static func online() -> bool:
	return NetWorldSync.is_online_mode() and NetClient.is_in_world()

## Mở tab Đấu Giá (MarketWindow gọi khi chọn tab).
func refresh() -> void:
	show_sub(_sub)

func show_sub(s: int) -> void:
	_sub = s
	var on := online()
	_offline_note.visible = not on
	if not on:
		_offline_note.text = tr("Đấu Giá chỉ có khi chơi Online.") if not NetWorldSync.is_online_mode() \
			else tr("Chưa kết nối tới máy chủ game (hoặc đang kết nối lại)...")
	for i in _pages.size():
		_pages[i].visible = on and i == s
		GameUi.set_active(_sub_buttons[i], i == s)
		_sub_buttons[i].disabled = not on
	if not on:
		return
	if s == Sub.FLOOR:
		_load(0)
	else:
		NetClient.send_auction("mine")
	if s == Sub.SELLING:
		_refresh_bag()

func _process(dt: float) -> void:
	if _busy and Time.get_ticks_msec() / 1000.0 - _busy_since > REPLY_TIMEOUT:
		_end_busy()
		_say.call(tr("Mạng chậm, chưa thấy máy chủ trả lời — hãy thử lại (bấm lại không bị làm 2 lần)."), false)
	_tick_acc += dt
	if _tick_acc < 1.0:
		return
	_tick_acc = 0.0
	var t := _server_now()
	for pair in _timers:
		var l: Label = pair[0]
		if is_instance_valid(l):
			var left := int(pair[1]) - t
			l.text = _left_text(left)
			## còn < 5 phút: chữ đỏ nhấp nháy
			l.modulate = Color.WHITE if left >= AuctionBook.EXT_WINDOW else (SocialUi.LABEL_RED if t % 2 == 0 else Color(1, 0.6, 0.5))

func _server_now() -> int:
	return int(Time.get_unix_time_from_system()) + _offset

static func _left_text(left: int) -> String:
	if left <= 0:
		return "Đang chốt phiên…"
	@warning_ignore("integer_division")
	return "Còn %02d:%02d:%02d" % [left / 3600, (left / 60) % 60, left % 60]

static func _price(v: int, cur: int) -> String:
	return AuctionBook.price_text(v, cur)

## Số đầy đủ để người chơi không nhầm vạn / lượng: "8.200.000 lượng".
static func _full(v: int, cur: int) -> String:
	var s := str(v)
	var out := ""
	while s.length() > 3:
		out = "." + s.right(3) + out
		s = s.left(s.length() - 3)
	return s + out + " " + AuctionBook.cur_name(cur)

# ================================================================ gửi / nhận

## Thao tác đổi tiền / đồ: khoá nút bấm, nhớ req_id (bấm lại sau khi mạng chậm -> cùng req_id).
func _send_mut(op: String, args: Dictionary, btn: Button = null, quiet := false) -> void:
	_quiet = quiet
	if _busy:
		_say.call(tr("Đang xử lý thao tác trước, xin chờ giây lát..."), false)
		return
	if not online():
		_say.call(tr("Chưa kết nối tới máy chủ game."), false)
		return
	var key := op + JSON.stringify(args)
	var req := _last_req if key == _last_key else ""
	_last_req = NetClient.send_auction(op, args, req)
	_last_key = key
	_busy = true
	_busy_since = Time.get_ticks_msec() / 1000.0
	_busy_btn = btn
	if btn != null and is_instance_valid(btn):
		_busy_text = btn.text
		btn.disabled = true
		btn.text = tr("Đang xử lý…")

func _end_busy() -> void:
	_busy = false
	if _busy_btn != null and is_instance_valid(_busy_btn):
		_busy_btn.disabled = false
		_busy_btn.text = _busy_text
	_busy_btn = null

func _on_msg(d: Dictionary) -> void:
	if d.has("now"):
		_offset = int(d["now"]) - int(Time.get_unix_time_from_system())
	match str(d.get("op", "")):
		"list":
			_page = int(d.get("page", 0))
			_pages_n = maxi(1, int(d.get("pages", 1)))
			_fill_floor(d.get("items", []), int(d.get("total", 0)))
		"mine":
			_mine = d
			_hub = bool(d.get("hub", true))
			_fill_mine()
		"hint":
			_show_hint(d)
		"done":
			## Lệnh chỉ đọc bị server bản cũ chặn "quá nhanh" (gửi ngay sau thao tác trước): lặng lẽ hỏi lại, không báo lỗi,
			## không đụng trạng thái thao tác đang chạy.
			if str(d.get("act", "")) in ["list", "mine", "hint"] and not bool(d.get("ok", false)):
				if str(d.get("msg", "")).contains("quá nhanh"):
					_refresh_later(0.3)
				return
			if str(d.get("req_id", "")) == _last_req or str(d.get("req_id", "")) == "":
				_end_busy()
				if bool(d.get("ok", false)):
					_last_key = ""
					_last_req = ""
			if not (_quiet and not bool(d.get("ok", false))):
				_say.call(str(d.get("msg", "")), bool(d.get("ok", false)))
			_quiet = false
			if d.has("inbox"):
				_set_badge(int(d["inbox"]))
			if bool(d.get("ok", false)):
				_refresh_later(0.25)
		"event":
			if d.has("inbox"):
				_set_badge(int(d["inbox"]))
			if is_visible_in_tree():
				if _sub != Sub.FLOOR:
					NetClient.send_auction("mine")
				else:
					_load(_page)
			_maybe_auto_claim(str(d.get("kind", "")))

## Tải lại danh sách sau `delay` giây: server (bản đang chạy trên VPS) chặn lệnh cách thao tác trước < 0,15s,
## gửi ngay sau "done" thì bị từ chối -> rao / trả giá xong không thấy phiên mới.
func _refresh_later(delay: float) -> void:
	if not is_inside_tree():
		return   ## bảng đang đóng: mở lại tab sẽ tự refresh()
	get_tree().create_timer(delay).timeout.connect(func() -> void:
		if is_inside_tree():
			refresh())

func _set_badge(n: int) -> void:
	_sub_buttons[Sub.INBOX].text = tr("Hòm Nhận") + (" ●%d" % n if n > 0 else "")

# ================================================================ Sàn Đấu Giá

func _build_floor() -> Control:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 6)
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 4)
	page.add_child(row1)
	_f_cat = _option(row1, MarketBook.CATEGORIES.map(func(c: Array) -> String: return tr(str(c[1]))), "Loại")
	_f_series = _option(row1, [tr("Toàn bộ")] + MarketWindow.ELEMENT_NAMES.map(func(e: String) -> String: return tr(e)), "Hệ")
	_f_cur = _option(row1, [tr("Toàn bộ"), tr("Ngân Lượng"), "KNB"], "Tiền")
	_f_sort = _option(row1, SORT_NAMES.map(func(s: Array) -> String: return tr(str(s[1]))), "")
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 6)
	page.add_child(row2)
	_f_name = SocialUi.line_edit("Tên vật phẩm")
	_f_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_f_name.text_submitted.connect(func(_t: String) -> void: _load(0))
	row2.add_child(_f_name)
	var find := SocialUi.stone_button(tr("Tìm"), Vector2(76, 34))
	find.pressed.connect(func() -> void: _load(0))
	row2.add_child(find)
	var row3 := HBoxContainer.new()
	row3.add_theme_constant_override("separation", 12)
	page.add_child(row3)
	_q_buyout = _check(row3, "Có mua đứt")
	_q_soon = _check(row3, "Còn < 1 giờ")
	_q_nobid = _check(row3, "Chưa ai trả")
	_floor_box = _scroll_list(page, 260)
	var pager := HBoxContainer.new()
	pager.alignment = BoxContainer.ALIGNMENT_CENTER
	pager.add_theme_constant_override("separation", 12)
	_prev = SocialUi.small_button(tr("« Trước"))
	_prev.pressed.connect(func() -> void: _load(_page - 1))
	pager.add_child(_prev)
	_pager = SocialUi.label("", SocialUi.TEXT, 13, HORIZONTAL_ALIGNMENT_CENTER)
	_pager.custom_minimum_size.x = 200
	pager.add_child(_pager)
	_next = SocialUi.small_button(tr("Sau »"))
	_next.pressed.connect(func() -> void: _load(_page + 1))
	pager.add_child(_next)
	page.add_child(pager)
	return page

func _option(parent: Control, entries: Array, label: String) -> OptionButton:
	var o := OptionButton.new()
	o.focus_mode = Control.FOCUS_NONE
	o.custom_minimum_size = Vector2(0, 30)
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	o.clip_text = true
	for i in entries.size():
		o.add_item(tr(label) if i == 0 and label != "" else str(entries[i]), i)
	if label != "":
		o.get_popup().about_to_popup.connect(func() -> void: o.set_item_text(0, str(entries[0])))
		o.get_popup().popup_hide.connect(func() -> void: o.set_item_text(0, tr(label)))
	o.item_selected.connect(func(_i: int) -> void: _load(0))
	parent.add_child(o)
	return o

func _check(parent: Control, text: String) -> CheckBox:
	var c := CheckBox.new()
	c.text = tr(text)
	c.focus_mode = Control.FOCUS_NONE
	c.toggled.connect(func(_on: bool) -> void: _load(0))
	parent.add_child(c)
	return c

func _scroll_list(parent: Control, min_h: float) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, min_h)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	TouchScrollHelperScript.attach(scroll, parent)
	parent.add_child(scroll)
	return box

func _load(p: int) -> void:
	if not online():
		return
	NetClient.send_auction("list", {
		"filter": {"cat": str(MarketBook.CATEGORIES[maxi(0, _f_cat.selected)][0]), "series": _f_series.selected - 1,
			"cur": _f_cur.selected - 1, "name": _f_name.text.strip_edges()},
		"sort": str(SORT_NAMES[maxi(0, _f_sort.selected)][0]),
		"quick": {"buyout": _q_buyout.button_pressed, "soon": _q_soon.button_pressed, "nobid": _q_nobid.button_pressed},
		"page": maxi(0, p)})

func _fill_floor(list: Array, total: int) -> void:
	_clear(_floor_box)
	_pager.text = "%s %d / %d  ·  %d %s" % [tr("Trang"), _page + 1, _pages_n, total, tr("phiên")]
	_prev.disabled = _page <= 0
	_next.disabled = _page >= _pages_n - 1
	if list.is_empty():
		_floor_box.add_child(SocialUi.label(tr("Không có phiên đấu giá phù hợp."), SocialUi.MUTED, 14))
		return
	for a in list:
		var card := _card(a, "")
		if card != null:
			card.pressed.connect(_inspect.bind(a))
			_floor_box.add_child(card)

func _clear(box: Container) -> void:
	for c in box.get_children():
		c.queue_free()
	_timers = _timers.filter(func(p: Array) -> bool: return is_instance_valid(p[0]) and not box.is_ancestor_of(p[0]))

## Thẻ 1 phiên: ô ảnh + tên · giá hiện tại (hoặc khởi điểm) · mua đứt · lượt trả · đồng hồ. `status` = chữ trạng thái riêng (Đang dẫn...).
func _card(a: Dictionary, status: String) -> Button:
	var item := ItemInstance.from_dict(a.get("item", {})) if a.get("item") is Dictionary else null
	if item == null:
		return null
	var cur := int(a.get("cur", 0))
	var b := GameUi.button("", GameUi.BUTTON)
	b.custom_minimum_size = Vector2(0, 70)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 8
	h.offset_right = -10
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(h)
	h.add_child(_icon(item, 52))
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(v)
	var name_l := SocialUi.label(MarketWindow._short_name(item), Color.html(ItemText.name_color_of(item)), 15)
	name_l.clip_text = true
	name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(name_l)
	var top := int(a.get("top", 0))
	var line := ("%s %s" % [tr("Hiện tại"), _price(top, cur)]) if top > 0 else ("%s %s" % [tr("Khởi điểm"), _price(int(a.get("start", 0)), cur)])
	if int(a.get("buyout", 0)) > 0:
		line += "  ·  %s %s" % [tr("Mua đứt"), _price(int(a["buyout"]), cur)]
	var price_l := SocialUi.label(line, SocialUi.LABEL_BLUE if cur == AuctionBook.CUR_JADE else SocialUi.GOLD, 13)
	price_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	price_l.clip_text = true
	v.add_child(price_l)
	var who := "%d %s" % [int(a.get("n_bids", 0)), tr("lượt")]
	if str(a.get("top_name", "")) != "":
		who += " · %s: %s" % [tr("Dẫn"), str(a["top_name"])]
	who += " · %s: %s" % [tr("Người rao"), str(a.get("seller", "?"))]
	if int(a.get("ext", 0)) >= AuctionBook.EXT_MAX and str(a.get("state", "")) == AuctionBook.ON:
		who += " · " + tr("Hết gia hạn — kết thúc đúng giờ")
	var who_l := SocialUi.label(who, SocialUi.MUTED, 12)
	who_l.clip_text = true
	who_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(who_l)
	var right := VBoxContainer.new()
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(right)
	if status != "":
		var st := SocialUi.label(status, _status_color(status), 13, HORIZONTAL_ALIGNMENT_RIGHT)
		st.mouse_filter = Control.MOUSE_FILTER_IGNORE
		right.add_child(st)
	if str(a.get("state", "")) == AuctionBook.ON:
		var clock := SocialUi.label(_left_text(int(a.get("until", 0)) - _server_now()), SocialUi.TEXT, 12, HORIZONTAL_ALIGNMENT_RIGHT)
		clock.mouse_filter = Control.MOUSE_FILTER_IGNORE
		right.add_child(clock)
		_timers.append([clock, int(a.get("until", 0))])
	if _is_mine(a):
		var mine := SocialUi.label(tr("Của bạn"), SocialUi.LABEL_GREEN, 12, HORIZONTAL_ALIGNMENT_RIGHT)
		mine.mouse_filter = Control.MOUSE_FILTER_IGNORE
		right.add_child(mine)
	return b

static func _status_color(s: String) -> Color:
	if s.begins_with("Đang dẫn") or s.begins_with("Thắng") or s.begins_with("Đã bán"):
		return SocialUi.LABEL_GREEN
	if s.begins_with("Bị vượt"):
		return SocialUi.LABEL_RED
	return SocialUi.MUTED

func _icon(item: ItemInstance, size: float) -> Control:
	var box := GameUi.panel(GameUi.PANEL)
	box.custom_minimum_size = Vector2(size, size)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var icon := TextureRect.new()
	icon.texture = item.get_icon(true) if item else null
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(size - 14, size - 14)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(icon)
	RarityRing.attach(box, item)
	return box

func _is_mine(a: Dictionary) -> bool:
	return int(a.get("sid", 0)) == SaveManager.online_character_id

## Chi tiết phiên: chỉ số đồ (từ dữ liệu món thật) + giá / lượt trả + nút Trả Giá / Mua Đứt (hoặc lý do không trả được).
func _inspect(a: Dictionary) -> void:
	var item := ItemInstance.from_dict(a.get("item", {}))
	var cur := int(a.get("cur", 0))
	var top := int(a.get("top", 0))
	var head := "[center][color=#f5d061]%s: %s[/color]\n" % [tr("Giá hiện tại") if top > 0 else tr("Khởi điểm"),
		_price(top if top > 0 else int(a.get("start", 0)), cur)]
	if int(a.get("buyout", 0)) > 0:
		head += "[color=#9fd3ff]%s: %s[/color]\n" % [tr("Mua đứt"), _price(int(a["buyout"]), cur)]
	head += "[color=#9fa39f]%s: %s (ID %d) · %s · %d %s[/color]\n" % [tr("Người rao"), str(a.get("seller", "?")), int(a.get("sid", 0)),
		_left_text(int(a.get("until", 0)) - _server_now()), int(a.get("n_bids", 0)), tr("lượt trả")]
	var bids: Array = a.get("bids", [])
	for i in range(bids.size() - 1, maxi(-1, bids.size() - 6), -1):
		head += "[color=#c8c8c8]%s — %s[/color]\n" % [str(bids[i].get("name", "?")), _price(int(bids[i].get("amt", 0)), cur)]
	var reason := _bid_block_reason(a)
	if reason != "":
		head += "[color=#ff7b6b]%s[/color]\n" % reason
	head += "[/center]\n"
	var actions := []
	if reason == "":
		actions.append(["Trả Giá", func() -> void: _bid_dialog(a)])
		if int(a.get("buyout", 0)) > 0:
			actions.append(["Mua Đứt", func() -> void: _confirm_buyout(a)])
	if not _is_mine(a):
		var seller := str(a.get("seller", ""))
		actions.append(["Tán gẫu", func() -> void: ChatPanel.open(_host(), ChatServer.PRIVATE, seller)])
	var note := str(a.get("note", ""))
	var note_box := MarketWindow._note_box(tr("Lời người rao") + ": " + note) if note.strip_edges() != "" else null
	ItemDetailPopup.open(_host(), head + ItemText.build(item, _profile, -1, -1, false), actions, item, note_box)

## Lý do không trả giá được (giống server; server vẫn kiểm tra lại).
func _bid_block_reason(a: Dictionary) -> String:
	if not _hub:
		return tr("Hãy về Trang chính để giao dịch đấu giá.")
	if str(a.get("state", "")) != AuctionBook.ON or int(a.get("until", 0)) <= _server_now():
		return tr("Phiên đã kết thúc.")
	if _is_mine(a):
		return tr("Phiên của bạn.")
	if int(a.get("top_sid", 0)) == SaveManager.online_character_id:
		return tr("Bạn đang dẫn giá.")
	var cur := int(a.get("cur", 0))
	var need := mini(int(a.get("min_next", 0)), int(a.get("buyout", 0)) if int(a.get("buyout", 0)) > 0 else 1 << 40)
	if AuctionBook.money_of(_profile, cur) < need:
		return tr("Không đủ tiền trong túi (cần %s).") % _price(need, cur)
	if SecurityLock.is_locked(_profile):
		return tr(SecurityLock.MSG_LOCKED)
	return ""

func _bid_dialog(a: Dictionary) -> void:
	var cur := int(a.get("cur", 0))
	var min_v := int(a.get("min_next", 0))
	var buyout := int(a.get("buyout", 0))
	var have := AuctionBook.money_of(_profile, cur)
	var win := SocialWindow.new("Trả giá", str(a.get("name", "")), 400.0)
	var info := SocialUi.label("%s: %s   ·   %s: %s" % [tr("Trả tối thiểu"), _price(min_v, cur), tr("Túi"), _price(have, cur)],
		SocialUi.TEXT, 13, HORIZONTAL_ALIGNMENT_CENTER)
	win.body.add_child(info)
	var edit := GameUi.make_numeric(SocialUi.line_edit("Số %s muốn trả" % AuctionBook.cur_name(cur)), 10)
	edit.text = str(min_v)
	win.body.add_child(edit)
	var quick := HBoxContainer.new()
	quick.add_theme_constant_override("separation", 6)
	win.body.add_child(quick)
	var full := SocialUi.label("", SocialUi.GOLD, 14, HORIZONTAL_ALIGNMENT_CENTER)
	win.body.add_child(full)
	var warn := SocialUi.label(tr("Tiền trả bị giữ tới khi bạn bị trả vượt (hoàn vào Hòm Nhận) hoặc phiên kết thúc. Đã trả thì không rút lại."),
		SocialUi.MUTED, 12, HORIZONTAL_ALIGNMENT_CENTER)
	warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	win.body.add_child(warn)
	var row := win.add_button_row()
	var ok := SocialUi.stone_button(tr("Trả Giá"))
	var cancel := SocialUi.stone_button(tr("Huỷ"))
	for b in [ok, cancel]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
	var value := func() -> int:
		var raw := edit.text.strip_edges()
		return clampi(int(raw), 0, int(AuctionBook.MAX_PRICE[cur])) if raw.is_valid_int() else 0
	var update := func() -> void:
		var v: int = value.call()
		if buyout > 0 and v >= buyout:
			v = buyout
			full.text = tr("= Mua Đứt") + " " + _full(v, cur)
		else:
			full.text = _full(v, cur)
		ok.disabled = v < min_v or v > have
		full.modulate = SocialUi.LABEL_RED if ok.disabled else Color.WHITE
	for pct in [5, 10, 50]:
		var qb := SocialUi.small_button("+%d%%" % pct)
		qb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		qb.pressed.connect(func() -> void:
			var base: int = maxi(value.call(), min_v)
			edit.text = str(mini(base + ceili(base * pct / 100.0), mini(have, int(AuctionBook.MAX_PRICE[cur]))))
			update.call())
		quick.add_child(qb)
	edit.text_changed.connect(func(_t: String) -> void: update.call())
	ok.pressed.connect(func() -> void:
		var v: int = value.call()
		if buyout > 0 and v >= buyout:
			v = buyout
		win.close_requested.emit()
		SocialWindow.confirm(_host(), "Xác nhận trả giá", "Trả %s cho %s? Tiền sẽ bị giữ." % [_full(v, cur), str(a.get("name", ""))],
			func() -> void: _send_mut("bid", {"id": str(a["id"]), "amount": v})))
	cancel.pressed.connect(func() -> void: win.close_requested.emit())
	SocialWindow.present(_host(), win, &"")
	update.call()

func _confirm_buyout(a: Dictionary) -> void:
	var cur := int(a.get("cur", 0))
	SocialWindow.confirm(_host(), "Mua đứt", "Mua đứt %s với %s?" % [str(a.get("name", "")), _full(int(a["buyout"]), cur)],
		func() -> void: _send_mut("bid", {"id": str(a["id"]), "amount": int(a["buyout"])}))

# ================================================================ Tôi Đang Trả

func _build_bidding() -> Control:
	var page := VBoxContainer.new()
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(SocialUi.label(tr("Các phiên bạn đã trả giá (phiên thua tự ẩn sau 24 giờ)."), SocialUi.MUTED, 12))
	_bidding_box = _scroll_list(page, 380)
	return page

func _fill_bidding() -> void:
	_clear(_bidding_box)
	var list: Array = _mine.get("bidding", [])
	if list.is_empty():
		_bidding_box.add_child(SocialUi.label(tr("Chưa trả giá phiên nào."), SocialUi.MUTED, 13))
		return
	for a in list:
		var my := str(a.get("my", ""))
		var status: String = {"lead": "Đang dẫn", "outbid": "Bị vượt", "won": "Thắng", "lost": "Thua"}.get(my, "")
		var card := _card(a, tr(status))
		if card == null:
			continue
		card.pressed.connect(_inspect.bind(a))
		if my == "outbid":
			var wrap := HBoxContainer.new()
			card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			wrap.add_child(card)
			var again := SocialUi.small_button(tr("Trả tiếp +5%"))
			again.custom_minimum_size = Vector2(110, 0)
			again.disabled = _bid_block_reason(a) != ""
			again.tooltip_text = _bid_block_reason(a)
			again.pressed.connect(func() -> void: _bid_dialog(a))
			wrap.add_child(again)
			_bidding_box.add_child(wrap)
		else:
			_bidding_box.add_child(card)

# ================================================================ Tôi Rao Bán

func _build_selling() -> Control:
	var page := HBoxContainer.new()
	page.add_theme_constant_override("separation", 12)
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(left)
	_selling_head = SocialUi.label("", SocialUi.LABEL_GREEN, 14)
	left.add_child(_selling_head)
	_selling_box = _scroll_list(left, 360)
	var right := SocialUi.info_box(tr("Hành trang"))
	right[0].custom_minimum_size = Vector2(280, 0)
	right[0].size_flags_vertical = Control.SIZE_EXPAND_FILL
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	right[1].add_child(tabs)
	for i in PlayerProfile.OPEN_BAGS:
		var b := GameUi.button("%s %d" % [tr("Túi"), i + 1], GameUi.TAB)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void:
			_bag_view.bag = i
			_refresh_bag())
		tabs.add_child(b)
		_bag_tabs.append(b)
	var bag_scroll := ScrollContainer.new()
	bag_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bag_scroll.custom_minimum_size = Vector2(PlayerProfile.ROOM_WIDTH * 37 + 10, 300)
	bag_scroll.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	bag_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_bag_view = ItemRoomView.new()
	_bag_view.cell = 37
	_bag_view.item_pressed.connect(_list_dialog)
	bag_scroll.add_child(_bag_view)
	right[1].add_child(bag_scroll)
	var tip := SocialUi.label(tr("Chạm vật phẩm để rao đấu giá"), SocialUi.TEXT, 13, HORIZONTAL_ALIGNMENT_CENTER)
	right[1].add_child(tip)
	var rule := SocialUi.label(tr("Phí rao 1% khởi điểm (không hoàn) · thuế 5% khi bán được · chỉ dùng tiền trong túi."),
		SocialUi.LABEL_GREEN, 12, HORIZONTAL_ALIGNMENT_CENTER)
	rule.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right[1].add_child(rule)
	page.add_child(right[0])
	return page

func _refresh_bag() -> void:
	for i in _bag_tabs.size():
		GameUi.set_active(_bag_tabs[i], i == _bag_view.bag)
	_bag_view.setup(_profile)

func _fill_selling() -> void:
	_clear(_selling_box)
	_selling_head.text = "%s %d / %d" % [tr("Đang rao"), int(_mine.get("running", 0)), int(_mine.get("max_running", AuctionBook.MAX_RUNNING))]
	var list: Array = _mine.get("selling", [])
	if list.is_empty():
		var e := SocialUi.label(tr("Chưa rao phiên nào — chạm vật phẩm trong hành trang để rao."), SocialUi.MUTED, 13)
		e.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_selling_box.add_child(e)
		return
	for a in list:
		var st := str(a.get("state", ""))
		var status: String = {AuctionBook.SOLD: "Đã bán %s" % _price(int(a.get("final", 0)), int(a.get("cur", 0))),
			AuctionBook.UNSOLD: "Không ai trả", AuctionBook.CANCELLED: "Đã huỷ", AuctionBook.PAUSED: "Tạm dừng"}.get(st, "")
		var card := _card(a, tr(status) if status != "" else "")
		if card == null:
			continue
		card.pressed.connect(_inspect.bind(a))
		var row := HBoxContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(card)
		var btns := VBoxContainer.new()
		btns.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_child(btns)
		if st == AuctionBook.ON:
			var left := int(a.get("until", 0)) - _server_now()
			var no_bids := int(a.get("n_bids", 0)) == 0
			var note_b := SocialUi.small_button(tr("Sửa lời rao"))
			note_b.disabled = not no_bids or not _hub
			note_b.tooltip_text = "" if no_bids else tr("Đã có người trả giá — lời rao đã chốt.")
			note_b.pressed.connect(func() -> void: _note_dialog(a))
			btns.add_child(note_b)
			var cancel_b := SocialUi.small_button(tr("Huỷ"))
			cancel_b.disabled = not no_bids or left < AuctionBook.NO_CANCEL_WINDOW or not _hub
			cancel_b.tooltip_text = tr("Đã có người trả giá, không thể huỷ.") if not no_bids else (
				tr("Phiên còn dưới 5 phút, không thể huỷ.") if left < AuctionBook.NO_CANCEL_WINDOW else "")
			cancel_b.pressed.connect(func() -> void:
				SocialWindow.confirm(_host(), "Huỷ phiên", "Huỷ phiên %s? Phí rao không được hoàn." % str(a.get("name", "")),
					func() -> void: _send_mut("cancel", {"id": str(a["id"])}, cancel_b)))
			btns.add_child(cancel_b)
		_selling_box.add_child(row)

func _note_dialog(a: Dictionary) -> void:
	var win := SocialWindow.new("Sửa lời rao", str(a.get("name", "")), 380.0)
	var note := SocialUi.line_edit("Lời rao (không bắt buộc)")
	note.max_length = AuctionBook.NOTE_MAX
	note.text = str(a.get("note", ""))
	win.body.add_child(note)
	var row := win.add_button_row()
	var ok := SocialUi.stone_button(tr("Lưu"))
	var cancel := SocialUi.stone_button(tr("Huỷ"))
	for b in [ok, cancel]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
	ok.pressed.connect(func() -> void:
		win.close_requested.emit()
		_send_mut("note", {"id": str(a["id"]), "note": MarketBook.clean_note(note.text)}))
	cancel.pressed.connect(func() -> void: win.close_requested.emit())
	SocialWindow.present(_host(), win, &"")

## Hộp Rao Đấu Giá: tiền, khởi điểm, mua đứt (tuỳ), thời gian, lời rao; xem trước phí + thực nhận; gợi ý giá; nhớ lựa chọn lần trước.
func _list_dialog(item: ItemInstance, start_value := 0) -> void:
	if not _hub:
		_say.call(tr("Hãy về Trang chính để giao dịch đấu giá."), false)
		return
	var why := AuctionBook.item_block_reason(item, 6, _server_now())
	if why != "":
		_say.call(tr(why), false)
		return
	var cur := [int(_prefs.get_value("list", "cur", AuctionBook.CUR_GOLD))]
	var hours := [int(_prefs.get_value("list", "hours", 12))]
	var win := SocialWindow.new("Rao Đấu Giá", MarketWindow._short_name(item), 420.0)
	var cur_row := HBoxContainer.new()
	cur_row.add_theme_constant_override("separation", 8)
	var gold_b := GameUi.button(tr("Ngân Lượng"), GameUi.TAB)
	var jade_b := GameUi.button("KNB", GameUi.TAB)
	for b in [gold_b, jade_b]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cur_row.add_child(b)
	win.body.add_child(cur_row)
	# Nhãn cố định trên mỗi ô (placeholder biến mất khi đã gõ) + lỗi đỏ ngay dưới ô khởi điểm.
	var start_lbl := SocialUi.label("", SocialUi.TEXT, 12, HORIZONTAL_ALIGNMENT_LEFT)
	win.body.add_child(start_lbl)
	var start := GameUi.make_numeric(SocialUi.line_edit("Giá khởi điểm"), 10)
	if start_value > 0:
		start.text = str(start_value)
	win.body.add_child(start)
	var start_err := SocialUi.label("", SocialUi.LABEL_RED, 12, HORIZONTAL_ALIGNMENT_LEFT)
	start_err.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	start_err.visible = false
	win.body.add_child(start_err)
	var buy_lbl := SocialUi.label("", SocialUi.TEXT, 12, HORIZONTAL_ALIGNMENT_LEFT)
	win.body.add_child(buy_lbl)
	var buy := GameUi.make_numeric(SocialUi.line_edit("Giá mua đứt (bỏ trống = không đặt)"), 10)
	win.body.add_child(buy)
	var buy_err := SocialUi.label("", SocialUi.LABEL_RED, 12, HORIZONTAL_ALIGNMENT_LEFT)
	buy_err.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	buy_err.visible = false
	win.body.add_child(buy_err)
	var dur_row := HBoxContainer.new()
	dur_row.add_theme_constant_override("separation", 6)
	var dur_btns: Array[Button] = []
	for hh in AuctionBook.DURATIONS_H:
		var db := GameUi.button("%dh" % hh, GameUi.TAB)
		db.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		dur_row.add_child(db)
		dur_btns.append(db)
	win.body.add_child(dur_row)
	var note := SocialUi.line_edit("Lời rao (không bắt buộc)")
	note.max_length = AuctionBook.NOTE_MAX
	win.body.add_child(note)
	var info := SocialUi.label("", SocialUi.TEXT, 13, HORIZONTAL_ALIGNMENT_CENTER)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	win.body.add_child(info)
	_hint_label = SocialUi.label("", SocialUi.LABEL_BLUE, 12, HORIZONTAL_ALIGNMENT_CENTER)
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	win.body.add_child(_hint_label)
	var row := win.add_button_row()
	var ok := SocialUi.stone_button(tr("Rao Bán"))
	var cancel := SocialUi.stone_button(tr("Huỷ"))
	for b in [ok, cancel]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
	var num := func(e: LineEdit) -> int:
		var raw := e.text.strip_edges()
		return clampi(int(raw), 0, int(AuctionBook.MAX_PRICE[cur[0]])) if raw.is_valid_int() else 0
	var update := func() -> void:
		GameUi.set_active(gold_b, cur[0] == AuctionBook.CUR_GOLD)
		GameUi.set_active(jade_b, cur[0] == AuctionBook.CUR_JADE)
		for i in dur_btns.size():
			GameUi.set_active(dur_btns[i], AuctionBook.DURATIONS_H[i] == hours[0])
		var s: int = num.call(start)
		var bo: int = num.call(buy)
		var c: int = cur[0]
		var fee := AuctionBook.fee_of(maxi(s, 0), c)
		var problems := []
		var min_s := int(AuctionBook.MIN_START[c])
		start_lbl.text = tr("Giá khởi điểm (tối thiểu %s)") % _price(min_s, c)
		start_err.text = tr("Khởi điểm dưới %s — chưa rao được, hãy nhập từ %s trở lên.") % [_price(min_s, c), _price(min_s, c)]
		start_err.visible = s < min_s
		buy_lbl.text = tr("Giá mua đứt (không bắt buộc, từ khởi điểm x 1,5)")
		buy_err.text = tr("Mua đứt phải từ %s trở lên, hoặc để trống.") % _price(AuctionBook.min_buyout(s), c)
		buy_err.visible = bo > 0 and bo < AuctionBook.min_buyout(s)
		if s < min_s:
			problems.append(tr("Khởi điểm tối thiểu %s.") % _price(int(AuctionBook.MIN_START[c]), c))
		if bo > 0 and bo < AuctionBook.min_buyout(s):
			problems.append(tr("Mua đứt phải từ %s (khởi điểm x 1,5).") % _price(AuctionBook.min_buyout(s), c))
		if AuctionBook.money_of(_profile, c) < fee:
			problems.append(tr("Không đủ phí rao trong túi."))
		var text := "%s: %s · %s %s → %s %s (%s %d%%)" % [tr("Khởi điểm"), _full(s, c), tr("Phí rao"), _price(fee, c),
			tr("nếu bán khởi điểm, thực nhận"), _price(s - AuctionBook.tax_of(s), c), tr("thuế"), AuctionBook.TAX_PERCENT]
		if not problems.is_empty():
			text += "\n" + " ".join(problems)
		info.text = text
		info.modulate = SocialUi.LABEL_RED if not problems.is_empty() else Color.WHITE
		ok.disabled = not problems.is_empty()
	var ask_hint := func() -> void:
		_hint_uid = item.uid
		NetClient.send_auction("hint", {"uid": item.uid, "cur": cur[0]})
	gold_b.pressed.connect(func() -> void:
		cur[0] = AuctionBook.CUR_GOLD
		update.call()
		ask_hint.call())
	jade_b.pressed.connect(func() -> void:
		cur[0] = AuctionBook.CUR_JADE
		update.call()
		ask_hint.call())
	for i in dur_btns.size():
		var hh: int = AuctionBook.DURATIONS_H[i]
		dur_btns[i].pressed.connect(func() -> void:
			hours[0] = hh
			update.call())
	start.text_changed.connect(func(_t: String) -> void: update.call())
	buy.text_changed.connect(func(_t: String) -> void: update.call())
	ok.pressed.connect(func() -> void:
		var s: int = num.call(start)
		var bo: int = num.call(buy)
		var c: int = cur[0]
		_prefs.set_value("list", "cur", c)
		_prefs.set_value("list", "hours", hours[0])
		_prefs.save(PREFS_PATH)
		var args := {"uid": item.uid, "start": s, "buyout": bo, "cur": c, "hours": hours[0], "note": MarketBook.clean_note(note.text)}
		win.close_requested.emit()
		var q := "Rao %s: khởi điểm %s%s, %d giờ. Phí rao %s không hoàn. Có người trả giá rồi thì KHÔNG huỷ được. Đồng ý?" % [
			MarketWindow._short_name(item), _full(s, c), (", mua đứt " + _full(bo, c)) if bo > 0 else "", hours[0],
			_price(AuctionBook.fee_of(s, c), c)]
		SocialWindow.confirm(_host(), "Xác nhận rao đấu giá", q, func() -> void: _send_mut("sell", args)))
	cancel.pressed.connect(func() -> void: win.close_requested.emit())
	SocialWindow.present(_host(), win, &"")
	update.call()
	ask_hint.call()

func _show_hint(d: Dictionary) -> void:
	if _hint_label == null or not is_instance_valid(_hint_label) or str(d.get("uid", "")) != _hint_uid:
		return
	var n := int(d.get("n", 0))
	var c := int(d.get("cur", 0))
	_hint_label.text = tr("Chưa có giá chốt gần đây của món cùng loại.") if n == 0 else \
		(tr("Giá chốt gần đây của món cùng loại: %s – %s (%d phiên / 30 ngày)") % [_price(int(d["lo"]), c), _price(int(d["hi"]), c), n])

# ================================================================ Hòm Nhận

func _build_inbox() -> Control:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 6)
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	page.add_child(head)
	_inbox_head = SocialUi.label("", SocialUi.LABEL_GREEN, 14)
	_inbox_head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_inbox_head)
	_auto_claim = CheckBox.new()
	_auto_claim.text = tr("Tự nhận vào túi khi còn chỗ")
	_auto_claim.focus_mode = Control.FOCUS_NONE
	_auto_claim.button_pressed = bool(_prefs.get_value("inbox", "auto", true))
	_auto_claim.toggled.connect(func(on: bool) -> void:
		_prefs.set_value("inbox", "auto", on)
		_prefs.save(PREFS_PATH))
	head.add_child(_auto_claim)
	_claim_all = SocialUi.small_button(tr("Nhận tất cả"))
	_claim_all.pressed.connect(func() -> void: _send_mut("claim", {"id": ""}, _claim_all))
	head.add_child(_claim_all)
	_inbox_box = _scroll_list(page, 360)
	return page

## Lý do không nhận được 1 mục vào túi lúc này ("" = nhận được). Server kiểm tra lại.
func _claim_block(e: Dictionary) -> String:
	if not _hub:
		return tr("Hãy về Trang chính để nhận.")
	if SecurityLock.is_locked(_profile):
		return tr(SecurityLock.MSG_LOCKED)
	if str(e.get("kind", "")) == "item":
		var it := ItemInstance.from_dict(e.get("item", {}))
		if _profile.find_free_spot_any(it.get_size()).z < 0:
			return tr("Hành trang không đủ chỗ (cần ô %dx%d). Hãy dọn túi.") % [it.get_size().x, it.get_size().y]
	else:
		var cur := int(e.get("cur", 0))
		if AuctionBook.money_of(_profile, cur) >= AuctionBook.money_cap(cur):
			return tr("Túi đầy tiền.")
	return ""

func _fill_inbox() -> void:
	_clear(_inbox_box)
	var list: Array = _mine.get("inbox", [])
	_inbox_head.text = "%s (%d / %d)" % [tr("Hòm Nhận"), list.size(), int(_mine.get("inbox_max", AuctionBook.INBOX_MAX))]
	_set_badge(list.size())
	_claim_all.disabled = list.is_empty() or not _hub
	if list.is_empty():
		_inbox_box.add_child(SocialUi.label(tr("Hòm Nhận trống."), SocialUi.MUTED, 13))
		return
	for e in list:
		var panel := GameUi.panel(GameUi.PANEL)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		panel.add_child(row)
		var title := ""
		if str(e.get("kind", "")) == "item":
			var it := ItemInstance.from_dict(e.get("item", {}))
			row.add_child(_icon(it, 44))
			title = MarketWindow._short_name(it)
		else:
			title = _full(int(e.get("amount", 0)), int(e.get("cur", 0)))
			row.add_child(SocialUi.label("$", SocialUi.GOLD, 22))
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(SocialUi.label(title, SocialUi.TEXT, 14))
		v.add_child(SocialUi.label(str(e.get("reason", "")), SocialUi.MUTED, 12))
		var why := _claim_block(e)
		if why != "":
			v.add_child(SocialUi.label(why, SocialUi.LABEL_RED, 12))
		row.add_child(v)
		var btn := SocialUi.small_button(tr("Nhận"))
		btn.disabled = why != ""
		btn.pressed.connect(func() -> void: _send_mut("claim", {"id": str(e["id"])}, btn))
		row.add_child(btn)
		_inbox_box.add_child(panel)

## Có mục mới vào Hòm + bật "Tự nhận": nhận những gì vừa túi (server làm đúng luật, không vừa thì để lại Hòm).
func _maybe_auto_claim(kind: String) -> void:
	if _auto_claim == null or not _auto_claim.button_pressed or _busy or not _hub or not online():
		return
	if not kind in ["inbox", "outbid", "won", "sold", "unsold", "reset"]:
		return
	_send_mut("claim", {"id": ""}, null, true)

func _fill_mine() -> void:
	_fill_bidding()
	_fill_selling()
	_fill_inbox()
	if _sub == Sub.SELLING:
		_refresh_bag()
