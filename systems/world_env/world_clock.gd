extends RefCounted
class_name WorldClock
## ĐỒNG HỒ THẾ GIỚI dùng chung cho MỌI người chơi: 1 ngày trong game = 4 tiếng thật, lặp mãi.
## Tính thẳng từ giờ Unix (giờ server khi online: S_WELCOME gửi kèm, xem set_server_unix) -> không cần gói tin
## đồng bộ: cùng một giây thì máy nào cũng ra cùng buổi (ngày / chiều / đêm) và cùng hiệu ứng mùa.
##
## Buổi trong chu kỳ 240 phút (phút tính từ đầu chu kỳ; chu kỳ bắt đầu ở giờ Unix chia hết cho 4 tiếng):
##     0 -  15  Bình minh  (đêm sáng dần lên)
##    15 - 120  Ban ngày
##   120 - 165  Buổi chiều (nắng vàng -> hoàng hôn)
##   165 - 240  Ban đêm    (tối, chỉ sáng quanh người chơi + chiêu thức)
## Hiệu ứng chọn NGẪU NHIÊN mỗi chu kỳ 4 tiếng (80% Trời quang, 20% chia đều 7 loại còn lại) theo số thứ tự chu kỳ (băm cố định
## -> mọi máy ra cùng 1 kết quả), đổi đúng lúc bình minh.

const CYCLE_SEC := 4 * 3600
const CYCLE_MIN := 240.0

enum Phase { DAWN, DAY, AFTERNOON, NIGHT }
enum Weather { XUAN, HA, THU, DONG, SUONG_MU, MUA_NHO, MUA_SAM, TROI_QUANG }
const WEATHER_COUNT := 8

const PHASE_NAMES := {Phase.DAWN: "Bình minh", Phase.DAY: "Ban ngày", Phase.AFTERNOON: "Buổi chiều", Phase.NIGHT: "Ban đêm"}
const WEATHER_NAMES := {Weather.XUAN: "Mùa Xuân", Weather.HA: "Mùa Hạ", Weather.THU: "Mùa Thu", Weather.DONG: "Mùa Đông",
		Weather.SUONG_MU: "Sương mù", Weather.MUA_NHO: "Mưa nhỏ", Weather.MUA_SAM: "Mưa sấm chớp",
		Weather.TROI_QUANG: "Trời quang"}

## Mốc ánh sáng: [phút, độ tối 0..1, màu nhân lên khung hình] — giữa 2 mốc nội suy tuyến tính.
const NIGHT_TINT := Color(0.27, 0.31, 0.52)
const KEYS := [
	[0.0, 0.80, NIGHT_TINT],
	[5.0, 0.45, Color(0.66, 0.54, 0.68)],
	[10.0, 0.20, Color(0.92, 0.78, 0.72)],
	[15.0, 0.0, Color(1.0, 0.96, 0.92)],
	[18.0, 0.0, Color(1.0, 1.0, 1.0)],
	[112.0, 0.0, Color(1.0, 1.0, 1.0)],
	[120.0, 0.14, Color(0.95, 0.78, 0.56)],
	[142.0, 0.24, Color(0.92, 0.66, 0.44)],
	[158.0, 0.42, Color(0.84, 0.48, 0.36)],
	[170.0, 0.80, NIGHT_TINT],
	[240.0, 0.80, NIGHT_TINT],
]

## Lệch giờ máy so với server (giây). 0 = tin giờ máy (offline).
static var server_offset := 0.0
## Thử nghiệm: >= 0 thì ép phút trong chu kỳ / hiệu ứng (env KIEMHIEP_WORLD_MIN, KIEMHIEP_WEATHER: xuan|ha|thu|dong|suong).
static var force_minute := -1.0
static var force_weather := -1
static var _env_read := false

static func _read_env() -> void:
	if _env_read:
		return
	_env_read = true
	var m := OS.get_environment("KIEMHIEP_WORLD_MIN")
	if m != "":
		force_minute = clampf(m.to_float(), 0.0, CYCLE_MIN - 0.001)
	var w := OS.get_environment("KIEMHIEP_WEATHER").to_lower()
	if w != "":
		force_weather = weather_from_name(w)

static func weather_from_name(w: String) -> int:
	match w.to_lower():
		"xuan", "0": return Weather.XUAN
		"ha", "1": return Weather.HA
		"thu", "2": return Weather.THU
		"dong", "3": return Weather.DONG
		"suong", "suong_mu", "fog", "4": return Weather.SUONG_MU
		"mua", "mua_nho", "rain", "5": return Weather.MUA_NHO
		"sam", "mua_sam", "storm", "6": return Weather.MUA_SAM
		"quang", "troi_quang", "clear", "7": return Weather.TROI_QUANG
	return -1

