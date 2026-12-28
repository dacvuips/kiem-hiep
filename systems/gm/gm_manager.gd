extends Node

const AuraDatabase = preload("res://systems/auras/aura_database.gd")

## SINGLETON HỆ THỐNG GAME MASTER (GM MANAGER)
## Cung cấp toàn bộ API quản trị, phân quyền, can thiệp thế giới, điều khiển người chơi và boss.

signal gm_state_changed()
signal audit_log_added(entry: Dictionary)
signal possession_changed(is_possessing: bool, target_name: String)
signal profile_modified(target_profile: PlayerProfile)

## Trạng thái quyền năng của GM
var is_invisible: bool = false:
	set(v):
		is_invisible = v
		_apply_invisibility()
		gm_state_changed.emit()

var is_god_mode: bool = false:
	set(v):
		is_god_mode = v
		if is_god_mode:
			var tree := Engine.get_main_loop() as SceneTree
			if tree:
				var player := tree.get_first_node_in_group("player")
				if player and is_instance_valid(player):
					if "health" in player and "max_health" in player:
						player.health = player.max_health
					if "mana" in player and "max_mana" in player:
						player.mana = player.max_mana
		gm_state_changed.emit()

var is_noclip: bool = false:
	set(v):
		is_noclip = v
		_apply_noclip()
		gm_state_changed.emit()

var speed_mult: float = 1.0:
	set(v):
		speed_mult = maxf(0.5, v)
		gm_state_changed.emit()

## Vòng sáng GM & Ngoại hình GM (tương ứng HaloGM & ChangeMask trong source 15 phái)
var is_gm_halo: bool = false:
	set(v):
		is_gm_halo = v
		_apply_gm_halo()
		gm_state_changed.emit()

var is_gm_mask: bool = false:
	set(v):
		is_gm_mask = v
		_apply_gm_mask()
		gm_state_changed.emit()

## Danh sách địa danh dịch chuyển trọng yếu (khớp bản đồ Võ Lâm 15 phái)
const LOCATIONS := {
	"Ba Lăng Huyện": Vector2(0, 0),
	"Biện Kinh": Vector2(1000, 1000),
	"Lâm An": Vector2(-1000, 1000),
	"Tương Dương": Vector2(1000, -1000),
	"Phượng Tường": Vector2(-1000, -1000),
	"Đại Lý": Vector2(-500, 1500),
	"Thành Đô": Vector2(-1500, 500),
	"Dương Châu": Vector2(1500, 500),
	"Chiến Trường Tống Kim": Vector2(2500, 2500),
	"Đấu Trường PK": Vector2(3000, 3000),
	"Phong Lăng Độ": Vector2(2000, -2000),
	"Cổ Dương Động": Vector2(50832, 53288),
}

## Bảng mã trang bị Hoàng Kim danh tiếng
const AN_BANG_INDICES := [215, 216, 217, 218]
const DINH_QUOC_INDICES := [152, 153, 154, 155, 156, 157]
const KIM_PHONG_ROWS := [176, 177, 178, 179, 180, 181, 182, 183, 184, 513]

## Cấu hình Boss thời gian thực
var boss_hp_mult: float = 1.0:
	set(v):
		boss_hp_mult = clampf(v, 0.1, 50.0)
		gm_state_changed.emit()

var boss_damage_mult: float = 1.0:
	set(v):
		boss_damage_mult = clampf(v, 0.1, 50.0)
		gm_state_changed.emit()

var boss_drop_mult: float = 1.0:
	set(v):
		boss_drop_mult = clampf(v, 1.0, 50.0)
		DropTable.item_rate_mult = boss_drop_mult
		gm_state_changed.emit()

## Quản lý boss đã triệu hồi
var spawned_bosses: Array[Node] = []

## Trạng thái chiếm quyền / điều khiển nhân vật khác
var original_profile: PlayerProfile = null
var possessed_profile: PlayerProfile = null
var is_possessing: bool = false

## Danh sách cấm ngôn / khóa nick cục bộ (đối với chế độ offline / local server)
var muted_players: Dictionary = {}   ## user_id/name -> unblock_timestamp
var banned_players: Dictionary = {}  ## user_id/name -> {until: timestamp, reason: String}

## Nhật ký thao tác GM (Audit Logs)
var audit_logs: Array[Dictionary] = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

## Tắt mọi quyền năng GM đang bật.
func reset_powers() -> void:
	is_invisible = false
	is_god_mode = false
	is_noclip = false
	speed_mult = 1.0
	is_gm_halo = false
	is_gm_mask = false
	boss_hp_mult = 1.0
	boss_damage_mult = 1.0
	boss_drop_mult = 1.0

## Kiểm tra người dùng hiện tại có quyền GM không
func is_gm() -> bool:
	return AccountApi.is_gm()

## Kiểm tra tài khoản có quyền hạn GM gốc không (kể cả khi đang tạm tắt chế độ GM)
func has_gm_permission() -> bool:
	return AccountApi.has_gm_permission()

## Ghi nhận thao tác GM vào Audit Log
func log_action(action: String, target: String, detail: String = "") -> void:
	var entry := {
		"time": Time.get_datetime_string_from_system(),
		"gm": AccountApi.username() if AccountApi.is_logged_in() else "Admin_Local",
		"action": action,
		"target": target,
		"detail": detail
	}
	audit_logs.append(entry)
	audit_log_added.emit(entry)
	print("[GM AUDIT] [%s] GM '%s' thực hiện: %s -> Mục tiêu: '%s'. Chi tiết: %s" % [
		entry["time"], entry["gm"], action, target, detail
	])

# ==============================================================================
# 1. QUYỀN NĂNG BẢN THÂN GM
# ==============================================================================

func _apply_invisibility() -> void:
	var player := get_player_node()
	if player == null:
		return
	if is_invisible:
		player.modulate = Color(1.0, 1.0, 1.0, 0.4)
		_ensure_gm_badge(player, true)
		# Xoá mục tiêu người chơi khỏi toàn bộ quái vật và kẻ địch ngay lập tức
		var tree := Engine.get_main_loop() as SceneTree
		if tree:
			for enemy in tree.get_nodes_in_group("enemies"):
				if is_instance_valid(enemy):
					if "target" in enemy and enemy.target == player:
						enemy.target = null
					if "_provoked" in enemy:
						enemy._provoked = false
			for other in tree.get_nodes_in_group("other_players"):
				if is_instance_valid(other) and "target" in other and other.target == player:
					other.target = null
	else:
		player.modulate = Color(1.0, 1.0, 1.0, 1.0)
		_ensure_gm_badge(player, false)

func _apply_noclip() -> void:
	var player := get_player_node()
	if player == null or not is_instance_valid(player):
		return
	var col := player.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if col:
		col.disabled = is_noclip

func _ensure_gm_badge(player: Node2D, show_badge: bool) -> void:
	var badge := player.get_node_or_null("GmOverheadBadge") as Label
	if show_badge:
		if badge == null:
			badge = Label.new()
			badge.name = "GmOverheadBadge"
			badge.text = "★ [GM TÀNG HÌNH] ★"
			badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			badge.add_theme_font_size_override("font_size", 11)
			badge.add_theme_color_override("font_color", Color(1.0, 0.85, 0.2))
			badge.add_theme_color_override("font_outline_color", Color.BLACK)
			badge.add_theme_constant_override("outline_size", 4)
			badge.size = Vector2(160, 16)
			badge.position = Vector2(-80, -82)
			player.add_child(badge)
		badge.visible = true
	else:
		if badge != null:
			badge.visible = false

