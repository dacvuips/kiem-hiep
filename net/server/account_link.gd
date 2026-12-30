class_name AccountLink
extends Node
## Game server gọi API nội bộ của server tài khoản (/internal/*) bằng khóa dịch vụ GAME_SERVICE_KEY.
## Khóa đọc từ biến môi trường của tiến trình game server — không nằm trong project / game.

var base_url := "http://127.0.0.1:8080"
var service_key := ""
var server_id := 1

## Xác minh người chơi vào map: trả {"ok", "code", "message", "account", "character"}.
func join(access_token: String, character_id: int) -> Dictionary:
	return await _call(HTTPClient.METHOD_POST, "/internal/game/join",
		{"access_token": access_token, "character_id": character_id, "server_id": server_id})

## Trạng thái khoá / cấm chat của nhiều tài khoản: {"statuses": {"id": {banned, ban_message, muted_until}}}.
func status(account_ids: Array, character_ids: Array = []) -> Dictionary:
	return await _call(HTTPClient.METHOD_POST, "/internal/game/status", {"account_ids": account_ids, "character_ids": character_ids})

func list_guilds() -> Dictionary:
	return await _call(HTTPClient.METHOD_GET, "/internal/game/guilds?server_id=%d" % server_id, {})

func save_guild(guild_name: String, data: Dictionary, old_name := "") -> Dictionary:
	return await _call(HTTPClient.METHOD_PUT, "/internal/game/guilds",
		{"server_id": server_id, "name": guild_name, "old_name": old_name, "data": data})

func delete_guild(guild_name: String) -> Dictionary:
	return await _call(HTTPClient.METHOD_DELETE, "/internal/game/guilds?server_id=%d&name=%s" % [server_id, guild_name.uri_encode()], {})

## grant_ids: quà chờ (Xu -> Nguyên bảo) đã cộng vào `data` — server tài khoản đánh dấu đã nhận cùng lúc lưu.
## Chợ Giao Thương: mỗi món treo 1 dòng (id do game server sinh), data = listing MarketBook.
func list_market() -> Dictionary:
	return await _call(HTTPClient.METHOD_GET, "/internal/game/market?server_id=%d" % server_id, {})

func save_market(id: String, data: Dictionary) -> Dictionary:
	return await _call(HTTPClient.METHOD_PUT, "/internal/game/market", {"server_id": server_id, "id": id, "data": data})

func delete_market(id: String) -> Dictionary:
	return await _call(HTTPClient.METHOD_DELETE, "/internal/game/market?server_id=%d&id=%s" % [server_id, id.uri_encode()], {})

## Đấu Giá: nạp toàn bộ phiên + Hòm Nhận của máy chủ.
func load_auction() -> Dictionary:
	return await _call(HTTPClient.METHOD_GET, "/internal/game/auction?server_id=%d" % server_id, {})

## Đấu Giá: ghi 1 thao tác trong CÙNG 1 transaction (hồ sơ theo version + đối chiếu tiền, phiên, Hòm Nhận, sổ cái).
## body: {req_id, chars, auctions, auctions_delete, inbox_add, inbox_delete, ledger} -> {ok, versions: {id: version}}.
func auction_commit(body: Dictionary) -> Dictionary:
	var b := body.duplicate()
	b["server_id"] = server_id
	return await _call(HTTPClient.METHOD_POST, "/internal/game/auction/commit", b)

## Bảng điểm Tống Kim theo tuần (vô song mãnh tướng): {this_week: [...], last_week: [{character_id, name, points}]} — top 10.
func songjin_top() -> Dictionary:
	return await _call(HTTPClient.METHOD_GET, "/internal/game/songjin_top?server_id=%d" % server_id, {})

func save_character(character_id: int, version: int, data: Dictionary, grant_ids: Array = []) -> Dictionary:
	return await _call(HTTPClient.METHOD_PUT, "/internal/game/characters/%d" % character_id,
		{"version": version, "data": data, "grant_ids": grant_ids})

## Chiến trường Tống Kim: báo trạng thái trận (số người, điểm, giai đoạn, địa chỉ) — game đọc qua GET /v1/battle.
## Máy chủ đã có chiến trường khác đang chạy (409 battle_taken — mỗi máy chủ chỉ 1 chiến trường) thì báo lỗi 1 lần mỗi khi lỗi đổi,
## không lặp mỗi vài giây.
var _battle_err := ""

func report_battle(state: Dictionary) -> void:
	var r: Dictionary = await _call(HTTPClient.METHOD_POST, "/internal/game/battle", state)
	var err := "" if r.ok else str(r.get("message", ""))
	if err != _battle_err:
		_battle_err = err
		if err != "":
			push_error("Báo trạng thái chiến trường lỗi: %s — người chơi KHÔNG được đưa vào chiến trường này" % err)
		else:
			print("Chiến trường đã nhận chỗ trên server tài khoản — người chơi vào trận này")

## Đấu trường PK: báo danh sách phòng + địa chỉ server đấu trường — popup PK đọc qua GET /v1/arena.
func report_arena(state: Dictionary) -> void:
	var r: Dictionary = await _call(HTTPClient.METHOD_POST, "/internal/game/arena", state)
	if not r.ok:
		push_warning("Báo trạng thái đấu trường lỗi: %s" % r.get("message", ""))

## Phòng train chung Vượt Ải: báo danh sách phòng + địa chỉ field server — màn Vượt Ải đọc qua GET /v1/field (tìm phòng theo ID).
func report_field(state: Dictionary) -> void:
	var r: Dictionary = await _call(HTTPClient.METHOD_POST, "/internal/game/field", state)
	if not r.ok:
		push_warning("Báo trạng thái phòng train chung lỗi: %s" % r.get("message", ""))

