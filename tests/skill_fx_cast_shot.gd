extends Node
## Chụp thử 1 chiêu thật trong map: nhân vật phái FX_SECT (mặc định duong_mon) ra chiêu FX_SKILL (id SkillDefinition,
## mặc định Nhiếp Hồn Nguyệt Ảnh) cấp 20 vào con quái gần nhất, chụp FX_SHOTS tấm cách nhau FX_STEP giây -> user://fx_<i>.png.
## FX_3D=1: chế độ 3D. FX_ALSO: học thêm skill (cấp 20). FX_RECAST_EVERY=n: cứ n tấm ra chiêu lại 1 lần. In danh sách đạn VltkMissile đang sống mỗi tấm.
##   KIEMHIEP_NO_SAVE=1 godot --path . --resolution 1280x720 res://tests/skill_fx_cast_shot.tscn
var runner := false

func _env(k: String, d: String) -> String:
	return OS.get_environment(k) if OS.get_environment(k) != "" else d

func _ready() -> void:
	if not runner:
		var r = get_script().new()
		r.runner = true
		get_tree().root.add_child.call_deferred(r)
		return
	GameSettings._load()
	GameSettings._render_3d = _env("FX_3D", "") != ""
	GameManager.game_mode = GameManager.GameMode.MAIN_MAP
	GameManager.field_map = MapCatalog.get_by_id(int(_env("W3D_MAP", "20")))
	GameManager.current_stage = null
	GameManager.is_game_over = false
	get_tree().change_scene_to_file.call_deferred("res://Main.tscn")
	for i in 120:
		await get_tree().process_frame
		if GameManager.local_profile != null:
			break
	var prof := GameManager.local_profile
	var sect := SectRegistry.get_by_id(_env("FX_SECT", "duong_mon"))
	if prof.sect_id != sect.id:
		prof.element = int(sect.element)
		prof.set_sect(sect)
	var skill: SkillDefinition = null
	for s in sect.skills:
		if s != null and s.id == _env("FX_SKILL", "duong_mon_nhiep_hon_nguyet_anh"):
			skill = s
	prof.skill_levels[skill.id] = 20
	## FX_ALSO=id1,id2: học thêm các skill này cấp 20 (VD skill 180 tự kích khi đánh trúng).
	for extra in _env("FX_ALSO", "").split(",", false):
		prof.skill_levels[extra] = 20
	if _env("FX_KEEP_LIMIT", "") == "":
		skill.weapon_limit = -2
	else:
		var w := StarterKit._generate_weapon(ItemDatabase.Detail.RANGE, 1, prof.get_element())
		prof.equipment[Equipment.Part.WEAPON] = w
		print("weapon class=", Equipment.get_weapon_class(prof.equipment), " name=", w.get_base().get("name"))
	GmManager.is_god_mode = true
	await get_tree().create_timer(6.0).timeout
	for cls in ["SocialWindow", "SectChoiceWindow"]:
		for pop in get_tree().root.find_children("*", cls, true, false):
			pop.queue_free()
	for n in get_tree().root.find_children("*", "", true, false):
		if n.get_script() and n.get_script().get_global_name() == "SectChoiceWindow":
			n.queue_free()
	for blk in get_tree().root.find_children("SectBlocker", "", true, false):
		blk.get_parent().queue_free()
	var pl := get_tree().get_first_node_in_group("player") as Node2D
	var best: Node2D = null
	for e in get_tree().get_nodes_in_group("enemies"):
		if e is VltkMonster and (best == null or (e as Node2D).global_position.distance_to(pl.global_position) \
				< best.global_position.distance_to(pl.global_position)):
			best = e
	pl.global_position = best.global_position + Vector2(-260, 30)
	pl.set("invincible", true)
	for e in get_tree().get_nodes_in_group("enemies"):
		e.set("aggro_range", 0.0)
	await get_tree().create_timer(1.5).timeout
	pl.update_facing(best.global_position - pl.global_position)
	var ok: bool = pl.skill_controller.try_cast_loop(skill, pl, best)
	print("cast ", skill.skill_name, " ok=", ok)
	if ok:
		pl.play_cast()
	var recast := int(_env("FX_RECAST_EVERY", "0"))
	for k in int(_env("FX_SHOTS", "12")):
		if recast > 0 and k > 0 and k % recast == 0 and is_instance_valid(best):
			print("recast ok=", pl.skill_controller.try_cast_loop(skill, pl, best))
		await get_tree().create_timer(float(_env("FX_STEP", "0.08"))).timeout
		get_tree().root.get_viewport().get_texture().get_image().save_png("user://fx_%d.png" % k)
		var info := []
		for n in get_tree().root.find_children("*", "", true, false):
			var cls: String = n.get_script().get_global_name() if n.get_script() else ""
			if cls in ["VltkMissile", "VltkEffect"]:
				info.append("%s[%s/%s] vis=%s pos=%s mod=%s" % [cls, n.get("skill").get("id", "?") if n.get("skill") is Dictionary else "?", n.get("data").get("name", "?") if n.get("data") is Dictionary else "?", (n as CanvasItem).is_visible_in_tree() if n is CanvasItem else "-", \
						(n as Node2D).global_position if n is Node2D else "-", n.get("modulate")])
		print("shot ", k, " ", info)
	get_tree().quit()