func _apply_gm_halo() -> void:
	var player := get_player_node()
	if player == null:
		return
	var halo := player.get_node_or_null("GmHaloTitle") as Label
	if is_gm_halo:
		if halo == null:
			halo = Label.new()
			halo.name = "GmHaloTitle"
			halo.text = "✦ BẬC THẦY VÕ LÂM (GM) ✦"
			halo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			halo.add_theme_font_size_override("font_size", 12)
			halo.add_theme_color_override("font_color", Color(1.0, 0.45, 0.9)) # Màu tím hồng danh hiệu GM
			halo.add_theme_color_override("font_outline_color", Color.BLACK)
			halo.add_theme_constant_override("outline_size", 4)
			halo.size = Vector2(200, 20)
			halo.position = Vector2(-100, -100)
			player.add_child(halo)
		halo.visible = true
	else:
		if halo != null:
			halo.visible = false

func _apply_gm_mask() -> void:
	var player := get_player_node()
	if player == null:
		return
	if is_gm_mask:
		player.modulate = Color(1.2, 1.1, 0.85, 1.0) # Bạch y tôn quý
	else:
		if not is_invisible:
			player.modulate = Color(1.0, 1.0, 1.0, 1.0)

## Gán Hào Quang (Aura) cho bản thân hoặc cho người chơi khác
func set_player_aura(target_data: Dictionary, state_id: int) -> bool:
	var aura_info := AuraDatabase.get_by_state(state_id)
	var aura_name: String = str(aura_info.get("name", "State #%d" % state_id)) if state_id > 0 else "Không Có"
	var target_name: String = str(target_data.get("name", "Người chơi"))
	var is_self: bool = target_data.get("is_self", false) == true

	# 1. Nếu là bản thân hoặc profile cục bộ
	if is_self or (target_data.get("profile") != null and target_data.get("profile") == GameManager.local_profile):
		var prof: PlayerProfile = target_data.get("profile") if target_data.has("profile") else GameManager.local_profile
		if prof == null:
			prof = GameManager.local_profile
		if prof != null:
			prof.gm_aura_state = state_id
			SaveManager.save_profile(prof)
			SaveManager.flush_online.call_deferred()
			profile_modified.emit(prof)
		var player := get_player_node()
		if player and player.has_method("set_gm_aura"):
			player.set_gm_aura(state_id)
		elif player and player.has_method("_refresh_aura_sprite"):
			player._refresh_aura_sprite()
		if NetClient.is_in_world():
			NetClient.send_chat(ChatServer.NEAR, "", "/aura %d" % state_id)
			if player and player.has_method("get_current_look"):
				NetClient.send_look(player.get_current_look())
			if prof != null:
				NetClient.send_profile(prof.to_dict())
		log_action("SET_AURA", "Bản Thân", "Gắn hào quang %s (ID %d)" % [aura_name, state_id])
		gm_state_changed.emit()
		return true

	# 2. Nếu là người chơi khác (RemotePlayer hoặc Bot)
	var remote: Node = target_data.get("remote_node")
	var target_eid: String = str(target_data.get("eid", target_data.get("id", "")))
	if remote == null and NetWorldSync.current != null and target_eid.is_valid_int():
		remote = NetWorldSync.current._remotes.get(int(target_eid))

	if remote != null and is_instance_valid(remote):
		if remote.has_method("_refresh_aura_sprite"):
			remote._refresh_aura_sprite(state_id)
		if "_look" in remote and remote._look is Dictionary:
			remote._look["aura_state"] = state_id

	if target_data.has("profile") and target_data["profile"] is PlayerProfile:
		var prof: PlayerProfile = target_data["profile"]
		prof.gm_aura_state = state_id
		SaveManager.save_profile(prof)
		profile_modified.emit(prof)

	if NetClient.is_in_world() and target_eid.is_valid_int() and int(target_eid) > 0:
		NetClient.send_chat(ChatServer.NEAR, "", "/aura %d %s" % [state_id, target_eid])

	log_action("SET_AURA", target_name, "Gắn hào quang %s (ID %d) cho %s" % [aura_name, state_id, target_name])
	gm_state_changed.emit()
	return true

func clear_player_aura(target_data: Dictionary) -> bool:
	return set_player_aura(target_data, 0)

## Đổi trạng thái PK / Phe (theo hàm GMChangeCamp của source 15 phái: 0: Luyện công, 1: Chính, 2: Tà, 3: Trung lập, 4: Sát thủ, 6: GM)
func change_player_camp(target: Variant, camp_type: int) -> void:
	var target_profile: PlayerProfile = null
	var target_eid: String = ""
	var target_name: String = ""
	var remote: Node = null

	if target is Dictionary:
		target_name = str(target.get("name", "Người chơi"))
		target_eid = str(target.get("id", ""))
		remote = target.get("remote_node")
		if target.get("is_self", false) or target.get("profile") == GameManager.local_profile:
			target_profile = GameManager.local_profile
		elif target.get("profile") is PlayerProfile:
			target_profile = target.get("profile")
	elif target is PlayerProfile:
		target_profile = target
	elif target == null:
		target_profile = GameManager.local_profile

	if target_profile == null and target is Dictionary and not target.get("is_self", false):
		# Đổi phe cho người chơi khác: online -> server sửa hồ sơ thật (GmServer "camp"); bot offline chỉ đổi màu tại chỗ
		if is_server_target(target):
			server_act(target, "camp", {"camp": camp_type})
			return
		if remote != null and is_instance_valid(remote) and remote.has_method("set_camp"):
			remote.set_camp(camp_type)
		if target.has("camp"):
			target["camp"] = camp_type
		var camp_name := Camp.get_camp_name(camp_type)
		log_action("CHANGE_CAMP", target_name, "Đổi sang phe/màu PK: %s (Camp %d)" % [camp_name, camp_type])
		gm_state_changed.emit()
		return

	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null:
		return

	target_profile.camp = camp_type
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()

	var player := get_player_node()
	if player:
		if player.has_method("set_camp"):
			player.set_camp(camp_type)
		if player.has_method("refresh_appearance"):
			player.refresh_appearance()

	if NetClient.is_in_world():
		NetClient.send_chat(ChatServer.NEAR, "", "/camp %d" % camp_type)
		NetClient.send_profile(target_profile.to_dict())

	var camp_name := Camp.get_camp_name(camp_type)
	log_action("CHANGE_CAMP", target_profile.display_name, "Đổi sang phe/màu PK: %s (Camp %d)" % [camp_name, camp_type])
	profile_modified.emit(target_profile)
	gm_state_changed.emit()

