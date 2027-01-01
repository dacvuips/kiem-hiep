extends RefCounted
class_name FarmTimeSystem
## Hệ thống tính thời gian & Thời Tiết Sơn Trang:
## - Ngày / đêm + thời tiết: theo thời tiết THẾ GIỚI (WorldClock), không còn bộ riêng.
## - Chu kỳ 4 mùa trồng trọt theo tháng thực trong năm.
## - Thời tiết tác động trực tiếp tới nông nghiệp, chăn nuôi và câu cá (bảng luật get_weather_info).

enum Season {
	SPRING = 0, # Xuân (Tháng 3, 4, 5)
	SUMMER = 1, # Hạ   (Tháng 6, 7, 8)
	AUTUMN = 2, # Thu  (Tháng 9, 10, 11)
	WINTER = 3  # Đông (Tháng 12, 1, 2)
}

enum DayPhase {
	DAY = 0,       # 06:00 - 18:00 (Sáng rực rỡ)
	SUNSET = 1,    # 18:00 - 20:00 (Hoàng hôn)
	NIGHT = 2,     # 20:00 - 05:00 (Đêm tối, chỉ sáng xung quanh nhân vật)
	DAWN = 3       # 05:00 - 06:00 (Bình minh)
}

enum Weather {
	SUNNY = 0,  # Nắng Đẹp (Quang hợp tốt: +15% sản lượng cây trồng)
	RAINY = 1,  # Mưa Rào (Tự động tưới mát luống đất, cá hồ cắn câu +30%)
	STORM = 2,  # Mưa Giông (Sấm chớp, gió lớn, cá biển dạt vào bờ +50%)
	FOGGY = 3,  # Sương Mù (Độ ẩm cao, tăng độ thân mật thú nuôi +25%, cá cắn câu nhanh)
	SNOWY = 4,  # Tuyết Rơi (Giá lạnh, Đống lửa trại x2 EXP sưởi ấm)
	WINDY = 5   # Gió Mát (Khí hậu mát mẻ, giảm tiêu hao thể lực)
}

const SEASON_NAMES := {
	Season.SPRING: "Mùa Xuân (Sinh Trưởng)",
	Season.SUMMER: "Mùa Hạ (Nắng Ấm)",
	Season.AUTUMN: "Mùa Thu (Thu Hoạch)",
	Season.WINTER: "Mùa Đông (Giá Lạnh)"
}

## THỜI TIẾT + NGÀY ĐÊM: Sơn Trang KHÔNG còn bộ riêng - đọc thời tiết thế giới (WorldClock, cùng mọi map / mọi người
## chơi: mưa sấm chớp + vũng nước, tuyết đọng, lá thu rụng, sương mù... do WorldAmbience vẽ). Enum Weather ở đây chỉ còn là
## nhóm LUẬT NÔNG TRẠI (tưới tự động, cá cắn câu, đống lửa x2...) quy đổi từ thời tiết thế giới, và cho PUBG.
## test_weather / custom_day_phase: CHỈ để test ép trạng thái (-1 = theo thế giới). Người chơi không đổi được.
static var test_weather: int = -1
static var custom_day_phase: int = -1

## Trả về mùa hiện tại dựa theo tháng thực
static func get_current_season() -> Season:
	var dt := Time.get_datetime_dict_from_system()
	var month := int(dt.get("month", 1))
	match month:
		3, 4, 5:
			return Season.SPRING
		6, 7, 8:
			return Season.SUMMER
		9, 10, 11:
			return Season.AUTUMN
		_:
			return Season.WINTER

## Trả về tên hiển thị của mùa hiện tại
static func get_season_name(season: int = -1) -> String:
	var s: Season = (get_current_season() if season < 0 else season) as Season
	return SEASON_NAMES.get(s, "Bốn Mùa")

## Trả về giai đoạn ngày / đêm (ưu tiên pha được chọn thủ công, nếu không thì theo giờ thực)
static func get_current_day_phase() -> DayPhase:
	if custom_day_phase >= 0:
		return custom_day_phase as DayPhase
	match WorldClock.phase():
		WorldClock.Phase.AFTERNOON: return DayPhase.SUNSET
		WorldClock.Phase.NIGHT: return DayPhase.NIGHT
	return DayPhase.DAY

## CHỈ cho test: ép giai đoạn ngày / đêm (DAY, SUNSET, NIGHT, DAWN)
static func set_day_phase(phase: int) -> void:
	custom_day_phase = phase

## Đặt lại: theo ngày đêm thế giới (WorldClock)
static func reset_day_phase_to_realtime() -> void:
	custom_day_phase = -1

## Trả về tên tiếng Việt của giai đoạn trong ngày
static func get_day_phase_name(phase: int = -1) -> String:
	var p: DayPhase = (get_current_day_phase() if phase < 0 else phase) as DayPhase
	match p:
		DayPhase.DAY:
			return "☀️ Ban Ngày"
		DayPhase.SUNSET:
			return "🌇 Hoàng Hôn"
		DayPhase.NIGHT:
			return "🌙 Ban Đêm"
		DayPhase.DAWN:
			return "🌅 Bình Minh"
	return "☀️ Ban Ngày"

