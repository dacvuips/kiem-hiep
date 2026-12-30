extends RefCounted
class_name WorldClock
## ĐỒNG HỒ THẾ GIỚI dùng chung cho MỌI người chơi: 1 ngày trong game = 4 tiếng thật, lặp mãi.
## Tính thẳng từ giờ Unix (giờ server khi online: S_WELCOME gửi kèm, xem set_server_unix) -> không cần gói tin
## đồng bộ: cùng một giây thì máy nào cũng ra cùng buổi (ngày / chiều / đêm) và cùng hiệu ứng mùa.
##
## Buổi trong chu kỳ 240 phút (phút tính từ đầu chu kỳ; chu kỳ bắt đầu ở giờ Unix chia hết cho 4 tiếng):
##     0 - 180  Ban ngày   (3 tiếng)
##   180 - 200  Buổi chiều (20 phút: nắng vàng -> hoàng hôn)
##   200 - 240  Ban đêm    (40 phút: rất tối, sáng rõ trong vòng tròn 400px quanh người chơi, ngoài vòng chỉ thấy bóng mờ)
## Hiệu ứng chia làm 2 NHÓM độc lập, mix ngẫu nhiên mỗi chu kỳ 4 tiếng (băm cố định -> mọi máy ra cùng kết quả,
## đổi đúng đầu chu kỳ phút 0):
##   - Nhóm 1 (Mùa): Xuân / Hạ / Thu / Đông (chia đều 25% mỗi mùa).
##   - Nhóm 2 (Thời tiết): 80% Trời quang; 20% còn lại xuất hiện 1 hoặc nhiều hiệu ứng SONG SONG trong 3 loại
##     (Sương mù, Mưa nhỏ, Mưa sấm chớp — biểu diễn bằng bitmask weather_mask 0..7).

const CYCLE_SEC := 4 * 3600
const CYCLE_MIN := 240.0

## Giữ số nguyên DAY=1, AFTERNOON=2, NIGHT=3 để tương thích giao thức gói tin cũ (đã bỏ DAWN/Bình minh).
enum Phase { DAY = 1, AFTERNOON = 2, NIGHT = 3 }
enum Weather { XUAN, HA, THU, DONG, SUONG_MU, MUA_NHO, MUA_SAM, TROI_QUANG }
const WEATHER_COUNT := 8
const SEASON_WEATHERS := [Weather.XUAN, Weather.HA, Weather.THU, Weather.DONG]
const SKY_WEATHERS := [Weather.SUONG_MU, Weather.MUA_NHO, Weather.MUA_SAM, Weather.TROI_QUANG]
const FLAG_SUONG_MU := 1
const FLAG_MUA_NHO := 2
const FLAG_MUA_SAM := 4
const MASK_ALL := FLAG_SUONG_MU | FLAG_MUA_NHO | FLAG_MUA_SAM   ## 7

const PHASE_NAMES := {Phase.DAY: "Ban ngày", Phase.AFTERNOON: "Buổi chiều", Phase.NIGHT: "Ban đêm"}
const WEATHER_NAMES := {Weather.XUAN: "Mùa Xuân", Weather.HA: "Mùa Hạ", Weather.THU: "Mùa Thu", Weather.DONG: "Mùa Đông",
		Weather.SUONG_MU: "Sương mù", Weather.MUA_NHO: "Mưa nhỏ", Weather.MUA_SAM: "Mưa sấm chớp",
		Weather.TROI_QUANG: "Trời quang"}

## Mốc ánh sáng: [phút, độ tối 0..1, màu nhân lên khung hình] — giữa 2 mốc nội suy mượt.
## Đêm sâu rất tối (6.5%–14% độ sáng) để ngoài vòng sáng 400px chỉ thấy bóng quái mờ mờ.
const NIGHT_TINT := Color(0.065, 0.08, 0.14)
const KEYS := [
	[0.0, 0.0, Color(1.0, 1.0, 1.0)],
	[178.0, 0.0, Color(1.0, 1.0, 1.0)],
	[180.0, 0.18, Color(0.95, 0.76, 0.52)],
	[190.0, 0.28, Color(0.90, 0.62, 0.40)],
	[197.0, 0.52, Color(0.76, 0.42, 0.34)],
	[200.0, 0.95, NIGHT_TINT],
	[238.5, 0.95, NIGHT_TINT],
	[240.0, 0.0, Color(1.0, 1.0, 1.0)],
]

