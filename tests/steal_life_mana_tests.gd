extends Node
## Hút sinh lực / hút nội lực (steallife_p / stealmana_p) theo VLTK gốc:
##   KNpc::AppendSkillEffect: % của đòn = % của skill + % trang bị (m_CurrentLifeStolen / m_CurrentManaStolen) CHỈ khi skill ngoại công.
##   KNpc::CalcDamage: chỉ tính trên damage_physics thực gây ra, cộng cho người đánh rồi chặn ở mức tối đa.
##   KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/steal_life_mana_tests.tscn
var _fail := 0

func check(n: String, c: bool) -> void:
	print("PASS " if c else "FAIL ", n)
	if not c: _fail += 1

class Fighter extends Node2D:
	var combat_stats := CombatantStats.new()
	var health := 500.0
	var max_health := 1000.0
	var mana := 100.0
	var max_mana := 1000.0
	func heal(a: float) -> void:
		health = minf(max_health, health + a)
	func restore_mana(a: float) -> void:
		mana = minf(max_mana, mana + a)

func _ready() -> void:
	test_attrib_table()
	test_hit_resolver()
	test_skill_stats()
	test_pvp_sanitize()
	test_all_outer_skills()
	print("RESULT fail=", _fail)
	get_tree().quit(1 if _fail > 0 else 0)

func test_attrib_table() -> void:
	var s := CombatantStats.new()
	check("stealmana_p được nhận", MagicAttribTable.apply(s, "stealmana_p", Vector3i(5, 0, 0)))
	check("đồ Hút nội lực +5%% -> steal_mana_p=5 (được %d)" % s.steal_mana_p, s.steal_mana_p == 5)
	MagicAttribTable.apply(s, "steallife_p", Vector3i(7, 0, 0))
	check("đồ Hút sinh lực +7% -> steal_life_p=7", s.steal_life_p == 7)

func _hit(attacker: Fighter, defender: Fighter, life_p: int, mana_p: int, type := CombatFormulas.DamageType.PHYSICS) -> int:
	var mods := CombatFormulas.HitModifiers.new()
	mods.use_attack_rating = false
	mods.attacker_node = attacker
	mods.steal_life_p = life_p
	mods.steal_mana_p = mana_p
	return HitResolver.receive(defender, defender.combat_stats, int(defender.health), attacker.combat_stats,
		400, 400, type, ElementTypes.ElementType.THUY, mods)

func test_hit_resolver() -> void:
	var a := Fighter.new()
	var d := Fighter.new()
	d.health = 100000.0
	d.max_health = 100000.0
	add_child(a)
	add_child(d)
	var dmg := _hit(a, d, 10, 5)
	check("đòn vật lý gây damage (%d)" % dmg, dmg > 0)
	check("hút nội lực 5%%: +%d nội lực (được %d)" % [dmg * 5 / 100, int(a.mana) - 100], int(a.mana) == 100 + dmg * 5 / 100)
	check("hút sinh lực 10%%: +%d máu" % (dmg * 10 / 100), int(a.health) == 500 + dmg * 10 / 100)
	a.mana = 995.0
	_hit(a, d, 0, 50)
	check("nội lực không vượt tối đa", is_equal_approx(a.mana, 1000.0))
	a.mana = 100.0
	a.health = 500.0
	_hit(a, d, 0, 0)
	check("đòn không có % hút: không hồi", is_equal_approx(a.mana, 100.0) and is_equal_approx(a.health, 500.0))
	_hit(a, d, 10, 10, CombatFormulas.DamageType.COLD)
	check("damage Băng sát (không vật lý) không hút", is_equal_approx(a.mana, 100.0) and is_equal_approx(a.health, 500.0))
	a.free()
	d.free()

func _ctrl(sect_id: String) -> SectSkillController:
	var ctrl := SectSkillController.new()
	ctrl.owner_profile = PlayerProfile.new()
	ctrl.owner_profile.sect_id = sect_id
	ctrl.setup(SectRegistry.get_by_id(sect_id))
	return ctrl

