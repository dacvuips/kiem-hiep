extends Node
## Sơn Trang dùng thời tiết THẾ GIỚI (WorldClock / WorldAmbience), không còn bộ thời tiết + ngày đêm riêng.
##   KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/son_trang_world_weather_tests.tscn

var _fail := 0

func check(test_name: String, ok: bool, info: Variant = "") -> void:
	print(("PASS " if ok else "FAIL ") + test_name + ("" if ok else "  " + str(info)))
	if not ok:
		_fail += 1

func _ready() -> void:
	FarmTimeSystem.clear_test_weather()
	FarmTimeSystem.reset_day_phase_to_realtime()
	check("đã bỏ ngày đêm riêng", not ResourceLoader.exists("res://systems/son_trang/farm_day_night_controller.gd"))
	check("thời tiết theo thế giới", FarmTimeSystem.get_current_weather() == FarmTimeSystem.from_world_weather(WorldClock.weather()))
	check("tên hiển thị = tên thế giới", FarmTimeSystem.get_weather_info()["name"] == WorldClock.weather_name(), FarmTimeSystem.get_weather_info()["name"])
	var wp := WorldClock.phase()
	var fp := FarmTimeSystem.get_current_day_phase()
	check("đêm trùng thế giới", (wp == WorldClock.Phase.NIGHT) == (fp == FarmTimeSystem.DayPhase.NIGHT), [wp, fp])
	var pairs := [[WorldClock.Weather.MUA_SAM, FarmTimeSystem.Weather.STORM], [WorldClock.Weather.MUA_NHO, FarmTimeSystem.Weather.RAINY],
		[WorldClock.Weather.SUONG_MU, FarmTimeSystem.Weather.FOGGY], [WorldClock.Weather.DONG, FarmTimeSystem.Weather.SNOWY],
		[WorldClock.Weather.THU, FarmTimeSystem.Weather.WINDY], [WorldClock.Weather.TROI_QUANG, FarmTimeSystem.Weather.SUNNY],
		[WorldClock.Weather.XUAN, FarmTimeSystem.Weather.SUNNY], [WorldClock.Weather.HA, FarmTimeSystem.Weather.SUNNY]]
	for pr in pairs:
		check("quy đổi %s" % WorldClock.weather_name(pr[0]), FarmTimeSystem.from_world_weather(pr[0]) == pr[1])
	check("mưa sấm chớp: tưới tự động", FarmTimeSystem.get_weather_info(FarmTimeSystem.Weather.STORM)["auto_water"] == true)
	FarmTimeSystem.set_weather(FarmTimeSystem.Weather.SNOWY)
	check("ép test: tuyết x2 lửa", FarmTimeSystem.get_weather_info()["campfire_bonus"] == 2.0)
	FarmTimeSystem.clear_test_weather()

	## WorldAmbience không tự tắt ở Sơn Trang nữa (trước: thấy FarmDayNightController là tắt)
	var amb := WorldAmbience.new()
	add_child(amb)
	await get_tree().process_frame
	check("WorldAmbience chạy ở Sơn Trang (không PUBG)", not amb._should_suspend())

	## Đống lửa cháy -> nguồn sáng ban đêm của WorldAmbience
	var cf := FarmCampfireController.SingleCampfire.new(FarmCampfireController.CAMPFIRE_CONFIGS[0], null)
	add_child(cf)
	await get_tree().process_frame
	check("đống lửa cháy vào nhóm fx_light", cf.is_in_group("fx_light"))
	check("đống lửa sáng rộng", float(cf.get_meta("light_px", 0.0)) == FarmCampfireController.CAMPFIRE_LIGHT_PX)

	print("RESULT " + ("OK" if _fail == 0 else "FAIL %d" % _fail))
	get_tree().quit(1 if _fail > 0 else 0)
