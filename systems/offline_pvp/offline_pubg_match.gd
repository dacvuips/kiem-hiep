extends Node
class_name OfflinePubgMatch
## PUBG OFFLINE — Chiến Trường Sinh Tồn chơi 1 mình với BOT (không mạng, không NetClient / AccountApi).
## Main gắn node này khi field_map là trận PUBG offline (PubgManager.start_offline_match). Vòng bo / thời tiết / rơi đồ của quái /
## hồ sơ tạm cấp 200 dùng nguyên PubgManager + VltkWorld như bản offline cũ; node này chỉ thêm ĐỐI THỦ:
##   - Đầu trận sinh đúng `bot_count` bot (OfflineBot, luật PUBG) rải khắp map, cách người chơi và cách nhau.
##   - Bot chết là HẾT — không sinh lại. Đồ trên người bot rơi xuống đất (nhặt lại được).
##   - Vòng bo trừ máu cả bot (PubgManager.register_bot), bot tự chạy vào bo.
##   - Người chơi chết -> xếp hạng = số người còn sống + 1, về Hub. Chỉ còn mình người chơi -> THẮNG.

const HUB_SCENE := "res://ui/character_hub/CharacterHub.tscn"
const FIGHTER_GROUP := &"pubg_fighters"
const PREPARE_SEC := 10.0          ## bot đứng yên chừng này giây đầu trận (người chơi chọn thẻ ngựa / vũ khí)
const LEAVE_AFTER_SEC := 10.0
const BOT_POTIONS := 50            ## = số bình người chơi được cấp (PubgManager.apply_match_build)
const MIN_SPAWN_GAP := 1000.0     ## bot rải xa nhau (như nhảy dù), không dồn 1 bãi quái mà đánh nhau ngay giây đầu
## [Sức mạnh, Thân pháp, Sinh khí, Nội công] — tỉ lệ chia điểm tiềm năng của bot PUBG.
const SPLIT_PHYSICAL := [0.35, 0.2, 0.45, 0.0]
const SPLIT_INNER := [0.0, 0.1, 0.45, 0.45]
const DEFAULT_BOTS := 15

var bot_count := DEFAULT_BOTS
var bot_difficulty: int = 1   ## OfflineBot.Difficulty: 0 Dễ, 1 Thường, 2 Khó (chọn ở thẻ tab Ải)
var bots: Array[OfflineBot] = []
var alive_bots := 0
var player_kills := 0
var running := false
var done := false
var match_time := 0.0
## Đếm số lần sinh bot (test kiểm tra không sinh lại).
var spawned_total := 0

var _player: Node2D = null
var _spawned := false
var _prepare := PREPARE_SEC
var _leave_in := -1.0
var _hud: CanvasLayer
var _info: Label
var _result: PanelContainer

func _ready() -> void:
	bot_count = clampi(int(GameManager.field_map.get("pubg_bots", DEFAULT_BOTS)), 1, 49)
	bot_difficulty = clampi(int(GameManager.field_map.get("pubg_bot_difficulty", OfflineBot.Difficulty.NORMAL)), 0, 2)
	_build_hud()

func _process(delta: float) -> void:
	if _leave_in >= 0.0:
		_leave_in -= delta
		if _leave_in <= 0.0:
			_leave_in = -1.0
			go_home()
		return
	if not _spawned:
		_try_spawn()
		return
	if done:
		return
	match_time += delta
	if not running:
		_prepare -= delta
		_update_hud()
		if _prepare <= 0.0:
			_start_fight()
		return
	_update_hud()

# ---------------------------------------------------------------- sinh bot (1 lần duy nhất)

