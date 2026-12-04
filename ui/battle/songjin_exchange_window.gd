extends SocialWindow
class_name SongjinExchangeWindow
## ĐỔI THƯỞNG TỐNG KIM — Quân Nhu Quan ở điểm báo danh (nút "Đổi thưởng" trên thẻ Chiến Trường Tống Kim, tab Ải).
## 5 mục theo NPC gốc (SongjinExchange): Kinh nghiệm · Đạo cụ · An Bang Định Quốc · Nhạc Vương Kiếm · Vô song mãnh tướng.
## Chỉ online: mọi thao tác gửi C_SONGJIN, game server đổi trên hồ sơ của server rồi gửi S_PROFILE + S_NOTICE — cửa sổ chỉ vẽ lại.

const TABS := ["Kinh nghiệm", "Đạo cụ", "An Bang Định Quốc", "Nhạc Vương Kiếm", "Vô song mãnh tướng"]

var _host: Node
var _points_label: Label
var _message: Label
var _content: VBoxContainer
var _tab_buttons: Array[Button] = []
var _tab := 0
var _rank: Dictionary = {}     ## /v1/rankings: songjin_week / songjin_last
var _rank_loading := false

static func open(host: Node) -> SongjinExchangeWindow:
	var win := SongjinExchangeWindow.new()
	win._host = host
	return SocialWindow.present(host, win, &"songjin_exchange") as SongjinExchangeWindow

func _init() -> void:
	super._init("Quân Nhu Quan — Đổi thưởng Tống Kim", "Tiêu diệt càng nhiều địch, chiến tích càng nhiều — hãy đổi điểm tích lũy tại đây", 640.0)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	body.add_child(tabs)
	for i in TABS.size():
		var b := GameUi.button(TABS[i], GameUi.TAB)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 32
		b.pressed.connect(_select.bind(i))
		tabs.add_child(b)
		_tab_buttons.append(b)
	_points_label = SocialUi.label("", SocialUi.GOLD, 15)
	body.add_child(_points_label)
	_message = SocialUi.label("", SocialUi.WARN, 13)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_message)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, 380)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", 8)
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_content)
	TouchScrollHelperScript.attach(scroll, _content)
	NetClient.server_notice.connect(_on_notice)
	_select(0)

func _profile() -> PlayerProfile:
	return GameManager.local_profile

func _now() -> int:
	return int(Time.get_unix_time_from_system())

## Gửi 1 thao tác lên server (chỉ khi đang online).
func _send(op: String, args := {}) -> void:
	if not NetClient.is_in_world():
		_message.text = "Đổi thưởng Tống Kim chỉ dùng được khi đang online."
		return
	_message.text = "Đang gửi yêu cầu…"
	NetClient.send_songjin(op, args)

func _on_notice(text: String) -> void:
	if is_instance_valid(_message):
		_message.text = text
	## Hồ sơ mới (S_PROFILE) tới cùng lúc: vẽ lại sau 1 nhịp.
	if is_inside_tree():
		get_tree().create_timer(0.3).timeout.connect(func() -> void:
			if is_instance_valid(_content):
				_select(_tab))

func _process(_d: float) -> void:
	var p := _profile()
	if p == null:
		_points_label.text = ""
		return
	var inf := SongjinExchange.info(p, _now())
	_points_label.text = "Điểm tích lũy: %s    Điểm tuần này: %s" % [_num(int(inf["points"])), _num(int(inf["week"]))]

func _select(i: int) -> void:
	_tab = i
	for k in _tab_buttons.size():
		GameUi.set_active(_tab_buttons[k], k == i)
	for c in _content.get_children():
		_content.remove_child(c)
		c.queue_free()
	match i:
		0: _build_exp()
		1: _build_shop()
		2: _build_gold()
		3: _build_sword()
		4: _build_rank()

func _note(text: String, color := SocialUi.MUTED, size := 13) -> Label:
	var l := SocialUi.label(text, color, size)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_content.add_child(l)
	return l

func _confirm(question: String, op: String, args := {}) -> void:
	SocialWindow.confirm(_host if is_instance_valid(_host) else self, "Quân Nhu Quan", question, func() -> void: _send(op, args))

# ---------------------------------------------------------------- Kinh nghiệm