func _find(ctrl: SectSkillController, id: String) -> SkillDefinition:
	for s: SkillDefinition in ctrl.sect.skills:
		if s.id == id:
			return s
	return null

func test_skill_stats() -> void:
	var me := Fighter.new()
	me.combat_stats.steal_mana_p = 5
	me.combat_stats.steal_life_p = 3
	add_child(me)
	var hs := _ctrl("hoa_son")
	var tt := _find(hs, "hoa_son_thien_than_dao_huyen")
	check("Thiên Thân Đảo Huyền là ngoại công", tt != null and tt.is_physical())
	var st := hs._resolve_stats(tt, me, 5)
	check("Thiên Thân Đảo Huyền + đồ Hút nội lực 5%%: đòn hút 5%% (được %d)" % st.steal_mana_p, st.steal_mana_p == 5)
	check("… và hút sinh lực 3%", st.steal_life_p == 3)
	check("make_hit_mods chép % hút", st.make_hit_mods(me).steal_mana_p == 5 and st.make_hit_mods(me).steal_life_p == 3)
	hs.free()

	## Skill nội công: đồ hút KHÔNG cộng (bIsPhysical gốc).
	var nm := _ctrl("nga_mi")
	var inner: SkillDefinition = null
	for s: SkillDefinition in nm.sect.skills:
		if not s.is_physical() and "Nội công" in s.school_text and not s.has_attrib("stealmana_p") and not s.has_attrib("steallife_p"):
			inner = s
			break
	if inner != null:
		var st2 := nm._resolve_stats(inner, me, 5)
		check("skill nội công (%s): đồ hút không cộng (%d/%d)" % [inner.skill_name, st2.steal_life_p, st2.steal_mana_p],
			st2.steal_life_p == 0 and st2.steal_mana_p == 0)
	else:
		print("SKIP không tìm được skill nội công Nga Mi")
	nm.free()

	## Skill tự có % hút (Thiên Nhẫn Vân Long Kích cấp 20: steallife 16 / stealmana 16) + đồ.
	var tn := _ctrl("thien_nhan_giao")
	var vlk := _find(tn, "thien_nhan_yunlong_ji")
	if vlk != null:
		var st3 := tn._resolve_stats(vlk, me, 20)
		var phys := vlk.is_physical()
		check("Vân Long Kích cấp 20: hút nội lực = 16 + đồ (được %d)" % st3.steal_mana_p, st3.steal_mana_p == 16 + (5 if phys else 0))
		check("Vân Long Kích cấp 20: hút sinh lực = 16 + đồ (được %d)" % st3.steal_life_p, st3.steal_life_p == 16 + (3 if phys else 0))
	tn.free()
	me.free()

func test_pvp_sanitize() -> void:
	var mods := CombatFormulas.HitModifiers.new()
	mods.steal_mana_p = 999
	mods.steal_life_p = 12
	var d := PvpHit.decode(PvpHit.encode(CombatantStats.new(), 1, 2, 0, 4, mods))
	PvpHit.sanitize(d, 1000.0)
	check("PvpHit mang % hút qua mạng", int(d["mods"].get("steal_life_p", 0)) == 12)
	check("PvpHit chặn % hút vô lý", int(d["mods"].get("steal_mana_p", 0)) == 100)

