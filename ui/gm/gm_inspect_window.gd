extends SocialWindow
class_name GmInspectWindow
## GM XEM TÀI KHOẢN người chơi: thông tin + tiền, trang bị đang mặc, hành trang, rương, kỹ năng, nhật ký GM.
## Online: dữ liệu là bản hồ sơ server gửi (GmServer "inspect" -> S_GM), dựng bằng PlayerProfile.from_dict. GM thao tác được:
## TRỪ tiền (lượng / tiền rương / xu / KNB), XOÁ món (túi / rương / đang mặc), THÁO món đang mặc — mỗi lệnh phải nhập lý do,
## server ghi nhật ký vào tài khoản người đó (account_gm_logs) TRƯỚC rồi mới sửa; xong server gửi lại hồ sơ + nhật ký mới.
## Offline (hồ sơ trên máy của chính mình): chỉ xem.

enum Page { INFO, EQUIP, BAG, STORAGE, SKILLS, LOGS }
const PAGE_NAMES := ["Thông Tin", "Trang Bị", "Hành Trang", "Rương", "Kỹ Năng", "Nhật Ký GM"]
const EDIT_ACTS := ["money", "item_del", "unequip"]
const MONEY := [["gold", "Ngân lượng"], ["storage_gold", "Tiền rương"], ["xu", "Tiền Xu"], ["jade", "Kim Nguyên Bảo"]]
const WHERE_NAMES := {"bag": "hành trang", "storage": "rương", "equip": "đang mặc"}

var _p: PlayerProfile
var _meta: Dictionary
var _page := Page.INFO
var _tabs: HBoxContainer
var _content: VBoxContainer
var _status: Label
var _logs: Array = []
var _logs_state := ""   ## "" = chưa tải, "ok", hoặc câu lỗi

## data = PlayerProfile.to_dict của người cần xem; meta = {id, name, where, temp} (server gửi -> sửa được).
static func open_data(host: Node, data: Dictionary, meta: Dictionary = {}) -> GmInspectWindow:
	var m := meta.duplicate()
	m["server"] = true
	var win := SocialWindow.present(host, GmInspectWindow.new(PlayerProfile.from_dict(data), m), &"gm_inspect") as GmInspectWindow
	win.show_player(data, m)   ## cửa sổ đã mở sẵn (người khác / bản cũ): đổi sang dữ liệu mới
	return win

static func open_profile(host: Node, p: PlayerProfile, meta: Dictionary = {}) -> GmInspectWindow:
	return SocialWindow.present(host, GmInspectWindow.new(p, meta), &"gm_inspect") as GmInspectWindow

func _init(p: PlayerProfile = null, meta: Dictionary = {}) -> void:
	_p = p if p != null else PlayerProfile.new()
	_meta = meta
	super._init("🔎 XEM TÀI KHOẢN: %s" % str(meta.get("name", _p.display_name)), _subtitle(), 780.0)
	custom_minimum_size = Vector2(780, 580)
	_tabs = HBoxContainer.new()
	_tabs.add_theme_constant_override("separation", 4)
	body.add_child(_tabs)
	for i in PAGE_NAMES.size():
		var b := GameUi.button(PAGE_NAMES[i], GameUi.TAB)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 32)
		b.pressed.connect(func() -> void:
			_page = i
			_render())
		_tabs.add_child(b)
	_status = SocialUi.label("", SocialUi.MUTED, 13)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_status)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.custom_minimum_size = Vector2(0, 430)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 8)
	scroll.add_child(_content)
	var close := SocialUi.stone_button("Đóng", Vector2(140, 30))
	close.pressed.connect(func() -> void: close_requested.emit())
	var bar := HBoxContainer.new()
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_child(close)
	body.add_child(bar)
	_render()

func _subtitle() -> String:
	if _meta.get("offline", false):
		return "Chỉ xem — bản đã lưu của nhân vật offline, muốn sửa thì dùng web Admin"
	if not can_edit():
		return "Chỉ xem"
	return "Xoá / tháo đồ, trừ tiền đều phải nhập lý do — ghi vĩnh viễn vào nhật ký của tài khoản này"

func _enter_tree() -> void:
	super._enter_tree()
	if not NetClient.gm_message.is_connected(_on_gm_message):
		NetClient.gm_message.connect(_on_gm_message)

func _exit_tree() -> void:
	if NetClient.gm_message.is_connected(_on_gm_message):
		NetClient.gm_message.disconnect(_on_gm_message)

## Sửa được khi dữ liệu là hồ sơ server gửi (online), không phải hồ sơ tạm PUBG / Lộn Xộn.
func can_edit() -> bool:
	return bool(_meta.get("server", false)) and not bool(_meta.get("temp", false)) and not bool(_meta.get("offline", false)) \
		and str(_meta.get("id", "")) != ""

