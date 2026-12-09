extends CanvasLayer
class_name HuyHoangField
## Phía máy chơi của map hái Quả Huy Hoàng (Main thêm khi GameManager.field_map.huy_hoang): hiện búp / quả ở điểm mọc,
## khung đếm ngược, nút Hái / Tới quả gần nhất. Online: FieldServer giữ quả đã hái và quyết định; offline: tự tính.

const ART := "res://assets/events/huy_hoang/"

var map_id := 0
var _online := false
var _offset := 0.0           ## giờ server - giờ máy (offline: 0)
var _picked := {}            ## như HuyHoang.point_state
var _pick_st := {}           ## offline: lần bấm hái đang dở
var _sprites := {}           ## i -> Sprite2D
var _states := {}            ## i -> trạng thái đang vẽ
var _meta := {}
var _tex := {}
var _anim := 0.0
var _refresh := 0.0
var _wait_i := -1
var _wait_left := 0.0
var _title: Label
var _info: Label
var _btn: Button
var _go: Button

static func create(id: int, online: bool) -> HuyHoangField:
	var f := HuyHoangField.new()
	f.map_id = id
	f._online = online
	return f

func _ready() -> void:
	layer = 21
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ART + "meta.json"))
	if parsed is Dictionary:
		_meta = parsed
	for k in _meta:
		_tex[k] = load(ART + str(k) + ".png")
	_build_hud()
	if _online:
		NetClient.field_message.connect(_on_message)

func _now() -> float:
	return Time.get_unix_time_from_system() + _offset if _online or _offset != 0.0 else HuyHoang.time()

func _build_hud() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.offset_top = 150.0 if GameSettings.portrait() else 92.0
	add_child(box)
	_title = GameUi.label("", GameUi.GOLD, 15)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_title)
	_info = GameUi.label("", SocialUi.TEXT, 12)
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_info)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)
	_go = SocialUi.small_button("Tới quả gần nhất")
	_go.pressed.connect(_walk_to_nearest)
	row.add_child(_go)
	_btn = SocialUi.stone_button("Hái quả", Vector2(150, 40))
	_btn.pressed.connect(_press_pick)
	row.add_child(_btn)

func _player() -> Node2D:
	return get_tree().get_first_node_in_group("player") as Node2D

func _feet() -> Vector2:
	var p := _player()
	return p.global_position + Vector2(0, VltkWorld.FEET_OFFSET) if p else Vector2.INF

func _points() -> Array:
	return HuyHoang.map_info(map_id).get("points", [])

## Điểm gần nhất đang có trạng thái `want` (-1 = không có).
func _nearest(want: int) -> int:
	var feet := _feet()
	var best := -1
	var best_d := INF
	for i in _states:
		if _states[i] != want:
			continue
		var p: Array = _points()[i]
		var d := feet.distance_squared_to(Vector2(p[0], p[1]))
		if d < best_d:
			best_d = d
			best = i
	return best

func _process(delta: float) -> void:
	_anim += delta
	_refresh -= delta
	if _refresh <= 0.0:
		_refresh = 0.25
		_update_points()
		_update_hud()
	if _wait_i >= 0:
		_wait_left -= delta
		## Quả Hoàng Kim: hết thanh thu thập thì tự hoàn tất (quả thường phải bấm lần 2).
		if _wait_left <= 0.0 and int(HuyHoang.map_info(map_id).get("tier", 0)) == 4:
			var i := _wait_i
			_wait_i = -1
			_pick(i)
	for i in _sprites:
		var s: Sprite2D = _sprites[i]
		if s.visible:
			var m: Dictionary = _meta[s.get_meta("art")]
			s.frame = int(_anim * 1000.0 / float(m["interval"])) % int(m["frames"])

