extends Node
## Thọ thương (KNpc::DoHurt gốc): công thức %, thời gian khựng, NHÂN VẬT THẬT bị khựng không đi / không ra chiêu, chiêu đang vận
## bị ngắt, bot server:
##   godot --headless --path . res://tests/hurt_tests.tscn
var _fail := 0

func check(n: String, c: bool) -> void:
	print("PASS " if c else "FAIL ", n)
	if not c: _fail += 1

func _ready() -> void:
	test_formulas()
	await test_player()
	await test_confused_monsters()
	print("RESULT fail=", _fail)
	get_tree().quit(1 if _fail > 0 else 0)

func test_formulas() -> void:
	var mods := CombatFormulas.HitModifiers.new()
	mods.do_hurt_p = 45
	var a := CombatantStats.new()
	var d := CombatantStats.new()
	check("% theo DoHurt của skill", CombatFormulas.hurt_chance(mods, a, d) == 45)
	check("áp được do_hurt_p / anti_do_hurt_p",
		MagicAttribTable.apply(a, "do_hurt_p", Vector3i(10, 0, 0)) and MagicAttribTable.apply(d, "anti_do_hurt_p", Vector3i(35, 0, 0)))
	check("45 + 10 - 35 = 20", CombatFormulas.hurt_chance(mods, a, d) == 20)
	d.anti_do_hurt_p = 200
	check("không âm", CombatFormulas.hurt_chance(mods, a, d) == 0)
	check("khựng gốc: 10 * 94 / 100 = 9 frame", is_equal_approx(CombatFormulas.player_hurt_seconds(0), 9.0 / 18.0))
	check("phục hồi 44 -> 5 frame", is_equal_approx(CombatFormulas.player_hurt_seconds(44), 5.0 / 18.0))
	check("phục hồi đủ 100 -> không khựng", CombatFormulas.player_hurt_seconds(94) == 0.0)
	var sent := PvpHit.decode(PvpHit.encode(a, 1, 2, 0, 0, mods))
	var got := CombatantStats.new()
	PvpHit._load(got, sent["as"])
	check("PvP mang do_hurt_p qua mạng", got.do_hurt_p == 10 and int(sent["mods"]["do_hurt_p"]) == 45)

func test_player() -> void:
	var profile := PlayerProfile.new()
	profile.display_name = "Thử"
	profile.set_sect(SectRegistry.get_by_id("thieu_lam"))
	profile.level = 100
	GameManager.local_profile = profile
	var p: Node2D = load("res://player/player.tscn").instantiate()
	add_child(p)
	p.global_position = Vector2(400, 400)
	await get_tree().physics_frame
	await get_tree().physics_frame
	p.combat_stats.hit_recover = 0
	var serial: int = p.hurt_serial
	p.is_casting = true
	p.start_hurt()
	check("đang thọ thương", p.is_hurting() and p.avatar.action == "hurt")
	check("ngắt chiêu đang vận", not p.is_casting and VltkSkillRunner.hurt_serial(p) == serial + 1)
	check("không ra chiêu / nhảy", not p.can_cast() and not p.start_jump())
	p.start_hurt()
	check("đang khựng thì không làm mới", p.hurt_serial == serial + 1)
	var at := p.global_position
	Input.action_press("move_right")
	for i in 10:
		await get_tree().physics_frame
	check("đứng yên dù giữ phím đi", p.global_position.distance_to(at) < 1.0 and p.avatar.action == "hurt")
	for i in 40:
		await get_tree().physics_frame
	Input.action_release("move_right")
	check("hết khựng thì đi và ra chiêu lại", not p.is_hurting() and p.can_cast() and p.global_position.distance_to(at) > 1.0)

	var mods := CombatFormulas.HitModifiers.new()
	mods.use_attack_rating = false
	mods.do_hurt_p = 100
	var atk := CombatantStats.new()
	p.take_damage_from(atk, 5, 5, CombatFormulas.DamageType.PHYSICS, ElementTypes.ElementType.KIM, mods)
	check("trúng đòn DoHurt 100% -> khựng", p.is_hurting())
	for i in 50:
		await get_tree().physics_frame
	mods.do_hurt_p = 0
	p.take_damage_from(atk, 5, 5, CombatFormulas.DamageType.PHYSICS, ElementTypes.ElementType.KIM, mods)
	check("trúng đòn DoHurt 0% -> không khựng", not p.is_hurting())
	await test_confused(p)
	p.queue_free()

## Quái hỗn loạn tự đi: quái offline (VltkMonster) và quái của game server.
func test_confused_monsters() -> void:
	var vm := VltkMonster.new()
	vm.monster_id = 36
	vm.data = MonsterData.monster(36).duplicate(true)
	vm.level = 20
	add_child(vm)
	vm.global_position = Vector2(2000, 2000)
	await get_tree().physics_frame
	var at := vm.global_position
	vm.status_controller.apply_state("debuff_hoang_loan", {"randmove": Vector3i(1, 0, 0)}, 5.0, {"state_id": 121, "is_debuff": true})
	for i in 30:
		await get_tree().physics_frame
	check("quái offline hỗn loạn tự đi", vm.global_position.distance_to(at) > 1.0)
	vm.queue_free()

	var gs := GameServer.new()
	var open := MapGrid.new()   ## lưới trống 200x200 ô, đi được hết
	open.cols = 200
	open.rows = 200
	open._cells.resize(200 * 200)
	gs.grid = open
	var sm := ServerMonster.from_entry({"t": 36, "lv": 20, "px": 2000.0, "py": 2000.0, "respawn": 40}, 1)
	sm.eid = 5
	sm.vis_states[NetProto.MSTATE_CONFUSED] = 100.0
	var from := sm.pos
	for i in 20:
		sm.tick(gs, 2)
	check("quái server hỗn loạn tự đi", sm.pos.distance_to(from) > 1.0)
	gs.free()

## Hỗn loạn (randmove): mất điều khiển, tự đi lung tung, hết giờ / bị xoá trạng thái thì lại điều khiển được.
func test_confused(p: Node2D) -> void:
	var s := CombatantStats.new()
	check("fastrecovery_v tính như thời gian phục hồi", MagicAttribTable.apply(s, "fastrecovery_v", Vector3i(40, 0, 0)) and s.hit_recover == 40)
	var st: StatusEffectController = p.status_controller
	st.apply_state("debuff_hoang_loan", {"randmove": Vector3i(1, 0, 0)}, 1.0, {"state_id": 121, "is_debuff": true})
	check("hỗn loạn: không ra chiêu / nhảy", p.is_confused() and not p.can_cast() and not p.start_jump())
	var at := p.global_position
	for i in 20:
		await get_tree().physics_frame
	check("hỗn loạn: tự đi dù không bấm gì", p.global_position.distance_to(at) > 1.0)
	for i in 60:
		await get_tree().physics_frame
	check("hết hỗn loạn", not p.is_confused() and p.can_cast())
	st.apply_state("debuff_hoang_loan", {"randmove": Vector3i(1, 0, 0)}, 5.0, {"state_id": 121, "is_debuff": true})
	st.clear_all()
	check("xoá mọi trạng thái -> hết hỗn loạn", not p.is_confused())
