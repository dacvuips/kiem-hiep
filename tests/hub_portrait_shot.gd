extends Node
## Hub nhân vật ở màn DỌC: vào Hub ngang, đổi sang dọc giữa chừng, đi qua các tab (Nhân vật, Trang bị, Chế tạo, Kỹ năng,
## Cài đặt), kiểm mọi khối nằm trong màn, 2 bảng giữa không đè nhau / không đè thanh tab; đổi lại ngang kiểm cột menu về
## bên phải. Không ghi file cài đặt. Ảnh: user://hub_portrait_<tab>.png
## Chạy: KIEMHIEP_NO_SAVE=1 godot --path . --resolution 540x1170 res://tests/hub_portrait_shot.tscn
var runner := false
var _fail := 0
func check(n: String, c: bool) -> void:
	if not c:
		print("FAIL ", n)
		_fail += 1
func _ready() -> void:
	if not runner:
		var r = get_script().new()
		r.runner = true
		get_tree().root.add_child.call_deferred(r)
		return
	GameSettings._load()
	GameSettings._portrait = false
	GameSettings.apply_orientation()
	get_tree().change_scene_to_file.call_deferred("res://ui/character_hub/CharacterHub.tscn")
	await get_tree().create_timer(2.5).timeout
	var hub := get_tree().current_scene
	check("đang ở Hub", hub != null and hub.name == "CharacterHub")
	var prof: PlayerProfile = hub._profile
	if prof != null and prof.needs_sect():
		for sect in SectRegistry.load_all():
			if prof.join_sect(sect):
				break
		hub._all_skills = hub._load_all_skills()
	if OS.get_environment("KIEMHIEP_SHOT_ALL") == "1":
		## Giả bản online: hiện đủ 6 nút chế độ chơi + 9 tab menu để đo chỗ
		for n in ["ChallengeButton", "PlayButton", "SiegeButton", "DaTauButton", "PubgButton", "LonXonButton"]:
			hub.get_node("Stage/TopBar/" + n).visible = true
		for c in hub.get_node("Stage/RightPanel/NavList").get_children():
			c.visible = true
	_shot("hub_landscape.png")
	GameSettings._portrait = true
	GameSettings.apply_orientation(true)
	await get_tree().create_timer(0.6).timeout
	var vp := get_viewport().get_visible_rect().size
	print("VIEWPORT doc: ", vp)
	for w in get_tree().get_nodes_in_group("social_windows"):
		if not w.is_docked:
			w.close_requested.emit()
	check("khung dọc cao >= 1280", vp.y >= 1279.0)
	for v in ["character", "equipment", "crafting", "skills", "settings"]:
		hub._set_view(v)
		await get_tree().create_timer(0.5).timeout
		_check_view(hub, v)
		_shot("hub_portrait_%s.png" % v)
		if v in ["character", "equipment", "crafting"]:
			(hub.get_node("Stage/PortraitTabs/Tab1") as Button).pressed.emit()
			await get_tree().create_timer(0.5).timeout
			_check_view(hub, v)
			_shot("hub_portrait_%s_tab2.png" % v)
	## Giao dịch: đổi qua từng trang vẫn nằm gọn trong vùng giữa (không bung về 1000x585)
	hub._is_test_mode = true   ## bản offline chặn Giao dịch
	hub._set_view("social")
	await get_tree().create_timer(0.5).timeout
	var mk = hub._market_view
	if mk != null:
		for t in 4:
			(mk._tab_buttons[t] as Button).pressed.emit()
			await get_tree().create_timer(0.4).timeout
			var r: Rect2 = (mk as Control).get_global_rect()
			var nav_top := (hub.get_node("Stage/RightPanel") as Control).get_global_rect().position.y
			check("giao dịch trang %d trong màn %s" % [t, r], r.position.x >= -2 and r.end.x <= vp.x + 2 and r.end.y <= nav_top + 2)
			print("giao dịch trang %d: thu phóng %.2f" % [t, (mk as Control).scale.x])
			check("giao dịch trang %d không bị thu nhỏ quá (%.2f)" % [t, (mk as Control).scale.x], (mk as Control).scale.x >= 0.8)
			_shot("hub_portrait_market_%d.png" % t)
	hub._set_view("character")
	await get_tree().create_timer(0.4).timeout
	## Kéo chuột sang trái trên thanh tab -> cuộn ngang, không bấm nhầm tab
	var nsc := hub.get_node("Stage/RightPanel/NavScroll") as ScrollContainer
	var view_before: String = hub._current_view
	## Sự kiện chuột tính theo điểm ảnh cửa sổ: đổi từ toạ độ khung (đã co giãn 720 rộng) sang cửa sổ
	var xf := get_tree().root.get_final_transform()
	var p0 := xf * nsc.get_global_rect().get_center()
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = p0
	press.global_position = p0
	Input.parse_input_event(press)
	await get_tree().process_frame
	for i in 10:
		var mm := InputEventMouseMotion.new()
		mm.button_mask = MOUSE_BUTTON_MASK_LEFT
		mm.position = p0 - Vector2(20.0 * (i + 1), 0)
		mm.global_position = mm.position
		mm.relative = Vector2(-20, 0)
		Input.parse_input_event(mm)
		await get_tree().process_frame
	var rel := press.duplicate() as InputEventMouseButton
	rel.pressed = false
	rel.position = p0 - Vector2(200, 0)
	rel.global_position = rel.position
	Input.parse_input_event(rel)
	await get_tree().create_timer(0.5).timeout
	print("NAV cuộn ngang: ", nsc.scroll_horizontal, " view ", view_before, " -> ", hub._current_view)
	check("kéo thanh tab thì cuộn ngang", nsc.scroll_horizontal > 50)
	check("kéo không bấm nhầm tab", hub._current_view == view_before)
	_shot("hub_portrait_nav_scrolled.png")
	## Chạm nhẹ (không kéo) vào nút Trang Bị vẫn mở tab
	await get_tree().create_timer(0.3).timeout
	var eq_btn := hub.get_node("%EquipmentButton") as Control if hub.has_node("%EquipmentButton") else null
	for b in hub.get_node("Stage/RightPanel/NavScroll/NavRow").get_children():
		if b is Button and (b as Button).text.contains("Trang"):
			eq_btn = b
	nsc.scroll_horizontal = 0
	await get_tree().process_frame
	var pt := xf * eq_btn.get_global_rect().get_center()
	var tp := InputEventMouseButton.new()
	tp.button_index = MOUSE_BUTTON_LEFT
	tp.pressed = true
	tp.position = pt
	tp.global_position = pt
	Input.parse_input_event(tp)
	await get_tree().process_frame
	var tr2 := tp.duplicate() as InputEventMouseButton
	tr2.pressed = false
	Input.parse_input_event(tr2)
	await get_tree().create_timer(0.3).timeout
	check("chạm nhẹ nút Trang Bị mở tab (đang %s)" % hub._current_view, hub._current_view == "equipment")
	## Kéo hàng nút chế độ chơi -> cuộn ngang
	var msc := hub.get_node("Stage/TopBar/ModeScroll") as ScrollContainer
	var m0 := xf * msc.get_global_rect().get_center()
	var md := press.duplicate() as InputEventMouseButton
	md.position = m0
	md.global_position = m0
	Input.parse_input_event(md)
	await get_tree().process_frame
	for i in 10:
		var mm := InputEventMouseMotion.new()
		mm.button_mask = MOUSE_BUTTON_MASK_LEFT
		mm.position = m0 - Vector2(20.0 * (i + 1), 0)
		mm.global_position = mm.position
		Input.parse_input_event(mm)
		await get_tree().process_frame
	var mu := md.duplicate() as InputEventMouseButton
	mu.pressed = false
	mu.position = m0 - Vector2(200, 0)
	mu.global_position = mu.position
	Input.parse_input_event(mu)
	await get_tree().create_timer(0.5).timeout
	check("kéo hàng chế độ chơi thì cuộn ngang (%d)" % msc.scroll_horizontal, msc.scroll_horizontal > 50)
	_shot("hub_portrait_mode_scrolled.png")
	await _check_tab_drag(hub)
	hub._set_view("skills")
	await get_tree().create_timer(0.3).timeout
	var sv: Control = hub._skills_view
	check("Kỹ năng dọc: 3 cột chồng", sv.body.get_node("BodyCol").get_child_count() == 3 and sv.body.get_node("BodyCol").visible)
	GameSettings._portrait = false
	GameSettings.apply_orientation(true)
	await get_tree().create_timer(0.6).timeout
	check("Kỹ năng về ngang: 3 cột cạnh nhau", sv.body.get_node("BodyRow").get_child_count() == 3 and sv.body.get_node("BodyRow").visible and not sv.body.get_node("BodyCol").visible)
	_shot("hub_landscape_skills.png")
	hub._set_view("character")
	GameSettings._portrait = false
	GameSettings.apply_orientation(true)
	await get_tree().create_timer(0.6).timeout
	var rp := hub.get_node("Stage/RightPanel") as Control
	var vp_land := get_viewport().get_visible_rect().size
	var rp_rect := rp.get_global_rect()
	check("về ngang: thanh menu ở phía dưới", rp_rect.position.y > vp_land.y * 0.75 and rp_rect.size.x > vp_land.x * 0.8)
	check("về ngang: 9 nút về thanh menu ngang", hub.get_node("Stage/RightPanel/NavList").get_child_count() == 9 and (hub.get_node("Stage/RightPanel/NavList") as Control).visible)
	check("về ngang: %NavButton0 vẫn tìm được", hub.get_node_or_null("%NavButton0") != null)
	var info_rect := (hub.get_node("Stage/LeftPanel/InfoBox") as Control).get_global_rect()
	var equip_rect := (hub.get_node("Stage/CenterPanel/EquipBox") as Control).get_global_rect()
	check("về ngang: InfoBox không đè thanh menu đáy", info_rect.end.y <= rp_rect.position.y + 2.0)
	check("về ngang: EquipBox không đè thanh menu đáy", equip_rect.end.y <= rp_rect.position.y + 2.0)
	check("về ngang: khu vực giữa phủ full bề ngang", info_rect.position.x <= rp_rect.position.x + 4.0 and equip_rect.end.x >= rp_rect.end.x - 4.0)
	_shot("hub_landscape_back.png")
	print("KET QUA: ", "DAT" if _fail == 0 else "LOI %d" % _fail)
	get_tree().quit(_fail)