## Chuyển đổi môn phái tức thời cho người chơi (GM chuyển phái)
func change_player_sect(target_profile: PlayerProfile, new_sect_id: String, auto_learn_skills: bool = true) -> bool:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null:
		return false

	if new_sect_id == "" or new_sect_id == "vo_mon_phai":
		target_profile.refund_all_points()
		target_profile.sect_id = ""
		target_profile.sect_name = PlayerProfile.NO_SECT_NAME
		SaveManager.save_profile(target_profile)
		SaveManager.flush_online.call_deferred()
		var player := get_player_node()
		if player:
			if player.has_method("refresh_sect"):
				player.refresh_sect()
			if player.has_method("refresh_appearance"):
				player.refresh_appearance()
			if player.has_method("refresh_combat_stats"):
				player.refresh_combat_stats()
		log_action("CHANGE_SECT", target_profile.display_name, "Chuyển về Vô Môn Phái")
		profile_modified.emit(target_profile)
		gm_state_changed.emit()
		return true

	var sect := SectRegistry.get_by_id(new_sect_id)
	if sect == null:
		return false

	# Hoàn lại điểm tiềm năng và kỹ năng cũ
	target_profile.refund_all_points()

	# Cập nhật thông tin môn phái, ngũ hành, giới tính bắt buộc nếu có
	target_profile.set_sect(sect)

	# Tự động học trọn bộ kỹ năng của môn phái mới nếu auto_learn_skills = true
	if auto_learn_skills:
		for skill in sect.skills:
			target_profile.skill_levels[skill.id] = skill.max_level
			if skill.is_main_attack and target_profile.main_skill_id.is_empty():
				target_profile.main_skill_id = skill.id

	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()

	var player := get_player_node()
	if player:
		if player.has_method("refresh_sect"):
			player.refresh_sect()
		if player.has_method("refresh_appearance"):
			player.refresh_appearance()
		if player.has_method("refresh_combat_stats"):
			player.refresh_combat_stats()

	log_action("CHANGE_SECT", target_profile.display_name, "Chuyển môn phái sang: %s (%s)" % [sect.sect_name, sect.id])
	profile_modified.emit(target_profile)
	gm_state_changed.emit()
	return true

## Học full kỹ năng môn phái hiện tại (theo hàm HocKyNangMonPhai / AddSkills của source 15 phái)
func learn_all_sect_skills(target_profile: PlayerProfile) -> int:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null:
		return 0
	var sect := SectRegistry.get_by_id(target_profile.sect_id)
	if sect == null:
		return 0
	var count := 0
	for skill in sect.skills:
		target_profile.skill_levels[skill.id] = skill.max_level
		count += 1
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()
	var player := get_player_node()
	if player and player.has_method("refresh_combat_stats"):
		player.refresh_combat_stats()
	log_action("LEARN_SECT_SKILLS", target_profile.display_name, "Lĩnh hội full %d tuyệt kỹ môn phái %s" % [count, sect.sect_name])
	profile_modified.emit(target_profile)
	return count

## Tẩy tủy nhanh toàn bộ điểm tiềm năng và kỹ năng (theo TayTuyNhanh gốc 15 phái)
func reset_skills_and_stats(target_profile: PlayerProfile) -> Dictionary:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null:
		return {}
	var res: Dictionary = target_profile.refund_all_points()
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()
	var player := get_player_node()
	if player and player.has_method("refresh_combat_stats"):
		player.refresh_combat_stats()
	log_action("RESET_POINTS", target_profile.display_name, "Tẩy tủy toàn bộ điểm tiềm năng và kỹ năng")
	profile_modified.emit(target_profile)
	return res

## Tặng điểm tiềm năng & kỹ năng tự do (theo pointtiemnang & pointkynang gốc 15 phái)
func add_free_points(target_profile: PlayerProfile, potential_pts: int, skill_pts: int) -> void:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null:
		return
	target_profile.potential_points = maxi(0, target_profile.potential_points + potential_pts)
	target_profile.skill_points = maxi(0, target_profile.skill_points + skill_pts)
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()
	log_action("ADD_POINTS", target_profile.display_name, "Cộng +%d điểm tiềm năng, +%d điểm kỹ năng" % [potential_pts, skill_pts])
	profile_modified.emit(target_profile)

## Tự tăng điểm tiềm năng theo số nhập vào (hỗ trợ nhập số tự do từ GM)
func add_potential_points(target_profile: PlayerProfile, points: int) -> void:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null or points == 0:
		return
	target_profile.potential_points = maxi(0, target_profile.potential_points + points)
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()
	log_action("ADD_POTENTIAL", target_profile.display_name, "Cộng %+d điểm tiềm năng tự do (Hiện có: %d)" % [points, target_profile.potential_points])
	profile_modified.emit(target_profile)

## Tự tăng trực tiếp vào 1 thuộc tính theo số nhập (Sức mạnh / Thân pháp / Sinh khí / Nội công)
func add_single_stat(target_profile: PlayerProfile, stat_type: String, points: int) -> void:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null or points == 0:
		return
	var stat_name := ""
	match stat_type.to_lower():
		"str", "strength", "suc_manh":
			target_profile.strength += points
			stat_name = "Sức mạnh"
		"dex", "dexterity", "than_phap":
			target_profile.dexterity += points
			stat_name = "Thân pháp"
		"vit", "vitality", "sinh_khi":
			target_profile.vitality += points
			stat_name = "Sinh khí"
		"eng", "energy", "noi_cong":
			target_profile.energy += points
			stat_name = "Nội công"
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()
	var player := get_player_node()
	if player and player.has_method("refresh_combat_stats"):
		player.refresh_combat_stats()
	log_action("ADD_STAT", target_profile.display_name, "Cộng %+d điểm %s" % [points, stat_name])
	profile_modified.emit(target_profile)

## Hồi phục 100% Sinh lực, Nội lực, Thể lực cho bản thân
func restore_self_full() -> void:
	var player := get_player_node()
	if player:
		if player.get("combat_stats"):
			player.health = float(player.combat_stats.max_hp)
			if "mana" in player:
				player.mana = float(player.combat_stats.max_mana)
		else:
			player.health = player.max_health
			if "mana" in player and "max_mana" in player:
				player.mana = player.max_mana
		if player.has_signal("health_changed"):
			player.health_changed.emit(player.health, player.max_health if player.get("max_health") else (float(player.combat_stats.max_hp) if player.get("combat_stats") else 100.0))
		if player.has_signal("mana_changed"):
			player.mana_changed.emit(player.mana, player.max_mana if player.get("max_mana") else (float(player.combat_stats.max_mana) if player.get("combat_stats") else 100.0))
	var p := GameManager.local_profile
	if p:
		p.stamina = p.max_stamina
		profile_modified.emit(p)
	log_action("RESTORE_SELF", "Bản thân", "Hồi phục toàn bộ HP/MP/SP")

## Cộng chỉ số trực tiếp cho nhân vật đang chọn hoặc bản thân
func adjust_stats(target_profile: PlayerProfile, str_add: int, dex_add: int, vit_add: int, eng_add: int) -> void:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null:
		return
	target_profile.strength += str_add
	target_profile.dexterity += dex_add
	target_profile.vitality += vit_add
	target_profile.energy += eng_add
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()
	var player := get_player_node()
	if player and player.has_method("refresh_combat_stats"):
		player.refresh_combat_stats()
	log_action("ADJUST_STATS", target_profile.display_name, "Sức mạnh: %+d, Thân pháp: %+d, Sinh khí: %+d, Nội công: %+d" % [
		str_add, dex_add, vit_add, eng_add
	])
	profile_modified.emit(target_profile)

