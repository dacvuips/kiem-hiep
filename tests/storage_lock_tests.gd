extends Node
## Kiểm thử tính năng Khóa Rương & Rương Chứa Đồ chuẩn VLTK

var _passes := 0
var _fails := 0

func _ready() -> void:
	print("\n--- BẮT ĐẦU TEST KHÓA RƯƠNG & RƯƠNG CHỨA ĐỒ CHUẨN GỐC VLTK ---")

	var profile := PlayerProfile.new()
	profile.display_name = "DaiHiep"

	# 1. Kiểm tra SecurityLock theo chuẩn gốc
	check("Chưa đặt mật mã thì has_password = false", not SecurityLock.has_password(profile))
	check("Chưa đặt mật mã thì is_locked = false", not SecurityLock.is_locked(profile))

	# 2. Đặt mật khẩu (1..16 ký tự theo MIN/MAX_PASSWORD_LENGTH)
	var err_set := SecurityLock.set_password(profile, "123456")
	check("Đặt mật mã bảo vệ thành công", err_set == "")
	check("Sau khi đặt mật mã thì has_password = true", SecurityLock.has_password(profile))
	check("Sau khi đặt mật mã thì tự động vào trạng thái Đang Khóa", SecurityLock.is_locked(profile))

	# 3. Khi đang khóa: các thao tác nguy hiểm bị chặn
	check("Đang khóa chặn mở quầy", SecurityLock.check(profile, SecurityLock.A_OPEN_STALL) != "")
	check("Đang khóa chặn giao dịch", SecurityLock.check(profile, SecurityLock.A_TRADE_START) != "")
	check("Đang khóa chặn vứt đồ", SecurityLock.check(profile, SecurityLock.A_DROP_ITEM) != "")
	check("Đang khóa chặn rút/gửi tiền rương", SecurityLock.check(profile, SecurityLock.A_STORE_MONEY) != "")
	check("Đang khóa chặn thao tác rương đồ", SecurityLock.check(profile, SecurityLock.A_STORAGE) != "")

	# 4. Mở khóa (Unlock)
	var err_wrong := SecurityLock.unlock(profile, "654321")
	check("Nhập sai mật mã thì không mở được khóa", err_wrong != "" and SecurityLock.is_locked(profile))

	var err_right := SecurityLock.unlock(profile, "123456")
	check("Nhập đúng mật mã thì mở khóa thành công", err_right == "" and not SecurityLock.is_locked(profile))
	check("Mở khóa xong cho phép thao tác rương đồ", SecurityLock.check(profile, SecurityLock.A_STORAGE) == "")

	# 5. Khóa lại ngay (Re-lock)
	var err_relock := SecurityLock.lock(profile)
	check("Bấm Khóa thì rương khóa lại ngay", err_relock == "" and SecurityLock.is_locked(profile))

	# 6. Kiểm tra giao diện CharacterHub có nút Rương và nút Khóa
	var hub_scene: PackedScene = load("res://ui/character_hub/CharacterHub.tscn")
	var hub = hub_scene.instantiate()
	add_child(hub)

	var has_storage_btn: bool = hub.has_node("%StorageButton")
	check("CharacterHub có nút %StorageButton (Rương Đồ)", has_storage_btn)

	var has_sec_btn: bool = hub.has_node("%SecurityButton")
	check("CharacterHub có nút %SecurityButton (Khóa Rương)", has_sec_btn)

	if has_sec_btn:
		var sec_btn: Button = hub.get_node("%SecurityButton")
		check("Nút Khóa Rương có text hiển thị trạng thái", sec_btn.text != "")

	hub.queue_free()

	# 7. Kiểm tra StorageWindow mở được và đúng thiết kế 8 slot dọc, 4 tabs (2,3,4 disabled)
	check("Rương chứa đồ có chiều cao 8 slot dọc", profile.storage.ROOM_HEIGHT == 8)
	var st := StorageWindow.new(profile)
	add_child(st)
	check("StorageWindow có lưới rương", st._box_view != null)
	check("StorageWindow có tấm che khóa bảo vệ", st._lock_cover != null)
	check("StorageWindow đang khóa thì tấm che hiện", st._lock_cover.visible == true)
	check("StorageWindow có 4 tab rương", st._box_tabs.get_child_count() >= 4)
	if st._box_tabs.get_child_count() >= 4:
		var tab0: Button = st._box_tabs.get_child(0)
		var tab1: Button = st._box_tabs.get_child(1)
		var tab2: Button = st._box_tabs.get_child(2)
		var tab3: Button = st._box_tabs.get_child(3)
		check("Tab Rương 1 khả dụng", not tab0.disabled)
		check("Tab Rương 2 bị khóa", tab1.disabled and "🔒" in tab1.text)
		check("Tab Rương 3 bị khóa", tab2.disabled and "🔒" in tab2.text)
		check("Tab Rương 4 bị khóa", tab3.disabled and "🔒" in tab3.text)
	st.queue_free()

	_test_npc_buy_and_server_guard()

	print("--- KẾT THÚC TEST: RESULT %d/%d (Thất bại: %d) ---\n" % [_passes, _passes + _fails, _fails])
	get_tree().quit(0 if _fails == 0 else 1)