## Kéo thả qua nút tab: giữ thì chuyển tab, thả thì mặc / tháo.
func _check_tab_drag(hub: Node) -> void:
	var prof: PlayerProfile = hub._profile
	StarterKit.give_sect_weapon(prof)
	var item: ItemInstance = null
	for it in prof.inventory:
		if Equipment.DETAIL_TO_PARTS.has(it.get_detail()):
			item = it
	check("có món để thử kéo", item != null)
	if item == null:
		return
	hub._set_view("equipment")
	await get_tree().create_timer(0.4).timeout
	await _drag_to_tab(hub, {"type": ItemRoomView.DRAG_TYPE, "item": item, "grab": Vector2i.ZERO}, 1)
	check("kéo đồ giữ trên tab Trang bị thì chuyển tab", hub._portrait_tab == 1)
	check("thả lên tab Trang bị thì mặc", prof.equipment.values().has(item))
	var part: Variant = prof.equipment.find_key(item)
	if part == null:
		return
	await _drag_to_tab(hub, {"type": ItemRoomView.DRAG_TYPE, "item": item, "source": "mannequin", "part": part, "grab": Vector2i.ZERO}, 0)
	check("kéo đồ mặc giữ trên tab Hành trang thì chuyển tab", hub._portrait_tab == 0)
	check("thả lên tab Hành trang thì tháo", prof.inventory.has(item) and not prof.equipment.values().has(item))