## Đặt cấp độ nhân vật
func set_player_level(target_profile: PlayerProfile, target_level: int) -> void:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null:
		return
	var old_lv := target_profile.level
	target_profile.gm_set_level(target_level)
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()
	if NetClient.is_in_world() and target_profile == GameManager.local_profile:
		NetClient.send_profile(target_profile.to_dict())
	var player := get_player_node()
	if player and player.get("refresh_appearance"):
		player.refresh_appearance()
	if player and player.has_method("refresh_combat_stats"):
		player.refresh_combat_stats()
	log_action("SET_LEVEL", target_profile.display_name, "Cấp cũ: %d -> Cấp mới: %d" % [old_lv, target_profile.level])
	profile_modified.emit(target_profile)

## Cộng/trừ số cấp nhân vật (VD +1, -10) — đi qua set_player_level nên lên cấp được cộng điểm như thật
func add_player_level(target_profile: PlayerProfile, delta: int) -> void:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null or delta == 0:
		return
	set_player_level(target_profile, target_profile.level + delta)

## Đổi cấp cho người chơi đang chọn ở tab Người Chơi: delta (absolute=false) hoặc đặt thẳng cấp (absolute=true).
## Bản thân/có profile thì sửa ngay; người chơi khác đang online thì gửi lệnh "/gmlevel" để server sửa (server
## mới là nơi giữ hồ sơ thật). Trả về câu báo cho GM.
func change_level_of(player_info: Dictionary, value: int, absolute: bool) -> String:
	var name_target: String = str(player_info.get("name", "người chơi"))
	var prof: PlayerProfile = player_info.get("profile")
	if prof == null and player_info.get("is_self", false):
		prof = GameManager.local_profile
	if prof != null:
		if absolute:
			set_player_level(prof, value)
		else:
			add_player_level(prof, value)
		player_info["level"] = prof.level
		return "Cấp của %s hiện tại: Cấp %d" % [name_target, prof.level]
	if is_server_target(player_info):
		server_act(player_info, "level", {"value": value, "abs": absolute})
		return "Đang gửi lệnh đổi cấp cho %s..." % name_target
	return "Không đổi cấp được cho %s (người chơi giả lập offline không có hồ sơ)" % name_target

## Đặt cấp tài lãnh đạo trực tiếp (0 - 100)
func set_player_lead_level(target_profile: PlayerProfile, target_lead_level: int) -> void:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null:
		return
	var old_lead := target_profile.lead_level
	var max_lead := SocialRules.max_lead_level()
	if max_lead <= 0:
		max_lead = 100
	target_profile.lead_level = clampi(target_lead_level, 0, max_lead)
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()
	if NetClient.is_in_world() and target_profile == GameManager.local_profile:
		NetClient.send_profile(target_profile.to_dict())
	log_action("SET_LEAD_LEVEL", target_profile.display_name, "Cấp lãnh đạo cũ: %d -> Cấp mới: %d" % [old_lead, target_profile.lead_level])
	profile_modified.emit(target_profile)

## Tăng/giảm số cấp tài lãnh đạo
func add_player_lead_level(target_profile: PlayerProfile, delta: int) -> void:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null or delta == 0:
		return
	var old_lead := target_profile.lead_level
	var max_lead := SocialRules.max_lead_level()
	if max_lead <= 0:
		max_lead = 100
	target_profile.lead_level = clampi(target_profile.lead_level + delta, 0, max_lead)
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()
	if NetClient.is_in_world() and target_profile == GameManager.local_profile:
		NetClient.send_profile(target_profile.to_dict())
	log_action("ADD_LEAD_LEVEL", target_profile.display_name, "Cộng %+d cấp lãnh đạo (Trước: %d, Sau: %d)" % [delta, old_lead, target_profile.lead_level])
	profile_modified.emit(target_profile)

## Tăng điểm kinh nghiệm tài lãnh đạo (tự động thăng cấp theo bảng KPlayer::AddLeadExp)
func add_player_lead_exp(target_profile: PlayerProfile, exp_amount: int) -> int:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null or exp_amount <= 0:
		return 0
	var old_lead := target_profile.lead_level
	var gained := ExpRules.add_lead_exp(target_profile, exp_amount)
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()
	if NetClient.is_in_world() and target_profile == GameManager.local_profile:
		NetClient.send_profile(target_profile.to_dict())
	log_action("ADD_LEAD_EXP", target_profile.display_name, "Cộng %+d kinh nghiệm lãnh đạo (Lên %d cấp, Cấp hiện tại: %d, Exp: %d)" % [
		exp_amount, gained, target_profile.lead_level, target_profile.lead_exp
	])
	profile_modified.emit(target_profile)
	return gained

# ==============================================================================
# 2. QUẢN TRỊ NGƯỜI CHƠI & TÌM KIẾM
# ==============================================================================

## Lấy node nhân vật người chơi chính
func get_player_node() -> CharacterBody2D:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	return tree.get_first_node_in_group("player") as CharacterBody2D

func _sect_name(sect_id: String) -> String:
	if sect_id == "":
		return "Vô môn phái"
	var s := SectRegistry.get_by_id(sect_id)
	return s.sect_name if s else "Vô môn phái"

## Danh sách người chơi online / giả lập đang có
func get_player_list() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	var local_p := GameManager.local_profile
	if local_p:
		## ID nhân vật (9 số) — cùng ID hiện ở tên/Cài đặt; chưa có thì mới lấy ID tài khoản
		var acc_id: String = str(local_p.id) if local_p.id > 0 else str(AccountApi.account.get("id", "LOCAL_01"))
		list.append({
			"id": acc_id if acc_id != "" else "LOCAL_01",
			"name": local_p.display_name,
			"level": local_p.level,
			"sect": _sect_name(local_p.sect_id),
			"camp": local_p.get_current_camp(),
			"map": VltkWorld.current.map_dir.get_file() if VltkWorld.current else "Ba Lăng Huyện",
			"pos": get_player_node().global_position if get_player_node() else Vector2.ZERO,
			"is_self": true,
			"profile": local_p,
			"server": NetClient.is_in_world()
		})

	## Nếu có danh sách người chơi từ server
	if NetClient.is_in_world() and NetWorldSync.current != null:
		for r in NetWorldSync.current._remotes.values():
			if not is_instance_valid(r):
				continue
			if local_p and r.display_name == local_p.display_name:
				continue
			list.append({
				"id": str(r.eid),
				"eid": r.eid,
				"name": r.display_name,
				"level": r.level,
				"sect": "Võ Lâm Cao Thủ",
				"camp": r.camp,
				"map": VltkWorld.current.map_dir.get_file() if VltkWorld.current else "Map chung",
				"pos": r.global_position,
				"is_self": false,
				"profile": null,
				"remote_node": r
			})
	elif local_p != null:
		## Chế độ offline: lấy danh sách người chơi giả lập từ SocialDirectory
		for m in SocialDirectory.players(local_p):
			list.append({
				"id": "BOT_%s" % m.name,
				"name": m.name,
				"level": m.level,
				"sect": _sect_name(m.sect_id),
				"camp": m.camp,
				"map": "Ba Lăng Huyện",
				"pos": Vector2(200, 200),
				"is_self": false,
				"profile": null
			})
	return list

