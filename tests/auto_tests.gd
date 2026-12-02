extends Node
## Auto đánh (AutoSettings / AutoController / AutoSettingsWindow): godot --headless --path . res://tests/auto_tests.tscn
var _fail := 0
func check(n: String, c: bool) -> void:
	print("PASS " if c else "FAIL ", n)
	if not c: _fail += 1

class Dummy extends Node2D:
	var dead := false
	var data := {"series": 0}
	var blue_boss := false
	var health := 100.0
	var max_health := 100.0
	func is_dead() -> bool: return dead
	func get_body_height() -> float: return 60.0

func _ready() -> void:
	var profile := PlayerProfile.new()
	profile.display_name = "Thử Auto"
	profile.set_sect(SectRegistry.load_all()[0])
	GameManager.local_profile = profile
	test_settings_roundtrip(profile)
	var player: Node2D = load("res://player/player.tscn").instantiate()
	add_child(player)
	player.global_position = Vector2.ZERO
	await get_tree().process_frame
	await test_targeting(player, profile)
	await test_melee_attack(player, profile)
	await test_anchor_chase(player, profile)
	await test_rest_no_mana(player, profile)
	await test_auto_return(player, profile)
	await test_loot(player, profile)
	await test_team_only_when_running(player, profile)
	await test_window(profile)
	print("RESULT fail=", _fail)
	get_tree().quit(1 if _fail > 0 else 0)

func test_settings_roundtrip(profile: PlayerProfile) -> void:
	var s := profile.get_auto_settings()
	s.scan_range = 1234
	s.attack_skills[1] = "abc"
	s.elements[2] = false
	s.route.append(Vector2(300, 400))
	s.has_anchor = true
	s.anchor = Vector2(10, 20)
	s.filter_rows.append({"text": "sinh lực", "min": 50})
	profile.auto_mode = AutoSettings.Mode.PK
	profile.auto_presets[1].target_monsters = false
	var json := JSON.stringify(profile.to_dict())
	var back := PlayerProfile.from_dict(JSON.parse_string(json))
	var b := back.auto_presets[0]
	check("lưu bộ đang chọn = PK", back.auto_mode == AutoSettings.Mode.PK)
	check("số nguyên giữ đúng kiểu", b.scan_range == 1234 and typeof(b.scan_range) == TYPE_INT)
	check("ô kỹ năng", b.attack_skills == ["", "abc", ""])
	check("ngũ hành", b.elements[2] == false and b.elements.size() == 5)
	check("toạ độ chạy", b.route.size() == 1 and b.route[0] == Vector2(300, 400))
	check("điểm đánh quanh", b.has_anchor and b.anchor == Vector2(10, 20))
	check("dòng lọc", b.filter_rows.size() == 1 and str(b.filter_rows[0]["text"]) == "sinh lực")
	check("bộ PK riêng", back.auto_presets[1].target_monsters == false)
	## trả lại mặc định cho các ca sau
	profile.auto_mode = AutoSettings.Mode.TRAIN
	profile.auto_presets[0] = AutoSettings.new()

func _dummy(pos: Vector2, series := 0) -> Dummy:
	var d := Dummy.new()
	d.global_position = pos
	d.data = {"series": series}
	d.add_to_group("enemies")
	add_child(d)
	return d

