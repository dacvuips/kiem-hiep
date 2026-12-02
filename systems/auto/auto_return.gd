class_name AutoReturn
extends RefCounted
## VÒNG "PHÙ VỀ THÀNH -> QUAY LẠI" CỦA AUTO.
##   1. Trong map, Auto gặp điều kiện "Dùng Thổ Địa Phù khi" -> go_to_town(): ghi VÉ QUAY LẠI (bản đồ, phòng train chung, toạ độ)
##      rồi dùng Thổ Địa Phù thật trong hành trang (ItemConsumer, như người chơi bấm "Về Thành") -> về Character Hub.
##   2. Character Hub mở -> on_hub_ready(): đếm ngược COUNTDOWN_SEC (có nút Huỷ) — chỗ này sau sẽ chen các bước Hậu cần
##      (rút tiền, bán, sửa, cất, mua dược) — rồi go_back(): vào lại đúng bản đồ, ưu tiên ĐÚNG PHÒNG cũ (vào bằng ID nên không bị
##      chặn chờ 30 phút); phòng đã đóng / đầy thì tạo phòng mới cùng bản đồ. Không có điểm cũ (hoặc tắt "Quay lại điểm cũ") thì
##      vào "Bản đồ luyện công" đã chọn.
##   3. Vào map xong -> AutoController thấy vé "arriving" đúng bản đồ: bật lại auto + đi bộ về toạ độ cũ (take_arrival()).
## Vé chỉ nằm trong bộ nhớ (static) — tắt game là thôi, không lưu file. Online mọi bước vẫn là thao tác bình thường của người chơi
## (dùng vật phẩm, vào phòng) nên server kiểm như thường.

const COUNTDOWN_SEC := 5.0
## Vào map rồi chờ chừng này giây (bản đồ + lưới tìm đường nạp xong, online đã nhận vị trí) mới bật auto đi về điểm cũ.
const ARRIVE_SETTLE_SEC := 2.0

const STATE_TOWN := "town"
const STATE_ARRIVING := "arriving"

## {state, entry (map đã vào, bỏ "field"), room, password, map_id, tier, stars, dir, feet, train (true = vào Bản đồ luyện công)}
static var ticket: Dictionary = {}
static var _arrive_seen_ms := 0

## Các loại bản đồ KHÔNG quay lại được (trận PK, chiến trường, sự kiện, ải thử thách, boss...) — chỉ map luyện công / Địa Ngục.
const NO_RETURN_KEYS := ["pk", "battle", "arena", "pubg", "pubg_online", "lonxon_online", "brawl", "boss", "thu_thanh_mode",
	"challenge", "city_war", "tong_kim_lol", "linh_lung_thap", "linh_lung_prep", "phong_lang_do", "escort", "viem_de", "da_tau", "tu_qua_nhai"]

## Bản đồ đang đứng có quay lại được không (map luyện công thường / Địa Ngục).
static func can_return_here() -> bool:
	if GameManager.current_stage != null:
		return false
	var fm: Dictionary = GameManager.field_map
	if fm.is_empty() or not fm.has("id"):
		return false
	for k in NO_RETURN_KEYS:
		if fm.has(k) and _truthy(fm[k]):
			return false
	var action: Dictionary = fm.get("field", {}).get("action", {})
	if str(action.get("op", "")) == "boss" or str(action.get("guild", "")) != "":
		return false
	return true

static func _truthy(v: Variant) -> bool:
	if v == null:
		return false
	if v is bool:
		return v
	if v is int or v is float:
		return v != 0
	if v is String:
		return v != ""
	if v is Dictionary or v is Array:
		return not v.is_empty()
	return true

static func find_town_portal(profile: PlayerProfile) -> ItemInstance:
	if profile == null:
		return null
	for it in profile.inventory:
		if ItemConsumer.is_town_portal(it):
			return it
	return null

## Map "Bản đồ luyện công" đã chọn ({} = chưa chọn / không có / chưa đủ cấp).
static func train_map_entry(s: AutoSettings, profile: PlayerProfile) -> Dictionary:
	var id_text := s.train_map.strip_edges()
	if not s.train_map_on or not id_text.is_valid_float():
		return {}
	var m := MapCatalog.get_by_id(int(float(id_text)))
	if m.is_empty() or not MapCatalog.is_playable(m):
		return {}
	if profile != null and not AccountApi.is_gm() \
			and profile.level < MapCatalog.min_level_for_tier(MapCatalog.tier_of_level(int(m.get("level", 1)))):
		return {}
	return m

