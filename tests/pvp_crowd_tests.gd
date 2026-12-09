extends Node
## 1) Đạn vẽ lại của đối thủ PK chỉ va đúng người nó va được trên máy người bắn (đồng đội người bắn không chắn đạn).
## 2) ĐO chi phí CPU phía máy người chơi (phần logic, headless không vẽ hình) khi hàng loạt đối thủ cùng bắn.
##   godot --headless --path . res://tests/pvp_crowd_tests.tscn

var _fail := 0
var _pass := 0

func check(label: String, ok: bool) -> void:
	if ok:
		_pass += 1
	else:
		_fail += 1
	print(("PASS " if ok else "FAIL ") + label)

func _ready() -> void:
	_blocking()
	await _client_load()
	print("RESULT %d đạt, %d hỏng" % [_pass, _fail])
	get_tree().quit(1 if _fail > 0 else 0)

func _remote(sync: NetWorldSync, eid: int, camp: int, enemy: bool) -> RemotePlayer:
	var r := RemotePlayer.new()
	r.process_mode = Node.PROCESS_MODE_DISABLED
	r.eid = eid
	r.camp = camp
	r.pk_enemy = enemy
	add_child(r)
	if enemy:
		r.add_to_group("enemies")
	sync._remotes[eid] = r
	return r

func _blocking() -> void:
	var sync := NetWorldSync.new()
	NetWorldSync.current = sync
	var me := Node2D.new()
	add_child(me)
	me.add_to_group("player")
	var caster := _remote(sync, 1, 1, true)
	var caster_mate := _remote(sync, 2, 1, true)
	var my_mate := _remote(sync, 3, 2, false)
	var bystander := _remote(sync, 4, 1, false)
	var monster := Node2D.new()
	add_child(monster)
	monster.add_to_group("enemies")
	var ctx := VltkCastContext.new()
	ctx.launcher = caster
	ctx.target_group = &"foes_of_caster"
	var m := VltkMissile.new()
	m.ctx = ctx
	m.skill = {"target_enemy": 1}
	var hit := ctx.targets().filter(func(t: Node) -> bool: return m._is_target(t))
	check("đạn đối thủ va được mình", me in hit)
	check("đạn đối thủ va được đồng đội của mình", my_mate in hit)
	check("đạn đối thủ va được quái", monster in hit)
	check("đồng đội của người bắn không chắn đạn", not caster_mate in hit and not caster in hit)
	check("người cùng phe người bắn đứng ngoài cuộc không chắn đạn", not bystander in hit)
	m.free()
	for n in get_children():
		n.free()
	NetWorldSync.current = null
	sync.free()

func _client_load() -> void:
	var sect := SectRegistry.get_by_id("nga_mi")
	var skill_id := 0
	for s: SkillDefinition in sect.skills:
		if s.id == "nga_mi_phieu_tuyet_xuyen_van":
			skill_id = s.vltk_skill_id
	var me := Node2D.new()
	add_child(me)
	me.add_to_group("player")
	var hit := {"as": {}, "min": 1, "max": 2, "type": 0, "el": 0, "mods": {}, "crit": 0.0}
	print("đối thủ cùng bắn | khung hình TB (ms) | khung chậm nhất 5%% (ms) | đạn đang bay")
	for n: int in [0, 25, 50, 100, 250, 500]:
		var casters: Array[Node2D] = []
		for i in n:
			var c := Node2D.new()
			c.position = Vector2.from_angle(TAU * i / n) * randf_range(200, 500)
			add_child(c)
			casters.append(c)
		var frames: Array[float] = []
		var done := 0
		var t0 := Time.get_ticks_msec()
		var last := Time.get_ticks_usec()
		var live := 0
		while Time.get_ticks_msec() - t0 < 4000:
			var due := int((Time.get_ticks_msec() - t0) / 1000.0 * n * 1.5)
			var burst := mini(due - done, 100)
			for k in burst:
				VltkSkillRunner.replay(casters[(done + k) % n], skill_id, 20, null, VltkMath.to_logic(Vector2.ZERO), 0.0, hit, me)
			done += maxi(0, burst)
			await get_tree().process_frame
			var now := Time.get_ticks_usec()
			if Time.get_ticks_msec() - t0 > 1000:
				frames.append((now - last) / 1000.0)
				live = maxi(live, _count_missiles(self))
			last = now
		frames.sort()
		var sum := 0.0
		for f in frames:
			sum += f
		print("%16d | %18.1f | %24.1f | %d" % [n, sum / frames.size(), frames[int(frames.size() * 0.95)], live])
		for c in casters:
			c.queue_free()
		await get_tree().create_timer(3.0).timeout

func _count_missiles(root: Node) -> int:
	var k := 0
	for c in root.get_children():
		if c is VltkMissile and c.visible:
			k += 1
	return k
