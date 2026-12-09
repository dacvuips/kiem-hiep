extends SocialWindow
class_name HuyHoangWindow
## Chọn map hái Quả Huy Hoàng: nhóm theo bậc quả, mỗi thẻ có ảnh bản đồ, số điểm mọc và đồng hồ đếm ngược / đang diễn ra.
## Luật ở HuyHoang; vào map: on_play(entry) (đã đăng nhập thì vào phòng chung của map trên field server).

const CARD_W := 210.0
const IMG_H := 112.0
const LIVE := Color(0.35, 0.95, 0.5)

var _profile: PlayerProfile
var _on_play: Callable
var _status: Label
var _used: Label
var _cards: Array = []     ## [map_id, Label trạng thái, PanelContainer]
var _busy := false

static func open(host: Node, profile: PlayerProfile, on_play: Callable = Callable()) -> SocialWindow:
	var script: GDScript = load("res://ui/events/huy_hoang_window.gd")
	var win: SocialWindow = script.new(profile, on_play)
	return SocialWindow.present(host, win, &"huy_hoang")

func _init(profile: PlayerProfile = null, on_play: Callable = Callable()) -> void:
	super._init("Quả Huy Hoàng & Quả Hoàng Kim", "Mỗi ngày 12:00 và 20:00 · 30 phút · búp 5 phút thì ra quả", 920.0)
	_profile = profile
	_on_play = on_play

	var head := GameUi.panel(GameUi.PANEL)
	body.add_child(head)
	var hb := VBoxContainer.new()
	hb.add_theme_constant_override("separation", 3)
	head.add_child(hb)
	_status = SocialUi.label("", SocialUi.GOLD, 15)
	hb.add_child(_status)
	_used = SocialUi.label("", SocialUi.TEXT, 12)
	_used.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hb.add_child(_used)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 380)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)

	var mine := HuyHoang.level_tier(profile.level) if profile else 1
	## Bậc hợp cấp mình lên đầu, rồi Hoàng Kim, rồi các bậc còn lại.
	var order := [mine, 4]
	for t in [1, 2, 3]:
		if t != mine:
			order.append(t)
	for tier in order:
		var title: String = HuyHoang.TIER_NAMES[tier]
		var fits: bool = profile != null and (profile.level >= 120 if tier == 4 else tier == mine)
		list.add_child(SocialUi.label(title + ("  ✦ hợp cấp của bạn" if fits else ""), SocialUi.GOLD if fits else SocialUi.MUTED, 14))
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 8)
		flow.add_theme_constant_override("v_separation", 8)
		list.add_child(flow)
		for m in HuyHoang.maps():
			if int(m["tier"]) == tier:
				flow.add_child(_make_card(m))

	var timer := Timer.new()
	timer.wait_time = 1.0
	timer.autostart = true
	timer.timeout.connect(_tick)
	add_child(timer)
	_tick()

func _make_card(m: Dictionary) -> Control:
	var id := int(m["id"])
	var card := GameUi.panel(GameUi.PANEL)
	card.custom_minimum_size = Vector2(CARD_W, 0)
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var press := {"at": Vector2.INF}
	card.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
			if ev.pressed:
				press.at = ev.global_position
			elif ev.global_position.distance_to(press.at) < 12.0:   ## vuốt để cuộn thì không vào map
				_enter(id))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(v)
	var img := TextureRect.new()
	img.texture = MapCatalog.minimap_texture(HuyHoang.map_entry(id))
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	img.custom_minimum_size = Vector2(CARD_W - 16.0, IMG_H)
	img.clip_contents = true
	img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(img)
	var count: int = (m["points"] as Array).size()
	var extra := "  · chỉ 12:00" if (m["hours"] as Array).size() == 1 else ""
	for pair in [[str(m["name"]), SocialUi.TEXT, 14], ["%d điểm mọc quả%s" % [count, extra], SocialUi.MUTED, 11]]:
		var l := SocialUi.label(pair[0], pair[1], pair[2])
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(l)
	var st := SocialUi.label("", SocialUi.MUTED, 11)
	st.mouse_filter = Control.MOUSE_FILTER_IGNORE
	st.custom_minimum_size = Vector2(CARD_W - 16.0, 30)
	st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(st)
	_cards.append([id, st])
	return card

func _tick() -> void:
	var now := int(HuyHoang.time())
	var live := false
	var soonest := 1 << 62
	for c in _cards:
		var id: int = c[0]
		var running := not HuyHoang.session(id, now).is_empty()
		live = live or running
		soonest = mini(soonest, HuyHoang.next_start(id, now))
		var l: Label = c[1]
		l.text = HuyHoang.status_text(id, now)
		l.add_theme_color_override("font_color", LIVE if running else SocialUi.MUTED)
	_status.text = "● Đang diễn ra — bấm bản đồ để vào hái" if live else "Đợt tiếp theo bắt đầu sau %s" % HuyHoang.clock(soonest - now)
	_status.add_theme_color_override("font_color", LIVE if live else SocialUi.GOLD)
	if _profile:
		_used.text = "Hôm nay đã ăn: Huy Hoàng %d/%d · Hoàng Kim %d/%d. Quả hái được nằm trong hành trang (hạn %d ngày), bấm Dùng để ăn." % [
			HuyHoang.counter(_profile, "eat", now), HuyHoang.EAT_LIMIT, HuyHoang.counter(_profile, "gold", now), HuyHoang.GOLD_LIMIT,
			HuyHoang.EXPIRE_DAYS]

func _enter(map_id: int) -> void:
	if _busy or not _on_play.is_valid():
		return
	var entry := HuyHoang.map_entry(map_id)
	if GameModeManager.is_online():
		_busy = true
		var r: Dictionary = await AccountApi.field(ServerSelectScreen.selected_server_id)
		if not is_inside_tree():
			return
		_busy = false
		if not r.ok or not r.data is Dictionary or not (r.data.get("open", false) == true):
			SocialWindow.info(self, "Quả Huy Hoàng", "Máy chủ bản đồ chưa mở, hãy thử lại sau.")
			return
		## Vào đúng tiến trình đang giữ phòng của map này nếu có (để mọi người thấy chung quả).
		var room := {}
		for x in r.data.get("rooms", []):
			if str(x.get("kind", "")) == "fruit" and int(x.get("map_id", 0)) == map_id:
				room = x
		entry["field"] = {"server": MapSelectWindow._field_server(r.data, room), "action": {"op": "fruit", "map_id": map_id}}
	var play := _on_play
	queue_free()
	play.call(entry)
