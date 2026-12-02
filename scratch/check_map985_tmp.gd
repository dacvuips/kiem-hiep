extends Node
const TuQuaNhai = preload("res://systems/challenge/tu_qua_nhai_challenge.gd")
func _ready() -> void:
	var w := VltkWorld.new()
	add_child(w)
	w.load_map("res://world/maps/map_985")
	print("Loaded map_985. safe blocked=", w._blocked_at(TuQuaNhai.SAFE_CENTER, false, false))
	var bad_m := 0
	for i in TuQuaNhai.MONSTER_COORDS.size():
		var p := TuQuaNhai.MONSTER_COORDS[i]
		var blk := w._blocked_at(p, false, false)
		var path := VltkWorld.find_path(TuQuaNhai.SAFE_CENTER, p)
		if blk or path.is_empty():
			bad_m += 1
			print("BAD MONSTER ", i, " pos=", p, " blk=", blk, " path_len=", path.size())
	var bad_b := 0
	for i in TuQuaNhai.BOSS_COORDS.size():
		var p := TuQuaNhai.BOSS_COORDS[i]
		var blk := w._blocked_at(p, false, false)
		var path := VltkWorld.find_path(TuQuaNhai.SAFE_CENTER, p)
		if blk or path.is_empty():
			bad_b += 1
			print("BAD BOSS ", i, " pos=", p, " blk=", blk, " path_len=", path.size())
	var bad_h := 0
	for i in TuQuaNhai.HERB_COORDS.size():
		var p := TuQuaNhai.HERB_COORDS[i]
		var blk := w._blocked_at(p, false, false)
		var path := VltkWorld.find_path(TuQuaNhai.SAFE_CENTER, p)
		if blk or path.is_empty():
			bad_h += 1
			print("BAD HERB ", i, " pos=", p, " blk=", blk, " path_len=", path.size())
	print("Summary: bad_m=", bad_m, " bad_b=", bad_b, " bad_h=", bad_h)
	get_tree().quit(0)
