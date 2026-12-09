extends CanvasLayer
class_name FieldClient
## Phía game của PHÒNG TRAIN CHUNG (FieldServer ở server): Main thêm node này khi vào map luyện công / Địa Ngục từ màn Vượt Ải lúc
## đã đăng nhập — GameManager.field_map.field = {server, action: {op: "create" {map_id, tier, stars} | "join" {room, map_id, tier}}}.
##   - Kết nối field server xong -> gửi tạo phòng / vào phòng.
##   - Khung sát góc trên-trái màn hình: "Phòng #ID" + nút Sao chép (đưa ID cho bạn bè nhập ở màn Vượt Ải), tên map, số người / tối đa.
##   - Vào phòng người khác bị từ chối ngay lần đầu (sai ID / mật khẩu, phòng đầy...): báo lý do rồi về Character Hub.
##   - Đang chơi mà mất phòng (chủ phòng rời / rớt mạng -> mã "field_end", hoặc gửi lại lệnh sau khi nối lại bị từ chối):
##     KHÔNG chuyển ngoại tuyến (online chỉ tin server) — tự kết nối lại và mở phòng mới trên cùng map (mình làm chủ), thử tối đa
##     MAX_RECOVER lần, mỗi lần cách RECOVER_DELAY giây; hết lượt thì hiện nút "Kết nối lại" / "Về thành".
##   - Rớt mạng thường: NetWorldSync tự nối lại (5 giây/lần), nối xong FieldClient gửi lại lệnh vào phòng.

const HUB_SCENE := "res://ui/character_hub/CharacterHub.tscn"
const LEAVE_DELAY := 3.0
const RECOVER_DELAY := 3.0
const MAX_RECOVER := 5
const MapChatHelper = preload("res://systems/map_chat_helper.gd")

var field := {}
var room_id := ""
var _title: Label
var _panel: Control   ## khung tên phòng / ID / số người góc trên-trái
var _info: Label
var _copy: Button
var _share: Button
var _leaving := false
var _joined_successfully := false
var _recorded_exit := false
var _recover_tries := 0
var _recover_in := -1.0        ## > 0: đang đếm ngược tới lần thử lại kế tiếp
var _recovering := false
var _retry_box: HBoxContainer  ## nút "Kết nối lại" / "Về thành" khi hết lượt tự thử

func can_show_room_id() -> bool:
	var action: Dictionary = field.get("action", {})
	var op: String = str(action.get("op", ""))
	if op == "fruit":
		return false
	if op == "create" or bool(action.get("is_host", false)):
		return true
	if bool(action.get("via_id", false)):
		return true
	if bool(action.get("from_room_list", false)):
		return false
	return op == "create"

func is_training_field() -> bool:
	var action: Dictionary = field.get("action", {})
	if str(action.get("op", "")) == "fruit":
		return false
	if str(action.get("op", "")) == "boss" or GameManager.field_map.has("boss"):
		return false
	if str(action.get("guild", "")) != "":
		return false
	return true

func _record_exit_once() -> void:
	if _recorded_exit:
		return
	_recorded_exit = true
	if _joined_successfully and is_training_field():
		GameManager.record_training_exit()

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE or what == NOTIFICATION_EXIT_TREE:
		_record_exit_once()

## Chiều cao (xấp xỉ) khung ID phòng góc trên-trái — main.gd đẩy hàng nút debug xuống dưới mức này.
const HUD_HEIGHT := 72.0

static func create(field_entry: Dictionary) -> FieldClient:
	var f := FieldClient.new()
	f.field = field_entry
	return f

## Ngang: góc trên-trái cạnh huy hiệu 18+ (thanh máu nằm giữa trên). Dọc: thanh máu nằm ngay góc đó -> xuống dưới hàng
## Luyện Công / GM (main.gd đặt hàng đó tới y = 104).
const PORTRAIT_PANEL_POS := Vector2(12.0, 112.0)

func _place_panel() -> void:
	if _panel == null or not is_instance_valid(_panel):
		return
	var pos := PORTRAIT_PANEL_POS if GameSettings.portrait() else Vector2(68.0, 8.0)
	_panel.offset_left = pos.x
	_panel.offset_top = pos.y
	_panel.offset_right = pos.x
	_panel.offset_bottom = pos.y

func _exit_tree() -> void:
	HudLayout.remove_listener(_place_panel)