## Trả về độ tối của bóng đêm tương ứng với giai đoạn
static func get_day_phase_darkness(phase: int = -1) -> float:
	var p: DayPhase = (get_current_day_phase() if phase < 0 else phase) as DayPhase
	match p:
		DayPhase.DAY:
			return 0.0
		DayPhase.SUNSET:
			return 0.42
		DayPhase.NIGHT:
			return 0.86
		DayPhase.DAWN:
			return 0.28
	return 0.0

## Trả về tone màu của bầu trời / màn phủ ban đêm tương ứng
static func get_day_phase_tint(phase: int = -1) -> Color:
	var p: DayPhase = (get_current_day_phase() if phase < 0 else phase) as DayPhase
	match p:
		DayPhase.DAY:
			return Color(0.9, 0.92, 1.0, 1.0)
		DayPhase.SUNSET:
			return Color(0.38, 0.16, 0.08, 1.0) # Sắc hoàng hôn cam trầm ấm
		DayPhase.NIGHT:
			return Color(0.04, 0.06, 0.18, 1.0) # Sắc đêm huyền ảo tím biếc
		DayPhase.DAWN:
			return Color(0.28, 0.20, 0.30, 1.0) # Sắc bình minh tím hồng mờ ảo
	return Color(0.04, 0.06, 0.18, 1.0)

## Kiểm tra có phải ban đêm không
static func is_night() -> bool:
	return get_current_day_phase() == DayPhase.NIGHT

## ======================= HỆ THỐNG THỜI TIẾT =======================

## Thời tiết thế giới -> nhóm luật nông trại.
static func from_world_weather(w: int) -> Weather:
	match w:
		WorldClock.Weather.MUA_NHO: return Weather.RAINY
		WorldClock.Weather.MUA_SAM: return Weather.STORM
		WorldClock.Weather.SUONG_MU: return Weather.FOGGY
		WorldClock.Weather.DONG: return Weather.SNOWY
		WorldClock.Weather.THU: return Weather.WINDY
	return Weather.SUNNY   ## Xuân / Hạ / Trời quang

static func get_current_weather() -> Weather:
	if test_weather >= 0:
		return test_weather as Weather
	return from_world_weather(WorldClock.weather())

## CHỈ cho test: ép nhóm thời tiết (bỏ ép: clear_test_weather).
static func set_weather(w: Weather) -> void:
	test_weather = int(w)

static func clear_test_weather() -> void:
	test_weather = -1

const WORLD_WEATHER_ICON := {
	WorldClock.Weather.XUAN: "🌸", WorldClock.Weather.HA: "☀️", WorldClock.Weather.THU: "🍁", WorldClock.Weather.DONG: "❄️",
	WorldClock.Weather.SUONG_MU: "🌫️", WorldClock.Weather.MUA_NHO: "🌦️", WorldClock.Weather.MUA_SAM: "⛈️",
	WorldClock.Weather.TROI_QUANG: "🌤️",
}

## EXP nhân vật mỗi giây ngồi gần đống lửa Sơn Trang (tuyết rơi x2) — dùng chung cho máy chơi offline, chữ nổi và game server.
const CAMPFIRE_EXP_PER_SEC := 2000

static func campfire_exp() -> int:
	return int(CAMPFIRE_EXP_PER_SEC * float(get_weather_info().get("campfire_bonus", 1.0)))