## Tìm người chơi CHỈ theo ID (khớp đúng ID) — không tìm theo tên để tránh nhầm người trùng/giống tên.
## Đây là bản trên MÁY (offline / người đứng gần); online bảng GM hỏi server bằng server_find (tìm khắp server theo ID nhân vật).
func search_players(keyword: String) -> Array[Dictionary]:
	var q := keyword.strip_edges().to_lower()
	var all_players := get_player_list()
	if q == "":
		return all_players
	var result: Array[Dictionary] = []
	for p in all_players:
		if str(p["id"]).to_lower() == q or str(p.get("eid", "")) == q:
			result.append(p)
	return result

# ---------------------------------------------------------------- online: server giữ hồ sơ thật (GmServer)

## Đang online: bảng GM hỏi / ra lệnh cho game server (kết quả về NetClient.gm_message).
func is_online() -> bool:
	return NetClient.is_in_world()

## Tìm người chơi trên CẢ server theo ID nhân vật (9 số) / mã thực thể / đúng tên; q rỗng = tất cả; filter "all" | "online" |
## "offline". Trả lời: S_GM "players".
func server_find(q: String, filter := "all") -> void:
	NetClient.send_event("gm_find", {"q": q.strip_edges(), "filter": filter})

## Mục tiêu là người chơi khác lấy từ danh sách server (không phải bản thân) -> mọi thao tác phải qua server.
func is_server_target(info: Dictionary) -> bool:
	return is_online() and info.get("server", false) and not info.get("is_self", false)

## Ra lệnh GM lên người chơi `info` (dòng từ server_find). Trả lời: S_GM "done" {act, ok, msg, player}.
func server_act(info: Dictionary, act: String, args: Dictionary = {}) -> void:
	var d := args.duplicate()
	d["act"] = act
	d["id"] = str(info.get("id", ""))
	NetClient.send_event("gm_act", d)
	log_action("SERVER_" + act.to_upper(), str(info.get("name", "")), "ID %s %s" % [d["id"], JSON.stringify(args)])

## Dòng người chơi server trả về (GmServer.row_of) -> dạng bảng GM dùng.
func info_from_row(row: Dictionary) -> Dictionary:
	var local_p := GameManager.local_profile
	var is_self := local_p != null and local_p.id > 0 and str(local_p.id) == str(row.get("id", ""))
	return {
		"id": str(row.get("id", "")),
		"eid": int(row.get("eid", 0)),
		"name": str(row.get("name", "?")),
		"level": int(row.get("level", 0)),
		"lead_level": int(row.get("lead_level", 0)),
		"sect": str(row.get("sect", "")),
		"camp": int(row.get("camp", 0)),
		"map": str(row.get("map", "")),
		"pos": Vector2(float(row.get("x", 0)), float(row.get("y", 0))),
		"hub": bool(row.get("hub", false)),
		"muted": bool(row.get("muted", false)),
		"offline": bool(row.get("offline", false)),   ## bản đã lưu ở server tài khoản — chỉ xem
		"is_self": is_self,
		"profile": local_p if is_self else null,
		"server": true,
	}

## Kích kẹt nhân vật về điểm an toàn
func kick_stuck(player_info: Dictionary) -> void:
	var name_target: String = player_info.get("name", "Người chơi")
	if is_online() and player_info.get("server", false):
		server_act(player_info, "stuck")   ## cả bản thân: server đặt vị trí (máy tự đặt sẽ bị kéo về)
	elif player_info.get("is_self", false):
		var p_node := get_player_node()
		var w := VltkWorld.current
		if p_node and w:
			var safe: Vector2 = w.respawn_point if w.respawn_point != Vector2.INF else w.arena_rect.get_center()
			if w.respawn_point != Vector2.INF or w.arena_rect.size != Vector2.ZERO:
				p_node.global_position = safe
			if p_node.get("status_controller"):
				p_node.status_controller.clear_all_effects()
		log_action("KICK_STUCK", name_target, "Giải phóng kẹt map, đưa về điểm an toàn")
	else:
		log_action("KICK_STUCK", name_target, "Người chơi giả lập offline — không có nhân vật thật để giải kẹt")

## Dịch chuyển BẢN THÂN GM tới tọa độ chỉ định (người khác: dùng Kéo Lại Đây / Dịch chuyển hàng loạt qua server)
func teleport_player(player_info: Dictionary, target_pos: Vector2) -> void:
	var name_target: String = player_info.get("name", "Người chơi")
	if player_info.get("is_self", false):
		var p_node := get_player_node()
		if p_node:
			p_node.global_position = target_pos
		log_action("TELEPORT", name_target, "Dịch chuyển tới tọa độ (%d, %d)" % [roundi(target_pos.x), roundi(target_pos.y)])

## Dịch chuyển đến địa danh trọng yếu theo tên (khớp GM_dichuyen gốc 15 phái)
func teleport_to_location(player_info: Dictionary, loc_name: String) -> void:
	if not LOCATIONS.has(loc_name):
		return
	var pos: Vector2 = LOCATIONS[loc_name]
	teleport_player(player_info, pos)
	log_action("TELEPORT_LOC", player_info.get("name", "Người chơi"), "Dịch chuyển tức thời đến '%s' (%d, %d)" % [
		loc_name, roundi(pos.x), roundi(pos.y)
	])

## Dịch chuyển GM tới vị trí người chơi (online: server đặt vị trí — client tự đặt sẽ bị server kéo về)
func goto_player(player_info: Dictionary) -> void:
	if is_server_target(player_info):
		server_act(player_info, "goto")
		return
	var p_node := get_player_node()
	if p_node and player_info.has("pos"):
		p_node.global_position = player_info["pos"]
		log_action("GOTO_PLAYER", player_info.get("name", ""), "GM bay đến cạnh mục tiêu tại (%d, %d)" % [
			roundi(player_info["pos"].x), roundi(player_info["pos"].y)
		])

## Kéo người chơi về vị trí GM
func summon_player(player_info: Dictionary) -> void:
	if is_server_target(player_info):
		server_act(player_info, "summon")
		return
	log_action("SUMMON_PLAYER", player_info.get("name", ""), "Người chơi giả lập offline — không có nhân vật thật để kéo")

## Dịch chuyển HÀNG LOẠT toàn bộ người chơi về 1 điểm sự kiện (online: server kéo mọi người; offline: chỉ GM)
func teleport_all_players(target_pos: Vector2, current_map_only: bool = true) -> void:
	if is_online():
		NetClient.send_event("gm_mass", {"x": int(target_pos.x), "y": int(target_pos.y), "scope": "map" if current_map_only else "all"})
	else:
		var p_node := get_player_node()
		if p_node:
			p_node.global_position = target_pos
	log_action("MASS_TELEPORT", "TẤT CẢ NGƯỜI CHƠI", "Kéo toàn bộ người chơi (%s) về tọa độ (%d, %d)" % [
		"Chỉ map hiện tại" if current_map_only else "Toàn Server",
		roundi(target_pos.x), roundi(target_pos.y)
	])