func check(desc: String, cond: bool) -> void:
	if cond:
		_passes += 1
		print("PASS: %s" % desc)
	else:
		_fails += 1
		print("FAIL: %s" % desc)

## Khoá bảo vệ chặn mua NPC (Hiệu thuốc / Ủy thác / Kỳ Trân Các) + server (ProfileGuard.merge) tự kiểm khoá khi lưu hồ sơ.
func _test_npc_buy_and_server_guard() -> void:
	var p := PlayerProfile.new()
	p.gold = 10_000_000
	p.jade = 1000
	p.xu = 100_000
	SecurityLock.reset_lockout_for_test()
	SecurityLock.set_password(p, "4321")
	var mid: String = PotionShop.items()[0]
	var inv_before := p.inventory.size()
	var r := PotionShop.buy(p, mid, 1)
	check("Đang khoá: Hiệu thuốc không bán", not r["ok"] and p.inventory.size() == inv_before and p.gold == 10_000_000)
	check("Đang khoá: Ủy thác không bán", not UyThac.buy(p, "6_1_74", 1)["ok"] and p.gold == 10_000_000)
	check("Đang khoá: Kỳ Trân Các không bán", not KyTranCacShop.buy_item(p, "6_1_74", 1, 10)["ok"] and p.xu == 100_000)
	SecurityLock.unlock(p, "4321")
	check("Mở khoá: Hiệu thuốc bán bình thường", PotionShop.buy(p, mid, 1)["ok"])

	## --- server: bản chuẩn có 1 món trong túi + 1 món trong rương
	var srv := PlayerProfile.new()
	srv.gold = 1000
	srv.storage_gold = 500
	var a := ItemGenerator.generate_misc(mid)
	var b := ItemGenerator.generate_misc(mid)
	srv.add_item(a)
	StorageService.store_item(srv, srv.inventory[0], 0)
	srv.add_item(b)
	SecurityLock.set_password(srv, "4321")   ## đặt xong là khoá
	var server_data := srv.to_dict()
	var storage_uids := func(d: Dictionary) -> Array:
		return (d.get("storage", []) as Array).map(func(x: Dictionary) -> String: return str(x["uid"]))

	## Lấy đồ ra khỏi rương + rút tiền khi server đang khoá -> bác, giữ bản server
	var cl := server_data.duplicate(true)
	var moved: Dictionary = (cl["storage"] as Array).pop_back()
	(cl["inventory"] as Array).append(moved)
	cl["storage_gold"] = 0
	cl["gold"] = 1500
	var m := ProfileGuard.merge(server_data, cl, 0, false)
	check("Server khoá: lấy đồ khỏi rương bị bác", storage_uids.call(m) == storage_uids.call(server_data) and m.get("_locked_reverted", false))
	check("Server khoá: rút tiền rương bị bác", int(m["storage_gold"]) == 500 and int(m["gold"]) == 1000)
	check("Server khoá: không nhân bản món (túi + rương)", ProfileGuard.items_by_uid(m).size() == 2 and (m["inventory"] as Array).size() == 1)

	## Bán NPC khi khoá: món biến mất nhưng không được cộng tiền
	var cl2 := server_data.duplicate(true)
	(cl2["inventory"] as Array).clear()
	cl2["gold"] = 1000 + 999_999
	var m2 := ProfileGuard.merge(server_data, cl2, 0, false)
	check("Server khoá: bán NPC không ra tiền", int(m2["gold"]) == 1000 and m2["_money_from_server"])

	## Đồ Hiệu thuốc mới (uid lạ) khi khoá: không nhận
	var cl3 := server_data.duplicate(true)
	var fresh := ItemGenerator.generate_misc(mid).to_dict()
	(cl3["inventory"] as Array).append(fresh)
	var m3 := ProfileGuard.merge(server_data, cl3, 0, false)
	check("Server khoá: không nhận đồ mua mới", not ProfileGuard.items_by_uid(m3).has(str(fresh["uid"])))

	## Đã mở khoá trên server: lấy đồ khỏi rương được nhận
	var server_open := server_data.duplicate(true)
	server_open["security_locked"] = false
	var cl4 := server_open.duplicate(true)
	var mv: Dictionary = (cl4["storage"] as Array).pop_back()
	(cl4["inventory"] as Array).append(mv)
	var m4 := ProfileGuard.merge(server_open, cl4, 0, false)
	check("Server mở khoá: lấy đồ khỏi rương được nhận", (m4["storage"] as Array).is_empty() and not m4["_locked_reverted"])