func _ready() -> void:
	add_to_group("field_client")
	layer = 20
	_build_hud()
	NetClient.connected_to_world.connect(func(_eid: int, _feet: Vector2, _name: String) -> void: _send_action())
	NetClient.field_message.connect(_on_message)
	NetClient.disconnected.connect(_on_disconnected)
	if NetClient.is_in_world():
		_send_action()

func _send_action() -> void:
	var action: Dictionary = field.get("action", {})
	var args := {"map_id": int(action.get("map_id", 0)), "tier": int(action.get("tier", 0)), "stars": int(action.get("stars", 0)),
		"room": str(action.get("room", "")), "guild": str(action.get("guild", "")),
		"boss_id": int(action.get("boss_id", 0)), "boss_name": str(action.get("boss_name", "")),
		"password": str(action.get("password", ""))}
	if action.has("spawn_coord"):
		args["spawn_coord"] = action["spawn_coord"]
	var op_type: int = FieldServer.OP_CREATE
	if str(action.get("op", "")) == "join":
		op_type = FieldServer.OP_JOIN
	elif str(action.get("op", "")) == "guild":
		op_type = FieldServer.OP_GUILD
	elif str(action.get("op", "")) == "boss":
		op_type = FieldServer.OP_BOSS
	if str(action.get("op", "")) == "fruit":
		op_type = FieldServer.OP_FRUIT
	NetClient.send_field(op_type, args)

func _on_message(msg: Dictionary) -> void:
	match str(msg.get("op", "")):
		"room":
			room_id = str(msg.get("id", ""))
			_joined_successfully = true
			var was_recovering := _recovering
			_end_recover()
			_show(msg)
			if _is_fruit():
				_say("Đã vào bản đồ hái quả chung — mọi người cùng một map.")
				return
			if was_recovering:
				_say("Đã kết nối lại máy chủ — vào phòng #%s." % room_id if can_show_room_id() else "Đã kết nối lại máy chủ.")
				return
			if str(msg.get("boss_name", "")) != "" or bool(msg.get("is_boss", false)) or str(field.get("action", {}).get("op", "")) == "boss":
				var bname: String = str(msg.get("boss_name", field.get("action", {}).get("boss_name", "Boss")))
				_say("Đã vào map Boss: %s! Chiến trường tự do, hỗ trợ PK." % bname)
			elif str(msg.get("guild", "")) != "":
				_say("Chào mừng đến Tổng Đà Bang Hội - %s!" % msg.get("guild"))
			elif str(field.get("action", {}).get("op", "")) == "join":
				if can_show_room_id():
					_say("Đã vào phòng #%s của %s." % [room_id, msg.get("host", "?")])
				else:
					_say("Đã vào phòng của %s." % msg.get("host", "?"))
			else:
				if can_show_room_id():
					_say("Phòng #%s — đưa ID này cho bạn bè để vào train chung." % room_id)
				else:
					_say("Đã tạo phòng thành công.")
		"state":
			_show(msg)
		"reject":
			var why := str(msg.get("msg", "Không vào được phòng."))
			if str(field.get("action", {}).get("op", "")) == "join" and not _joined_successfully:
				_back_to_hub(why)   ## vào phòng người khác bị từ chối (sai mật khẩu, đầy, đã đóng): về Hub, không chơi một mình map của họ
			else:
				_recover(why)

## Map hái Quả Huy Hoàng: 1 bản chung cố định cho mọi người (như chiến trường), không phải phòng của riêng ai.
func _is_fruit() -> bool:
	return str(field.get("action", {}).get("op", "")) == "fruit"