## Đổi tên nhân vật
func rename_player(player_info: Dictionary, new_name: String) -> void:
	var clean_name := new_name.strip_edges()
	if clean_name == "":
		return
	var old_name: String = player_info.get("name", "")
	var p: PlayerProfile = player_info.get("profile") if player_info.get("profile") else (GameManager.local_profile if player_info.get("is_self", false) else null)
	if p:
		p.display_name = clean_name
		SaveManager.save_profile(p)
		SaveManager.flush_online.call_deferred()
		profile_modified.emit(p)
		var p_node := get_player_node()
		if p_node and p_node.has_node("Label"):
			(p_node.get_node("Label") as Label).text = clean_name
	log_action("RENAME_PLAYER", old_name, "Đổi tên thành: '%s'" % clean_name)

## Khóa tài khoản (online: server ghi vào tài khoản như web Admin + đá ra; offline: chỉ ghi sổ cục bộ)
func ban_player(player_info: Dictionary, duration_hours: int, reason: String) -> void:
	if is_server_target(player_info):
		server_act(player_info, "ban", {"minutes": duration_hours * 60, "reason": reason})
		return
	var id_target: String = player_info.get("id", player_info.get("name", ""))
	var until_time := Time.get_unix_time_from_system() + duration_hours * 3600
	banned_players[id_target] = {"until": until_time, "reason": reason}
	log_action("BAN_PLAYER", player_info.get("name", ""), "Khóa %d giờ. Lý do: %s" % [duration_hours, reason])

## Cấm ngôn / Khóa chat (online: server ghi vào tài khoản; offline: chỉ ghi sổ cục bộ)
func mute_player(player_info: Dictionary, duration_minutes: int, reason: String) -> void:
	if is_server_target(player_info):
		server_act(player_info, "mute", {"minutes": duration_minutes, "reason": reason})
		return
	var id_target: String = player_info.get("id", player_info.get("name", ""))
	var until_time := Time.get_unix_time_from_system() + duration_minutes * 60
	muted_players[id_target] = until_time
	log_action("MUTE_PLAYER", player_info.get("name", ""), "Cấm chat %d phút. Lý do: %s" % [duration_minutes, reason])

func unmute_player(player_info: Dictionary) -> void:
	if is_server_target(player_info):
		server_act(player_info, "unmute")
		return
	muted_players.erase(player_info.get("id", player_info.get("name", "")))
	log_action("UNMUTE_PLAYER", player_info.get("name", ""), "Mở chat")

## Kích đăng xuất cưỡng chế (chỉ online)
func kick_player(player_info: Dictionary) -> void:
	if is_server_target(player_info):
		server_act(player_info, "kick")
		return
	log_action("KICK_PLAYER", player_info.get("name", ""), "Không có kết nối để ngắt (offline / bản thân)")

## Mở khóa rương bảo vệ khẩn cấp
func unlock_security_storage(target_profile: PlayerProfile) -> void:
	if target_profile:
		target_profile.security_hash = ""
		target_profile.security_locked = false
		SaveManager.save_profile(target_profile)
		SaveManager.flush_online.call_deferred()
		log_action("UNLOCK_STORAGE", target_profile.display_name, "Đã xóa mật mã rương bảo vệ khẩn cấp")
		profile_modified.emit(target_profile)

# ==============================================================================
# 3. CẤP ĐỒ, TIỀN & VẬT PHẨM
# ==============================================================================

## Cấp Tiền, Tiền Xu, KNB, Danh Vọng, Phúc Duyên
func give_resources(target_profile: PlayerProfile, gold: int, knb: int, repute: int, fuyuan: int, xu: int = 0) -> void:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null:
		return
	if gold != 0:
		target_profile.gold = maxi(0, target_profile.gold + gold)
	if knb != 0:
		target_profile.jade = maxi(0, target_profile.jade + knb)
	if xu != 0:
		target_profile.xu = maxi(0, target_profile.xu + xu)
	if repute != 0:
		target_profile.prestige = maxi(0, target_profile.prestige + repute)
	if fuyuan != 0:
		target_profile.fuyuan = maxi(0, target_profile.fuyuan + fuyuan)
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()
	log_action("GIVE_RESOURCES", target_profile.display_name, "Tiền: %+d, Xu: %+d, KNB: %+d, Danh vọng: %+d, Phúc duyên: %+d" % [
		gold, xu, knb, repute, fuyuan
	])
	profile_modified.emit(target_profile)

## Cấp vật phẩm trực tiếp vào hành trang
func give_item(target_profile: PlayerProfile, item: ItemInstance) -> bool:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null or item == null:
		return false
	var ok: bool = target_profile.add_item(item)
	if ok:
		SaveManager.save_profile(target_profile)
		SaveManager.flush_online.call_deferred()
		log_action("GIVE_ITEM", target_profile.display_name, "Cấp vật phẩm: %s" % item.get_display_name())
		profile_modified.emit(target_profile)
	return ok

## Cấp trọn bộ Trang Bị Hoàng Kim Môn Phái hoàn mỹ (tương ứng LayMenuHKMP của 15 phái)
func give_hkmp_set(target_profile: PlayerProfile, group_id: int = 0) -> int:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null:
		return 0
	var gid := group_id
	if gid <= 0:
		gid = ItemDatabase.default_gold_group_for_sect(target_profile.sect_id)
	var members: Array[int] = ItemDatabase.get_gold_set_members(gid)
	if members.is_empty():
		members = ItemDatabase.get_gold_set_members(1)
	var count := 0
	for idx in members:
		var item := ItemGenerator.generate_gold(idx, 10)
		if item and target_profile.add_item(item):
			count += 1
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()
	log_action("GIVE_HKMP_SET", target_profile.display_name, "Cấp bộ Trang Bị Hoàng Kim Môn Phái (Nhóm %d, %d món)" % [gid, count])
	profile_modified.emit(target_profile)
	return count

## Cấp trọn bộ Hoàng Kim An Bang (Dây chuyền, Bội, 2 Nhẫn)
func give_an_bang_set(target_profile: PlayerProfile) -> int:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null:
		return 0
	var count := 0
	for idx in AN_BANG_INDICES:
		var it := ItemGenerator.generate_gold(idx, 10)
		if it and target_profile.add_item(it):
			count += 1
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()
	log_action("GIVE_SET", target_profile.display_name, "Cấp trọn bộ Hoàng Kim An Bang (%d món)" % count)
	profile_modified.emit(target_profile)
	return count

## Cấp trọn bộ Hoàng Kim Định Quốc (Mão, Áo, Đai, Hộ uyển, Giày, Ban chỉ)
func give_dinh_quoc_set(target_profile: PlayerProfile) -> int:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null:
		return 0
	var count := 0
	for idx in DINH_QUOC_INDICES:
		var it := ItemGenerator.generate_gold(idx, 10)
		if it and target_profile.add_item(it):
			count += 1
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()
	log_action("GIVE_SET", target_profile.display_name, "Cấp trọn bộ Hoàng Kim Định Quốc (%d món)" % count)
	profile_modified.emit(target_profile)
	return count

## Cấp trọn bộ Kim Phong (9 món Kim Phong + Thuần Tịnh Chi Giới)
func give_kim_phong_set(target_profile: PlayerProfile) -> int:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null:
		return 0
	var count := 0
	for row in KIM_PHONG_ROWS:
		var idx := ItemDatabase.gold_index_of_row(row)
		if idx >= 0:
			var it := ItemGenerator.generate_gold(idx, 10)
			if it and target_profile.add_item(it):
				count += 1
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()
	log_action("GIVE_SET", target_profile.display_name, "Cấp trọn bộ Kim Phong (%d món)" % count)
	profile_modified.emit(target_profile)
	return count

