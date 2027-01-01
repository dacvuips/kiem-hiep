extends HubSession
## KẾT NỐI SẢNH trong Sơn Trang (online). Map Sơn Trang chạy riêng trên máy, không có phòng trên game server, nhưng cấp + EXP chỉ
## server được đổi: FarmManager xin EXP sưởi lửa (C_ITEM_OP "campfire"), server cộng vào hồ sơ của nó, lưu, rồi báo S_PROGRESS.
## Nối lại khi rớt mạng, gửi bản cuối lúc rời: dùng nguyên HubSession.

var player: Node

static func create(p: Node) -> Node:
	var s: Node = new()
	s.name = "ManorSession"
	s.player = p
	return s

func _ready() -> void:
	NetClient.progress.connect(_on_progress)
	super()

func _on_progress(gained: int, level: int, current_exp: int) -> void:
	var profile := GameManager.local_profile
	if profile == null:
		return
	var before := profile.level
	profile.add_exp(gained)   ## cộng điểm kỹ năng / tiềm năng lúc lên cấp y như server, rồi chốt theo số của server
	profile.level = clampi(level, 1, PlayerProfile.MAX_LEVEL)
	profile.current_exp = 0 if profile.level >= PlayerProfile.MAX_LEVEL else current_exp
	if profile.level != before:
		_refresh_player()
		_toast("Lên cấp %d!" % profile.level)
		SaveManager.notify_profile_changed(profile)
	else:
		SaveManager.request_exp_save(profile)   ## gom 5 giây: không vẽ lại mọi cửa sổ mỗi giây

func _on_profile_applied() -> void:
	_refresh_player()

func _refresh_player() -> void:
	if is_instance_valid(player) and player.has_method("refresh_combat_stats"):
		player.refresh_combat_stats()

func _toast(text: String) -> void:
	if is_instance_valid(player) and player.has_method("notify"):
		player.notify(text)
