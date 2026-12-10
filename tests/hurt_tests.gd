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
	p.queue_free()