func test_targeting(player: Node2D, profile: PlayerProfile) -> void:
	var s := profile.get_auto_settings()
	var auto: AutoController = player.auto
	var near := _dummy(Vector2(80, 0), 1)
	var far := _dummy(Vector2(400, 0), 0)
	player.is_auto_mode = true
	await get_tree().physics_frame
	await get_tree().physics_frame
	check("auto chạy khi bật", auto.running)
	check("chọn quái gần nhất", auto._find_target(s, false) == near)
	s.elements[1] = false
	check("lọc ngũ hành bỏ hệ Mộc", auto._find_target(s, false) == far)
	s.elements[1] = true
	far.blue_boss = true
	check("ưu tiên Boss", auto._find_target(s, false) == far)
	s.prefer_boss = false
	near.health = 90.0
	far.health = 10.0
	s.prefer_low_hp = true
	check("ưu tiên thấp máu", auto._find_target(s, false) == far)
	s.prefer_low_hp = false
	s.target_monsters = false
	check("tắt đánh quái", auto._find_target(s, false) == null)
	s.target_monsters = true
	s.scan_range = 50
	check("ngoài phạm vi", auto._find_target(s, false) == null)
	s.scan_range = 1500
	s.anchor_on = true
	s.has_anchor = true
	s.anchor = Vector2(400, 30)
	s.anchor_radius = 100
	check("đánh quanh điểm chỉ đánh trong vùng", auto._find_target(s, false) == far)
	var feet_at_spawn := player.global_position + Vector2(0, VltkWorld.FEET_OFFSET)
	check("player ở (0,0) ngoài vùng anchor", auto._is_outside_zone(feet_at_spawn, s))
	auto.tick(0.16, true)
	check("player ở ngoài vùng anchor không nhắm mục tiêu bừa", auto.target == null)
	var feet_at_anchor := s.anchor
	check("player ở anchor trong vùng", not auto._is_outside_zone(feet_at_anchor, s))
	s.anchor_on = false
	player.is_auto_mode = false
	await get_tree().physics_frame
	check("tắt auto thì dừng", not auto.running)
	near.queue_free()
	far.queue_free()
	await get_tree().process_frame

	## Thử tự động dùng TDP khi hết bình sinh lực
	player.is_auto_mode = true
	auto.running = true
	s.tdp_no_hp_potion = true
	player.health = player.max_health * (s.hp_lv2 + 5) / 100.0
	auto._tick_recovery(s)
	check("hết bình máu nhưng còn trên Mức 2: vẫn đánh tiếp", player.is_auto_mode and auto.running)
	player.health = player.max_health * (s.hp_lv2 - 5) / 100.0
	check("phù khi hết bình máu và máu dưới Mức 2", auto._tick_recovery(s))
	check("tự dừng auto sau khi phù", not player.is_auto_mode and not auto.running)
	player.health = 100.0

	## Thử khoảng cách tiếp cận
	s.approach = 200
	var stop_d := auto._stop_distance(s)
	check("tính cự ly tiếp cận hợp lệ", stop_d > 0.0 and stop_d <= 200.0)

func test_melee_attack(player: Node2D, profile: PlayerProfile) -> void:
	for i in 90:
		if not player.is_casting and not player.is_attacking:
			break
		await get_tree().physics_frame
	var tvb := SectRegistry.get_by_id("thien_vuong_bang")
	var old_sect := profile.sect_id
	var old_main := profile.main_skill_id
	if tvb != null:
		profile.set_sect(tvb)
		player.skill_controller.setup(tvb)
		profile.main_skill_id = ""
	var enemy := VltkMonster.spawn(self, 1, 1, player.global_position + Vector2(0, VltkWorld.FEET_OFFSET), false)
	if enemy == null:
		check("spawn VltkMonster cho test cận chiến", false)
		return
	var cast_count := [0]
	var on_cast := func(_id: String) -> void: cast_count[0] += 1
	player.skill_controller.skill_cast.connect(on_cast)
	player.is_auto_mode = true
	for i in 30:
		await get_tree().physics_frame
		if cast_count[0] > 0:
			break
	player.is_auto_mode = false
	player.skill_controller.skill_cast.disconnect(on_cast)
	check("auto tự đánh quái bằng chiêu cận chiến tầm ngắn", cast_count[0] > 0)
	enemy.queue_free()
	var restore_sect := SectRegistry.get_by_id(old_sect)
	profile.sect_id = old_sect
	profile.main_skill_id = old_main
	player.skill_controller.setup(restore_sect)
	await get_tree().process_frame