func _build_exp() -> void:
	var p := _profile()
	var inf := SongjinExchange.info(p, _now()) if p else {}
	_note("Đổi điểm tích lũy lấy kinh nghiệm: 1 điểm = %d kinh nghiệm. Từ cấp %d. Mỗi tuần đổi tối đa %s điểm." % [
		SongjinExchange.EXP_PER_POINT, SongjinExchange.MIN_LEVEL, _num(SongjinExchange.EXP_WEEK_LIMIT)])
	if p:
		_note("Tuần này đã đổi: %s / %s điểm." % [_num(int(inf["exp_used"])), _num(SongjinExchange.EXP_WEEK_LIMIT)], SocialUi.TEXT, 14)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	_content.add_child(grid)
	var choices: Array = SongjinExchange.EXP_CHOICES.duplicate()
	choices.append(0)
	for pts in choices:
		var label := ("%s điểm" % _num(pts)) if pts > 0 else "Tất cả điểm"
		var b := SocialUi.stone_button(label, Vector2(180, 40))
		b.pressed.connect(func() -> void:
			var have := p.songjin_points if p else 0
			var n: int = pts if pts > 0 else have
			_confirm("Dùng %s điểm tích lũy đổi lấy %s điểm kinh nghiệm?" % [_num(n), _num(n * SongjinExchange.EXP_PER_POINT)],
				"exp", {"points": pts}))
		grid.add_child(b)

# ---------------------------------------------------------------- Đạo cụ

func _build_shop() -> void:
	_note("Mua đạo cụ bằng điểm tích lũy (cửa hàng Quân Nhu gốc).")
	for row in SongjinExchange.SHOP:
		var mid: String = row[0]
		var price: int = row[1]
		var rec := ItemDatabase.get_misc(mid)
		var line := _item_row(ItemDatabase.get_icon(rec), str(rec.get("name", mid)), "%s · %s điểm" % [_shop_text(mid, rec), _num(price)])
		for n in [1, 10]:
			var b := SocialUi.small_button("Đổi %d" % n)
			b.pressed.connect(func() -> void:
				_confirm("Dùng %s điểm tích lũy đổi %d %s?" % [_num(price * n), n, str(rec.get("name", mid))], "buy", {"mid": mid, "n": n}))
			line.add_child(b)

static func _shop_text(mid: String, rec: Dictionary) -> String:
	if UyThac.is_item(mid):
		var def: Dictionary = UyThac.ITEMS[mid]
		return "Dùng: +%d giờ ủy thác (x%s kinh nghiệm)" % [int(def["hours"]), str(def["mult"])]
	return ItemText.plain(ItemText.clean_vltk_tags(str(rec.get("intro", ""))))

# ---------------------------------------------------------------- An Bang Định Quốc

func _build_gold() -> void:
	_note("Đổi điểm tích lũy lấy trang bị Hoàng Kim An Bang / Định Quốc (giá theo Đồ phổ Hoàng Kim của Quân Nhu gốc).")
	for i in SongjinExchange.GOLD.size():
		var idx := SongjinExchange.gold_index(i)
		if idx < 0:
			continue
		var cost: int = SongjinExchange.GOLD[i][1]
		var rec := ItemDatabase.get_gold(idx)
		var line := _item_row(ItemDatabase.get_icon(rec), str(rec.get("name", "")), "%s điểm tích lũy" % _num(cost))
		var b := SocialUi.small_button("Đổi")
		b.pressed.connect(func() -> void:
			_confirm("Dùng %s điểm tích lũy đổi %s?" % [_num(cost), str(rec.get("name", ""))], "gold", {"i": i}))
		line.add_child(b)

# ---------------------------------------------------------------- Nhạc Vương Kiếm