func _update_points() -> void:
	var root := VltkWorld.entity_parent()
	if root == null:
		return
	var now := int(_now())
	var gold := int(HuyHoang.map_info(map_id).get("tier", 0)) == 4
	var points := _points()
	for i in points.size():
		var state := HuyHoang.point_state(map_id, i, _picked, now)
		if _states.get(i, HuyHoang.NONE) == state:
			continue
		_states[i] = state
		var s: Sprite2D = _sprites.get(i)
		if state == HuyHoang.NONE:
			if s:
				s.visible = false
			continue
		if s == null:
			s = Sprite2D.new()
			s.centered = false
			s.position = Vector2(points[i][0], points[i][1])
			root.add_child(s)
			_sprites[i] = s
		var art := ("gold_" if gold else "") + ("bud" if state == HuyHoang.BUD else "fruit")
		var m: Dictionary = _meta.get(art, {})
		if m.is_empty():
			continue
		s.set_meta("art", art)
		s.frame = 0
		s.texture = _tex[art]
		s.hframes = int(m["cols"])
		s.offset = Vector2(m["offset"][0], m["offset"][1])
		s.visible = true

func _update_hud() -> void:
	var now := int(_now())
	_title.text = "Quả Huy Hoàng · %s" % str(HuyHoang.map_info(map_id).get("name", ""))
	var buds := _states.values().count(HuyHoang.BUD)
	var fruits := _states.values().count(HuyHoang.FRUIT)
	_info.text = HuyHoang.status_text(map_id, now)
	if buds + fruits > 0:
		_info.text += "\nCòn %d quả · %d búp" % [fruits, buds]
	_go.visible = buds + fruits > 0
	var i := _nearest(HuyHoang.FRUIT)
	var near := i >= 0 and _feet().distance_to(Vector2(_points()[i][0], _points()[i][1])) <= HuyHoang.REACH
	_btn.visible = near
	_btn.text = "Chờ %d giây" % ceili(_wait_left) if _wait_i >= 0 and _wait_left > 0.0 else "Hái quả"

func _walk_to_nearest() -> void:
	var i := _nearest(HuyHoang.FRUIT)
	if i < 0:
		i = _nearest(HuyHoang.BUD)
	var p := _player()
	if i < 0 or p == null:
		return
	if not p.call("walk_to_feet", Vector2(_points()[i][0], _points()[i][1])):
		_say("Không tìm được đường tới quả.")

func _press_pick() -> void:
	var i := _wait_i if _wait_i >= 0 else _nearest(HuyHoang.FRUIT)
	if i >= 0:
		_pick(i)

func _pick(i: int) -> void:
	var p := _player()
	if p == null or p.call("is_dead"):
		return
	if _online:
		NetClient.send_field(FieldServer.OP_FRUIT_PICK, {"i": i})
		return
	var profile: PlayerProfile = GameManager.local_profile
	var res := HuyHoang.try_pick(profile, map_id, i, _feet(), _pick_st, _picked, _now())
	if res.ok:
		SaveManager.save_profile(profile)
		_wait_i = -1
	else:
		_apply_wait(i, float(res.get("wait", 0.0)))
	_say(str(res.msg))
	_refresh = 0.0

func _apply_wait(i: int, wait: float) -> void:
	_wait_i = i if wait > 0.0 else -1
	_wait_left = wait

func _on_message(msg: Dictionary) -> void:
	match str(msg.get("op", "")):
		"fruit":
			_offset = float(msg.get("now", 0.0)) - Time.get_unix_time_from_system()
			_picked.clear()
			for e in msg.get("picked", []):
				_picked[int(e[0])] = [int(e[1]), int(e[2])]
		"fruit_wait":
			_apply_wait(int(msg.get("i", -1)), float(msg.get("wait", 0.0)))
			_say(str(msg.get("msg", "")))
		"fruit_got":
			_wait_i = -1
			_say(str(msg.get("msg", "")))
	_refresh = 0.0

func _say(text: String) -> void:
	var p := _player()
	if p and text != "":
		p.call("notify", text)

func _exit_tree() -> void:
	for s in _sprites.values():
		if is_instance_valid(s):
			s.queue_free()
