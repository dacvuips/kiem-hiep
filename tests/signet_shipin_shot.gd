extends Node
## Chụp màn Hub "Trang Bị" có đeo Ấn + Trang sức (chạy CÓ cửa sổ, KIEMHIEP_NO_SAVE=1) -> user://signet_shipin_hub.png
##   godot --path . res://tests/signet_shipin_shot.tscn

func _gold(detail: int, prefix: String) -> ItemInstance:
	for i in ItemDatabase.find_gold(detail, -2, -1):
		if str(ItemDatabase.get_gold(i).get("name", "")).begins_with(prefix):
			return ItemGenerator.generate_gold(i, 10)
	return null

func _ready() -> void:
	var p := PlayerProfile.new()
	p.level = 150
	p.sect_id = "thieu_lam"
	p.equipment[Equipment.Part.SIGNET] = _gold(ItemDatabase.Detail.SIGNET, "Hoàng Kim Ấn (Cường hóa) cấp 10")
	p.equipment[Equipment.Part.SHIPIN] = _gold(ItemDatabase.Detail.SHIPIN, "Long Đảm")
	GameManager.local_profile = p
	var hub: Node = load("res://ui/character_hub/CharacterHub.tscn").instantiate()
	add_child(hub)
	for i in 30:
		await get_tree().process_frame
	get_tree().root.get_viewport().get_texture().get_image().save_png("user://signet_shipin_hub.png")
	hub.queue_free()
	var layer := CanvasLayer.new()
	add_child(layer)
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(host)
	CharacterStatusScreen.attach(host, p)
	for i in 30:
		await get_tree().process_frame
	get_tree().root.get_viewport().get_texture().get_image().save_png("user://signet_shipin_status.png")
	print("SHOT ", ProjectSettings.globalize_path("user://"))
	get_tree().quit()
