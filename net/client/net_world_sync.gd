extends Node
class_name NetWorldSync
## Nối map MAIN_MAP với game server khi chơi online (main.gd thêm node này nếu đã đăng nhập + đã chọn nhân vật trên server):
##   - kết nối NetClient, đặt nhân vật mình ở vị trí server cấp;
##   - gửi vị trí / hướng / động tác của mình tối đa NetProto.CLIENT_SEND_RATE lần/giây kèm giờ lấy mẫu (đứng yên thì 1 lần/giây);
##   - tạo / cập nhật / xóa RemotePlayer cho người chơi khác trong tầm nhìn;
##   - bị server kéo về (đi quá nhanh / xuyên vật cản) thì đặt lại vị trí.

const RECONNECT_DELAY := 5.0
const HUB_SCENE := "res://ui/character_hub/CharacterHub.tscn"
const CountdownOverlay = preload("res://ui/common/countdown_overlay.gd")
## Các mã kết thúc phòng / trận đấu: trở về Character Hub, KHÔNG tự kết nối lại và KHÔNG đăng xuất tài khoản.
const RETURN_TO_HUB := ["battle_end", "battle_no_side", "arena_end", "field_end"]
## Lỗi tài khoản nghiêm trọng: đăng xuất và chuyển về màn hình đăng nhập.
const FATAL := ["logged_in_elsewhere", "banned", "version", "unauthorized", "character_not_found", "service_key"]

var player: CharacterBody2D   ## player.gd (không có class_name) — gọi hàm theo kiểu động
var _remotes: Dictionary = {}     ## eid -> RemotePlayer
var _remote_guilds: Dictionary = {} ## eid -> {name, emblem}
## Kết nối tới máy chủ game KHÁC máy chủ đã chọn (chiến trường Tống Kim: {host, port, ws_url, name}) — {} = máy chủ đã chọn.
var server_override: Dictionary = {}
var _monsters: Dictionary = {}    ## eid -> VltkMonster (chế độ online)
var _drops: Dictionary = {}       ## drop_id -> GroundDrop
var _send_timer := 0.0
var _heartbeat := 0.0
var _last_sent := {}
var _last_look := {}
var _reconnect_in := -1.0
var _last_killed_monster_name: String = ""

## Đang chạy trong map (để SocialDirectory lấy người chơi thật ở gần).
static var current: NetWorldSync
## Danh sách bang trên server (S_GUILD_LIST) cho màn xin vào bang.

static func is_online_mode() -> bool:
	if GameModeManager.is_offline():
		return false
	return AccountApi.is_logged_in() and SaveManager.online_character_id != 0 and not ServerSelectScreen.selected_server.is_empty()

func _ready() -> void:
	NetClient.connected_to_world.connect(_on_connected)
	NetClient.disconnected.connect(_on_disconnected)
	NetClient.entity_spawned.connect(_on_spawn)
	NetClient.entity_despawned.connect(_on_despawn)
	NetClient.entity_state.connect(_on_state)
	NetClient.entity_look.connect(_on_look)
	NetClient.position_corrected.connect(_on_corrected)
	NetClient.monster_attack.connect(_on_monster_attack)
	NetClient.monster_states.connect(_on_monster_states)
	NetClient.player_cast.connect(_on_player_cast)
	NetClient.monster_killed.connect(_on_monster_killed)
	NetClient.progress.connect(_on_progress)
	NetClient.drops_received.connect(_on_drops)
	NetClient.picked.connect(_on_picked)
	NetClient.drop_gone.connect(_on_drop_gone)
	NetClient.stall_items.connect(_on_stall_items)
	NetClient.stall_sign.connect(_on_stall_sign)
	NetClient.camp_changed.connect(func(eid: int, new_camp: int, new_nation: int) -> void:
		if eid == NetClient.my_eid:
			## Phe "Sát thủ" (FREE) không bao giờ ghi vào hồ sơ (server bản cũ báo phe này khi bật Đồ Sát — ghi vào thì tên đỏ
			## mãi, và bản hồ sơ gửi lên server lúc GM thoát map lưu luôn phe Sát thủ).
			## Phe trận Tống Kim (nation SONG/JIN) cũng KHÔNG ghi vào hồ sơ — chỉ đè tạm trên Player.battle_camp.
			var in_battle := Nation.is_valid_choice(new_nation)
			if GameManager.local_profile and new_camp != Camp.Type.FREE and not in_battle:
				GameManager.local_profile.camp = new_camp
			if player and is_instance_valid(player) and player.has_method("set_battle_camp"):
				player.set_battle_camp(new_camp, new_nation)
			elif player and is_instance_valid(player) and player.has_method("set_camp"):
				player.set_camp(new_camp)
		var rp := remote_of(eid)
		if rp:
			rp.set_camp(new_camp, new_nation))
	NetClient.player_guild_changed.connect(_on_player_guild_changed)
	NetClient.enmity_state.connect(_on_enmity)
	NetClient.pvp_hit.connect(_on_pvp_hit)
	NetClient.view_equip.connect(_on_view_equip)
	## Hồ sơ / thông báo / lời mời xã hội: phần dùng chung với sảnh Hub (HubSession).
	var social := NetSocial.create(_notify)
	social.profile_applied.connect(_on_profile_applied)
	add_child(social)
	current = self
	_add_chat_box()
	_connect()