func _try_spawn() -> void:
	OfflineBotChat.ensure(self)
	var parent := VltkWorld.entity_parent()
	_player = get_tree().get_first_node_in_group("player") as Node2D
	if parent == null or _player == null or VltkWorld.current == null:
		return
	_spawned = true
	_player.add_to_group(FIGHTER_GROUP)
	if "suppress_death_popup" in _player:
		_player.suppress_death_popup = true
	if _player.has_signal("died"):
		_player.died.connect(_on_player_died)
	var box := PubgManager.fixed_outer_boundary
	var grid := SurvivalMaps.grid(PubgManager.map_id)
	var taken: Array[Vector2] = [VltkMath.ground_of(_player)]
	for i in bot_count:
		var feet := _pick_spawn(box, grid, taken)
		taken.append(feet)
		var bot := OfflineBot.new()
		bot.name = "PubgBot_%d" % (i + 1)
		bot.is_match_fighter = true
		bot.pubg_rules = true
		bot.difficulty = bot_difficulty
		bot.sight_px = 1100.0
		bot.fighter_group = FIGHTER_GROUP
		bot.cast_target_group = &"moba_all"   ## trúng người chơi + bot khác + quái (lấy đồ)
		bot.setup(make_bot_profile())
		bot.position = feet - Vector2(0, PkBot.FEET_OFFSET)
		bot.pk_enemy = true
		bot.invulnerable = true
		bot.active = false
		bot.add_to_group(FIGHTER_GROUP)
		parent.add_child(bot)
		bot.potions_left = BOT_POTIONS
		bot.died.connect(_on_bot_died)
		PubgManager.register_bot(bot)
		bots.append(bot)
		spawned_total += 1
	alive_bots = bots.size()
	_say("Chiến Trường Sinh Tồn: %d đối thủ đã nhảy dù xuống map. Bot sẽ hành động sau %d giây!" % [bot_count, int(PREPARE_SEC)])
	_update_hud()

func _pick_spawn(box: Rect2, grid: MapGrid, taken: Array[Vector2]) -> Vector2:
	var best := Vector2.ZERO
	var best_gap := -1.0
	for _try in 24:
		var p := SurvivalMaps.pick_spawn_pos(box, grid)
		var gap := INF
		for t in taken:
			gap = minf(gap, p.distance_to(t))
		if gap >= MIN_SPAWN_GAP:
			return p
		if gap > best_gap:
			best_gap = gap
			best = p
	return best if best != Vector2.ZERO else box.get_center()

## Nhân vật bot PUBG = như người chơi: cấp 200, max kỹ năng phái, tay trắng trừ vũ khí trắng cấp 10 hợp đòn chính + 1 ngựa 8x
## (bằng 2 thẻ người chơi chọn đầu trận); đồ tốt hơn phải tự nhặt trong trận.
static func make_bot_profile() -> PlayerProfile:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var p := PkBotProfile.create(200, "", rng)
	var sect := SectRegistry.get_by_id(p.sect_id)
	## Cộng lại điểm tiềm năng kiểu người chơi PUBG (tay trắng, không đồ cộng máu): dồn nhiều Sinh khí hơn bot PK thường,
	## không thì vài đòn là gục, không kịp bơm thuốc.
	var start := p.get_start_stats()
	var spent := (p.strength - int(start[0])) + (p.dexterity - int(start[1])) + (p.vitality - int(start[2])) + (p.energy - int(start[3]))
	p.apply_start_stats()
	p.potential_points += maxi(0, spent)
	if sect != null:
		var split: Array = SPLIT_PHYSICAL if PkBotProfile.is_physical_sect(sect) else SPLIT_INNER
		var total := p.potential_points
		var order := [PlayerProfile.BaseStat.STRENGTH, PlayerProfile.BaseStat.DEXTERITY, PlayerProfile.BaseStat.VITALITY, PlayerProfile.BaseStat.ENERGY]
		for i in order.size():
			p.add_potential_points(order[i], int(total * float(split[i])))
		p.add_potential_points(PlayerProfile.BaseStat.VITALITY, p.potential_points)
	if sect != null:
		for sk in sect.skills:
			if sk != null and sk.id != "":
				p.skill_levels[sk.id] = sk.max_level if sk.max_level > 0 else 20
		var main := PkBotProfile.best_attack_skill(p, sect)
		if main != null:
			p.main_skill_id = main.id
	var main_skill: SkillDefinition = null
	if sect != null:
		for s in sect.skills:
			if s.id == p.main_skill_id:
				main_skill = s
	p.equipment.clear()
	p.inventory.clear()
	for detail in [ItemDatabase.Detail.MELEE, ItemDatabase.Detail.RANGE]:
		var particular := PkBotProfile._pick_particular(detail, main_skill, rng)
		if particular < 0:
			continue
		var w := ItemGenerator.generate(detail, particular, PubgDraftPopup.weapon_level(PubgDraftPopup.TIER_PUBG), rng.randi() % 5, [])
		if w != null:
			p.equipment[Equipment.Part.WEAPON] = w
			break
	var horse := PubgDraftPopup.make_horse(rng.randi_range(1, 5), rng.randi() % 5)
	if horse != null:
		p.equipment[Equipment.Part.HORSE] = horse
	return p

