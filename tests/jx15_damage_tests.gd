extends Node
## Công thức sát thương theo server 15 phái (jx_linux_y):
##   - Đòn của người chơi / bot không nhân hệ số riêng theo loại (không x5 vật lý, không hệ số Băng / Hỏa / Lôi).
##   - Chiêu nội công cộng điểm Nội công vào sát thương hệ của chiêu; chiêu ngoại công thì không.
##   KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/jx15_damage_tests.tscn
var _fail := 0

func check(n: String, c: bool) -> void:
	print("PASS " if c else "FAIL ", n)
	if not c: _fail += 1

class Fighter extends Node2D:
	var combat_stats := CombatantStats.new()
	var health := 100000.0
	var max_health := 100000.0
	var mana := 0.0
	var max_mana := 1000.0

func _ready() -> void:
	test_no_scaling()
	test_energy_damage()
	print("RESULT fail=", _fail)
	get_tree().quit(1 if _fail > 0 else 0)

func test_no_scaling() -> void:
	var a := Fighter.new()
	var d := Fighter.new()
	add_child(a)
	add_child(d)
	for type in [CombatFormulas.DamageType.PHYSICS, CombatFormulas.DamageType.COLD, CombatFormulas.DamageType.FIRE,
			CombatFormulas.DamageType.LIGHT]:
		var mods := CombatFormulas.HitModifiers.new()
		mods.use_attack_rating = false
		mods.attacker_node = a
		var dmg := HitResolver.receive(d, d.combat_stats, int(d.health), a.combat_stats, 1000, 1000, type,
				a.combat_stats.element, mods)
		check("đòn loại %d: 1000 gốc, không kháng -> 1000 (được %d)" % [type, dmg], dmg == 1000)
	a.free()
	d.free()

## Sát thương hệ + độc mỗi nhịp của `skill` khi người ra chiêu có `energy` điểm Nội công.
func _resolve(ctrl: SectSkillController, skill: SkillDefinition, energy: int) -> ResolvedSkillStats:
	var me := Fighter.new()
	me.combat_stats.energy = energy
	var st := ctrl._resolve_stats(skill, me, 5)
	me.free()
	return st

func test_energy_damage() -> void:
	var seen := {}
	for sect: SectDefinition in SectRegistry.load_all():
		var ctrl := SectSkillController.new()
		ctrl.owner_profile = PlayerProfile.new()
		ctrl.owner_profile.sect_id = sect.id
		ctrl.setup(sect)
		for skill: SkillDefinition in sect.skills:
			if skill.is_state_skill():
				continue
			var elements: Dictionary = skill.get_combat_damage_at_level(5)["elements"]
			for type in elements:
				var key := "%s/%d" % ["ngoai" if skill.is_physical() else "noi", type]
				if seen.has(key):
					continue
				var low := _resolve(ctrl, skill, 0)
				var high := _resolve(ctrl, skill, 500)
				var a: Vector2i = low.extra_damage_ranges.get(type, Vector2i.ZERO)
				var b: Vector2i = high.extra_damage_ranges.get(type, Vector2i.ZERO)
				if a == Vector2i.ZERO:
					continue
				seen[key] = true
				var label := "%s (%s, loại %d): %s -> %s" % [skill.skill_name, key, type, a, b]
				if skill.is_physical():
					check("ngoại công không cộng Nội công: " + label, a == b)
				elif type == CombatFormulas.DamageType.POISON:
					check("độc nội công tăng theo Nội công: " + label, b.x > a.x)
				else:
					check("nội công +500 vào min và max: " + label, b - a == Vector2i(500, 500))
		ctrl.free()
	for type in [CombatFormulas.DamageType.COLD, CombatFormulas.DamageType.FIRE, CombatFormulas.DamageType.LIGHT,
			CombatFormulas.DamageType.POISON]:
		check("đã thử chiêu nội công loại %d" % type, seen.has("noi/%d" % type))