## Lấy thông tin chi tiết đầy đủ của thời tiết
static func get_weather_info(w: int = -1) -> Dictionary:
	var target_w: Weather = (get_current_weather() if w < 0 else w) as Weather
	var season := get_current_season()

	# Tính nhiệt độ (°C) và độ ẩm tương đối theo mùa & thời tiết
	var base_temp := 28
	match season:
		Season.SPRING: base_temp = 24
		Season.SUMMER: base_temp = 33
		Season.AUTUMN: base_temp = 21
		Season.WINTER: base_temp = 8

	var temp := base_temp
	var humidity := 65
	var name_str := "Nắng Đẹp"
	var icon_str := "☀️"
	var buff_title := "Quang Hợp Thuận Lợi"
	var buff_desc := "Cây trồng phát triển xanh tốt, tăng +15% sản lượng thu hoạch."
	var auto_water := false
	var crop_bonus := 0.15
	var fish_bonus := 0.0
	var campfire_bonus := 1.0
	var theme_color := Color(1.0, 0.88, 0.3)

	match target_w:
		Weather.SUNNY:
			name_str = "Nắng Đẹp"
			icon_str = "☀️"
			temp = base_temp + 2
			humidity = 55
			buff_title = "Quang Hợp Thuận Lợi"
			buff_desc = "Tia nắng ấm áp giúp cây trồng quang hợp nhanh (+15% sản lượng)."
			auto_water = false
			crop_bonus = 0.15
			fish_bonus = 0.0
			campfire_bonus = 1.0
			theme_color = Color(1.0, 0.85, 0.25)
		Weather.RAINY:
			name_str = "Mưa Rào"
			icon_str = "🌧️"
			temp = base_temp - 3
			humidity = 92
			buff_title = "Đất Mát Nước Dồi Dào"
			buff_desc = "Mưa rào tự động tưới nước toàn bộ đất trồng trọt (+20% tốc độ). Cá hồ cắn câu +30%."
			auto_water = true
			crop_bonus = 0.20
			fish_bonus = 0.30
			campfire_bonus = 1.0
			theme_color = Color(0.4, 0.8, 1.0)
		Weather.STORM:
			name_str = "Mưa Giông Sấm Chớp"
			icon_str = "⛈️"
			temp = base_temp - 5
			humidity = 98
			buff_title = "Sóng Biển Cuộn Trào"
			buff_desc = "Sóng lớn xô cá biển dạt vào gần bờ (+50% tỷ lệ cá hiếm). Tự động tưới nước toàn đảo."
			auto_water = true
			crop_bonus = 0.25
			fish_bonus = 0.50
			campfire_bonus = 1.2
			theme_color = Color(0.7, 0.6, 1.0)
		Weather.FOGGY:
			name_str = "Sương Mù Huyền Bí"
			icon_str = "🌫️"
			temp = base_temp - 2
			humidity = 95
			buff_title = "Khí Trời Ôn Hòa"
			buff_desc = "Sương giăng mờ ảo làm dịu đàn thú (+25% thân mật vuốt ve). Cá cắn câu nhanh x1.5."
			auto_water = false
			crop_bonus = 0.05
			fish_bonus = 0.40
			campfire_bonus = 1.3
			theme_color = Color(0.8, 0.85, 0.95)
		Weather.SNOWY:
			name_str = "Tuyết Rơi Giá Lạnh"
			icon_str = "❄️"
			temp = mini(base_temp - 6, 2)
			humidity = 80
			buff_title = "Lửa Sưởi Ấm Gấp Đôi"
			buff_desc = "Trời lạnh tuyết rơi! Ngồi bên Đống Lửa Sơn Trang nhận x2 EXP tu vi và EXP trang trại."
			auto_water = true
			crop_bonus = -0.10
			fish_bonus = 0.10
			campfire_bonus = 2.0
			theme_color = Color(0.65, 0.92, 1.0)
		Weather.WINDY:
			name_str = "Gió Mát Lành"
			icon_str = "🍃"
			temp = base_temp - 1
			humidity = 60
			buff_title = "Gió Dịu Sảng Khoái"
			buff_desc = "Khí hậu mát mẻ trong lành, đàn thú nuôi di chuyển dạo chơi ngoài trời tung tăng vui vẻ."
			auto_water = false
			crop_bonus = 0.10
			fish_bonus = 0.15
			campfire_bonus = 1.0
			theme_color = Color(0.4, 0.95, 0.6)

	if w < 0 and test_weather < 0:
		## Tên hiển thị theo thời tiết thế giới (cùng tên thông báo trên các map khác), luật vẫn theo nhóm ở trên.
		var ww := WorldClock.weather()
		name_str = WorldClock.weather_name(ww)
		icon_str = WORLD_WEATHER_ICON.get(ww, icon_str)
	return {
		"id": int(target_w),
		"name": name_str,
		"icon": icon_str,
		"temp": temp,
		"humidity": humidity,
		"buff_title": buff_title,
		"buff_desc": buff_desc,
		"auto_water": auto_water,
		"crop_bonus": crop_bonus,
		"fish_bonus": fish_bonus,
		"campfire_bonus": campfire_bonus,
		"theme_color": theme_color
	}

## Lấy danh sách toàn bộ 6 kiểu thời tiết để hiển thị trong UI
static func get_all_weathers() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for w in [Weather.SUNNY, Weather.RAINY, Weather.STORM, Weather.FOGGY, Weather.SNOWY, Weather.WINDY]:
		list.append(get_weather_info(w))
	return list

## ======================= HỆ SỐ SINH TRƯỞNG =======================

## Hệ số tăng tốc độ sinh trưởng nếu cây được trồng đúng mùa
## +50% nếu đúng mùa, -40% nếu trái mùa (trừ khi cây thích hợp mọi mùa best_season = -1)
static func get_growth_rate_multiplier(plant_best_season: int, current_season: int = -1) -> float:
	if plant_best_season < 0:
		return 1.0 # Cây 4 mùa (như Dược Thảo)
	var cur := get_current_season() if current_season < 0 else (current_season as Season)
	if plant_best_season == cur:
		return 1.5 # +50% tốc độ
	else:
		return 0.6 # -40% tốc độ
