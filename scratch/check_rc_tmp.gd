extends Node
func _ready() -> void:
	var p := PlayerProfile.new()
	p.sect_id = "cai_bang"
	p.level = 90
	p.learned_skills["cai_bang_phi_long_tai_thien"] = 20
	p.main_skill_id = "cai_bang_phi_long_tai_thien"
	GameManager.local_profile = p
	var sc := SectSkillController.new()
	add_child(sc)
	var ms := sc.get_main_skill()
	print("main_skill=", ms.id if ms else "NULL", " is_aura=", ms.is_aura if ms else false)
	var ws := WebMouseSkills.right_skill(sc)
	print("right_skill=", ws.id if ws else "NULL")
	# Now test changing main_skill via WebMouseSkills.set_right
	var basic := sc.get_default_main_skill()
	WebMouseSkills.set_right(null, basic)
	print("after set_right(basic): main_skill_id=", p.main_skill_id, " get_main_skill=", sc.get_main_skill().id if sc.get_main_skill() else "NULL")
	get_tree().quit(0)