## Lệch giờ máy so với server (giây). 0 = tin giờ máy (offline).
static var server_offset := 0.0
## Thử nghiệm: >= 0 thì ép phút trong chu kỳ / mùa / thời tiết (env KIEMHIEP_WORLD_MIN, KIEMHIEP_SEASON, KIEMHIEP_WEATHER).
static var force_minute := -1.0
static var force_season := -1
static var force_weather := -1
static var _env_read := false

static func _read_env() -> void:
	if _env_read:
		return
	_env_read = true
	var m := OS.get_environment("KIEMHIEP_WORLD_MIN")
	if m != "":
		force_minute = clampf(m.to_float(), 0.0, CYCLE_MIN - 0.001)
	var s := OS.get_environment("KIEMHIEP_SEASON").to_lower()
	if s != "":
		var sv := weather_from_name(s)
		if sv in SEASON_WEATHERS:
			force_season = sv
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
## Phút bắt đầu khi GM chọn buổi: đúng đầu buổi (dư 6 giây = 0.1 phút tránh làm tròn giây lệch về buổi trước),
## để GM bấm chọn là thấy ánh sáng buổi đó NGAY và chạy đủ trọn thời lượng (180p ngày / 20p chiều / 40p đêm).
const PHASE_START_MIN := {Phase.DAY: 0.1, Phase.AFTERNOON: 180.1, Phase.NIGHT: 200.1}
static var gm_enabled := true
static var gm_season := -1
static var gm_weather := -1
static var gm_weather_mask := -1   ## -1 = ngẫu nhiên (80% trời quang, 20% 1..7); 0 = Trời quang; 1..7 = mix song song Sương/Mưa nhỏ/Mưa sấm
static var gm_shift := 0
static var _local_loaded := false

static func flag_of_weather(w: int) -> int:
	match w:
		Weather.SUONG_MU: return FLAG_SUONG_MU
		Weather.MUA_NHO: return FLAG_MUA_NHO
		Weather.MUA_SAM: return FLAG_MUA_SAM
	return 0

static func primary_weather_of_mask(mask: int) -> Weather:
	if (mask & FLAG_MUA_SAM) != 0:
		return Weather.MUA_SAM
	if (mask & FLAG_MUA_NHO) != 0:
		return Weather.MUA_NHO
	if (mask & FLAG_SUONG_MU) != 0:
		return Weather.SUONG_MU
	return Weather.TROI_QUANG

static func config() -> Dictionary:
	_load_local()
	return {"enabled": gm_enabled, "season": gm_season, "weather": gm_weather, "weather_mask": gm_weather_mask, "shift": gm_shift}

## Nhận cấu hình (từ server hoặc file máy); giá trị sai thì kẹp lại.
static func apply_config(d: Variant) -> void:
	_local_loaded = true
	if not d is Dictionary:
		return
	gm_enabled = bool(d.get("enabled", true))
	var w := clampi(int(d.get("weather", -1)), -1, WEATHER_COUNT - 1)
	if d.has("season"):
		gm_season = clampi(int(d.get("season", -1)), -1, Weather.DONG)
	elif w >= Weather.XUAN and w <= Weather.DONG:
		gm_season = w
	if d.has("weather_mask"):
		gm_weather_mask = clampi(int(d.get("weather_mask", -1)), -1, MASK_ALL)
		gm_weather = -1 if gm_weather_mask < 0 else int(primary_weather_of_mask(gm_weather_mask))
	elif w >= Weather.XUAN and w <= Weather.DONG:
		gm_weather = Weather.TROI_QUANG
		gm_weather_mask = 0
	elif w >= Weather.SUONG_MU and w < WEATHER_COUNT:
		gm_weather = w
		if gm_weather_mask < 0 or int(primary_weather_of_mask(gm_weather_mask)) != w:
			gm_weather_mask = flag_of_weather(w)
	else:
		gm_weather = -1
		gm_weather_mask = -1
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
	gm_season = -1
	gm_weather = -1
	gm_weather_mask = -1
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
	if m < 180.0:
		return Phase.DAY
	if m < 200.0:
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

