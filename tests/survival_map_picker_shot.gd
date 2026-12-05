extends Node
## Chụp cửa sổ PUBG + Lộn Xộn có khung CHỌN BẢN ĐỒ (ảnh + ô tích): user://pick_pubg.png, user://pick_lonxon.png.
##   KIEMHIEP_NO_SAVE=1 godot --path . --resolution 1600x900 res://tests/survival_map_picker_shot.tscn

func _ready() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(host)
	SurvivalMaps.set_selection([319, 320, 340])
	var p := PlayerProfile.new()
	p.display_name = "Thu"
	p.level = 120
	var w := PubgWindow.open(host, p)
	await _settle()
	var picker := w.find_children("*", "SurvivalMapPicker", true, false)
	if not picker.is_empty():
		(w.find_children("*", "ScrollContainer", true, false)[0] as ScrollContainer).ensure_control_visible(picker[0])
	await _settle()
	await _shot("pick_pubg")
	w.queue_free()
	var lw := LonXonWindow.open(host, p)
	await _settle()
	var sc := lw.find_children("*", "ScrollContainer", true, false)
	if not sc.is_empty():
		(sc[0] as ScrollContainer).scroll_vertical = 140
	await _settle()
	await _shot("pick_lonxon")
	get_tree().quit()

func _settle() -> void:
	for i in 20:
		await get_tree().process_frame

func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("user://%s.png" % n)
	print("SHOT ", ProjectSettings.globalize_path("user://%s.png" % n))