func _build_sword() -> void:
	var p := _profile()
	var stones := SongjinExchange.count_misc(p, SongjinExchange.STONE_ID) if p else 0
	var jade := p.jade if p else 0
	var sword := ItemDatabase.get_misc(SongjinExchange.SWORD_ID)
	var stone := ItemDatabase.get_misc(SongjinExchange.STONE_ID)
	_item_row(ItemDatabase.get_icon(sword), str(sword.get("name", "Nhạc Vương Kiếm")), ItemText.plain(ItemText.clean_vltk_tags(str(sword.get("intro", "")))))
	_note("Từ tinh hoa trong Nhạc Vương Hồn Thạch, Quân Nhu Quan đúc ra Nhạc Vương Kiếm: cần %d %s và %d KNB. Kiếm chiếm 6 ô (2 x 3) trong hành trang." % [
		SongjinExchange.SWORD_STONES, str(stone.get("name", "Nhạc Vương Hồn Thạch")), SongjinExchange.SWORD_JADE], SocialUi.TEXT, 14)
	_note("Đang có: %d / %d Hồn Thạch · %d / %d KNB. (Hồn Thạch đổi ở tab Đạo cụ.)" % [stones, SongjinExchange.SWORD_STONES, jade, SongjinExchange.SWORD_JADE],
		SocialUi.GOLD if stones >= SongjinExchange.SWORD_STONES and jade >= SongjinExchange.SWORD_JADE else SocialUi.WARN)
	var b := SocialUi.stone_button("Đúc Nhạc Vương Kiếm", Vector2(220, 42))
	b.pressed.connect(func() -> void:
		_confirm("Dùng %d Nhạc Vương Hồn Thạch và %d KNB đúc Nhạc Vương Kiếm?" % [SongjinExchange.SWORD_STONES, SongjinExchange.SWORD_JADE], "sword"))
	_content.add_child(b)

# ---------------------------------------------------------------- Vô song mãnh tướng

func _build_rank() -> void:
	_note("Để biểu dương công lao trong chiến trường: xếp hạng điểm tích lũy Tống Kim nhận trong tuần (tính từ thứ Hai). Top %d tuần trước được trọng thưởng: hạng 1 %s, hạng 2 %s, hạng 3 %s kinh nghiệm — mỗi tuần nhận 1 lần." % [
		SongjinExchange.TOP_EXP.size(), _num(SongjinExchange.TOP_EXP[0]), _num(SongjinExchange.TOP_EXP[1]), _num(SongjinExchange.TOP_EXP[2])])
	var claim := SocialUi.stone_button("Ta muốn lĩnh thưởng", Vector2(220, 40))
	claim.pressed.connect(func() -> void: _send("claim"))
	_content.add_child(claim)
	if _rank.is_empty():
		_note("Đang tải bảng xếp hạng…")
		_load_rank()
		return
	_board("Bảng tổng kết tuần trước", _rank.get("songjin_last", []))
	_board("Bảng xếp hạng tuần này", _rank.get("songjin_week", []))

func _board(title: String, rows: Array) -> void:
	_content.add_child(SocialUi.label(title, SocialUi.TITLE, 15))
	if rows.is_empty():
		_note("Chưa có ai.")
		return
	for r in rows:
		var rank := int(r.get("rank", 0))
		var l := SocialUi.label("%d. %s  (cấp %d)  —  %s điểm" % [rank, str(r.get("name", "")), int(r.get("level", 0)), _num(int(r.get("points", 0)))],
			SocialUi.GOLD if rank <= SongjinExchange.TOP_EXP.size() else SocialUi.TEXT, 14)
		_content.add_child(l)

func _load_rank() -> void:
	if _rank_loading or not AccountApi.is_logged_in():
		return
	_rank_loading = true
	var r: Dictionary = await AccountApi.rankings(ServerSelectScreen.selected_server_id)
	_rank_loading = false
	if not is_instance_valid(self):
		return
	_rank = {"songjin_week": r.get("songjin_week", []) if r.get("songjin_week") is Array else [],
		"songjin_last": r.get("songjin_last", []) if r.get("songjin_last") is Array else []}
	if _tab == 4:
		_select(4)

# ---------------------------------------------------------------- chung

func _item_row(icon: Texture2D, name: String, sub: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(44, 44)
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	frame.add_theme_stylebox_override("panel", GameUi.box(GameUi.BG_INNER, GameUi.BORDER, 4, 1, 2))
	var tex := TextureRect.new()
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex.custom_minimum_size = Vector2(36, 36)
	tex.texture = icon
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(tex)
	row.add_child(frame)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(SocialUi.label(name, SocialUi.TEXT, 14))
	var s := SocialUi.label(sub, SocialUi.MUTED, 12)
	s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(s)
	row.add_child(info)
	_content.add_child(row)
	return row

static func _num(n: int) -> String:
	return UyThac.format_money(n)