## Cấp thần mã VIP (tương ứng LayMenuNgua gốc 15 phái: Phiên Vũ, Bôn Tiêu, Chiếu Dạ, Xích Thố)
func give_horse_vip(target_profile: PlayerProfile, horse_name: String = "Phiên Vũ") -> bool:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null:
		return false
	var particular := 7 # Phiên Vũ (particular = 7, level = 10)
	if horse_name == "Bôn Tiêu":
		particular = 6
	elif horse_name == "Chiếu Dạ" or horse_name == "Xích Thố":
		particular = 5
	var horse_item := ItemGenerator.generate(ItemDatabase.Detail.HORSE, particular, 10, target_profile.get_element(), [])
	if horse_item and target_profile.add_item(horse_item):
		SaveManager.save_profile(target_profile)
		SaveManager.flush_online.call_deferred()
		log_action("GIVE_HORSE", target_profile.display_name, "Cấp chiến mã VIP: %s" % horse_name)
		profile_modified.emit(target_profile)
		return true
	return false

## Cấp trọn gói Thủy Tinh, Tinh Hồng Bảo Thạch, Phúc Duyên & Huyền Tinh Cấp 10
func give_gem_pack(target_profile: PlayerProfile) -> int:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null:
		return 0
	var count := 0
	for code in ["4_238_1", "4_239_1", "4_240_1"]: # Lam, Tử, Lục Thủy Tinh
		for i in 2:
			var it := ItemGenerator.generate_misc(code)
			if it and target_profile.add_item(it): count += 1
	for i in 2: # Tinh Hồng Bảo Thạch
		var it := ItemGenerator.generate_misc("4_353_1")
		if it and target_profile.add_item(it): count += 1
	for i in 5: # Phúc Duyên Lộ (Đại)
		var it := ItemGenerator.generate_misc("6_1_124")
		if it and target_profile.add_item(it): count += 1
	for i in 3: # Huyền Tinh Cấp 10
		var it := ItemGenerator.generate_misc(Compound.XUANJING, 10, 0, 1)
		if it and target_profile.add_item(it): count += 1
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()
	log_action("GIVE_GEMS", target_profile.display_name, "Cấp gói Nguyên Liệu Chế Tạo & Thủy Tinh (%d món)" % count)
	profile_modified.emit(target_profile)
	return count

## Cấp trọn bộ 5 Mặt Nạ thử nghiệm
func give_mask_set(target_profile: PlayerProfile) -> int:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null:
		return 0
	var count := 0
	for p in 5:
		var it := ItemGenerator.generate(ItemDatabase.Detail.MASK, p, 1, target_profile.get_element(), [5, 5, 5, 5, 5, 5])
		if it and target_profile.add_item(it):
			count += 1
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()
	log_action("GIVE_MASKS", target_profile.display_name, "Cấp bộ Mặt Nạ thử nghiệm (%d món)" % count)
	profile_modified.emit(target_profile)
	return count

## Cấp trọn bộ 5 Phi Phong thử nghiệm
func give_mantle_set(target_profile: PlayerProfile) -> int:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null:
		return 0
	var count := 0
	for lv in [1, 3, 5, 6, 7]:
		var it := ItemGenerator.generate(ItemDatabase.Detail.MANTLE, 0, lv, target_profile.get_element(), [6, 6, 6, 6, 6, 6])
		if it and target_profile.add_item(it):
			count += 1
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()
	log_action("GIVE_MANTLES", target_profile.display_name, "Cấp bộ Phi Phong thử nghiệm (%d món)" % count)
	profile_modified.emit(target_profile)
	return count

## Cấp bộ Ấn + Trang sức thử nghiệm (ItemGenerator.signet_shipin_test_items) — trả về số món đã vào hành trang.
func give_signet_shipin_set(target_profile: PlayerProfile) -> int:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null:
		return 0
	var count := 0
	for it in ItemGenerator.signet_shipin_test_items():
		if it and target_profile.add_item(it):
			count += 1
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()
	log_action("GIVE_SIGNET_SHIPIN", target_profile.display_name, "Cấp bộ Ấn + Trang sức thử nghiệm (%d món)" % count)
	profile_modified.emit(target_profile)
	return count

## Cấp trọn bộ 10 Trang Bị Xanh Cấp 10 (Full 6 dòng thuộc tính tối đa)
func give_blue_set(target_profile: PlayerProfile, elem: int = -1) -> int:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null:
		return 0
	var series := elem if elem >= 0 else target_profile.get_element()
	var slots := [
		[ItemDatabase.Detail.MELEE, 0],   # Kiếm Cấp 10
		[ItemDatabase.Detail.ARMOR, 0],   # Áo Cấp 10
		[ItemDatabase.Detail.HELM, 0],    # Mão Cấp 10
		[ItemDatabase.Detail.BOOT, 0],    # Giày Cấp 10
		[ItemDatabase.Detail.BELT, 0],    # Thắt Lưng Cấp 10
		[ItemDatabase.Detail.CUFF, 0],    # Hộ Uyển Cấp 10
		[ItemDatabase.Detail.AMULET, 0],  # Dây Chuyền Cấp 10
		[ItemDatabase.Detail.PENDANT, 0], # Ngọc Bội Cấp 10
		[ItemDatabase.Detail.RING, 0],    # Nhẫn 1 Cấp 10
		[ItemDatabase.Detail.RING, 0],    # Nhẫn 2 Cấp 10
	]
	var max_lines := [10, 10, 10, 10, 10, 10]
	var count := 0
	for s in slots:
		var it := ItemGenerator.generate(s[0], s[1], 10, series, max_lines)
		if it and target_profile.add_item(it):
			count += 1
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()
	log_action("GIVE_BLUE_SET", target_profile.display_name, "Cấp bộ 10 Trang Bị Xanh Cấp 10 full 6 dòng (%d món)" % count)
	profile_modified.emit(target_profile)
	return count

## Cấp túi Dược Phẩm, Phúc Duyên Lộ & Lệnh Bài Hoạt Động
func give_consumables_pack(target_profile: PlayerProfile) -> int:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null:
		return 0
	var count := 0
	# 5 Phúc Duyên Lộ (Đại)
	for i in 5:
		var it := ItemGenerator.generate_misc("6_1_124")
		if it and target_profile.add_item(it): count += 1
	# 5 Tiên Thảo Lộ Đặc Biệt
	for i in 5:
		var it := ItemGenerator.generate_misc("6_1_1180")
		if it and target_profile.add_item(it): count += 1
	# 5 Bách Quả Lộ
	for i in 5:
		var it := ItemGenerator.generate_misc("6_1_1437")
		if it and target_profile.add_item(it): count += 1
	# 3 Lệnh Bài Phong Lăng Độ
	for i in 3:
		var it := ItemGenerator.generate_misc("4_489_1")
		if it and target_profile.add_item(it): count += 1
	# 3 Lệnh Bài Thủy Tặc
	for i in 3:
		var it := ItemGenerator.generate_misc("6_1_2745")
		if it and target_profile.add_item(it): count += 1
	# 3 Sát Thủ Giản
	for i in 3:
		var it := ItemGenerator.generate_misc("6_1_400")
		if it and target_profile.add_item(it): count += 1
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()
	log_action("GIVE_CONSUMABLES", target_profile.display_name, "Cấp gói Dược Phẩm, Phúc Duyên & Lệnh Bài (%d món)" % count)
	profile_modified.emit(target_profile)
	return count

