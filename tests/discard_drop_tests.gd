extends Node
## Vứt đồ khỏi hành trang: món vứt ra rơi dưới chân KHÔNG được tự nhặt lại (lỗi báo ở map PUBG — thật ra mọi map),
## đồ rơi thường vẫn tự nhặt khi đi ngang qua, bấm vào món đã vứt vẫn nhặt lại được.
##   KIEMHIEP_NO_SAVE=1 godot --headless --path . res://tests/discard_drop_tests.tscn
var _fail := 0
func check(n: String, c: bool) -> void:
	print("PASS " if c else "FAIL ", n)
	if not c: _fail += 1

func _ready() -> void:
	var profile := PlayerProfile.new()
	profile.display_name = "ThửVứt"
	GameManager.local_profile = profile

	var player := Node2D.new()
	player.add_to_group("player")
	add_child(player)
	var feet := player.global_position + Vector2(0, 30)

	var thrown := ItemGenerator.random_equipment(10)
	var normal := ItemGenerator.random_equipment(10)
	GroundDrop.spawn_drops(self, feet + Vector2(4, 6), [{"type": "item", "item": thrown, "discarded": true}])
	GroundDrop.spawn_drops(self, feet + Vector2(-4, 6), [{"type": "item", "item": normal}])
	for i in 5:
		await get_tree().process_frame

	check("Món vừa vứt nằm lại trên đất (không tự nhặt lại)", _drop_of(thrown) != null and not profile.inventory.has(thrown))
	check("Đồ rơi thường vẫn tự nhặt khi đứng gần", profile.inventory.has(normal))

	var g := _drop_of(thrown)
	g._pick_up(player)
	check("Bấm vào món đã vứt -> nhặt lại được", profile.inventory.has(thrown))

	# Online: đánh dấu uid trước khi server gửi vật rớt về
	var online_item := ItemGenerator.random_equipment(10)
	GroundDrop.mark_discarded(online_item.ensure_uid())
	var g2 := GroundDrop.new()
	g2.setup_item(ItemInstance.from_dict(online_item.to_dict()))
	check("Online: vật rớt có uid vừa vứt -> discarded", g2.discarded and online_item.uid != "")
	g2.free()

	# Đồ Hoàng Kim chỉ vứt được trong trận PUBG / Lộn Xộn
	var gold := ItemGenerator.generate_gold(0)
	check("Tạo được đồ Hoàng Kim để thử", gold != null and gold.is_gold())
	check("Ngoài PUBG: chặn vứt đồ Hoàng Kim", PubgManager.discard_block_reason(gold, false) == PubgManager.GOLD_DISCARD_BLOCKED)
	check("Trong PUBG: vứt được đồ Hoàng Kim", PubgManager.discard_block_reason(gold, true) == "")
	check("Đồ thường vứt được ở mọi nơi", PubgManager.discard_block_reason(normal, false) == "")
	check("Hub ngoài trận -> không phải PUBG", not PubgManager.is_pubg_active())
	check("Hub ngoài trận -> không cho vứt Hoàng Kim", not PubgManager.gold_discard_allowed_here())
	LonXonManager.is_active = true
	check("Trong Lộn Xộn: cho vứt Hoàng Kim", PubgManager.gold_discard_allowed_here()
		and PubgManager.discard_block_reason(gold, PubgManager.gold_discard_allowed_here()) == "")
	LonXonManager.is_active = false

	# Màu chữ vật phẩm rớt trên đất: tất cả trắng, chỉ Hoàng Kim vàng, đồ xanh dương, đồ tím
	var money_drop := GroundDrop.new()
	money_drop.setup_money(500)
	check("Tiền rớt trên đất chữ màu trắng", money_drop.label_color() == Color.WHITE)
	money_drop.free()

	var scroll_drop := GroundDrop.new()
	scroll_drop.setup_item(ItemGenerator.generate_misc("6_1_206"))
	check("Địa đồ chí rớt trên đất chữ màu trắng", scroll_drop.label_color() == Color.WHITE)
	scroll_drop.free()

	var ht8_drop := GroundDrop.new()
	ht8_drop.setup_item(ItemGenerator.generate_misc("6_1_147", 8, 0, 1))
	check("Huyền Tinh cấp 8 rớt trên đất chữ màu trắng", ht8_drop.label_color() == Color.WHITE)
	ht8_drop.free()

	var white_eq := ItemGenerator.random_equipment(10)
	white_eq.magic.clear()
	white_eq.quality = 0
	var white_drop := GroundDrop.new()
	white_drop.setup_item(white_eq)
	check("Đồ trắng rớt trên đất chữ màu trắng", white_drop.label_color() == Color.WHITE)
	white_drop.free()

	var blue_eq := ItemGenerator.random_equipment(10)
	blue_eq.quality = 0
	if blue_eq.magic.is_empty():
		blue_eq.magic.append({"attrib": "life_v", "value": 10})
	var blue_drop := GroundDrop.new()
	blue_drop.setup_item(blue_eq)
	check("Đồ xanh rớt trên đất chữ màu xanh", blue_drop.label_color() == Color(0.45, 0.7, 1.0))
	blue_drop.free()

	var purple_eq := ItemGenerator.random_equipment(10)
	purple_eq.quality = ItemInstance.QUALITY_PURPLE
	var purple_drop := GroundDrop.new()
	purple_drop.setup_item(purple_eq)
	check("Đồ tím rớt trên đất chữ màu tím", purple_drop.label_color() == Color(0.8, 0.5, 1.0))
	purple_drop.free()

	var gold_drop := GroundDrop.new()
	gold_drop.setup_item(gold)
	check("Đồ Hoàng Kim rớt trên đất chữ màu vàng", gold_drop.label_color() == Color(1.0, 0.82, 0.25))
	gold_drop.free()

	print("RESULT fail=", _fail)
	get_tree().quit(1 if _fail > 0 else 0)

func _drop_of(it: ItemInstance) -> GroundDrop:
	for n in get_tree().get_nodes_in_group(GroundDrop.GROUP):
		if n is GroundDrop and (n as GroundDrop).item == it and not n.is_queued_for_deletion():
			return n
	return null