func _on_pvp_hit(attacker_eid: int, hit: Dictionary) -> void:
	if player and is_instance_valid(player):
		CrowdLod.note_attacker(remote_of(attacker_eid))
		PvpHit.apply(player, hit, remote_of(attacker_eid))

func _on_view_equip(snap: Dictionary) -> void:
	if not snap.is_empty():
		ViewEquipWindow.open_snapshot(get_tree().current_scene, ViewEquipService.snapshot_from_wire(snap))

func _exit_tree() -> void:
	if current == self:
		current = null
	## GM online: gửi bản cuối để server lưu lại đầy đủ (cấp/đồ test).
	## Người thường online: KHÔNG gửi — để server rollback về bản trước trận (server tự giữ bản đúng, không lưu bản chết/thoát giữa chừng).
	if NetClient.is_in_world() and GameManager.local_profile:
		if AccountApi.is_gm():
			NetClient.send_profile(GameManager.local_profile.to_dict())
		## else: không gửi — server giữ bản lưu gần nhất (không bị ghi đè bởi bản giữa trận)
	NetClient.disconnect_from_server()
	SaveManager.mark_version_unknown()

## Khung chat trên lớp giao diện của màn chơi (giữa, sát đáy màn hình — mọc lên trên khi mở).
func _add_chat_box() -> void:
	var ui: Node = get_parent().get_node_or_null("UI")
	if ui == null:
		return
	if ui.get_node_or_null("ChatBox") == null:
		ChatBox.attach(ui)

func _connect() -> void:
	_reconnect_in = -1.0
	_notify("Đang kết nối máy chủ game…")
	var token: String = await AccountApi.access_token()
	if token == "":
		_notify("Phiên đăng nhập đã hết hạn — hãy đăng nhập lại")
		return
	NetClient.connect_to(_server(), token, SaveManager.online_character_id)

## Kết nối lại ngay (FieldClient gọi sau khi phòng train chung bị đóng — mã "field_end" không tự nối lại).
func reconnect_now() -> void:
	if NetClient.status != NetClient.Status.OFFLINE:
		return
	_connect()

func _server() -> Dictionary:
	return server_override if not server_override.is_empty() else ServerSelectScreen.selected_server

func remotes() -> Array:
	return _remotes.values()

func monsters() -> Array:
	return _monsters.values()

func _notify(text: String) -> void:
	if player and is_instance_valid(player):
		player.notify(text)

func _on_connected(_eid: int, feet: Vector2, _name: String) -> void:
	NetClient.send_guild(GuildServer.G_LIST)
	_notify("Đã vào %s" % _server().get("name", ""))
	if not GameManager.field_map.has("field") and not VltkWorld.is_brawl() and not VltkWorld.is_tong_kim_lol():
		_teleport(feet)
	_last_sent = {}
	_last_look = {}