func show_player(data: Dictionary, meta: Dictionary) -> void:
	var same := str(meta.get("id", "")) == str(_meta.get("id", ""))
	_p = PlayerProfile.from_dict(data)
	_meta = meta
	if not same:
		_logs = []
		_logs_state = ""
		_page = Page.INFO
		_status.text = ""
	set_title("🔎 XEM TÀI KHOẢN: %s" % str(meta.get("name", _p.display_name)))
	set_subtitle(_subtitle())
	_render()

func _on_gm_message(d: Dictionary) -> void:
	match str(d.get("op", "")):
		"inspect":
			if bool(_meta.get("server", false)) and str(d.get("id", "")) == str(_meta.get("id", "")):
				var m := d.duplicate()
				m.erase("data")
				m["server"] = true
				show_player(d.get("data", {}), m)
		"logs":
			if str(d.get("id", "")) == str(_meta.get("id", "")):
				_logs = d.get("logs", []) if d.get("logs") is Array else []
				_logs_state = "ok" if d.get("ok", false) else "Không tải được nhật ký: %s" % str(d.get("msg", "máy chủ tài khoản lỗi"))
				if _page == Page.LOGS:
					_render()
				else:
					_update_tabs()
		"done":
			if str(d.get("act", "")) in EDIT_ACTS:
				_status.text = ("✔ " if d.get("ok", false) else "✖ ") + str(d.get("msg", ""))
				_status.add_theme_color_override("font_color", SocialUi.GOLD if d.get("ok", false) else SocialUi.LABEL_RED)

func _update_tabs() -> void:
	for i in _tabs.get_child_count():
		var b := _tabs.get_child(i) as Button
		GameUi.set_active(b, i == _page)
		if i == Page.LOGS:
			b.text = PAGE_NAMES[i] + (" (%d)" % _logs.size() if _logs_state == "ok" else "")

func _render() -> void:
	_update_tabs()
	for c in _content.get_children():
		c.queue_free()
	match _page:
		Page.INFO:
			_build_info()
		Page.EQUIP:
			_build_equip()
		Page.BAG:
			_build_room(_p, PlayerProfile.OPEN_BAGS, "Túi")
		Page.STORAGE:
			_content.add_child(SocialUi.label("Tiền gửi rương: %s lượng" % _fmt(_p.storage_gold), SocialUi.GOLD, 13))
			_build_room(_p.storage, _p.storage.bag_count, "Rương")
		Page.SKILLS:
			_build_skills()
		Page.LOGS:
			_build_logs()

static func _fmt(n: int) -> String:
	return InventoryPopup.format_money(n)

func _line(text: String, color := SocialUi.TEXT) -> void:
	var l := SocialUi.label(text, color, 13)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_child(l)

func _build_info() -> void:
	var sect := SectRegistry.get_by_id(_p.sect_id) if _p.sect_id != "" else null
	_line("%s  ·  ID: %s  ·  Cấp %d  ·  %s  ·  Phe: %s" % [_p.display_name, str(_meta.get("id", _p.id)), _p.level,
		sect.sect_name if sect else "Vô môn phái", Camp.get_camp_name(_p.get_current_camp())], SocialUi.GOLD)
	if _meta.has("where"):
		_line("Đang ở: %s%s" % [_meta["where"], "  (hồ sơ TẠM của trận PUBG / Lộn Xộn — không phải hồ sơ thật, không sửa được)" if _meta.get("temp", false) else ""],
			SocialUi.LABEL_RED if _meta.get("temp", false) else SocialUi.MUTED)
	_line("Kinh nghiệm: %s" % _fmt(_p.current_exp))
	_line("Danh vọng: %s  ·  Phúc duyên: %s  ·  Lãnh đạo: cấp %d  ·  Trị PK: %d" % [_fmt(_p.prestige), _fmt(_p.fuyuan), _p.lead_level, _p.pk_value])
	_line("Sức mạnh %d  ·  Thân pháp %d  ·  Sinh khí %d  ·  Nội công %d  ·  Tiềm năng chưa cộng: %d  ·  Điểm kỹ năng: %d" % [
		_p.strength, _p.dexterity, _p.vitality, _p.energy, _p.potential_points, _p.skill_points])
	var n_bag := _p.inventory.size()
	var n_store := _p.storage.inventory.size()
	_line("Hành trang: %d món  ·  Rương: %d món (%d rương)  ·  Đang mặc: %d món" % [n_bag, n_store, _p.storage.bag_count, _p.equipment.size()])
	_line("Khoá bảo vệ: %s  ·  Bang: %s" % ["ĐANG KHOÁ" if _p.security_locked else ("có mật mã" if _p.security_hash != "" else "chưa đặt"),
		str(_p.guild.get("name", "—")) if _p.guild is Dictionary else "—"])
	## Tiền: mỗi loại 1 dòng, có nút Trừ (online)
	_content.add_child(SocialUi.label("💰 TIỀN", SocialUi.GOLD, 14))
	for m in MONEY:
		var field: String = m[0]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var l := SocialUi.label("%s: %s" % [m[1], _fmt(int(_p.get(field)))], SocialUi.TEXT, 13)
		l.custom_minimum_size.x = 300
		row.add_child(l)
		if can_edit():
			var b := SocialUi.small_button("➖ Trừ %s" % m[1])
			b.disabled = int(_p.get(field)) <= 0
			b.pressed.connect(func() -> void: _ask_money(field, m[1]))
			row.add_child(b)
		_content.add_child(row)