## Server gửi giờ Unix của nó lúc vào map -> lấy lệch so với máy (máy chỉnh sai giờ vẫn cùng buổi với mọi người).
static func set_server_unix(unix: int) -> void:
	if unix > 1_000_000_000:
		server_offset = float(unix) - Time.get_unix_time_from_system()

static func now_unix() -> float:
	return Time.get_unix_time_from_system() + server_offset

## ---------- GM chỉnh (bảng GM › Trời & Thời tiết) ----------
## Online: server giữ (server tài khoản lưu, mọi tiến trình nhận qua heartbeat) và gửi S_WORLD_ENV cho mọi người chơi.
## Offline: lưu trên máy (user://world_env_gm.json).
##   enabled = false: tắt hẳn (không tối, không hạt, không sương)
##   weather = -1: ngẫu nhiên mỗi 4 tiếng; 0..4 = ép cố định
##   shift   = giây cộng vào đồng hồ ngày: GM chọn buổi -> đồng hồ nhảy tới đầu buổi đó rồi chạy tiếp bình thường
##             (chọn Đêm -> hết đêm là bình minh, ngày, chiều, rồi đêm...).
const LOCAL_FILE := "user://world_env_gm.json"
## Phút bắt đầu khi GM chọn buổi (sau đoạn chuyển màu -> vừa chọn là thấy ngay). Lùi vào trong buổi 0,5 phút: giờ server gửi
## dạng số nguyên giây -> máy chơi lệch < 1 giây không bị rơi về buổi trước.
const PHASE_START_MIN := {Phase.DAWN: 5.0, Phase.DAY: 20.0, Phase.AFTERNOON: 122.0, Phase.NIGHT: 172.0}
static var gm_enabled := true
static var gm_weather := -1
static var gm_shift := 0
static var _local_loaded := false

static func config() -> Dictionary:
	_load_local()
	return {"enabled": gm_enabled, "weather": gm_weather, "shift": gm_shift}

## Nhận cấu hình (từ server hoặc file máy); giá trị sai thì kẹp lại.
static func apply_config(d: Variant) -> void:
	_local_loaded = true
	if not d is Dictionary:
		return
	gm_enabled = bool(d.get("enabled", true))
	gm_weather = clampi(int(d.get("weather", -1)), -1, WEATHER_COUNT - 1)
	gm_shift = posmod(int(d.get("shift", 0)), CYCLE_SEC)

## Lệch cần để LÚC NÀY rơi đúng đầu buổi `p` (tính theo giờ `now`, không tính lệch cũ).
static func shift_for_phase(p: int, now: float = -1.0) -> int:
	if now < 0.0:
		now = now_unix()
	var target := int(float(PHASE_START_MIN.get(p, 0.0)) * 60.0)
	return posmod(target - int(fposmod(now, float(CYCLE_SEC))), CYCLE_SEC)

## Offline: đổi + lưu trên máy.
static func set_local_config(d: Dictionary) -> void:
	apply_config(d)
	var f := FileAccess.open(LOCAL_FILE, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(config()))

## Rời online: về cấu hình của máy.
static func use_local_config() -> void:
	_local_loaded = false
	_load_local()

static func _load_local() -> void:
	if _local_loaded:
		return
	_local_loaded = true
	gm_enabled = true
	gm_weather = -1
	gm_shift = 0
	if FileAccess.file_exists(LOCAL_FILE):
		apply_config(JSON.parse_string(FileAccess.get_file_as_string(LOCAL_FILE)))

static func is_enabled() -> bool:
	_load_local()
	return gm_enabled

## Giờ của đồng hồ ngày (giờ thật + lệch GM).
static func world_unix() -> float:
	_load_local()
	return now_unix() + gm_shift

## Số thứ tự chu kỳ 4 tiếng hiện tại.
static func cycle_index(t: float = -1.0) -> int:
	if t < 0.0:
		t = world_unix()
	return int(floor(t / CYCLE_SEC))

## Phút trong chu kỳ (0..240).
static func minute(t: float = -1.0) -> float:
	_read_env()
	if force_minute >= 0.0:
		return force_minute
	if t < 0.0:
		t = world_unix()
	return fposmod(t, float(CYCLE_SEC)) / 60.0

static func phase(m: float = -1.0) -> Phase:
	if m < 0.0:
		m = minute()
	if m < 15.0:
		return Phase.DAWN
	if m < 120.0:
		return Phase.DAY
	if m < 165.0:
		return Phase.AFTERNOON
	return Phase.NIGHT

static func phase_name(p: int = -1) -> String:
	return PHASE_NAMES.get(phase() if p < 0 else p, "")

## [độ tối 0..1, màu nhuộm] tại phút m.
static func light_at(m: float = -1.0) -> Array:
	if m < 0.0:
		m = minute()
	for i in range(KEYS.size() - 1):
		var a: Array = KEYS[i]
		var b: Array = KEYS[i + 1]
		if m <= float(b[0]):
			var f := clampf((m - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.001), 0.0, 1.0)
			f = f * f * (3.0 - 2.0 * f)
			return [lerpf(a[1], b[1], f), (a[2] as Color).lerp(b[2], f)]
	var last: Array = KEYS[KEYS.size() - 1]
	return [last[1], last[2]]