## Bản nhân vật chuẩn của server (vào map / sau giao dịch): chép vào hồ sơ đang dùng rồi làm mới hình + chỉ số.
## Đã nhận bản nhân vật chuẩn của server trong phiên này (trước đó hồ sơ trong game có thể còn số liệu chưa được server xác nhận).
var profile_synced := false

## NetSocial vừa chép hồ sơ chuẩn của server vào GameManager.local_profile.
func _on_profile_applied() -> void:
	profile_synced = true
	if player and is_instance_valid(player):
		player.refresh_combat_stats()
		## Trang bị đổi do server (ép Phi Phong, sửa đồ tháo món hỏng...) -> vẽ lại nhân vật; không đổi gì thì không làm gì.
		if player.has_method("refresh_appearance"):
			player.refresh_appearance()
		if player.has_method("_refresh_aura_sprite"):
			player._refresh_aura_sprite()
		if player.has_method("refresh_nameplate"):
			player.refresh_nameplate()

func _on_drops(list: Array) -> void:
	for d in list:
		var id := int(d.id)
		## GroundDrop tự queue_free() khi hết hạn, nên dictionary có thể còn giữ
		## một reference đã được giải phóng. Đọc qua Variant trước khi kiểm tra.
		var existing: Variant = _drops.get(id)
		if is_instance_valid(existing):
			continue
		_drops.erase(id)
		var g := GroundDrop.new()
		if d.has("amount"):
			g.setup_money(int(d.amount))
		else:
			g.setup_item(ItemInstance.from_dict(d.item))
		g.net_id = id
		g.position = d.pos
		_parent().add_child(g)
		_drops[id] = g

func _on_picked(id: int, amount: int, item: Dictionary) -> void:
	var profile := GameManager.local_profile
	if profile:
		if amount > 0:
			profile.gold += amount
			_notify("Nhặt được %d lượng" % amount)
		elif not item.is_empty():
			var it := ItemInstance.from_dict(item)
			if it.misc_id in ["6_1_206", "6_1_213"]:
				var cur_map_id := int(GameManager.field_map.get("id", -1)) if GameManager else -1
				var res := DaTauManager.try_collect_picked_scroll(profile, it.misc_id, cur_map_id)
				if res.get("counted", false):
					_notify("Nhặt được %s (%d/%d) — Dã Tẩu đã ghi nhận" % [res.get("name", "Địa đồ chí"), res.get("done", 1), res.get("need", 1)])
				elif res.get("bag_full", false):
					_notify("Hành trang đã đầy, không thể nhặt %s!" % res.get("name", "Địa đồ chí"))
					return
				else:
					_notify("Nhặt được %s → +1 mảnh Sơn Hà Xã Tắc (Hiện có: %d)" % [res.get("name", it.get_display_name()), int(res.get("shxt_total", 1))])
			else:
				if it.room_x >= 0 and profile.can_place(it, it.room_x, it.room_y, it.room_bag):
					_place_at(profile, it)
				elif ItemDatabase.max_stack(it.misc_id) > 1 and it.is_misc():
					profile.add_item_stacked(it)   ## chồng được: gộp như server (server gửi thêm bản chuẩn nếu đã gộp)
				elif not profile.can_place(it, it.room_x, it.room_y, it.room_bag) or not _place_at(profile, it):
					profile.add_item(it)
				_notify("Nhặt được %s" % it.get_display_name())
		SaveManager.save_profile(profile)
	_on_drop_gone(id)

## Đặt món đúng ô server đã xếp (giữ khớp với hồ sơ server).
func _place_at(profile: PlayerProfile, it: ItemInstance) -> bool:
	if it.room_x < 0:
		return false
	profile.inventory.append(it)
	return true

func _on_drop_gone(id: int) -> void:
	## Không gán thẳng reference trong dictionary vào biến kiểu Node: nếu drop đã
	## tự queue_free() vì hết hạn, phép gán đó sẽ phát lỗi "previously freed instance".
	var g: Variant = _drops.get(id)
	_drops.erase(id)
	if is_instance_valid(g):
		(g as Node).queue_free()