## Đánh quanh điểm: quái trong vùng nhưng ngoài tầm đòn -> phải đuổi tới và đánh (trước đây vừa rời điểm > 80px là bỏ mục tiêu,
## chạy về điểm rồi lại chọn chính nó -> đi qua đi lại không bao giờ ra chiêu). Điểm lưu ở bản đồ khác thì bỏ qua, vẫn đánh.
func test_anchor_chase(player: Node2D, profile: PlayerProfile) -> void:
	for case in [["đánh quanh điểm: đuổi quái trong vùng và đánh", ""], ["điểm lưu ở bản đồ khác: bỏ qua điểm, vẫn đánh", "map_khac"]]:
		for i in 90:
			if not player.is_casting and not player.is_attacking:
				break
			await get_tree().physics_frame
		profile.auto_presets[0] = AutoSettings.new()
		var s := profile.get_auto_settings()
		player.global_position = Vector2.ZERO
		player.stop_walking()
		s.anchor_on = true
		s.has_anchor = true
		s.anchor_map = case[1]
		s.anchor = Vector2(0, VltkWorld.FEET_OFFSET) if case[1] == "" else Vector2(5000, 5000)
		var enemy := VltkMonster.spawn(self, 1, 1, Vector2(300, VltkWorld.FEET_OFFSET), false)
		var n := [0]
		var on_cast := func(_id: String) -> void: n[0] += 1
		player.skill_controller.skill_cast.connect(on_cast)
		player.is_auto_mode = true
		for i in 300:
			await get_tree().physics_frame
			if n[0] > 0:
				break
		player.is_auto_mode = false
		player.skill_controller.skill_cast.disconnect(on_cast)
		check(case[0], n[0] > 0)
		if is_instance_valid(enemy):
			enemy.queue_free()
		await get_tree().physics_frame
	profile.auto_presets[0] = AutoSettings.new()

## Hết nội lực, không có bình nội lực, quanh mình không có địch -> ngồi thiền (hồi cả nội lực), không đứng bấm chiêu mãi.
func test_rest_no_mana(player: Node2D, profile: PlayerProfile) -> void:
	for i in 90:
		if not player.is_casting and not player.is_attacking:
			break
		await get_tree().physics_frame
	var old_sect := profile.sect_id
	var old_mode := GameManager.game_mode
	GameManager.game_mode = GameManager.GameMode.MAIN_MAP   ## Vượt Ải offline miễn nội lực -> thử ở bản đồ chính
	var nm := SectRegistry.get_by_id("nga_mi")
	profile.set_sect(nm)
	player.skill_controller.setup(nm)
	profile.auto_presets[0] = AutoSettings.new()
	var s := profile.get_auto_settings()
	s.attack_skills[0] = "nga_mi_phieu_tuyet_xuyen_van"     ## chiêu đánh tốn nội lực, không hạn chế vũ khí
	var skill: SkillDefinition = player.auto._attack_skill(s)
	check("chiêu tốn nội lực được chọn", skill != null and skill.id == "nga_mi_phieu_tuyet_xuyen_van")
	var old_mana: float = player.mana
	player.mana = 0.0
	check("báo thiếu nội lực", player.skill_controller.get_resource_shortage(skill, player) != "")
	player.is_auto_mode = true
	for i in 20:
		await get_tree().physics_frame
	check("hết nội lực, không có địch: ngồi thiền", player.is_sitting())
	player.is_auto_mode = false
	await get_tree().physics_frame
	if player.is_sitting():
		player.toggle_sit()
	player.mana = old_mana
	GameManager.game_mode = old_mode
	profile.auto_presets[0] = AutoSettings.new()
	var back := SectRegistry.get_by_id(old_sect)
	profile.set_sect(back)
	player.skill_controller.setup(back)
	await get_tree().process_frame