func _show(s: Dictionary) -> void:
	if _is_fruit():
		var people: Array = s.get("members", [])
		_title.text = str(s.get("name", "Quả Huy Hoàng"))
		_info.text = "Bản đồ chung  ·  %d người đang ở đây" % people.size()
		_info.tooltip_text = ", ".join(people)
		_copy.visible = false
		if _share:
			_share.visible = false
		return
	var boss_name: String = str(s.get("boss_name", ""))
	if boss_name != "" or s.get("is_boss", false):
		_title.text = "Săn Boss: %s" % (boss_name if boss_name != "" else str(s.get("name", "Boss Hoàng Kim")))
		var members: Array = s.get("members", [])
		_info.text = "%d cao thủ đang khiêu chiến (Chế độ PK tự do)" % members.size()
		_info.tooltip_text = ", ".join(members)
		_copy.visible = false
		return
	var guild: String = str(s.get("guild", ""))
	if guild != "":
		_title.text = "Tổng Đà: %s" % guild
		var members: Array = s.get("members", [])
		_info.text = "%s  ·  %d thành viên đang ở Tổng Đà" % [guild, members.size()]
		_info.tooltip_text = ", ".join(members)
		_copy.visible = false
		return
	if not can_show_room_id():
		_title.text = "Phòng Luyện Công"
		_copy.visible = false
		if _share:
			_share.visible = false
	else:
		_title.text = ("Phòng #%s 🔒" if bool(s.get("locked", false)) else "Phòng #%s") % s.get("id", room_id)
		_copy.visible = true
		_copy.disabled = room_id == ""
		if _share:
			_share.visible = true
			_share.disabled = room_id == ""
	var stars := int(s.get("stars", 0))
	var where := str(s.get("name", ""))
	if stars > 0:
		where += " · Tinh Anh %d★" % stars
	var members: Array = s.get("members", [])
	_info.text = "%s  ·  %d/%d người  ·  Chủ: %s" % [where, members.size(), int(s.get("max", FieldServer.MAX_MEMBERS)), s.get("host", "?")]
	_info.tooltip_text = ", ".join(members)
	if can_show_room_id():
		_copy.disabled = room_id == ""
		if _share:
			_share.disabled = room_id == ""

func _on_disconnected(code: String, message: String) -> void:
	if code == "field_end":
		_recover(message if message != "" else "Phòng đã đóng.")
	elif not _leaving and _retry_box != null and not _retry_box.visible:
		## Rớt mạng thường: NetWorldSync tự nối lại, ở đây chỉ báo trạng thái.
		_info.text = "Mất kết nối máy chủ — đang tự kết nối lại…"

func _copy_id() -> void:
	if room_id == "":
		return
	DisplayServer.clipboard_set(room_id)
	_say("Đã sao chép ID phòng %s." % room_id)

func _share_chat() -> void:
	if room_id == "":
		return
	MapChatHelper.share_room_to_chat(room_id, self)

## Mất phòng giữa chừng (phòng đóng / bị từ chối khi gửi lại): ở lại map, tự kết nối lại và vào phòng mới sau RECOVER_DELAY giây.
## Hết MAX_RECOVER lượt -> hiện nút "Kết nối lại" / "Về thành". Không bao giờ chuyển sang tự sinh quái ngoại tuyến.
func _recover(reason: String) -> void:
	if _leaving or not is_inside_tree():
		return
	_recovering = true
	_recover_tries += 1
	room_id = ""
	_copy.disabled = true
	if _share:
		_share.disabled = true
	if _recover_tries > MAX_RECOVER:
		_recover_in = -1.0
		_info.text = "%s — chưa kết nối lại được." % reason
		_retry_box.visible = true
		_say("Chưa kết nối lại được phòng — bấm \"Kết nối lại\" hoặc \"Về thành\".")
		return
	_switch_to_own_room()
	_recover_in = RECOVER_DELAY
	_info.text = "%s — đang kết nối lại (lần %d/%d)…" % [reason, _recover_tries, MAX_RECOVER]
	if _recover_tries == 1:
		_say("%s Đang tự kết nối lại…" % reason)

## Phòng cũ đã mất: phòng train thường đổi lệnh "vào phòng #ID" thành "mở phòng mới" trên cùng map (mình làm chủ, không mật khẩu).
## Tổng Đà / Boss giữ nguyên lệnh (server tự gom người cùng bang / cùng boss vào lại).
func _switch_to_own_room() -> void:
	var action: Dictionary = field.get("action", {})
	if str(action.get("op", "")) != "join":
		return
	action["op"] = "create"
	action["is_host"] = true
	action["room"] = ""
	action["password"] = ""
	if int(action.get("stars", 0)) <= 0:
		action["stars"] = int((GameManager.field_map.get("hell", {}) as Dictionary).get("stars", 0))
	field["action"] = action
	_title.text = "Đang mở phòng…"

func _attempt_recover() -> void:
	if NetClient.is_in_world():
		_send_action()
	elif NetWorldSync.current != null and is_instance_valid(NetWorldSync.current):
		NetWorldSync.current.reconnect_now()   ## nối xong -> connected_to_world -> _send_action()
	## Không có hồi âm "room": phòng đóng / bị từ chối lại thì gọi _recover lần nữa; rớt mạng thì NetWorldSync tự thử tiếp.

func _end_recover() -> void:
	_recovering = false
	_recover_tries = 0
	_recover_in = -1.0
	if _retry_box:
		_retry_box.visible = false