## Màu NHÂN lên cả khung hình (1,1,1 = không đổi): trời tối = gần màu đêm, chiều = vàng cam.
static func ambient_color(m: float = -1.0) -> Color:
	return light_at(m)[1]

## Độ tối 0..1 (0 = ban ngày): quyết định quầng sáng quanh người / chiêu mạnh tới đâu.
static func darkness(m: float = -1.0) -> float:
	return light_at(m)[0]

## Hiệu ứng của chu kỳ (băm số thứ tự chu kỳ, xem weather_of_cycle).
static func weather(t: float = -1.0) -> Weather:
	_read_env()
	if force_weather >= 0:
		return force_weather as Weather
	_load_local()
	if gm_weather >= 0:
		return gm_weather as Weather
	return weather_of_cycle(cycle_index(t))

## Phần trăm chu kỳ trời quang khi chọn ngẫu nhiên.
const CLEAR_PCT := 80

static func weather_of_cycle(idx: int) -> Weather:
	var h := (idx * 2654435761 + 0x9E3779B9) & 0xFFFFFFFF
	h = ((h ^ (h >> 16)) * 0x45d9f3b) & 0xFFFFFFFF
	h = ((h ^ (h >> 16)) * 0x45d9f3b) & 0xFFFFFFFF
	h = h ^ (h >> 16)
	## 80% Trời quang; 20% còn lại chia đều cho 7 hiệu ứng kia (mỗi loại ~2,86%).
	if h % 100 < CLEAR_PCT:
		return Weather.TROI_QUANG
	var k := int((h >> 8) % (WEATHER_COUNT - 1))   ## 0..6 = XUAN..MUA_SAM (đứng trước TROI_QUANG)
	return k as Weather

static func weather_name(w: int = -1) -> String:
	return WEATHER_NAMES.get(weather() if w < 0 else w, "")

## Giây còn lại tới lần đổi hiệu ứng (đầu chu kỳ sau).
static func seconds_to_next_cycle() -> int:
	return CYCLE_SEC - int(fposmod(world_unix(), float(CYCLE_SEC)))

## ---------- chớp (Mưa sấm chớp) ----------
## Lịch chớp tính từ GIỜ THẬT (giờ server) theo ô 6 giây -> mọi người chơi thấy chớp cùng lúc. Trả độ sáng 0..1 lúc `t`
## (chớp đôi: loé - tắt - loé - tắt dần), 0 nếu ô đó không có chớp.
const FLASH_SLOT := 6.0
static func lightning(t: float = -1.0) -> float:
	if t < 0.0:
		t = now_unix()
	var idx := int(floor(t / FLASH_SLOT))
	var best := 0.0
	for k: int in [idx, idx - 1]:   ## chớp cuối ô trước còn tắt dần sang ô này
		var h: int = _hash32(k * 7919 + 17)
		if h % 100 >= 55:
			continue
		var at: float = float(k) * FLASH_SLOT + float((h >> 8) % 4000) / 1000.0
		var dt: float = t - at
		var strength := 0.55 + float((h >> 20) % 45) / 100.0
		var v := 0.0
		if dt < 0.0 or dt > 1.2:
			v = 0.0
		elif dt < 0.07:
			v = 1.0
		elif dt < 0.15:
			v = 0.2
		elif dt < 0.24:
			v = 0.85
		else:
			v = 0.85 * exp(-(dt - 0.24) * 5.0)
		best = maxf(best, v * strength)
	return best

## Lúc chớp gần nhất bắt đầu (giây giờ thật) và độ mạnh — WeatherAudio canh tiếng sấm, SeasonParticles vẽ tia sét.
static func lightning_start(t: float = -1.0) -> Array:
	if t < 0.0:
		t = now_unix()
	var idx := int(floor(t / FLASH_SLOT))
	for k: int in [idx, idx - 1]:
		var h: int = _hash32(k * 7919 + 17)
		if h % 100 >= 55:
			continue
		var at: float = float(k) * FLASH_SLOT + float((h >> 8) % 4000) / 1000.0
		if at <= t:
			return [at, 0.55 + float((h >> 20) % 45) / 100.0, h]
	return [-1.0, 0.0, 0]

static func _hash32(x: int) -> int:
	var h := (x * 2654435761 + 0x9E3779B9) & 0xFFFFFFFF
	h = ((h ^ (h >> 16)) * 0x45d9f3b) & 0xFFFFFFFF
	h = ((h ^ (h >> 16)) * 0x45d9f3b) & 0xFFFFFFFF
	return h ^ (h >> 16)