## Vòng Thổ Địa Phù -> quay lại (AutoReturn): vé ghi đúng map/phòng/toạ độ, map PK không quay lại, ở lại thành khi vẫn hết bình,
## vào lại đúng bản đồ thì tự bật auto + đi về toạ độ cũ, sang bản đồ khác thì bỏ vé.
func test_auto_return(player: Node2D, profile: PlayerProfile) -> void:
	var old_fm: Dictionary = GameManager.field_map
	var old_stage = GameManager.current_stage
	var old_world := VltkWorld.current
	GameManager.current_stage = null
	profile.auto_presets[0] = AutoSettings.new()
	var s := profile.get_auto_settings()
	var m: Dictionary = MapCatalog.in_tier(1)[0] if not MapCatalog.in_tier(1).is_empty() else {"id": 1, "name": "Thử", "dir": "res://x", "level": 1}
	var fm: Dictionary = m.duplicate(true)
	fm["field"] = {"server": {"host": "h"}, "action": {"op": "create", "map_id": int(m["id"]), "tier": 0, "stars": 0, "password": "abc"}}
	GameManager.field_map = fm
	check("map luyện công quay lại được", AutoReturn.can_return_here())
	var tk := AutoReturn.make_ticket(s, profile, Vector2(120, 340))
	check("vé: đúng bản đồ, bỏ khoá field, giữ mật khẩu + toạ độ đứng", int(tk.get("map_id", 0)) == int(m["id"])
			and not (tk["entry"] as Dictionary).has("field") and str(tk["password"]) == "abc" and tk["feet"] == [120.0, 340.0]
			and bool(tk["online_room"]) and not bool(tk["train"]))
	s.anchor_on = true
	s.has_anchor = true
	s.anchor = Vector2(500, 600)
	tk = AutoReturn.make_ticket(s, profile, Vector2(120, 340))
	check("vé: bật Đánh quanh điểm thì về đúng điểm đã lưu", tk["feet"] == [500.0, 600.0])
	s.anchor_on = false
	var pk_fm := fm.duplicate(true)
	pk_fm["pk"] = {"mode": 1}
	GameManager.field_map = pk_fm
	check("map PK không quay lại", not AutoReturn.can_return_here())
	s.train_map = str(m["id"])
	tk = AutoReturn.make_ticket(s, profile, Vector2.ZERO)
	check("không quay lại điểm cũ được -> Bản đồ luyện công", bool(tk.get("train", false)) and int(tk["map_id"]) == int(m["id"]))
	s.train_map = ""
	check("không điểm cũ, không bản đồ luyện công -> ở lại thành", AutoReturn.make_ticket(s, profile, Vector2.ZERO).is_empty())
	## Ở lại thành khi vẫn hết bình (chưa có Hậu cần): không quay lại để phù tiếp
	AutoReturn.ticket = {"state": AutoReturn.STATE_TOWN, "reason": "Hết bình sinh lực"}
	var had: Array = profile.inventory.duplicate()
	profile.inventory = profile.inventory.filter(func(it: ItemInstance) -> bool: return not PotionEffect.heals(it))
	check("vẫn hết bình sinh lực -> ở lại thành", AutoReturn.stay_reason(s, profile) == "Hết bình sinh lực")
	AutoReturn.ticket["reason"] = "Hành trang đầy"
	check("túi còn chỗ -> quay lại được", AutoReturn.stay_reason(s, profile) == "")
	profile.inventory = had
	## Không có phù trong túi: go_to_town báo false (auto dừng tại chỗ như cũ)
	var no_tdp: Array = profile.inventory.filter(func(it: ItemInstance) -> bool: return not ItemConsumer.is_town_portal(it))
	var keep_inv: Array = profile.inventory.duplicate()
	profile.inventory = no_tdp
	GameManager.field_map = fm
	check("không có Thổ Địa Phù -> không về thành", not AutoReturn.go_to_town(player, s, Vector2.ZERO, "x"))
	profile.inventory = keep_inv
	## Tới nơi: đúng bản đồ của vé -> bật auto + đi về toạ độ cũ
	var w := VltkWorld.new()
	w.map_dir = "res://world/maps/map_thu"
	VltkWorld.current = w
	player.is_auto_mode = false
	await get_tree().physics_frame
	AutoReturn.ticket = {"state": AutoReturn.STATE_ARRIVING, "dir": "res://world/maps/map_thu", "feet": [300.0, 30.0]}
	AutoReturn._arrive_seen_ms = Time.get_ticks_msec() - 5000
	player.auto.tick(0.016, false)
	check("tới đúng bản đồ: tự bật lại auto", player.is_auto_mode and AutoReturn.ticket.is_empty())
	check("tới đúng bản đồ: đi về toạ độ cũ", player.auto._return_feet == Vector2(300, 30))
	player.is_auto_mode = false
	await get_tree().physics_frame
	player.auto._return_feet = Vector2.INF
	player.stop_walking()
	AutoReturn.ticket = {"state": AutoReturn.STATE_ARRIVING, "dir": "res://world/maps/map_khac", "feet": [1.0, 1.0]}
	player.auto.tick(0.016, false)
	check("sang bản đồ khác: bỏ vé, không bật auto", not player.is_auto_mode and AutoReturn.ticket.is_empty())
	VltkWorld.current = old_world
	w.free()
	GameManager.field_map = old_fm
	GameManager.current_stage = old_stage
	profile.auto_presets[0] = AutoSettings.new()