# ---------------------------------------------------------------- giao lưu với người chơi thật

## Người chơi thật đang trong tầm nhìn, dạng MockPlayer (giao diện xã hội có sẵn dùng định dạng này). id = eid trên server.
func nearby_players() -> Array[MockPlayer]:
	var out: Array[MockPlayer] = []
	for r: RemotePlayer in _remotes.values():
		if not is_instance_valid(r):
			continue
		var m := MockPlayer.new()
		m.id = r.eid
		m.name = r.display_name
		m.level = r.level
		m.camp = r.camp
		m.stall_open = (r.flags & NetProto.FLAG_STALL) != 0 or r.stall_title != ""
		m.stall_title = r.stall_title
		m.trade_open = (r.flags & NetProto.FLAG_TRADE_OPEN) != 0
		m.invite_accept_rate = 1.0
		out.append(m)
	return out

## Cừu sát hiện tại của mình: {state, eid, name, launcher} (state = RelationServer.ENMITY_*).
var enmity: Dictionary = {}

func _on_enmity(state: int, other_eid: int, other_name: String, launcher: bool) -> void:
	var old := int(enmity.get("eid", 0))
	enmity = {"state": state, "eid": other_eid, "name": other_name, "launcher": launcher} if state != RelationServer.ENMITY_NONE else {}
	if state == RelationServer.ENMITY_WAIT:
		CountdownOverlay.start(self)
	elif state == RelationServer.ENMITY_NONE:
		var overlay := get_node_or_null("CountdownOverlay")
		if overlay and overlay.has_method("cancel"):
			overlay.cancel()
	if old != 0 and old != other_eid and remote_of(old) != null:
		remote_of(old).set_pk_enemy(false)
	_apply_enmity(other_eid)

## Đối thủ cừu sát (đang trong giai đoạn đánh) thành "địch": vào nhóm enemies để chiêu của mình đánh trúng, tên đổi màu.
func _apply_enmity(eid: int) -> void:
	var r: RemotePlayer = remote_of(eid)
	if r == null or not is_instance_valid(r):
		return
	r.set_pk_enemy(int(enmity.get("eid", 0)) == eid and int(enmity.get("state", 0)) == RelationServer.ENMITY_FIGHT)

## Chuỗi các bước của menu người chơi cần tới node người chơi khác (theo eid).
## Đọc kiểu Variant trước: gán thẳng node đã free vào biến có kiểu sẽ báo lỗi "previously freed instance".
func remote_of(eid: int) -> RemotePlayer:
	var v: Variant = _remotes.get(eid)
	return v as RemotePlayer if is_instance_valid(v) else null

func _monster_of(eid: int) -> VltkMonster:
	var v: Variant = _monsters.get(eid)
	return v as VltkMonster if is_instance_valid(v) else null

## Khung chat (chỉ có khi online).
func chat_box() -> ChatBox:
	return get_parent().get_node_or_null("UI/ChatBox") as ChatBox

## Biển quầy của ai đó đổi. Của mình mà "" = server đã dọn quầy (hết hàng, rời chỗ ngồi...) -> tắt quầy trên máy.
func _on_stall_sign(eid: int, title: String) -> void:
	if eid == NetClient.my_eid:
		var p := GameManager.local_profile
		if p != null and title == "" and p.stall_open:
			StallService.close_stall(p)
		elif p != null and title != "" and not p.stall_open:
			NetClient.send_stall(SocialServer.STALL_CLOSE)   ## máy đã dọn quầy (không ngồi được) trước khi server mở xong
		return
	var r := remote_of(eid)
	if r:
		r.set_stall_title(title)

func _on_stall_items(_seller_eid: int, title: String, items: Array) -> void:
	if StallBrowseWindow.current != null and is_instance_valid(StallBrowseWindow.current):
		StallBrowseWindow.current.set_goods(title, items)