# ---------------------------------------------------------------- trận

func _start_fight() -> void:
	running = true
	for b in bots:
		if is_instance_valid(b) and not b.is_dead():
			b.invulnerable = false
			b.active = true
	_say("Bắt đầu! Hạ hết đối thủ, chạy vào vòng bo để sống sót.")
	_greet(bots)

func _on_bot_died(bot: PkBot) -> void:
	alive_bots = maxi(0, alive_bots - 1)
	PubgManager.unregister_bot(bot)
	var killer := bot.last_attacker_name if bot.last_attacker_name != "" else "Vòng bo"
	if bot.last_attacker != null and is_instance_valid(bot.last_attacker) and bot.last_attacker == _player:
		player_kills += 1
	_say("%s hạ gục %s — còn %d người." % [killer, bot.profile.display_name, _alive_total()])
	if bot is OfflineBot:
		var loot: Array = (bot as OfflineBot).death_loot()
		if not loot.is_empty() and bot.get_parent() != null:
			GroundDrop.spawn_drops(bot.get_parent(), bot.get_ground_position(), loot)
	bot.remove_from_group(FIGHTER_GROUP)
	get_tree().create_timer(4.0).timeout.connect(func() -> void:
		if is_instance_valid(bot):
			bot.queue_free())
	_update_hud()
	if alive_bots == 0 and _player != null and not (_player.has_method("is_dead") and _player.is_dead()):
		_finish(1)

func _on_player_died() -> void:
	if done:
		return
	_taunt_player_killer(bots, _player)
	_finish(alive_bots + 1)

## Vài bot chào đầu trận (rải thời gian như người gõ).
static func _greet(list: Array) -> void:
	var chat := OfflineBotChat.current
	if chat == null:
		return
	var pool := list.duplicate()
	pool.shuffle()
	var n := 0
	for b in pool:
		if n >= 3:
			break
		if is_instance_valid(b) and chat.event(b, "greet", 1.0, {}, 0.8 + n * randf_range(1.0, 2.0)):
			n += 1

## Bot vừa ra đòn trúng người chơi lúc người chơi gục -> khiêu khích.
static func _taunt_player_killer(list: Array, player: Node) -> void:
	var chat := OfflineBotChat.current
	if chat == null or player == null:
		return
	var best: OfflineBot = null
	for b in list:
		if is_instance_valid(b) and b is OfflineBot and (b as OfflineBot).last_hit_node == player \
				and (b as OfflineBot)._time - (b as OfflineBot).last_hit_time < 3.0:
			if best == null or (b as OfflineBot).last_hit_time > best.last_hit_time:
				best = b
	if best != null:
		var pn := GameManager.local_profile.display_name if GameManager.local_profile != null else "ngươi"
		chat.event(best, "kill", 0.9, {"v": pn}, 0.5)

func _alive_total() -> int:
	var p_alive: bool = _player != null and is_instance_valid(_player) and not (_player.has_method("is_dead") and _player.is_dead())
	return alive_bots + (1 if p_alive else 0)