func _drag_to_tab(hub: Node, data: Dictionary, i: int) -> void:
	var tab := hub.get_node("Stage/PortraitTabs/Tab%d" % i) as Control
	var p := get_tree().root.get_final_transform() * tab.get_global_rect().get_center()
	(hub as Control).force_drag(data, null)
	for k in 3:
		var mm := InputEventMouseMotion.new()
		mm.button_mask = MOUSE_BUTTON_MASK_LEFT
		mm.position = p + Vector2(k, 0)
		mm.global_position = mm.position
		Input.parse_input_event(mm)
		await get_tree().process_frame
	await get_tree().create_timer(0.8).timeout
	## Nhích chuột lại ngay trước khi thả (chuột thật trên máy có thể đã làm lệch điểm đang rê)
	var last := InputEventMouseMotion.new()
	last.button_mask = MOUSE_BUTTON_MASK_LEFT
	last.position = p
	last.global_position = p
	Input.parse_input_event(last)
	await get_tree().process_frame
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = p
	up.global_position = p
	Input.parse_input_event(up)
	await get_tree().create_timer(0.4).timeout

func _shot(name: String) -> void:
	get_viewport().get_texture().get_image().save_png("user://" + name)
	print("ANH: ", ProjectSettings.globalize_path("user://" + name))