## Xóa sạch toàn bộ vật phẩm trong hành trang của nhân vật (tiện ích dọn dẹp khi test đồ)
func clear_inventory(target_profile: PlayerProfile) -> int:
	if target_profile == null:
		target_profile = GameManager.local_profile
	if target_profile == null:
		return 0
	var count := target_profile.inventory.size()
	target_profile.inventory.clear()
	SaveManager.save_profile(target_profile)
	SaveManager.flush_online.call_deferred()
	log_action("CLEAR_INVENTORY", target_profile.display_name, "Dọn sạch %d vật phẩm trong túi đồ" % count)
	profile_modified.emit(target_profile)
	return count

# ==============================================================================
# 4. QUẢN LÝ BOSS, TỈ LỆ RƠI ĐỒ & THẢ BOSS
# ==============================================================================

## Triệu hồi một Boss tại tọa độ chỉ định
func spawn_boss(boss_name: String, boss_res: String, series: int, level: int, boss_type: String, pos: Vector2) -> VltkMonster:
	var data := {
		"name": boss_name,
		"res": boss_res if boss_res != "" else "boss001",
		"series": series,
		"level": level,
		"is_boss": true,
		"boss_type": boss_type,
		"ai_type": "boss",
		"exp": level * 1000
	}
	var monster := VltkMonster.new()
	monster.monster_id = 9999
	monster.data = data
	monster.level = level
	monster.global_position = pos
	## Áp dụng chỉnh sửa Max HP của GM
	if monster.get("combat_stats"):
		monster.combat_stats.max_hp = int(monster.combat_stats.max_hp * boss_hp_mult)
		monster.max_health = float(monster.combat_stats.max_hp)
		monster.health = monster.max_health
	var parent := VltkWorld.entity_parent()
	if parent:
		parent.add_child(monster)
	spawned_bosses.append(monster)
	log_action("SPAWN_BOSS", boss_name, "Triệu hồi Boss cấp %d tại (%d, %d). Máu x%.1f, Dame x%.1f" % [
		level, roundi(pos.x), roundi(pos.y), boss_hp_mult, boss_damage_mult
	])
	return monster

## Dọn sạch toàn bộ boss do GM triệu hồi
func clear_spawned_bosses() -> void:
	var count := 0
	for m in spawned_bosses:
		if is_instance_valid(m):
			m.queue_free()
			count += 1
	spawned_bosses.clear()
	log_action("CLEAR_BOSSES", "Toàn Map", "Dọn sạch %d Boss đã triệu hồi" % count)

## Tìm và định vị các Boss đang hoạt động trên map (khớp tính năng GMHelp / findgoldboss gốc 15 phái)
func find_bosses() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return result
	var gm_pos := Vector2.ZERO
	var p_node := get_player_node()
	if p_node:
		gm_pos = p_node.global_position

	for node in tree.get_nodes_in_group("monsters"):
		if node is VltkMonster:
			var is_b: bool = node.gold_boss or node.small_gold_boss or (node.data.get("is_boss", false) == true)
			if is_b:
				var b_pos: Vector2 = node.global_position
				result.append({
					"name": str(node.data.get("name", "Boss")),
					"level": node.level,
					"pos": b_pos,
					"dist": gm_pos.distance_to(b_pos),
					"hp": node.health,
					"max_hp": node.max_health,
					"node": node
				})
	for b in spawned_bosses:
		if is_instance_valid(b) and b is VltkMonster:
			var already := false
			for r in result:
				if r.get("node") == b:
					already = true
					break
			if not already:
				var b_pos: Vector2 = b.global_position
				result.append({
					"name": str(b.data.get("name", "Boss GM")),
					"level": b.level,
					"pos": b_pos,
					"dist": gm_pos.distance_to(b_pos),
					"hp": b.health,
					"max_hp": b.max_health,
					"node": b
				})
	log_action("FIND_BOSSES", "Toàn Map", "Quét tìm thấy %d Boss đang hoạt động" % result.size())
	return result

# ==============================================================================
# 5. CHIẾM QUYỀN / ĐIỀU KHIỂN NHÂN VẬT KHÁC (IMPERSONATE)
# ==============================================================================

## Tiếp quản và điều khiển một nhân vật khác theo ID / Profile
func possess_player(target_profile: PlayerProfile) -> bool:
	if target_profile == null or is_possessing:
		return false
	## Không cho chiếm quyền chính nhân vật đang chơi
	if target_profile == GameManager.local_profile:
		return false
	original_profile = GameManager.local_profile
	possessed_profile = target_profile
	GameManager.local_profile = possessed_profile
	is_possessing = true
	var player_node := get_player_node()
	if player_node:
		if player_node.get("refresh_appearance"):
			player_node.refresh_appearance()
		if player_node.get("refresh_combat_stats"):
			player_node.refresh_combat_stats()
	possession_changed.emit(true, possessed_profile.display_name)
	profile_modified.emit(possessed_profile)
	log_action("POSSESS_PLAYER", possessed_profile.display_name, "GM chiếm quyền điều khiển trực tiếp nhân vật")
	return true

## Trả lại quyền kiểm soát nhân vật ban đầu cho GM
func release_possession() -> void:
	if not is_possessing or original_profile == null:
		return
	var target_name := possessed_profile.display_name if possessed_profile else ""
	var orig_p := original_profile
	GameManager.local_profile = original_profile
	possessed_profile = null
	original_profile = null
	is_possessing = false
	var player_node := get_player_node()
	if player_node:
		if player_node.get("refresh_appearance"):
			player_node.refresh_appearance()
		if player_node.get("refresh_combat_stats"):
			player_node.refresh_combat_stats()
	possession_changed.emit(false, "")
	profile_modified.emit(orig_p)
	log_action("RELEASE_POSSESSION", target_name, "GM hoàn trả quyền điều khiển về nhân vật gốc")

# ==============================================================================
# 6. THÔNG BÁO & SỰ KIỆN TOÀN SERVER
# ==============================================================================

## Phát thông báo toàn server (chạy chữ vàng Marquee)
func broadcast_announcement(text: String) -> void:
	if text.strip_edges() == "":
		return
	if NetClient.is_in_world():
		NetClient.send_chat(ChatServer.WORLD, "", "[HỆ THỐNG GM]: %s" % text)
	log_action("BROADCAST", "Toàn Server", text)

## Lưu toàn bộ dữ liệu & Kick an toàn chống Rollback (tương ứng kickroll / kickall của GM 15 phái)
func kick_all_save_data() -> void:
	if GameManager.local_profile:
		SaveManager.save_profile(GameManager.local_profile)
	SaveManager.flush_online()
	if NetClient.is_in_world():
		NetClient.send_chat(ChatServer.WORLD, "", "[HỆ THỐNG]: GM đã lưu toàn bộ tiến trình người chơi và kích hoạt bảo trì.")
	log_action("KICK_ALL_SAVE", "Toàn Server", "Đã lưu toàn bộ tiến trình nhân vật & kích hoạt bảo vệ chống Rollback")