func _finish(rank: int) -> void:
	if done:
		return
	done = true
	running = false
	for b in bots:
		if is_instance_valid(b):
			b.active = false
			b.invulnerable = true
	var won := rank == 1
	var title := "ĐẠI CÁT ĐẠI LỢI — TỐI NAY ĂN GÀ!" if won else "Bạn đã bị loại"
	_show_result(title, "Hạng #%d / %d   ·   Hạ gục: %d" % [rank, bot_count + 1, player_kills])
	_say("%s Hạng #%d." % [title, rank])
	if won and OfflineBotChat.current != null:
		var names: Array = []
		for b in bots:
			if is_instance_valid(b) and b is PkBot and (b as PkBot).profile != null:
				names.append((b as PkBot).profile.display_name)
		OfflineBotChat.current.match_over(GameManager.local_profile.display_name if GameManager.local_profile else "Bạn", names, true)
	_leave_in = LEAVE_AFTER_SEC

func go_home() -> void:
	done = true
	GameManager.field_map = {}
	GameManager.is_game_over = false
	if is_inside_tree():
		get_tree().change_scene_to_file(HUB_SCENE)

# ---------------------------------------------------------------- HUD

func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.layer = 25
	add_child(_hud)
	_info = Label.new()
	_info.set_anchors_preset(Control.PRESET_CENTER_TOP)   ## giữa phía trên, ngay dưới dòng trạng thái vòng bo
	_info.offset_left = -300
	_info.offset_right = 300
	_info.offset_top = 66
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_info.add_theme_font_size_override("font_size", 16)
	_info.add_theme_color_override("font_color", Color(1.0, 0.88, 0.45))
	_info.add_theme_color_override("font_outline_color", Color.BLACK)
	_info.add_theme_constant_override("outline_size", 4)
	_hud.add_child(_info)
	var leave := GameUi.button("Rời trận")
	leave.set_anchors_preset(Control.PRESET_TOP_LEFT)   ## dưới huy hiệu chế độ góc trên trái, không đè mini map / ô thuốc
	leave.offset_left = 16
	leave.offset_right = 136
	leave.offset_top = 112
	leave.offset_bottom = 144
	leave.pressed.connect(func() -> void:
		SocialWindow.confirm(get_tree().current_scene, "Rời trận", "Rời Chiến Trường Sinh Tồn? Đồ nhặt trong trận sẽ mất hết.", go_home))
	_hud.add_child(leave)

func _update_hud() -> void:
	if _info == null:
		return
	var head := "⚔ PUBG Offline — Còn sống: %d / %d   Hạ gục: %d" % [_alive_total(), bot_count + 1, player_kills]
	if _spawned and not running and not done:
		head += "\nĐối thủ hành động sau %d giây" % ceili(maxf(_prepare, 0.0))
	_info.text = head

func _show_result(title: String, line: String) -> void:
	_result = PanelContainer.new()
	_result.set_anchors_preset(Control.PRESET_CENTER)
	_result.offset_left = -260
	_result.offset_right = 260
	_result.offset_top = -80
	_result.offset_bottom = 80
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	_result.add_child(box)
	for t in [[title, 24, Color(1.0, 0.85, 0.3)], [line, 18, Color.WHITE], ["Về thành sau %d giây..." % int(LEAVE_AFTER_SEC), 14, Color(0.8, 0.8, 0.8)]]:
		var l := Label.new()
		l.text = t[0]
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", t[1])
		l.add_theme_color_override("font_color", t[2])
		box.add_child(l)
	var btn := GameUi.button("Về thành ngay")
	btn.pressed.connect(go_home)
	box.add_child(btn)
	_hud.add_child(_result)

func _say(text: String) -> void:
	if _player != null and is_instance_valid(_player) and _player.has_method("notify"):
		_player.notify(text)
	ChatBox.push_system("[color=#ffd700][PUBG][/color] %s" % text)