## Kinh nghiệm / cấp do server tính: cộng y hệt cách server cộng (cùng PlayerProfile.add_exp) rồi chốt theo số của server.
func _on_progress(gained: int, level: int, current_exp: int) -> void:
	var profile := GameManager.local_profile
	if profile == null:
		return
	var before := profile.level
	profile.add_exp(gained)
	profile.level = clampi(level, 1, PlayerProfile.MAX_LEVEL)
	profile.current_exp = 0 if profile.level >= PlayerProfile.MAX_LEVEL else current_exp
	if gained > 0:
		SkillPractice.on_local_kill_exp(profile, gained)   ## luyện skill bị động / hào quang 90/120/150
		var mname := _last_killed_monster_name if _last_killed_monster_name != "" else "Quái"
		ChatBox.push_exp(mname, gained)
		_last_killed_monster_name = ""
	if profile.level != before:
		if player and is_instance_valid(player):
			player.refresh_combat_stats()
			ChatBox.push_system("[color=#ffaa00][Hệ thống][/color] Chúc mừng bạn đã thăng cấp [color=#55ff55]%d[/color]!" % profile.level)
			_notify("Lên cấp %d!" % profile.level)
		SaveManager.notify_profile_changed(profile)
	else:
		SaveManager.request_exp_save(profile, 5.0)

func _on_disconnected(code: String, message: String) -> void:
	SaveManager.mark_version_unknown()
	for r in _remotes.values():
		r.queue_free()
	_remotes.clear()
	_remote_guilds.clear()
	for m in _monsters.values():
		if is_instance_valid(m):
			m.queue_free()
	_monsters.clear()
	_notify(message)
	if code in RETURN_TO_HUB:
		_reconnect_in = -1.0
		var client_handler: Node = null
		if is_inside_tree() and get_tree() != null:
			client_handler = get_tree().get_first_node_in_group("arena_client")
			if client_handler == null:
				client_handler = get_tree().get_first_node_in_group("battle_client")
			if client_handler == null:
				client_handler = get_tree().get_first_node_in_group("field_client")
		if client_handler == null and is_inside_tree():
			GameManager.field_map = {}
			get_tree().change_scene_to_file.call_deferred(HUB_SCENE)
		return
	if code == "version":
		## Lệch giao thức game <-> máy chủ (VD máy chủ chưa build lại): KHÔNG đăng xuất — phiên đăng nhập vẫn tốt,
		## đăng xuất làm người chơi tưởng "phiên hết hạn". Về Hub, Hub tự báo lại lý do.
		_reconnect_in = -1.0
		if is_inside_tree():
			GameManager.field_map = {}
			get_tree().change_scene_to_file.call_deferred(HUB_SCENE)
		return
	if code not in FATAL:
		_reconnect_in = RECONNECT_DELAY
	else:
		AccountScreen.next_login_message = message if message != "" else "Tài khoản vừa đăng nhập ở thiết bị khác"
		AccountApi.logout()
		get_tree().change_scene_to_file.call_deferred(AccountScreen.LOGIN_SCENE)

func _is_invalid_position(feet: Vector2) -> bool:
	if VltkWorld.current == null or VltkWorld.current.map == null:
		return false
	var m = VltkWorld.current.map
	if m.has_method("is_invalid_target"):
		## Map nạp theo chunk: vùng xa chưa nạp KHÔNG phải ô chặn (trước đây nuốt mất lệnh đưa về hậu doanh Tống Kim).
		return m.is_invalid_target(feet)
	if m.has_method("is_blocked") and m.is_blocked(feet):
		return true
	if m.grid != null:
		var c: Vector2i = m.world_to_cell(feet) if m.has_method("world_to_cell") else Vector2i.ZERO
		if not m.grid.is_in_boundsv(c):
			return true
	return false

func _teleport(feet: Vector2) -> void:
	if player == null or not is_instance_valid(player):
		return
	if not VltkWorld.net_monsters:
		return
	if _is_invalid_position(feet):
		return
	if VltkWorld.is_brawl() or VltkWorld.is_tong_kim_lol():
		if feet.distance_to(PkRules.ARENA_CENTER) < 500.0:
			return
	player.global_position = feet - Vector2(0, RemotePlayer.FEET_OFFSET)
	player.velocity = Vector2.ZERO
	if VltkWorld.current and VltkWorld.current.map:
		VltkWorld.current.map.prepare_around(feet)
		if VltkWorld.current.map is VltkWorld.SortedMap:
			(VltkWorld.current.map as VltkWorld.SortedMap).warm_up(player.global_position)

