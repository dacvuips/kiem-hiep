extends Node
## ĐO tải đường gửi chiêu của game server khi rất đông người đánh xa dồn một chỗ (không cần mạng / server tài khoản):
## dựng N kết nối giả trong cùng ô tầm nhìn, nửa Đồ Sát khác phe, mỗi người ra CASTS_PER_SEC chiêu/giây có gói đòn PvP.
## Đo thời gian CPU server xử lý 1 giây trận đấu và số byte / gói gửi ra (không tính phần đầu gói ENet/UDP).
##   godot --headless --path . res://tests/cast_load_bench.tscn

const SIZES := [50, 100, 200, 300, 500]
const CASTS_PER_SEC := 1.5

func _ready() -> void:
	var payload := _payload()
	print("gói đòn máy người đánh gửi lên: %d byte" % payload.size())
	print("người | CPU server cho 1 giây trận | gửi ra tổng | mỗi máy nhận | gói/giây")
	for n: int in SIZES:
		_run(n, payload)
	get_tree().quit()

func _payload() -> PackedByteArray:
	var ctx := VltkCastContext.new()
	var st := ResolvedSkillStats.new()
	st.damage_min = 800.0
	st.damage_max = 1200.0
	st.crit_chance = 0.2
	ctx.stats = st
	var a := CombatantStats.new()
	a.attack_rating = 4000
	ctx.attacker_stats = a
	return ctx.pvp_payload()

func _run(n: int, payload: PackedByteArray) -> void:
	var gs := GameServer.new()
	gs.relation = RelationServer.new(gs)
	var conns: Array = []
	for i in n:
		var c := GameServer.Conn.new()
		c.state = GameServer.ConnState.IN_WORLD
		c.profile = PlayerProfile.new()
		c.profile.set_sect(SectRegistry.get_by_id("nga_mi" if i % 2 == 0 else "ngu_doc_giao"))
		c.profile.level = 150
		c.max_hit = 100000.0
		var e := ServerEntity.new()
		e.eid = i + 1
		e.pos = Vector2(5000, 5000) + Vector2(randf_range(-400, 400), randf_range(-400, 400))
		e.flags = NetProto.FLAG_PK
		c.entity = e
		gs.aoi.update(e)
		gs._players_by_eid[e.eid] = c
		gs._conns[str(i)] = c
		conns.append(c)
	for c in conns:
		for o in conns:
			if o != c:
				c.known[o.entity.eid] = 0
	var casts := int(n * CASTS_PER_SEC)
	## Khởi động: mỗi người ra 1 chiêu (gói đòn gửi lần đầu) — đo riêng, không tính vào giây ổn định.
	var w0 := Time.get_ticks_usec()
	for i in n:
		_one_cast(gs, conns[i], conns[(i + 1) % n], payload)
	if gs.has_method("_flush_casts"):
		gs.call("_flush_casts")
	print("        (loạt chiêu đầu của %d người: %.0f ms, %.1f MB)" % [n, (Time.get_ticks_usec() - w0) / 1000.0, gs._m_bytes / 1048576.0])
	gs._m_bytes = 0
	gs._m_packets = 0
	var us := 0
	## 1 giây trận đấu = 18 tick, chiêu rải đều.
	var done := 0
	for tick in NetProto.TICK_RATE:
		var upto := casts * (tick + 1) / NetProto.TICK_RATE
		var t0 := Time.get_ticks_usec()
		while done < upto:
			_one_cast(gs, conns[done % n], conns[(done + 1) % n], payload)
			done += 1
		if gs.has_method("_flush_casts"):
			gs.call("_flush_casts")
		us += Time.get_ticks_usec() - t0
	print("%5d | %8.0f ms (%.0f%% 1 nhân) | %7.2f MB/s | %7.1f KB/s | %d" % [n, us / 1000.0, us / 10000.0,
		gs._m_bytes / 1048576.0, gs._m_bytes / 1024.0 / n, gs._m_packets])
	gs.free()

## Đúng đường xử lý C_CAST của server (bỏ phần kiểm tra nhịp chiêu / độ bền).
func _one_cast(gs: GameServer, c: GameServer.Conn, target: GameServer.Conn, payload: PackedByteArray) -> void:
	var b := StreamPeerBuffer.new()
	b.put_u32(payload.size())
	b.put_data(payload)
	b.seek(0)
	var pvp := gs._read_cast_pvp(c, b, 0)
	gs.broadcast_cast(c.entity, 90, 20, 0, target.entity.eid, target.entity.pos, 30, pvp)