func _process(delta: float) -> void:
	if _recover_in > 0.0:
		_recover_in -= delta
		if _recover_in <= 0.0:
			_recover_in = -1.0
			_attempt_recover()

func _on_retry_pressed() -> void:
	_recover_tries = 0
	_retry_box.visible = false
	_recover("Đang thử lại")

func _on_home_pressed() -> void:
	if _leaving:
		return
	_leaving = true
	_recover_in = -1.0
	_record_exit_once()
	NetClient.disconnect_from_server()
	get_tree().paused = false
	var transition: Node = get_tree().root.get_node_or_null("SceneTransition")
	if transition != null and transition.has_method("change_scene"):
		transition.change_scene(HUB_SCENE, "Về Thành")
	else:
		get_tree().change_scene_to_file(HUB_SCENE)

## Báo lý do, chờ LEAVE_DELAY giây rồi ngắt mạng và về Character Hub.
func _back_to_hub(message: String) -> void:
	if _leaving or not is_inside_tree():
		return
	_record_exit_once()
	_leaving = true
	_title.text = "Không vào được phòng"
	_info.text = message
	_copy.visible = false
	if _share:
		_share.visible = false
	_say(message)
	await get_tree().create_timer(LEAVE_DELAY).timeout
	if not is_inside_tree():
		return
	NetClient.disconnect_from_server()
	get_tree().paused = false
	var transition: Node = get_tree().root.get_node_or_null("SceneTransition")
	if transition != null and transition.has_method("change_scene"):
		transition.change_scene(HUB_SCENE, "Về Thành")
	else:
		get_tree().change_scene_to_file(HUB_SCENE)

func _say(text: String) -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player and player.has_method("notify"):
		player.notify(text)

func _build_hud() -> void:
	var action: Dictionary = field.get("action", {})
	var is_boss: bool = str(action.get("op", "")) == "boss" or GameManager.field_map.has("boss")
	var panel := PanelContainer.new()
	var bare := StyleBoxEmpty.new()   ## không nền / viền — chỉ giữ lề chữ
	bare.content_margin_left = 6
	bare.content_margin_top = 2
	bare.content_margin_right = 6
	bare.content_margin_bottom = 2
	panel.add_theme_stylebox_override("panel", bare)
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_panel = panel
	_place_panel()
	add_child(panel)
	HudLayout.add_listener(_place_panel)   ## đổi ngang <-> dọc thì đổi chỗ
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	box.add_child(head)
	if is_boss:
		var bname: String = str(action.get("boss_name", "Boss Hoàng Kim"))
		_title = GameUi.label("Săn Boss: %s" % bname, GameUi.GOLD, 16)
		head.add_child(_title)
		_copy = SocialUi.small_button("Sao chép")
		_copy.visible = false
		head.add_child(_copy)
		_info = GameUi.label("Chiến trường săn Boss liên đấu (Hỗ trợ PK)", SocialUi.TEXT, 12)
		_info.mouse_filter = Control.MOUSE_FILTER_STOP
		box.add_child(_info)
	else:
		_title = GameUi.label("Phòng Luyện Công" if not can_show_room_id() else "Đang mở phòng…", GameUi.GOLD, 16)
		head.add_child(_title)
		_copy = SocialUi.small_button("Sao chép")
		_copy.tooltip_text = "Sao chép ID phòng để gửi cho bạn bè"
		_copy.disabled = true
		_copy.visible = can_show_room_id()
		_copy.pressed.connect(_copy_id)
		head.add_child(_copy)
		_share = SocialUi.small_button("Gắn chat")
		_share.tooltip_text = "Gắn ID phòng vào khung chat để rủ bạn bè"
		_share.disabled = true
		_share.visible = can_show_room_id()
		_share.pressed.connect(_share_chat)
		head.add_child(_share)
		_info = GameUi.label("", SocialUi.TEXT, 12)
		_info.mouse_filter = Control.MOUSE_FILTER_STOP
		box.add_child(_info)
	## Hết lượt tự kết nối lại: cho người chơi tự chọn thử lại hay về thành (ẩn khi đang chơi bình thường).
	_retry_box = HBoxContainer.new()
	_retry_box.add_theme_constant_override("separation", 8)
	_retry_box.visible = false
	box.add_child(_retry_box)
	var retry := SocialUi.small_button("Kết nối lại")
	retry.pressed.connect(_on_retry_pressed)
	_retry_box.add_child(retry)
	var home := SocialUi.small_button("Về thành")
	home.pressed.connect(_on_home_pressed)
	_retry_box.add_child(home)