func _on_corrected(feet: Vector2) -> void:
	if not VltkWorld.net_monsters:
		return
	if _is_invalid_position(feet):
		return
	if VltkWorld.is_brawl() or VltkWorld.is_tong_kim_lol():
		if feet.distance_to(PkRules.ARENA_CENTER) < 500.0:
			return
	_teleport(feet)

func _parent() -> Node:
	if VltkWorld.current and VltkWorld.current.map:
		return VltkWorld.current.map.objects_root
	return get_parent()

func _on_spawn(info: Dictionary) -> void:
	if int(info.kind) == NetProto.KIND_MONSTER:
		_spawn_monster(info)
		return
	if int(info.kind) != NetProto.KIND_PLAYER or remote_of(int(info.eid)) != null:
		return
	var r := RemotePlayer.new()
	_parent().add_child(r)
	r.setup(info)
	_remotes[r.eid] = r
	if _remote_guilds.has(r.eid):
		var gd: Dictionary = _remote_guilds[r.eid]
		r.set_guild(str(gd.get("name", "")), int(gd.get("emblem", 0)))
	_apply_enmity(r.eid)

func _on_player_guild_changed(eid: int, gname: String, gemblem: int) -> void:
	if gname == "":
		_remote_guilds.erase(eid)
	else:
		_remote_guilds[eid] = {"name": gname, "emblem": gemblem}
	if eid == NetClient.my_eid and player and is_instance_valid(player):
		var lp := GameManager.local_profile
		if lp != null and gname == "" and not lp.guild.is_empty():
			lp.guild = {}
		if player.has_method("refresh_nameplate"):
			player.refresh_nameplate()
		return
	var r := remote_of(eid)
	if r:
		r.set_guild(gname, gemblem)

func _spawn_monster(info: Dictionary) -> void:
	var eid := int(info.eid)
	if _monster_of(eid) != null:
		return
	var data := MonsterData.monster(int(info.monster_id))
	if data.is_empty():
		return
	var m := VltkMonster.new()
	m.net_eid = eid
	m.monster_id = int(info.monster_id)
	m.data = data.duplicate()
	m.data["series"] = int(info.series)
	m.level = maxi(1, int(info.level))
	m.blue_boss = info.get("blue") == true
	## Phòng Địa Ngục (phòng train chung): sát thương quái ×sao tính ở máy mình như bản offline (máu do server giữ).
	m.hell_stars = int((GameManager.field_map.get("hell", {}) as Dictionary).get("stars", 0))
	m.ai_enabled = false
	m.position = info.pos
	_parent().add_child(m)
	m.net_push_state(NetClient.server_now_ms() - NetClient.interp_delay_ms(NetClient.Interp.MONSTER), info, false)
	_monsters[eid] = m

func _on_monster_states(m_eid: int, states: Array) -> void:
	var m: VltkMonster = _monster_of(m_eid)
	if m and is_instance_valid(m):
		m.net_apply_states(states)

func _on_monster_attack(m_eid: int, slot: int, target_eid: int, dir64: int) -> void:
	var m: VltkMonster = _monster_of(m_eid)
	if m == null or not is_instance_valid(m):
		return
	var mine := target_eid == NetClient.my_eid
	var target_node: Node2D = player if mine else remote_of(target_eid)
	if target_node == null:
		return
	m.net_attack(slot, target_node, dir64, mine)

const CROWD_LOD_SECONDS := 0.25
var _lod_time := 0.0

