class_name CrowdLod
extends RefCounted
## VẼ GIẢN LƯỢC KHI ĐÔNG (online) — chỉ đổi phần HÌNH trên máy này, không đổi va chạm / trúng đòn.
##   FULL  : trong khung hình, thuộc `limit` người gần nhất (đã FULL thì chỉ hạ khi tụt quá limit + HYSTERESIS).
##   SIMPLE: trong khung hình, ngoài hạng đó — bóng dưới chân + tên.
##   OFF   : ngoài khung hình (chừa MARGIN px) — không vẽ, vẫn cập nhật vị trí.
## Mục tiêu đang chọn, đồng đội và người vừa đánh trúng mình luôn FULL.

enum { FULL, SIMPLE, OFF }
const MARGIN := 150.0
const HYSTERESIS := 10
const ATTACKER_KEEP_MS := 5000
const HIT_META := &"hit_me_ms"
const CROWD_FX_PER_SEC := 40
const CROWD_NUMBERS_PER_SEC := 20

## Đang đông hơn giới hạn (bớt hiệu ứng nổ, số sát thương, âm thanh).
static var crowded := false
static var _window := 0
static var _fx := 0
static var _numbers := 0

static func note_attacker(attacker: Node) -> void:
	if attacker != null and is_instance_valid(attacker):
		attacker.set_meta(HIT_META, Time.get_ticks_msec())

static func _roll_window() -> void:
	var now := Time.get_ticks_msec()
	if now - _window >= 1000:
		_window = now
		_fx = 0
		_numbers = 0

## Hiệu ứng trúng đòn / nổ trên người khác (trên mình luôn vẽ).
static func allow_hit_fx(target: Node) -> bool:
	if not crowded or (target != null and is_instance_valid(target) and target.is_in_group(&"player")):
		return true
	_roll_window()
	_fx += 1
	return _fx <= CROWD_FX_PER_SEC

static func allow_damage_number() -> bool:
	if not crowded:
		return true
	_roll_window()
	_numbers += 1
	return _numbers <= CROWD_NUMBERS_PER_SEC

## `remotes`: RemotePlayer đang có; `view`: khung hình trong thế giới (rỗng = không xét ngoài khung, VD chế độ 3D).
static func update(remotes: Array, me: Vector2, view: Rect2, selected: Node, limit: int) -> void:
	crowded = limit > 0 and remotes.size() > limit
	if limit <= 0:
		for r: RemotePlayer in remotes:
			r.set_lod(FULL)
		return
	var area := view.grow(MARGIN)
	var now := Time.get_ticks_msec()
	var ranked: Array = []   ## [điểm xếp hạng, RemotePlayer]
	var forced := 0
	for r: RemotePlayer in remotes:
		if r == selected or r.team_captain_camp() != RemotePlayer.NO_TEAM_CAMP \
				or (r.has_meta(HIT_META) and now - int(r.get_meta(HIT_META)) < ATTACKER_KEEP_MS):
			r.set_lod(FULL)
			forced += 1
		elif view.has_area() and not area.has_point(r.position):
			r.set_lod(OFF)
		else:
			ranked.append([r.position.distance_to(me), r])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var room := maxi(0, limit - forced)
	var kept := 0
	## Người đang FULL được giữ nếu còn trong hạng room + HYSTERESIS; phần còn trống mới cho người mới vào.
	var newcomers: Array = []
	for i in ranked.size():
		var r: RemotePlayer = ranked[i][1]
		if r.lod == FULL and i < room + HYSTERESIS and kept < room:
			kept += 1
		else:
			newcomers.append(ranked[i])
	for entry: Array in newcomers:
		var r: RemotePlayer = entry[1]
		if kept < room:
			r.set_lod(FULL)
			kept += 1
		else:
			r.set_lod(SIMPLE)