## Trừ tiền: hỏi số (tối đa = số đang có) -> hỏi lý do -> gửi server.
func _ask_money(field: String, label: String) -> void:
	var cur := int(_p.get(field))
	SocialWindow.prompt(self, "Trừ %s của %s" % [label, _p.display_name],
		"Số %s cần trừ (đang có %s)" % [label.to_lower(), _fmt(cur)], func(text: String) -> void:
			var n := int(text) if text.strip_edges().is_valid_int() else 0
			if n <= 0:
				_say(false, "Số cần trừ phải lớn hơn 0.")
				return
			_ask_reason("Trừ %s %s của %s" % [_fmt(n), label, _p.display_name], func(reason: String) -> void:
				_send("money", {"field": field, "amount": n, "reason": reason})), "", false, cur)

## Hỏi lý do (bắt buộc — ghi vào nhật ký tài khoản), có lý do thì làm.
func _ask_reason(what: String, on_ok: Callable) -> void:
	SocialWindow.prompt(self, "Lý do: " + what, "Lý do (bắt buộc, ghi vào nhật ký của tài khoản)", func(text: String) -> void:
		var r := text.strip_edges()
		if r == "":
			_say(false, "Chưa nhập lý do — không làm gì.")
			return
		on_ok.call(r))

func _send(act: String, args: Dictionary) -> void:
	_say(true, "Đang gửi lệnh tới máy chủ...")
	GmManager.server_act({"id": str(_meta.get("id", "")), "name": _p.display_name}, act, args)

func _say(ok: bool, text: String) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", SocialUi.MUTED if ok else SocialUi.LABEL_RED)

## Chi tiết món + nút Xoá / Tháo (online). where: "bag" | "storage" | "equip".
func _detail(item: ItemInstance, where: String, part := -1) -> void:
	var actions := []
	if can_edit() and item.uid != "":
		var item_name := item.get_display_name()
		if where == "equip":
			actions.append(["⬇ Tháo vào hành trang", func() -> void:
				_ask_reason("Tháo %s của %s" % [item_name, _p.display_name], func(reason: String) -> void:
					_send("unequip", {"uid": item.uid, "reason": reason}))])
		actions.append(["🗑 Xoá món (%s)" % WHERE_NAMES.get(where, where), func() -> void:
			_ask_reason("XOÁ %s (%s) của %s" % [item_name, WHERE_NAMES.get(where, where), _p.display_name], func(reason: String) -> void:
				_send("item_del", {"uid": item.uid, "reason": reason}))])
	ItemDetailPopup.open(get_tree().current_scene, ItemText.build(item, _p, -1, part, true), actions, item)

func _build_equip() -> void:
	var open_btn := SocialUi.small_button("👤 Mở khung trang bị (hình nhân vật)")
	open_btn.pressed.connect(func() -> void:
		ViewEquipWindow.open_snapshot(get_tree().current_scene, ViewEquipService.snapshot_of_profile(_p)))
	_content.add_child(open_btn)
	if can_edit():
		_line("Bấm vào món để Tháo / Xoá.", SocialUi.MUTED)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 8)
	_content.add_child(grid)
	for part in Equipment.PART_NAMES:
		var item: ItemInstance = _p.equipment.get(part)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var slot := ItemSlotButton.new()
		slot.custom_minimum_size = Vector2(52, 52)
		slot.small_icons = true
		if item:
			slot.show_item(item, ItemText.build(item, _p, -1, part, true))
			slot.pressed.connect(func() -> void: _detail(item, "equip", part))
		else:
			slot.show_item(null, "", "Trống")
		row.add_child(slot)
		var l := SocialUi.label("%s\n%s" % [Equipment.PART_NAMES[part], item.get_display_name() if item else "—"],
			SocialUi.TEXT if item else SocialUi.MUTED, 12)
		l.custom_minimum_size.x = 170
		row.add_child(l)
		grid.add_child(row)

