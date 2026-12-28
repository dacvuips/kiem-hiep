class_name DamageBudget
extends RefCounted
## NGÂN SÁCH SÁT THƯƠNG của 1 người chơi lên quái (chống máy gian báo C_DAMAGE dồn dập). Trần 1 đòn (ProfileGuard.max_hit) +
## trần đòn/giây chưa đủ: 400 đòn trần/giây hạ được mọi boss tức thì. Đơn vị ở đây là "đòn trần" (sát thương / max_hit) nên
## không đổi theo cấp / đồ. max_hit đã gồm chí mạng x3 và dư 20% -> 1 đòn thường chỉ tốn một phần đơn vị.
##   - TỪNG QUÁI: tối đa TARGET_PER_SEC đơn vị/giây (dồn sẵn TARGET_CAP). Skill nhiều nhịp nhất (3 đạn x 18 nhịp/giây) vẫn lọt.
##   - TỔNG: nạp CAST_CREDIT mỗi lần server NHẬN 1 chiêu đánh đúng nhịp (_cast_allowed) + TRICKLE_PER_SEC cho đòn không gắn
##     chiêu (độc, phản đòn, hào quang). Không ra chiêu thì chỉ còn phần nhỏ giọt.

const TARGET_PER_SEC := 20.0
const TARGET_CAP := 60.0
const TRICKLE_PER_SEC := 15.0
const CAST_CREDIT := 60.0
const TOTAL_CAP := 180.0
const POISON_HIT_MULT := 10.0   ## nhịp rút độc chồng lớp được lớn hơn 1 đòn thường, nhưng không còn là không trần
const MAX_TARGETS := 256

var _pool := TOTAL_CAP
var _pool_at := 0.0
var _targets: Dictionary = {}   ## eid quái -> [đơn vị còn, giờ cập nhật]

func on_cast() -> void:
	_pool = minf(TOTAL_CAP, _pool + CAST_CREDIT)

## Xin `want` đơn vị đánh vào quái `eid` lúc `now` (giây). Trả số đơn vị được phép (0..want).
func take(eid: int, want: float, now: float) -> float:
	_pool = minf(TOTAL_CAP, _pool + maxf(0.0, now - _pool_at) * TRICKLE_PER_SEC)
	_pool_at = now
	var t: Array = _targets.get(eid, [])
	if t.is_empty():
		if _targets.size() >= MAX_TARGETS:
			_prune(now)
		t = [TARGET_CAP, now]
		_targets[eid] = t
	t[0] = minf(TARGET_CAP, float(t[0]) + maxf(0.0, now - float(t[1])) * TARGET_PER_SEC)
	t[1] = now
	var got := clampf(want, 0.0, minf(_pool, float(t[0])))
	_pool -= got
	t[0] = float(t[0]) - got
	return got

## Bỏ quái đã lâu không đánh (ngân sách của chúng đằng nào cũng đầy lại).
func _prune(now: float) -> void:
	for eid in _targets.keys():
		if now - float(_targets[eid][1]) >= TARGET_CAP / TARGET_PER_SEC:
			_targets.erase(eid)