## Quét MỌI skill ngoại công của mọi phái (kể cả đánh thường): đồ Hút sinh lực 3% / Hút nội lực 5% phải vào đòn,
## và đòn có phần sát thương vật lý thì đánh trúng phải hồi máu + nội lực.
func test_all_outer_skills() -> void:
	var me := Fighter.new()
	me.combat_stats.steal_mana_p = 5
	me.combat_stats.steal_life_p = 3
	me.combat_stats.unarmed_min_damage = 42   ## sát thương vũ khí (Huyền Thiết Kiếm 42~78)
	me.combat_stats.unarmed_max_damage = 780   ## đủ lớn để 3% hút của đòn yếu nhất không bị làm tròn về 0
	add_child(me)
	var total := 0
	var bad_stats: Array[String] = []
	var bad_hit: Array[String] = []
	var no_physics: Array[String] = []
	var skills_seen := {}
	for sect: SectDefinition in SectRegistry.load_all():
		var ctrl := SectSkillController.new()
		ctrl.owner_profile = PlayerProfile.new()
		ctrl.owner_profile.sect_id = sect.id
		ctrl.setup(sect)
		for sk: SkillDefinition in sect.skills:
			if not sk.is_active or sk.is_aura or not sk.is_physical() or sk.is_state_skill():
				continue
			var key := "%s/%s" % [sect.id, sk.id]
			if skills_seen.has(key):
				continue
			skills_seen[key] = true
			var lv := maxi(1, sk.max_level)
			var st := ctrl._resolve_stats(sk, me, lv)
			if st.is_state_only:
				continue
			total += 1
			var own_life: int = sk.get_attrib("steallife_p", lv).x if sk.has_attrib("steallife_p") else 0
			var own_mana: int = sk.get_attrib("stealmana_p", lv).x if sk.has_attrib("stealmana_p") else 0
			var mods := st.make_hit_mods(me)
			if mods.steal_life_p != own_life + 3 or mods.steal_mana_p != own_mana + 5:
				bad_stats.append("%s %s (sinh %d, nội %d)" % [sect.id, sk.skill_name, mods.steal_life_p, mods.steal_mana_p])
				continue
			var lo := int(st.damage_min if st.damage_min >= 0.0 else st.damage)
			var hi := int(st.damage_max if st.damage_max >= 0.0 else st.damage)
			var main_type: int = st.main_damage_type if st.main_damage_type >= 0 else CombatFormulas.DamageType.PHYSICS
			var phys_hi := hi if main_type == CombatFormulas.DamageType.PHYSICS else 0
			phys_hi += (st.extra_damage_ranges.get(CombatFormulas.DamageType.PHYSICS, Vector2i.ZERO) as Vector2i).y
			if phys_hi <= 0:
				no_physics.append("%s %s" % [sect.id, sk.skill_name])
				continue
			var d := Fighter.new()
			d.health = 1.0e9
			d.max_health = 1.0e9
			add_child(d)
			me.health = 1.0
			me.max_health = 1.0e9
			me.mana = 0.0
			me.max_mana = 1.0e9
			mods.use_attack_rating = false
			mods.is_deadly_strike = false
			var dealt := HitResolver.receive(d, d.combat_stats, int(d.health), me.combat_stats, lo, maxi(lo, hi),
				main_type as CombatFormulas.DamageType, st.element, mods)
			if dealt <= 0 or me.mana <= 0.0 or me.health <= 1.0:
				bad_hit.append("%s %s (dmg %d, +nội %d, +máu %d)" % [sect.id, sk.skill_name, dealt, int(me.mana), int(me.health - 1.0)])
			d.free()
		ctrl.free()
	print("  skill ngoại công đã quét: ", total, " — không có sát thương vật lý (gốc không hút): ", no_physics.size())
	for n in no_physics:
		print("    · ", n)
	check("mọi skill ngoại công nhận %% hút từ đồ (%d lỗi)" % bad_stats.size(), bad_stats.is_empty())
	for n in bad_stats:
		print("    ✗ ", n)
	check("mọi skill ngoại công có sát thương vật lý: trúng là hồi máu + nội lực (%d lỗi)" % bad_hit.size(), bad_hit.is_empty())
	for n in bad_hit:
		print("    ✗ ", n)
	check("đã quét được skill ngoại công", total > 50)
	me.free()