## Lưới đồ (ItemRoomView interactive = false: không kéo thả) + nút chọn túi / rương. Bấm món = chi tiết (+ Xoá khi online).
func _build_room(source: Object, bags: int, bag_label: String) -> void:
	var where := "storage" if source != _p else "bag"
	var view := ItemRoomView.new()
	view.interactive = false
	view.cell = 40
	var sel := HBoxContainer.new()
	sel.add_theme_constant_override("separation", 4)
	_content.add_child(sel)
	if can_edit():
		_line("Bấm vào món để Xoá.", SocialUi.MUTED)
	_content.add_child(view)
	view.setup(source, _p)
	view.item_pressed.connect(func(it: ItemInstance) -> void: _detail(it, where))
	for b in maxi(bags, 1):
		var count := 0
		for it: ItemInstance in source.inventory:
			if it.room_bag == b:
				count += 1
		var btn := SocialUi.small_button("%s %d (%d món)" % [bag_label, b + 1, count])
		btn.pressed.connect(func() -> void:
			view.bag = b
			view.rebuild())
		sel.add_child(btn)

func _build_skills() -> void:
	var sect := SectRegistry.get_by_id(_p.sect_id) if _p.sect_id != "" else null
	if sect == null:
		_line("Chưa vào môn phái.", SocialUi.MUTED)
	else:
		_line("Môn phái: %s  ·  Điểm kỹ năng chưa dùng: %d" % [sect.sect_name, _p.skill_points], SocialUi.GOLD)
	var shown := {}
	if sect:
		for s: SkillDefinition in sect.skills:
			if s.is_hidden:
				continue
			shown[s.id] = true
			var lv := int(_p.skill_levels.get(s.id, 0))
			_line("%s  —  cấp %d / %d" % [s.skill_name, lv, s.max_level], SocialUi.TEXT if lv > 0 else SocialUi.MUTED)
	for id in _p.skill_levels:
		if not shown.has(id):
			_line("%s  —  cấp %d (ngoài môn phái hiện tại)" % [str(id), int(_p.skill_levels[id])], SocialUi.MUTED)

## Nhật ký GM của TÀI KHOẢN này (mọi nhân vật) — lưu ở server tài khoản, không sửa / xoá được.
func _build_logs() -> void:
	if not bool(_meta.get("server", false)):
		_line("Nhật ký GM lưu ở máy chủ tài khoản — chỉ xem được khi online.", SocialUi.MUTED)
		return
	var reload := SocialUi.small_button("⟳ Tải lại nhật ký")
	reload.pressed.connect(func() -> void:
		_logs_state = ""
		_render()
		GmManager.server_act({"id": str(_meta.get("id", "")), "name": _p.display_name}, "logs"))
	_content.add_child(reload)
	if _logs_state == "":
		_line("Đang tải nhật ký...", SocialUi.MUTED)
		return
	if _logs_state != "ok":
		_line(_logs_state, SocialUi.LABEL_RED)
		return
	if _logs.is_empty():
		_line("GM chưa thao tác gì lên tài khoản này.", SocialUi.MUTED)
		return
	for e in _logs:
		if e is Dictionary:
			_line(log_text(e), SocialUi.TEXT)

## 1 dòng nhật ký: "#id  thời gian  ·  GM  ·  nhân vật  ·  việc  ·  lý do".
static func log_text(e: Dictionary) -> String:
	var d: Dictionary = e.get("detail", {}) if e.get("detail") is Dictionary else {}
	var what := str(e.get("action", ""))
	match what:
		"money_take":
			what = "Trừ %s %s (trước: %s)" % [_fmt(int(d.get("amount", 0))), str(d.get("field_name", d.get("field", ""))), _fmt(int(d.get("before", 0)))]
		"item_delete":
			what = "Xoá %s (%s)" % [str(d.get("item_name", "?")), WHERE_NAMES.get(str(d.get("where", "")), str(d.get("where", "")))]
		"item_unequip":
			what = "Tháo %s vào hành trang" % str(d.get("item_name", "?"))
	var at := local_time(str(e.get("created_at", "")))
	return "#%d  %s  ·  GM %s  ·  %s (%s)  ·  %s  ·  Lý do: %s" % [int(e.get("id", 0)), at, str(e.get("gm", "?")),
		str(e.get("character_name", "")), str(e.get("character_id", "")), what, str(e.get("reason", ""))]

## "2026-12-04T13:06:23.09Z" (UTC, server tài khoản) -> "2026-12-04 20:06:23" giờ máy.
static func local_time(iso: String) -> String:
	if iso.length() < 19:
		return iso
	var t := Time.get_unix_time_from_datetime_string(iso.left(19))
	t += int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	return Time.get_datetime_string_from_unix_time(t, true)