func _tick_crowd_lod(delta: float) -> void:
	_lod_time += delta
	if _lod_time < CROWD_LOD_SECONDS:
		return
	_lod_time = 0.0
	var view := Rect2()
	if not GameSettings.render_3d():   ## 3D nhìn phối cảnh: chỉ xếp hạng theo khoảng cách
		var vp := player.get_viewport()
		view = vp.get_canvas_transform().affine_inverse() * vp.get_visible_rect()
	var list: Array = _remotes.values().filter(func(r: Variant) -> bool: return is_instance_valid(r))
	CrowdLod.update(list, player.position, view, player.get_selected_target(), GameSettings.crowd_limit())

## Ngân sách hiệu ứng chiêu KHÔNG đánh được mình (đồng đội / người ngoài cuộc): đoàn đông chỉ vẽ chừng này chiêu mỗi giây.
## Chiêu của đối thủ luôn vẽ đủ vì đạn vẽ lại quyết định trúng / trượt.
const COSMETIC_CASTS_PER_SEC := 30
var _cosmetic_window := 0
var _cosmetic_count := 0

func _cosmetic_budget() -> bool:
	var now := Time.get_ticks_msec()
	if now - _cosmetic_window >= 1000:
		_cosmetic_window = now
		_cosmetic_count = 0
	_cosmetic_count += 1
	return _cosmetic_count <= COSMETIC_CASTS_PER_SEC

## Người khác ra chiêu: vẽ lại trên nhân vật của họ. Không sát thương, trừ khi có `pvp_hit` và họ là đối thủ PK của mình:
## đạn vẽ lại chạm nhân vật mình thì máy mình tự trừ máu ngay (đòn tầm xa); đòn cận chiến vẫn qua S_PVP_HIT như cũ.
func _on_player_cast(caster_eid: int, skill_id: int, level: int, cast_flags: int, target_eid: int, aim: Vector2, fire_delay := 0.0,
		pvp_hit: Dictionary = {}) -> void:
	var r: RemotePlayer = remote_of(caster_eid)
	if r == null or not is_instance_valid(r):
		return
	var target_node: Node2D = null
	if target_eid != 0 and (cast_flags & NetProto.CAST_SUPPORT) == 0:
		if target_eid == NetClient.my_eid:
			target_node = player
		elif _remotes.has(target_eid):
			target_node = remote_of(target_eid)
		elif _monsters.has(target_eid):
			target_node = _monster_of(target_eid)
	if not r.pk_enemy:
		pvp_hit = {}
	var victim: Node2D = player if (not pvp_hit.is_empty() and player != null and is_instance_valid(player)) else null
	if r.pk_enemy or target_eid == NetClient.my_eid or _cosmetic_budget():
		VltkSkillRunner.replay(r, skill_id, level, target_node, VltkMath.to_logic(aim), fire_delay, pvp_hit, victim)
	## Buff vùng của đồng đội cùng phe (Thanh Phong phù, Bất Động Minh Vương...): mình đứng trong vùng thì tự nhận.
	if (cast_flags & NetProto.CAST_SUPPORT) != 0 and player != null and is_instance_valid(player):
		var sk := SectSkillController.skill_by_vltk_id(skill_id)
		if sk != null and not sk.is_aura:
			SectSkillController.receive_ally_support(player, r, sk, level, false)
			SectSkillController.play_ally_hit_fx_around(r, sk, level)

## Nhịp hào quang hỗ trợ của người chơi khác (10 frame như KNpc::ProcessState gốc): đồng đội cùng phe đang bật hào quang
## và mình đứng trong vùng đạn skill con (10 ô, Phổ Độ Chúng Sinh 14) -> nhận chỉ số hào quang ~1 giây, nhịp sau làm mới.
var _ally_aura_time := 0.0