func test_loot(player: Node2D, profile: PlayerProfile) -> void:
	var s := profile.get_auto_settings()
	var drop := GroundDrop.new()
	drop.setup_money(77)
	add_child(drop)
	drop.global_position = player.global_position + Vector2(10, VltkWorld.FEET_OFFSET)
	var gold_before := profile.gold
	s.pick_money = false
	check("tắt nhặt tiền thì bỏ qua", not player.auto._wants(drop, s))
	s.pick_money = true
	player.is_auto_mode = true
	for i in 20:
		await get_tree().physics_frame
	player.is_auto_mode = false
	check("auto nhặt tiền", profile.gold == gold_before + 77)
	var item := ItemInstance.new()
	item.magic = [{"attrib": "lifemax_v", "value": [60, 0, 0]}]
	var text := ItemText.format_attrib("lifemax_v", [60, 0, 0])
	var key := text.substr(0, 5)
	check("lọc thuộc tính khớp (%s)" % text, AutoController.matches_filter(item, [{"text": key, "min": 50}]))
	check("lọc thuộc tính dưới mức", not AutoController.matches_filter(item, [{"text": key, "min": 70}]))

## Thiết lập tổ đội của Auto chỉ có hiệu lực khi auto đang chạy.
func test_team_only_when_running(player: Node2D, profile: PlayerProfile) -> void:
	var s := profile.get_auto_settings()
	var team := SocialHub.of(profile).team
	s.team_on = true
	s.accept_mode = 0
	player.is_auto_mode = false
	player.auto.tick(0.016, false)
	player.auto.apply_settings()   ## như lưu cửa sổ thiết lập lúc auto đang tắt
	check("auto tắt: thiết lập tổ đội chưa có hiệu lực", not player.auto.running and not team.auto_team and not team.auto_refuse_invite)
	## Auto đang chạy (_start gọi apply_settings) — đặt thẳng cờ chạy: tick thật còn tự hồi phục / phù về thành tuỳ túi đồ.
	player.auto.running = true
	player.auto.apply_settings()
	check("auto bật: thiết lập tổ đội có hiệu lực", player.auto.running and team.auto_team and team.auto_refuse_invite)
	player.auto.tick(0.016, false)  ## tắt auto
	check("tắt auto: thiết lập tổ đội thôi hiệu lực", not team.auto_team and not team.auto_refuse_invite)
	s.accept_mode = 1

func test_window(profile: PlayerProfile) -> void:
	var win := AutoSettingsWindow.open(self, profile)
	for page in AutoSettingsWindow.PAGES.size():
		win._set_page(page)
		await get_tree().process_frame
	win._set_mode(AutoSettings.Mode.PK)
	await get_tree().process_frame
	check("đổi thẻ PK đổi bộ dùng", profile.auto_mode == AutoSettings.Mode.PK and win._s == profile.auto_presets[1])
	check("khung có nội dung", win._content.get_child_count() > 0)
	win._set_page(2)
	await get_tree().process_frame
	var spin := _find_first_spinbox(win._content)
	check("tab Di chuyển có SpinBox", spin != null)
	if spin != null:
		spin.get_line_edit().text = "350"
	win.close_requested.emit()
	check("đóng modal vẫn lưu số vừa gõ vào SpinBox chưa nhấn Enter", profile.auto_presets[1].anchor_radius == 350)

func _find_first_spinbox(node: Node) -> SpinBox:
	if node is SpinBox:
		return node as SpinBox
	for c in node.get_children():
		var found := _find_first_spinbox(c)
		if found != null:
			return found
	return null
