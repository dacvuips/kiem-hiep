extends Node
## Thẻ chọn 2D / 3D khi nhân vật mới vào map. Không ghi file cài đặt.
##   godot --path . --resolution 1280x720 res://tests/render_choice_shot.tscn
## Chụp user://rc_cards.png (2 thẻ) và user://rc_3d.png (sau khi chọn 3D).
var runner := false
func _ready() -> void:
	if not runner:
		var r = get_script().new()
		r.runner = true
		get_tree().root.add_child.call_deferred(r)
		return
	GameSettings._load()
	GameSettings._render_3d = false
	GameSettings._render_choice_pending = true   ## như vừa tạo nhân vật (không ghi file)
	GameManager.game_mode = GameManager.GameMode.MAIN_MAP
	GameManager.field_map = MapCatalog.get_by_id(20)
	GameManager.current_stage = null
	GameManager.is_game_over = false
	get_tree().change_scene_to_file.call_deferred("res://Main.tscn")
	await get_tree().create_timer(6.0, true, false, true).timeout
	for pop in get_tree().root.find_children("*", "SocialWindow", true, false):
		pop.queue_free()
	for blk in get_tree().root.find_children("SectBlocker", "", true, false):
		blk.get_parent().queue_free()
	var choosers := get_tree().root.find_children("*", "RenderModeChooser", true, false)
	print("chooser count=", choosers.size(), " paused=", get_tree().paused)
	await get_tree().process_frame
	get_tree().root.get_viewport().get_texture().get_image().save_png("user://rc_cards.png")
	if choosers.is_empty():
		print("FAIL: khong co the chon")
		get_tree().quit(1)
		return
	## Không ghi file: thay finish_render_choice bằng gán thẳng.
	var c: RenderModeChooser = choosers[0]
	GameSettings._render_3d = true
	GameSettings._render_choice_pending = false
	World3DView.sync()
	if c._paused_by_me:
		c._paused_by_me = false
		get_tree().paused = false
	c.chosen.emit(true)
	c.queue_free()
	await get_tree().create_timer(4.0).timeout
	print("3d active=", World3DView.is_active(), " paused=", get_tree().paused)
	for pop in get_tree().root.find_children("*", "SocialWindow", true, false):
		pop.queue_free()
	for blk in get_tree().root.find_children("SectBlocker", "", true, false):
		blk.get_parent().queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().root.get_viewport().get_texture().get_image().save_png("user://rc_3d.png")
	get_tree().quit()