func _inside(r: Rect2, vp: Vector2) -> bool:
	return r.position.x >= -2 and r.position.y >= -2 and r.end.x <= vp.x + 2 and r.end.y <= vp.y + 2

func _check_view(hub: Node, v: String) -> void:
	var vp := get_viewport().get_visible_rect().size
	var blocks: Array = []
	for path in ["Stage/TopBar/ModeScroll", "Stage/TopBar/KyTranCacTopButton", "Stage/TopBar/TienTrangTopButton",
			"Stage/RightPanel", "Stage/BottomBar/GmButton", "Stage/BottomBar/ManorButton"]:
		var c := hub.get_node_or_null(path) as Control
		if c and c.is_visible_in_tree():
			blocks.append([path.get_file(), c.get_global_rect()])
	check("%s: có thanh tab ngang" % v, hub.get_node_or_null("Stage/RightPanel/NavScroll/NavRow") != null)
	var ns := hub.get_node("Stage/RightPanel/NavScroll") as ScrollContainer
	check("%s: thanh tab trong màn" % v, _inside(ns.get_global_rect(), vp))
	## Thấy 5,5 nút: bề ngang khung / bề ngang 1 nút
	var nbtn: Control = null
	var nvis := 0
	for c in hub.get_node("Stage/RightPanel/NavScroll/NavRow").get_children():
		if c is Control and c.visible:
			nbtn = c
			nvis += 1
	if nbtn and nvis > 6:
		var seen := ns.size.x / (nbtn.size.x + 3.0)
		check("%s: thấy ~5,5 nút tab (%.2f)" % [v, seen], absf(seen - 5.5) < 0.15)
		check("%s: không hiện thanh cuộn" % v, ns.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_SHOW_NEVER)
	var mids: Array = []
	if v == "crafting":
		var inv := (hub.get_node("Stage/LeftPanel/InventoryView") as Control).is_visible_in_tree()
		check("crafting: chỉ hiện 1 tab", inv != (hub._crafting_view as Control).is_visible_in_tree())
	if v in ["character", "equipment"]:
		var shown := 0
		for path in ["Stage/LeftPanel", "Stage/CenterPanel"]:
			shown += 1 if (hub.get_node(path) as Control).is_visible_in_tree() else 0
		check("%s: chỉ hiện 1 tab" % v, shown == 1)
	for path in ["Stage/LeftPanel/InfoBox", "Stage/LeftPanel/InventoryView/InvBox", "Stage/CenterPanel/EquipBox"]:
		var c := hub.get_node_or_null(path) as Control
		if c and c.is_visible_in_tree():
			mids.append([path.get_file(), c.get_global_rect()])
	for w in [hub._crafting_view, hub._skills_view, hub._settings_view]:
		if w and is_instance_valid(w) and w.is_visible_in_tree():
			mids.append([w.name, w.get_global_rect()])
	check("%s: có bảng giữa" % v, mids.size() > 0)
	for b in blocks + mids:
		check("%s: %s trong màn %s" % [v, b[0], b[1]], _inside(b[1], vp))
	## Bảng giữa không đè nhau, không đè thanh chế độ / thanh tab
	var all: Array = blocks + mids
	for i in mids.size():
		for o in all:
			if o[0] == mids[i][0]:
				continue
			var ov: float = (mids[i][1] as Rect2).intersection(o[1]).get_area()
			check("%s: %s không đè %s (%d px2)" % [v, mids[i][0], o[0], int(ov)], ov < 200.0)
	print("%s: %d khối giữa %s" % [v, mids.size(), mids.map(func(m): return "%s %s" % [m[0], m[1]])])