func _tick_ally_auras(delta: float) -> void:
	_ally_aura_time += delta
	if _ally_aura_time < SectSkillController.AURA_TICK:
		return
	_ally_aura_time = fmod(_ally_aura_time, SectSkillController.AURA_TICK)
	if player == null or not is_instance_valid(player) or (player.has_method("is_dead") and player.is_dead()):
		return
	for r: RemotePlayer in _remotes.values():
		if r == null or not is_instance_valid(r):
			continue
		var aura := r.get_aura()
		if aura.x <= 0 or aura.y <= 0:
			continue
		var sk := SectSkillController.skill_by_vltk_id(aura.x)
		if sk != null and sk.is_aura and not sk.target_enemy:
			## Hào quang tổng hợp (Bế Nguyệt Phất Trần) -> nhận từng hào quang con (máy mình không biết cấp từng con
			## của họ nên lấy theo cấp hào quang tổng — cấp con gốc cũng bị chặn bởi cấp này).
			for part in sk.aura_parts(SectRegistry.get_by_id(SectSkillController.sect_id_of(sk)), aura.y):
				SectSkillController.receive_ally_support(player, r, part["skill"], int(part["level"]), true)

func _on_monster_killed(k: Dictionary) -> void:
	var m: VltkMonster = _monster_of(int(k.eid))
	if m and is_instance_valid(m) and m.data:
		_last_killed_monster_name = str(m.data.get("name", "Quái"))
	else:
		var rec: Dictionary = MonsterData.monster(int(k.get("monster_id", 0)))
		if not rec.is_empty():
			_last_killed_monster_name = str(rec.get("name", "Quái"))
	if m == null or not is_instance_valid(m):
		return
	m.grant_rewards(k.get("last_hit") == true)

func _on_despawn(eid: int) -> void:
	var node: Node = _monster_of(eid) if _monsters.has(eid) else remote_of(eid)
	_monsters.erase(eid)
	_remotes.erase(eid)
	_remote_guilds.erase(eid)
	if node == null:
		return
	if player and player.get_selected_target() == node:
		player.clear_target()
	node.queue_free()

func _on_state(eid: int, server_ms: int, st: Dictionary) -> void:
	var r: RemotePlayer = remote_of(eid)
	if r:
		r.push_state(server_ms, st)
		return
	var m: VltkMonster = _monster_of(eid)
	if m and is_instance_valid(m):
		m.net_push_state(float(server_ms), st)

func _on_look(eid: int, look: Dictionary) -> void:
	var r: RemotePlayer = remote_of(eid)
	if r:
		r.set_look(look)

func _process(delta: float) -> void:
	if _reconnect_in > 0.0:
		_reconnect_in -= delta
		if _reconnect_in <= 0.0:
			_connect()
		return
	if not NetClient.is_in_world() or player == null or not is_instance_valid(player):
		return
	_tick_crowd_lod(delta)
	var av: CharacterAvatar = player.avatar
	var look: Dictionary = player.get_current_look() if player.has_method("get_current_look") else {
		"helm": av.helm_res, "armor": av.armor_res, "weapon": av.weapon_res, "horse": av.horse_res, "mantle": av.mantle_res
	}
	if look != _last_look:
		_last_look = look
		NetClient.send_look(look)
	_tick_ally_auras(delta)
	_send_timer -= delta
	_heartbeat -= delta
	if _send_timer > 0.0:
		return
	var z: float = av.get_height()
	var flags := 0
	if player.is_riding():
		flags |= NetProto.FLAG_RIDING
	if player.is_sitting():
		flags |= NetProto.FLAG_SITTING
	if player.is_dead():
		flags |= NetProto.FLAG_DEAD
	if z > 0.5:
		flags |= NetProto.FLAG_JUMPING
	var cur_pk_mode: int = int(player.get("pk_mode")) if player else 0
	if cur_pk_mode == 2:  ## Đồ Sát (PK Murder gốc VLTK)
		flags |= NetProto.FLAG_PK
	elif cur_pk_mode == 1:  ## Chiến Đấu Phe (PK War gốc VLTK)
		flags |= NetProto.FLAG_PK_WAR
	var cur := {"feet": player.get_ground_position().round(), "dir": av.direction, "action": av.action, "z": int(z), "flags": flags}
	if cur == _last_sent and _heartbeat > 0.0:
		return
	_last_sent = cur
	_send_timer = 1.0 / NetProto.CLIENT_SEND_RATE
	_heartbeat = 1.0
	NetClient.send_move(cur.feet, cur.dir, cur.action, cur.z, flags)

func force_sync() -> void:
	_last_sent.clear()
	_send_timer = 0.0