## Auto gặp điều kiện phù: dùng Thổ Địa Phù thật + ghi vé quay lại. false = không có phù (người gọi dừng auto tại chỗ như cũ).
static func go_to_town(player: Node2D, s: AutoSettings, feet: Vector2, reason: String = "") -> bool:
	var profile := GameManager.local_profile
	var tdp := find_town_portal(profile)
	if tdp == null:
		return false
	ticket = make_ticket(s, profile, feet)
	if not ticket.is_empty():
		ticket["reason"] = reason
	var res := ItemConsumer.use_item(profile, tdp, player, player.get_tree().current_scene)
	if not bool(res.get("exit_to_hub", false)):
		ticket = {}
		return false
	return true

## Vé quay lại: điểm cũ (nếu bật "Quay lại điểm cũ" và bản đồ quay lại được), không thì Bản đồ luyện công; {} = ở lại thành.
static func make_ticket(s: AutoSettings, profile: PlayerProfile, feet: Vector2) -> Dictionary:
	if s.return_to_spot and can_return_here():
		var fm: Dictionary = GameManager.field_map
		var entry: Dictionary = fm.duplicate(true)
		entry.erase("field")
		var action: Dictionary = fm.get("field", {}).get("action", {})
		var room := ""
		var fc: Node = (Engine.get_main_loop() as SceneTree).get_first_node_in_group("field_client")
		if fc != null and "room_id" in fc:
			room = str(fc.get("room_id"))
		var spot: Vector2 = s.anchor if s.anchor_active() else feet
		return {"state": STATE_TOWN, "entry": entry, "room": room, "password": str(action.get("password", "")),
			"map_id": int(action.get("map_id", fm.get("id", 0))), "tier": int(action.get("tier", 0)), "stars": int(action.get("stars", 0)),
			"online_room": fm.has("field"), "dir": str(fm.get("dir", "")), "feet": [spot.x, spot.y], "train": false}
	var m := train_map_entry(s, profile)
	if not m.is_empty():
		return {"state": STATE_TOWN, "entry": m.duplicate(true), "room": "", "password": "", "map_id": int(m.get("id", 0)),
			"tier": 0, "stars": 0, "online_room": false, "dir": str(m.get("dir", "")), "feet": [], "train": true}
	return {}

static func has_town_ticket() -> bool:
	return str(ticket.get("state", "")) == STATE_TOWN

static func cancel() -> void:
	ticket = {}

## Lý do PHẢI ở lại thành ("" = quay lại được): điều kiện ĐÃ làm auto phù vẫn còn (chưa có Hậu cần tự mua/bán/sửa/cất) —
## quay lại thì phù tiếp ngay, đốt phù vô ích.
static func stay_reason(s: AutoSettings, profile: PlayerProfile) -> String:
	if profile == null:
		return ""
	match str(ticket.get("reason", "")):
		"Hết bình sinh lực":
			if s.hp_on and not _has(profile, func(it: ItemInstance) -> bool: return PotionEffect.heals(it)):
				return "Hết bình sinh lực"
		"Hết bình nội lực":
			if s.mp_on and not _has(profile, func(it: ItemInstance) -> bool: return PotionEffect.restores_mana(it)):
				return "Hết bình nội lực"
		"Hành trang đầy":
			if profile.find_free_spot_any(Vector2i.ONE).x < 0:
				return "Hành trang đầy"
		"Độ bền trang bị thấp":
			for it in profile.equipment.values():
				var item := it as ItemInstance
				if ItemDurability.has_durability(item) and item.durability * 100.0 / item.get_max_durability() < s.tdp_low_dura:
					return "Độ bền trang bị thấp"
	return ""

static func _has(profile: PlayerProfile, pred: Callable) -> bool:
	for it in profile.inventory:
		if pred.call(it):
			return true
	return false

## Character Hub vừa mở: có vé thì hiện bảng đếm ngược + nút Huỷ, hết giờ thì quay lại map. Điều kiện phù vẫn còn thì ở lại thành.
static func on_hub_ready(hub: Node) -> void:
	if not has_town_ticket():
		return
	var profile := GameManager.local_profile
	var stay := stay_reason(profile.get_auto_settings() if profile else AutoSettings.new(), profile)
	if stay != "":
		cancel()
		if profile:
			profile.add_auto_log("Ở lại thành — %s (chưa có Hậu cần tự động)" % stay, "tdp")
		_hub_toast(hub, "Auto: %s — ở lại thành. Bổ sung rồi vào map bật auto lại." % stay)
		return
	var map_name := str(ticket.get("entry", {}).get("name", "bản đồ"))
	var panel := GameUi.panel()      ## khung / nút chung của game (GameUi)
	panel.name = "AutoReturnPanel"
	panel.top_level = true
	panel.z_index = 100
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	var label := GameUi.label("", GameUi.GOLD)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	box.add_child(label)
	var cancel_btn := GameUi.button("Huỷ")
	box.add_child(cancel_btn)
	hub.add_child(panel)
	var left := [COUNTDOWN_SEC]
	var refresh := func() -> void:
		label.text = "Auto: quay lại %s sau %d giây" % [map_name, ceili(left[0])]
		var vp := hub.get_viewport().get_visible_rect().size
		panel.position = Vector2((vp.x - panel.get_combined_minimum_size().x) * 0.5, 24)
	refresh.call()
	var timer := Timer.new()
	timer.wait_time = 1.0
	hub.add_child(timer)
	cancel_btn.pressed.connect(func() -> void:
		cancel()
		timer.stop()
		panel.queue_free())
	timer.timeout.connect(func() -> void:
		left[0] -= 1.0
		if not has_town_ticket():
			timer.stop()
			panel.queue_free()
			return
		if left[0] > 0.0:
			refresh.call()
			return
		timer.stop()
		label.text = "Auto: đang vào lại %s..." % map_name
		cancel_btn.disabled = true
		go_back(hub))
	timer.start()