## Nhóm 1 — Mùa của chu kỳ (Xuân / Hạ / Thu / Đông, chia đều 25% khi ngẫu nhiên).
static func season(t: float = -1.0) -> Weather:
	_read_env()
	if force_season >= Weather.XUAN and force_season <= Weather.DONG:
		return force_season as Weather
	if force_weather >= Weather.XUAN and force_weather <= Weather.DONG:
		return force_weather as Weather
	_load_local()
	if gm_season >= Weather.XUAN and gm_season <= Weather.DONG:
		return gm_season as Weather
	return season_of_cycle(cycle_index(t))

## Bitmask thời tiết bầu trời hiện tại (0 = Trời quang; bit 1 = Sương mù, bit 2 = Mưa nhỏ, bit 4 = Mưa sấm chớp).
static func weather_mask(t: float = -1.0) -> int:
	_read_env()
	if force_weather >= Weather.SUONG_MU and force_weather < WEATHER_COUNT:
		return flag_of_weather(force_weather)
	if force_weather >= Weather.XUAN and force_weather <= Weather.DONG:
		return 0
	_load_local()
	if gm_weather_mask >= 0:
		return gm_weather_mask
	if gm_weather >= Weather.SUONG_MU and gm_weather < WEATHER_COUNT:
		return flag_of_weather(gm_weather)
	return sky_mask_of_cycle(cycle_index(t))

static func has_weather(flag: int, t: float = -1.0) -> bool:
	return (weather_mask(t) & flag) != 0

## Nhóm 2 — Thời tiết chính của chu kỳ (tương thích hàm cũ: ưu tiên Mưa sấm > Mưa nhỏ > Sương mù > Trời quang).
static func weather(t: float = -1.0) -> Weather:
	return primary_weather_of_mask(weather_mask(t))

## Phần trăm chu kỳ Trời quang khi chọn ngẫu nhiên Nhóm 2.
const CLEAR_PCT := 80

static func season_of_cycle(idx: int) -> Weather:
	var h := _hash32(idx * 1597334677 + 0x517CC1B7)
	return SEASON_WEATHERS[h % SEASON_WEATHERS.size()] as Weather

## 80% Trời quang (mask = 0); 20% còn lại chọn ngẫu nhiên 1 trong 7 tổ hợp khác rỗng (1..7) của Sương mù / Mưa nhỏ / Mưa sấm chớp.
static func sky_mask_of_cycle(idx: int) -> int:
	var h := _hash32(idx)
	if h % 100 < CLEAR_PCT:
		return 0
	return 1 + int((h >> 8) % MASK_ALL)   ## 1..7: có thể đơn lẻ hoặc mix song song

static func sky_of_cycle(idx: int) -> Weather:
	return primary_weather_of_mask(sky_mask_of_cycle(idx))

## Giữ hàm cũ (tương thích ngược): trả về thời tiết bầu trời chính của chu kỳ.
static func weather_of_cycle(idx: int) -> Weather:
	return sky_of_cycle(idx)

static func season_name(s: int = -1) -> String:
	return WEATHER_NAMES.get(season() if s < 0 else s, "")

static func weather_mask_name(mask: int = -1) -> String:
	var m := weather_mask() if mask < 0 else mask
	if m <= 0:
		return WEATHER_NAMES[Weather.TROI_QUANG]
	var parts: Array[String] = []
	if (m & FLAG_SUONG_MU) != 0:
		parts.append(WEATHER_NAMES[Weather.SUONG_MU])
	if (m & FLAG_MUA_NHO) != 0:
		parts.append(WEATHER_NAMES[Weather.MUA_NHO])
	if (m & FLAG_MUA_SAM) != 0:
		parts.append(WEATHER_NAMES[Weather.MUA_SAM])
	return " + ".join(parts)

static func weather_name(w: int = -1) -> String:
	if w < 0:
		return weather_mask_name()
	return WEATHER_NAMES.get(w, "")

static func combo_name(s: int = -1, mask: int = -1) -> String:
	return "%s · %s" % [season_name(s), weather_mask_name(mask)]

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