## Nhịp tim vận hành (web Admin › Máy chủ): báo trạng thái tiến trình; trả {ok, settings: {exp_mult, drop_item_mult, drop_money_mult},
## command: {id, action: "restart", seconds, message} | không có}.
func heartbeat(state: Dictionary) -> Dictionary:
	return await _call(HTTPClient.METHOD_POST, "/internal/game/heartbeat", state)

## Lịch sự kiện năm GM đặt (start = end = 0: về mặc định) — lưu ở server tài khoản để MỌI tiến trình game nhận qua heartbeat.
## Trả {ok, event_overrides: {event_id: {start, end}}}.
func set_event_override(event_id: String, start: int, end: int, by: String) -> Dictionary:
	return await _call(HTTPClient.METHOD_POST, "/internal/game/event-override",
		{"event_id": event_id, "start": start, "end": end, "by": by})

## Giới hạn dùng / mở 1 vật phẩm sự kiện năm do GM đặt (limit < 0: về mặc định) — lưu ở server tài khoản, MỌI tiến trình nhận qua
## heartbeat. Trả {ok, event_use_limits: {misc_id: số lần}}.
func set_event_use_limit(item_id: String, limit: int, by: String) -> Dictionary:
	return await _call(HTTPClient.METHOD_POST, "/internal/game/event-use-limit",
		{"item_id": item_id, "limit": limit, "by": by})

## Trời GM chỉnh {enabled, season, weather, weather_mask, shift} — lưu ở server tài khoản để MỌI tiến trình game nhận qua heartbeat.
## Trả {ok, world_env: {...}}.
func set_world_env(cfg: Dictionary, by: String) -> Dictionary:
	return await _call(HTTPClient.METHOD_POST, "/internal/game/world-env",
		{"enabled": cfg["enabled"], "season": cfg.get("season", -1), "weather": cfg["weather"],
			"weather_mask": cfg.get("weather_mask", -1), "shift": cfg["shift"], "by": by})

## GM trong game khoá nick / cấm chat (action "ban" | "mute" | "unmute") — ghi vào tài khoản như web Admin. Trả {ok, until}.
func gm_sanction(account_id: int, action: String, minutes: int, reason: String, by: String) -> Dictionary:
	return await _call(HTTPClient.METHOD_POST, "/internal/game/gm-sanction",
		{"account_id": account_id, "action": action, "minutes": minutes, "reason": reason, "by": by})

## Ghi nhật ký GM (xoá / tháo đồ, trừ tiền người chơi) vào account_gm_logs, gắn với tài khoản đó — bảng chỉ thêm, giữ vĩnh viễn.
## Phải gọi TRƯỚC khi sửa hồ sơ: {ok:false} thì không được làm thao tác. Trả {ok, id}.
func gm_log(account_id: int, character_id: int, character_name: String, action: String, reason: String, gm: String,
		gm_account_id: int, detail: Dictionary) -> Dictionary:
	return await _call(HTTPClient.METHOD_POST, "/internal/game/gm-log", {"account_id": account_id, "character_id": character_id,
		"character_name": character_name, "action": action, "reason": reason, "gm": gm, "gm_account_id": gm_account_id, "detail": detail})

## Nhật ký GM của tài khoản (mọi nhân vật, mới nhất trước).
## Trả {ok, logs: [{id, character_id, character_name, action, reason, gm, gm_account_id, detail, created_at}]}.
func gm_logs(account_id: int, limit := 100) -> Dictionary:
	return await _call(HTTPClient.METHOD_GET, "/internal/game/gm-log?account_id=%d&limit=%d" % [account_id, limit], {})

## GM tra nhân vật không online trên tiến trình này (theo ID nhân vật hoặc đúng tên, cùng máy chủ) — bản đã lưu, chỉ để xem.
## Trả {ok, character: {id, account_id, name, level, sect_id, saved_ago_sec, online, xu, data} | null}.
func gm_character(q: String) -> Dictionary:
	return await _call(HTTPClient.METHOD_GET, "/internal/game/gm-character?server_id=%d&q=%s" % [server_id, q.uri_encode()], {})

## Danh sách nhân vật đã lưu của máy chủ (mới lưu trước, tối đa 200) cho bộ lọc Offline; q rỗng = tất cả.
## Trả {ok, characters: [{id, name, level, sect_id, saved_ago_sec, online}], total}.
func gm_characters(q: String) -> Dictionary:
	return await _call(HTTPClient.METHOD_GET, "/internal/game/gm-characters?server_id=%d&q=%s" % [server_id, q.uri_encode()], {})

func _call(method: HTTPClient.Method, path: String, body: Dictionary) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = 10.0
	add_child(http)
	var payload := "" if method == HTTPClient.METHOD_GET else JSON.stringify(body)
	var err := http.request(base_url + path, ["Content-Type: application/json", "X-Service-Key: " + service_key], method, payload)
	if err != OK:
		http.queue_free()
		return {"ok": false, "code": "account_unreachable", "message": "Máy chủ tài khoản không phản hồi"}
	var res: Array = await http.request_completed
	http.queue_free()
	if res[0] != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "code": "account_unreachable", "message": "Máy chủ tài khoản không phản hồi"}
	var data: Variant = JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())
	if not data is Dictionary:
		data = {}
	if int(res[1]) >= 200 and int(res[1]) < 300:
		data["ok"] = true
		return data
	return {"ok": false, "code": str(data.get("code", "error")), "message": str(data.get("message", "Lỗi máy chủ tài khoản"))}