## Vào lại bản đồ theo vé (ưu tiên đúng phòng cũ). Lỗi thì báo ở Hub và bỏ vé.
static func go_back(hub: Node) -> void:
	if not has_town_ticket():
		return
	var entry: Dictionary = (ticket.get("entry", {}) as Dictionary).duplicate(true)
	if entry.is_empty() or not MapCatalog.is_playable(entry):
		_hub_toast(hub, "Auto: không vào lại được bản đồ — dừng ở thành.")
		cancel()
		return
	var online := MapSelectWindow._online() and not GameModeManager.is_offline()
	var train := bool(ticket.get("train", false))
	if train and GameModeManager.is_offline():
		entry["survivor_mode"] = true    ## như bấm Vào ở màn Vượt Ải lúc chơi offline
		entry["no_monsters"] = true
	if online and (bool(ticket.get("online_room", false)) or train):
		var st := await _fetch_field()
		if not is_instance_valid(hub) or not has_town_ticket():
			return
		if not st.is_empty():
			var room := _find_room(st, str(ticket.get("room", "")))
			if not room.is_empty() and MapSelectWindow.join_problem(room, str(room.get("id", ""))) == "":
				entry["field"] = {"server": MapSelectWindow._field_server(st, room), "action": {"op": "join", "room": str(room["id"]),
					"map_id": int(room["map_id"]), "tier": int(room.get("tier", 0)), "password": str(ticket.get("password", "")),
					"via_id": true}}
			else:
				## Phòng cũ đã đóng (chủ phòng rời) / đầy: mở phòng mới cùng bản đồ (Thường / Địa Ngục cùng số sao).
				entry["field"] = {"server": MapSelectWindow._field_server(st), "action": {"op": "create",
					"map_id": int(ticket.get("map_id", entry.get("id", 0))), "tier": int(ticket.get("tier", 0)),
					"stars": int(ticket.get("stars", 0)), "password": "", "is_host": true}}
	ticket["state"] = STATE_ARRIVING
	ticket["dir"] = str(entry.get("dir", ticket.get("dir", "")))
	_arrive_seen_ms = 0
	MapChatHelper._execute_enter_map(entry, hub.get_tree())

static func _fetch_field() -> Dictionary:
	var r: Dictionary = await AccountApi.field(ServerSelectScreen.selected_server_id)
	if not r.ok or not r.data is Dictionary or not (r.data.get("open", false) == true):
		return {}
	return r.data

static func _find_room(st: Dictionary, id: String) -> Dictionary:
	if id == "":
		return {}
	for r in st.get("rooms", []):
		if r is Dictionary and str(r.get("id", "")) == id and str(r.get("kind", "")) == "":
			return r
	return {}

static func _hub_toast(hub: Node, msg: String) -> void:
	if is_instance_valid(hub) and hub.has_method("_show_toast"):
		hub._show_toast(msg, true)

## Gọi mỗi frame từ AutoController khi auto đang tắt. Vé "arriving" + đang đứng đúng bản đồ của vé + đã chờ ổn định
## -> trả về {"feet": Vector2 | INF} và bỏ vé (bật lại auto). {} = chưa / không có gì. Đứng ở bản đồ khác -> bỏ vé.
static func take_arrival() -> Dictionary:
	if str(ticket.get("state", "")) != STATE_ARRIVING:
		return {}
	var w := VltkWorld.current
	if w == null or not is_instance_valid(w):
		return {}
	var want := str(ticket.get("dir", ""))
	if want != "" and w.map_dir != want:
		cancel()          ## người chơi đã sang bản đồ khác: thôi quay lại
		return {}
	var now := Time.get_ticks_msec()
	if _arrive_seen_ms == 0:
		_arrive_seen_ms = now
		return {}
	if now - _arrive_seen_ms < int(ARRIVE_SETTLE_SEC * 1000.0):
		return {}
	var feet := Vector2.INF
	var f: Array = ticket.get("feet", [])
	if f.size() >= 2:
		feet = Vector2(float(f[0]), float(f[1]))
	cancel()
	return {"feet": feet}
