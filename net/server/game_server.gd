extends Node
class_name GameServer
## GAME SERVER (Godot headless) cho chế độ MAIN_MAP. Chạy:
##   godot --headless --path . res://net/server/game_server.tscn
## Cấu hình bằng biến môi trường (xem server/run_game_server.sh):
##   GAME_SERVICE_KEY  khóa gọi API nội bộ của server tài khoản (bắt buộc)
##   GAME_ACCOUNT_URL  địa chỉ server tài khoản           (mặc định http://127.0.0.1:8080)
##   GAME_SERVER_ID    mã máy chủ trong bảng game_servers  (mặc định 1)
##   GAME_ENET_PORT / GAME_WS_PORT                          (mặc định 7777 / 7778)
##   GAME_MAX_PLAYERS                                       (mặc định 2000)
##   GAME_MAP_DIR      thư mục map server chạy             (mặc định DEFAULT_MAP_DIR)
##   GAME_BATTLE=1     tiến trình CHIẾN TRƯỜNG TỐNG KIM (BattleServer) — chạy map chiến trường, cổng riêng; xem BattleServer
##   GAME_FIELD=1      tiến trình PHÒNG TRAIN CHUNG (FieldServer) — map luyện công / Địa Ngục của màn Vượt Ải, mỗi phòng 1 bản map riêng
##
## Nghe cùng lúc ENet (UDP — PC/mobile) và WebSocket (web). Mỗi kết nối: chờ C_HELLO (access token + mã nhân vật)
## -> hỏi server tài khoản -> vào map. Server mô phỏng 18 tick/giây, gửi vị trí 9 lần/giây theo lưới tầm nhìn (AOI).
##
## Di chuyển (B1): game tự chạy nhân vật rồi gửi vị trí; server KIỂM TRA (tốc độ tối đa theo "ngân sách quãng đường",
## ô vật cản, ra ngoài map) và kéo về vị trí hợp lệ nếu sai. Bước sau server sẽ tự tính cả chiêu thức / quái.

const DEFAULT_MAP_DIR := "res://world/maps/map_200"   ## map chính: Cổ Dương Động (198/208)
const HELLO_TIMEOUT := 10.0
## Quái mô phỏng mỗi chừng này tick (= NetProto.SNAPSHOT_EVERY: vị trí chỉ gửi đi theo nhịp này nên bước nhỏ hơn không ai thấy).
const MONSTER_TICK_EVERY := NetProto.SNAPSHOT_EVERY
## Tốc độ tối đa chấp nhận (px/giây): lao chiêu ~390, nhảy 216 — để dư cho trễ mạng.
const MAX_SPEED := 440.0
## Ngân sách quãng đường tích tối đa (giây) — bù gói đến dồn do mạng giật, không cho tích lâu để dịch chuyển xa.
const MOVE_BUDGET_CAP := 1.2
## Nút tốc chạy lớn nhất của bảng GM (ui/gm/gm_control_window.gd) — chỉ kết nối GM được nhân trần tốc độ lên chừng này.
const GM_SPEED_HEADROOM := 5.0
const MAX_PACKETS_PER_SEC := 80
## Sát thương báo lên: tối đa bao nhiêu ĐÒN mỗi giây (đếm theo số đòn gộp trong C_DAMAGE_BATCH, không theo gói), xa hơn khoảng
## này không tính. Skill nhiều nhịp gốc đánh bầy quái ra rất nhiều đòn: Tạo Hóa Thái Thanh 4.5 nhịp/giây × mỗi quái trong vùng
## 11×11 ô, Tam Giới Quy Thiền 3 đạn × 18 nhịp/giây — 30 như trước bỏ mất phần lớn sát thương.
const MAX_DAMAGE_PER_SEC := 400
const MAX_HIT_DISTANCE := 1200.0
## Lưu nhân vật lên server tài khoản tối đa mỗi chừng này giây (khi có thay đổi) + lúc thoát.
const SAVE_INTERVAL := 60.0
## Ủy thác: lưu nhịp (kể cả không đổi gì) để mốc uy_thac_seen trên DB không cũ quá UyThac.MIN_SECS — nhân vật còn online ở
## máy chủ khác (sảnh <-> map) không bị tính là đã rời game.
const UY_THAC_HEARTBEAT := 300.0
const MAX_PROFILE_PER_SEC := 2
## Đồ rơi: nằm trên đất chừng này giây; chủ (người hạ quái) được nhặt trước OWNER_SECONDS giây, sau đó ai cũng nhặt được.
const DROP_LIFETIME := 90.0
const DROP_OWNER_SECONDS := 30.0
const PICKUP_REACH := 200.0

enum ConnState { WAIT_HELLO, AUTH, IN_WORLD, CLOSING }
## Gói được phép từ kết nối SẢNH — mọi gói "trong map" khác (di chuyển, ra chiêu, sát thương, nhặt / vứt đồ, PK, cừu sát, xem trang bị
## người đứng gần, giao dịch / bày bán tại chỗ, chiến trường / đấu trường / phòng train chung...) bị bỏ qua.
const HUB_ALLOWED := [NetProto.C_PROFILE, NetProto.C_MARKET, NetProto.C_TRADE_REQ_ID, NetProto.C_TRADE_ANSWER, NetProto.C_TRADE_OP,
	NetProto.C_CHAT, NetProto.C_TEAM, NetProto.C_GUILD, NetProto.C_FRIEND, NetProto.C_SECURITY, NetProto.C_PING,
	NetProto.C_SHOP_BUY, NetProto.C_CRAFT, NetProto.C_DA_TAU, NetProto.C_PUBG, NetProto.C_LONXON, NetProto.C_UY_THAC,
	NetProto.C_REPAIR, NetProto.C_EVENT, NetProto.C_ITEM_OP, NetProto.C_AUCTION, NetProto.C_SONGJIN]

class Conn:
	var key := ""
	var peer: MultiplayerPeer
	var peer_id := 0
	var state := ConnState.WAIT_HELLO
	var since := 0.0
	var entity: ServerEntity
	var account_id := 0
	var username := ""
	var character_id := 0
	var known: Dictionary = {}          ## eid đang thấy (đã gửi gói xuất hiện)
	var known_drops: Dictionary = {}    ## drop_id đang thấy (đã gửi gói xuất hiện)
	var view_cell := Vector2i(1 << 30, 1 << 30)   ## ô AOI tâm lúc gửi trước
	var move_budget := 0.0              ## quãng đường (px) còn được phép đi
	var last_move_at := 0.0
	var packets := 0
	var packets_window := 0.0
	var packet_types: Dictionary = {}   ## loại gói -> số gói trong cửa sổ 1 giây hiện tại (để ghi log khi bị đá vì gửi dồn)
	var damage_msgs := 0
	var cast_msgs := 0
	var abrade_region := Vector2i(1 << 30, 1 << 30)   ## vùng bản đồ lúc trước — đổi vùng thì tụt độ bền giày / ngựa (ItemDurability)
	var last_view_equip := -100.0
	## Cừu sát (RelationServer): {other, state, until, launcher}; {} = không.
	var enmity: Dictionary = {}
	var pvp_msgs := 0
	var pvp_window := 0.0
	var last_pvp_from := 0
	var last_pvp_at := -100.0
	var cast_window := 0.0
	## Nhịp ra chiêu theo gốc (_cast_allowed): mốc được ra chiêu đánh tiếp, mốc hết hồi chiêu riêng từng skill (vltk id -> giây),
	## tốc độ đánh / xuất chiêu của nhân vật (attackspeed_v / castspeed_v, cập nhật cùng max_hit), số gói ra chiêu bị bác.
	var next_action_at := 0.0
	var skill_ready_at: Dictionary = {}
	var hide_reply_ready_at := 0.0   ## Huyền Băng Vô Tắc: lần tự ẩn thân (Dung Tuyết Vô Tung) sớm nhất tiếp theo
	var attack_speed := 0
	var cast_speed := 0
	var cast_rejects := 0
	var cast_reject_logged_at := -100.0
	var damage_window := 0.0
	var damage_budget := DamageBudget.new()   ## ngân sách sát thương lên quái, nạp theo nhịp ra chiêu
	var damage_cuts := 0
	var damage_cut_logged_at := -100.0
	var mstate_window := 0.0
	var mstate_msgs := 0
	## Bản dữ liệu nhân vật của SERVER (PlayerProfile.to_dict) — nguồn sự thật về cấp / kinh nghiệm khi online.
	var data: Dictionary = {}
	var profile: PlayerProfile
	var char_version := 0
	var dirty := false
	var last_save := 0.0
	var saving := false
	var save_queued := false
	## Bị đá vì đăng nhập nơi khác: phiên mới nhận dữ liệu + version; lần lưu đang chạy của phiên cũ chuyển version sang đây.
	var handoff: Conn
	## Đang trong trận Chiến Trường Sinh Tồn (room_id trận, PubgServer): hồ sơ là bản TẠM cấp 200 — không bao giờ lưu.
	var pubg_match := 0
	## Đang trong 1 host Lộn Xộn (room_id host, LonXonServer): hồ sơ là bản TẠM — không bao giờ lưu.
	var lonxon_host := 0
	## Kết nối đã đứt (đang dọn trong _drop): không gửi gì tới nữa (ENet báo lỗi peer null).
	var gone := false
	## Xã hội (SocialServer)
	var trade = null                    ## SocialServer.Trade đang tham gia
	var team = null                     ## SocialServer.Team đang ở
	var trade_open := false
	## uid -> true: món đã rời nhân vật này qua giao dịch thành công. Bản game gửi lên (C_PROFILE) còn món đó mà bản server không có
	## thì bỏ — kể cả chế độ tin máy (GAME_DEV_TRUST_CLIENT / GM), kẻo đồ "ma" trên máy được lưu thành đồ nhân đôi.
	var traded_away: Dictionary = {}
	## Kết nối SẢNH (Character Hub, NetProto.HELLO_HUB): nhân vật không đứng trên map (không vào lưới tầm nhìn, room_id -1 = không
	## "gần" ai), chỉ được gửi các gói trong HUB_ALLOWED — dùng cho Chợ, giao dịch theo ID, chat, tổ đội, bang, bạn bè từ Hub.
	var hub := false
	## Sưởi lửa Sơn Trang (C_ITEM_OP "campfire"): số giây còn được nhận EXP, nạp theo giờ server (_on_campfire).
	var campfire_budget := 0.0
	var campfire_at := -100.0
	var stall_open := false
	var stall_title := ""
	## C_PROFILE đến dồn (quá MAX_PROFILE_PER_SEC): giữ bản mới nhất, xử lý ở tick sau thay vì bỏ.
	var pending_profile: Dictionary = {}
	var pending_ack := 0
	## Chat
	var muted_until := 0.0              ## giây unix (web Admin cấm chat)
	var last_chat := -100.0
	var last_world_chat := -100.0
	var max_hit := 2000.0
	var max_speed := MAX_SPEED          ## px/giây được phép — theo tốc chạy thật của nhân vật (ProfileGuard.max_speed)
	var last_profile_at := -10.0
	## "Quà" server đã cho (nhặt đồ / tiền) mà game có thể chưa áp: [{seq, amount, item}] — gói C_PROFILE gửi trước khi
	## game nhận S_PICKED không được làm mất quà (server cộng lại phần game chưa xác nhận).
	var grant_seq := 0
	var grants: Array = []
	## Quà chờ từ web (đổi Xu -> Nguyên bảo): id đã cộng vào RAM (chống cộng 2 lần) / id chưa lưu (gửi kèm lần lưu tới).
	var seen_web_grants: Dictionary = {}
	var unsaved_web_grants: Array = []
	## Lần gửi bản chuẩn (S_PROFILE) gần nhất có seq này: bản game gửi lên với ack nhỏ hơn là bản CŨ (trước khi game nhận
	## bản chuẩn — VD vừa giao dịch xong) -> bỏ qua, không thì mất đồ / tiền vừa nhận.
	var min_ack := 0
	var is_gm := false
	## Đăng nhập từ thiết bị (IP) đã quen > 24 giờ (server tài khoản tính lúc join) — Đấu Giá giới hạn thiết bị mới.
	var trusted_device := true

var grid: MapGrid
var aoi := AoiGrid.new()
var account: AccountLink
var _enet := ENetMultiplayerPeer.new()
var _ws := WebSocketMultiplayerPeer.new()
var _conns: Dictionary = {}            ## key -> Conn
var _by_character: Dictionary = {}     ## character_id -> Conn (1 nhân vật chỉ online 1 nơi)
var _by_account: Dictionary = {}       ## account_id -> Conn (1 tài khoản chỉ online 1 nơi trên server)
var _saving_chars: Dictionary = {}     ## character_id -> số lần lưu đang chạy (vào lại ngay sau khi thoát phải chờ)
var _entities: Dictionary = {}         ## eid -> ServerEntity
var _monsters: Array[ServerMonster] = []
var _players_by_eid: Dictionary = {}   ## eid -> Conn
## Đồ rơi trên đất: drop_id -> {pos, owner, free_at, until, amount, item (Dictionary), room, base, cell}
var _drops: Dictionary = {}
var _drops_by_cell: Dictionary = {} ## cell (Vector2i) -> Dictionary(drop_id -> true)
var _next_drop := 1
var _next_eid := 1
var _tick := 0
var _acc := 0.0
var _now := 0.0
## Lần quét đồ hết hạn sử dụng gần nhất (_check_expired_items, mỗi EXPIRE_CHECK_SEC giây).
var _last_expire_check := 0.0
const EXPIRE_CHECK_SEC := 60.0
var max_players := 2000
var social: SocialServer
var chat: ChatServer
var guild: GuildServer
## Chợ Giao Thương — chỉ máy chủ thế giới (null ở tiến trình chiến trường).
var market: MarketServer
var auction: AuctionServer
## Phát mỗi khi 1 lần lưu nhân vật kết thúc (thành công hay lỗi) — flush_save chờ tín hiệu này.
signal char_saved(c: Conn)
var relation: RelationServer
var rps: RpsServer
## Bảng GM trong game (tìm người chơi theo ID nhân vật + thao tác lên hồ sơ server) — GmServer.
var gm: GmServer
## Chiến trường Tống Kim (chỉ tiến trình GAME_BATTLE=1), null = server thế giới thường.
var battle: BattleServer
## Đấu trường PK (GAME_ARENA=1, map 397): phòng 1 chọi 1 + người xem — ArenaServer.
var arena: ArenaServer
## Phòng train chung (GAME_FIELD=1): mỗi phòng 1 bản map luyện công / Địa Ngục + quái riêng, vào bằng ID 6 số — FieldServer.
var field: FieldServer
## Chiến Trường Sinh Tồn (chỉ server thế giới): đội chờ từ Hub + các trận PUBG — PubgServer.
var pubg: PubgServer
## Bot người chơi do server điều khiển (Lộn Xộn / PUBG) — BotManager.
var bots: BotManager
## Lộn Xộn (chỉ server thế giới): các host hỗn chiến tự do — LonXonServer.
var lonxon: LonXonServer
var map_dir := DEFAULT_MAP_DIR
## Hỏi server tài khoản trạng thái khoá / cấm chat của người đang online mỗi chừng này giây.
var STATUS_POLL_SECONDS := 30.0
var _status_polling := false
var _look_dirty: Array[ServerEntity] = []   ## thực thể đổi ngoại hình từ lượt gửi trước
## Số đo hiệu năng (in mỗi METRICS_SECONDS giây): thời gian xử lý tick, byte gửi đi, số gói.
const METRICS_SECONDS := 10.0
var _m_ticks := 0
var _m_tick_us := 0
var _m_sim_us := 0
var _m_snap_us := 0
var _m_tick_max_us := 0
var _m_bytes := 0
var _m_packets := 0
var _m_awake := 0
## Bán kính (ô AOI) vùng quái "thức" quanh mỗi người chơi — GAME_AWAKE_RADIUS, mặc định 1 (= vùng nhìn thấy 3x3).
var awake_radius := 1                  ## tổng số quái được mô phỏng (thức) qua các tick trong kỳ đo
var _m_at := 0.0
var _last_status_poll := 0.0
## Chế độ kiểm thử (GAME_TEST_MODE=1): mỗi quái chết luôn rớt thêm 1 túi tiền để bài test chắc chắn có đồ rơi. TẮT khi chạy thật.
var test_mode := false
## Server THỬ (GAME_TEST_MODE=1) không ai kết nối quá chừng này giây thì tự tắt (GAME_TEST_IDLE_EXIT, 0 = không tự tắt) — tránh
## bản thử quên tắt chạy ngầm mãi: battle server thử còn giữ chỗ chiến trường của máy chủ (server tài khoản chỉ nhận 1 chiến
## trường / máy chủ) -> người chơi bị đưa vào bản thử thay vì bản Docker / VPS.
var test_idle_exit := 0.0
var _idle_for := 0.0
## CHỈ KHI PHÁT TRIỂN (GAME_DEV_TRUST_CLIENT=1): nhận nguyên hồ sơ game gửi (cấp / đồ / tiền từ nút TEST) — xem ProfileGuard.merge.
var dev_trust_client := true
var damage_budget_enforced := true
## Dấu phiên bản gói (res://build_info.json do server/dev.sh ghi lúc build): {commit, dirty, built_at} — {} khi chạy thẳng từ mã nguồn.
var build_info: Dictionary = {}
## ---- Vận hành từ web Admin (nhịp tim tới server tài khoản — xem _heartbeat)
const HEARTBEAT_SECONDS := 5.0
## Hệ số kinh nghiệm hạ quái (Thông số game ở web Admin, kẹp 1..EXP_MULT_MAX). Hệ số rơi đồ / tiền nằm ở DropTable.set_rates.
var exp_mult := 1.0
const EXP_MULT_MAX := 10.0
var _hb_at := 0.0
var _hb_busy := false
var _started_unix := 0
var _last_tick_avg := 0.0
var _last_tick_max := 0.0
var _last_kbs := 0.0
var _ack_command := 0             ## mã lệnh admin gần nhất đã nhận (báo lại để server tài khoản xoá lệnh)
## Đang KHỞI ĐỘNG LẠI ÊM: không nhận người mới, đếm ngược báo người chơi, hết giờ thì lưu mọi nhân vật rồi thoát (Docker tự bật lại).
var draining := false
var _drain_until := 0.0
var _drain_message := ""
var _drain_next_notice := 0.0
var _shutting_down := false

func _ready() -> void:
	DaTauManager.server_mode = true
	Engine.max_fps = 120
	build_info = load_build_info()
	_started_unix = int(Time.get_unix_time_from_system())
	map_dir = _env("GAME_MAP_DIR", DEFAULT_MAP_DIR)
	grid = MapGrid.load_from(map_dir)
	if grid == null:
		get_tree().quit(1)
		return
	account = AccountLink.new()
	account.base_url = _env("GAME_ACCOUNT_URL", "http://127.0.0.1:8080").trim_suffix("/")
	account.service_key = _env("GAME_SERVICE_KEY", "")
	account.server_id = int(_env("GAME_SERVER_ID", "1"))
	max_players = int(_env("GAME_MAX_PLAYERS", "2000"))
	test_mode = _env("GAME_TEST_MODE", "0") == "1"
	if test_mode:
		push_warning("GAME_TEST_MODE=1: mỗi quái chết rớt thêm tiền (chỉ dùng khi kiểm thử)")
		test_idle_exit = float(_env("GAME_TEST_IDLE_EXIT", "600"))
	dev_trust_client = _env("GAME_DEV_TRUST_CLIENT", "0") == "1"   ## mặc định TẮT: thiếu biến = máy thật, mọi dữ liệu phải qua ProfileGuard
	damage_budget_enforced = _env("GAME_DAMAGE_BUDGET", "1") != "0"
	if dev_trust_client:
		push_warning("GAME_DEV_TRUST_CLIENT=1: nhận nguyên hồ sơ game gửi (chỉ dùng khi phát triển, KHÔNG bật trên máy chủ thật)")
	add_child(account)
	if account.service_key == "":
		push_error("Thiếu GAME_SERVICE_KEY — game server không xác thực được người chơi")
		get_tree().quit(1)
		return
	if _env("GAME_FIELD", "0") == "1":
		field = FieldServer.new(self)   ## map của tiến trình chỉ là "sảnh" chờ vào phòng: không sinh quái
	else:
		_spawn_monsters()
	bots = BotManager.new(self)
	social = SocialServer.new(self)
	chat = ChatServer.new(self)
	guild = GuildServer.new(self)
	relation = RelationServer.new(self)
	rps = RpsServer.new(self)
	gm = GmServer.new(self)
	if _env("GAME_BATTLE", "0") == "1":
		battle = BattleServer.new(self, map_dir)
		if not battle.is_ready():
			get_tree().quit(1)
			return
	if _env("GAME_ARENA", "0") == "1":
		arena = ArenaServer.new(self)
	guild.load_all()
	if battle == null and arena == null and field == null:
		market = MarketServer.new(self)
		market.load_all()
		auction = AuctionServer.new(self)
		auction.load_all()
		pubg = PubgServer.new(self)
		lonxon = LonXonServer.new(self)
	STATUS_POLL_SECONDS = float(_env("GAME_STATUS_POLL", "30"))
	awake_radius = clampi(int(_env("GAME_AWAKE_RADIUS", "1")), 1, 3)
	var enet_port := int(_env("GAME_ENET_PORT", "7777"))
	var ws_port := int(_env("GAME_WS_PORT", "7778"))
	if _enet.create_server(enet_port, mini(max_players, 4095), 2) != OK:
		push_error("Không mở được cổng ENet %d" % enet_port)
		get_tree().quit(1)
		return
	if _ws.create_server(ws_port) != OK:
		push_error("Không mở được cổng WebSocket %d" % ws_port)
		get_tree().quit(1)
		return
	for p: MultiplayerPeer in [_enet, _ws]:
		p.peer_connected.connect(_on_peer_connected.bind(p))
		p.peer_disconnected.connect(_on_peer_disconnected.bind(p))
	print("Game server %s: map %dx%d ô, %d quái, ENet :%d, WebSocket :%d, máy chủ %d, tài khoản %s" % [build_label(),
		grid.cols, grid.rows, _monsters.size(), enet_port, ws_port, account.server_id, account.base_url])

## Quái theo bãi trong map.json (role "monster" có dữ liệu mẫu) — luôn tồn tại trên server, không phụ thuộc người chơi.
func _spawn_monsters() -> void:
	for n in grid.data.get("npcs", []):
		if str(n.get("role", "")) != "monster":
			continue
		var m := ServerMonster.from_entry(n, _next_eid)
		if m == null:
			continue
		_next_eid += 1
		_monsters.append(m)
		_entities[m.eid] = m
		aoi.update(m)

static func load_build_info() -> Dictionary:
	var path := "res://build_info.json"
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}

## "bản a1b2c3d (có sửa) 2026-10-15T10:00:00Z" / "chạy từ mã nguồn".
func build_label() -> String:
	if build_info.is_empty():
		return "(chạy từ mã nguồn)"
	return "bản %s%s %s" % [build_info.get("commit", "?"), " (có sửa)" if build_info.get("dirty", false) else "", build_info.get("built_at", "")]

## Biến môi trường k; không có thì đọc file ở k_FILE (Docker Swarm secrets, /run/secrets/...).
func _env(k: String, def: String) -> String:
	var v := OS.get_environment(k)
	if v == "" and OS.get_environment(k + "_FILE") != "":
		v = FileAccess.get_file_as_string(OS.get_environment(k + "_FILE")).strip_edges()
	return v if v != "" else def

# ---------------------------------------------------------------- vòng lặp

func _process(delta: float) -> void:
	_now += delta
	if test_idle_exit > 0.0:
		_idle_for = _idle_for + delta if _conns.is_empty() else 0.0
		if _idle_for >= test_idle_exit:
			print("Server thử không ai kết nối %d giây — tự tắt (GAME_TEST_IDLE_EXIT)" % int(test_idle_exit))
			get_tree().quit(0)
			test_idle_exit = 0.0
	for p: MultiplayerPeer in [_enet, _ws]:
		p.poll()
		while p.get_available_packet_count() > 0:
			var from := p.get_packet_peer()
			var pkt := p.get_packet()
			var c: Conn = _conns.get(_key(p, from))
			if c:
				_on_packet(c, pkt)
	_acc += delta
	var step := 1.0 / NetProto.TICK_RATE
	while _acc >= step:
		var t0 := Time.get_ticks_usec()
		_acc -= step
		_tick += 1
		var ts := Time.get_ticks_usec()
		_simulate(step)
		_tick_hidden()
		_m_sim_us += Time.get_ticks_usec() - ts
		social.tick(step, _now)
		relation.tick(_now)
		rps.tick(_now)
		guild.tick(step)
		if market:
			market.tick(step)
		if auction:
			auction.tick(step)
		if battle:
			battle.tick(step)
		if arena:
			arena.tick(step)
		if field:
			field.tick(step)
		if pubg:
			pubg.tick(step)
		if lonxon:
			lonxon.tick(step)
		if bots:
			bots.tick(step)
		for c: Conn in _conns.values():
			if not c.pending_profile.is_empty() and c.trade == null and _now - c.last_profile_at >= 1.0 / MAX_PROFILE_PER_SEC:
				_apply_profile(c, c.pending_profile, c.pending_ack)
		if _tick % NetProto.TICK_RATE == 0:
			_save_due()
			_prune_drops()
			if _now - _last_status_poll >= STATUS_POLL_SECONDS:
				_last_status_poll = _now
				_poll_status()
		if _tick % NetProto.SNAPSHOT_EVERY == 0:
			var tn := Time.get_ticks_usec()
			_send_snapshots()
			_flush_casts()   ## sau vị trí: người mới vào tầm đã có gói xuất hiện + gói đòn trước khi nhận chiêu
			_m_snap_us += Time.get_ticks_usec() - tn
		var dt_us := Time.get_ticks_usec() - t0
		_m_ticks += 1
		_m_tick_us += dt_us
		_m_tick_max_us = maxi(_m_tick_max_us, dt_us)
	if _now - _m_at >= METRICS_SECONDS:
		_print_metrics()
	if _now - _hb_at >= HEARTBEAT_SECONDS:
		_hb_at = _now
		_heartbeat()
	if draining:
		_tick_drain()

func _print_metrics() -> void:
	var span := maxf(0.001, _now - _m_at)
	var online := _by_character.size()
	if online > 0 or _m_ticks > 0:
		var alive := 0
		for m in _monsters:
			if not m.hidden and not m.is_dead():
				alive += 1
		print("[đo] online %d | tick tb %.2f ms, max %.2f ms (ngân sách %.1f ms) (quái %.2f, gửi vị trí %.2f) | gửi %.1f KB/s (%.2f KB/s/người), %d gói/s | quái sống %d, thức %d" % [
			online, _m_tick_us / 1000.0 / maxi(1, _m_ticks), _m_tick_max_us / 1000.0, 1000.0 / NetProto.TICK_RATE,
			_m_sim_us / 1000.0 / maxi(1, _m_ticks), _m_snap_us / 1000.0 / maxi(1, _m_ticks),
			_m_bytes / 1024.0 / span, _m_bytes / 1024.0 / span / maxi(1, online), int(_m_packets / span), alive, _m_awake / maxi(1, _m_ticks)])
	_last_tick_avg = _m_tick_us / 1000.0 / maxi(1, _m_ticks)
	_last_tick_max = _m_tick_max_us / 1000.0
	_last_kbs = _m_bytes / 1024.0 / span
	_m_at = _now
	_m_ticks = 0
	_m_tick_us = 0
	_m_tick_max_us = 0
	_m_sim_us = 0
	_m_snap_us = 0
	_m_bytes = 0
	_m_packets = 0
	_m_awake = 0

func _simulate(_dt: float) -> void:
	if _now - _last_expire_check >= EXPIRE_CHECK_SEC:
		_last_expire_check = _now
		_check_expired_items()
	for c: Conn in _conns.values():
		if c.state == ConnState.WAIT_HELLO and _now - c.since > HELLO_TIMEOUT:
			_kick(c, "timeout", "Hết thời gian chờ vào game")
		elif c.state == ConnState.IN_WORLD and not c.hub and c.profile != null and not c.profile.active_states.is_empty():
			var had := c.profile.active_states.size()
			c.profile.tick_active_states(_dt)
			if c.profile.active_states.size() != had:
				c.data["active_states"] = c.profile.active_states.duplicate(true)
				c.dirty = true
	## Quái chỉ "thức" trong 3x3 ô quanh người chơi = đúng vùng người đó NHÌN THẤY. Quái xa hơn 1 ô (>= 1024 px) không ai thấy và cũng
	## không phát hiện được ai (tầm nhìn quái ~400) — cho ngủ để khỏi tốn CPU / băng thông đi tuần vô ích.
	var awake := {}
	for c: Conn in _conns.values():
		if c.entity != null and c.state == ConnState.IN_WORLD and not c.hub:
			var cell := c.entity.cell
			for dx in range(-awake_radius, awake_radius + 1):
				for dy in range(-awake_radius, awake_radius + 1):
					awake[cell + Vector2i(dx, dy)] = true
	for m in _monsters:
		if m.hidden:
			if _now >= m.dead_at + m.respawn_seconds:
				m.reset()
				_entities[m.eid] = m
				aoi.update(m)
			continue
		if m.is_dead():
			if _now >= m.dead_at + ServerMonster.CORPSE_SECONDS:
				m.hidden = true
				aoi.remove(m)
				_entities.erase(m.eid)
			continue
		## Quái chạy MONSTER_TICK_EVERY tick 1 lần (= nhịp gửi vị trí); >1 thì chia nhóm theo eid để mỗi tick gánh 1 phần.
		if awake.has(m.cell) and (m.eid + _tick) % MONSTER_TICK_EVERY == 0:
			_m_awake += 1
			m.tick(self, MONSTER_TICK_EVERY)

## Người chơi còn sống gần nhất trong tầm nhìn (đơn vị logic) của quái.
## exclude_side (chiến trường): quái của phe này -> chỉ nhắm người đã vào phe KIA. base = vùng ô AOI của phòng quái đang ở.
func nearest_player(feet: Vector2, vision_logic: float, exclude_side := "", base := Vector2i.ZERO) -> ServerEntity:
	var here := VltkMath.to_logic(feet)
	var best: ServerEntity = null
	var best_d := vision_logic
	var center := aoi.cell_of(feet, base)
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			for e: ServerEntity in aoi.player_bucket(center + Vector2i(dx, dy)).values():
				if (e.flags & (NetProto.FLAG_DEAD | NetProto.FLAG_HIDE)) != 0 or not e.has_moved:
					continue   ## người đang ẩn thân: quái không thấy (KNpcAI gốc bỏ m_HideState.nTime > 0)
				if exclude_side != "" and battle:
					var side := battle.side_of(_players_by_eid.get(e.eid))
					if side == "" or side == exclude_side:
						continue
				var d := here.distance_to(VltkMath.to_logic(e.pos))
				if d <= best_d:
					best_d = d
					best = e
	return best

## Quái bắt đầu ra chiêu: báo cho mọi người đang thấy quái (máy người bị nhắm chạy đòn thật).
## Dùng lưới AOI thay vì duyệt toàn bộ kết nối — O(ô) thay vì O(n người chơi).
func monster_attack(m: ServerMonster, slot: int, target: ServerEntity) -> void:
	if target is ServerBot and bots:
		bots.on_monster_attack(m, target)   ## bot không có máy: server tính đòn quái vào bot
	var b := NetProto.writer(NetProto.S_MATTACK)
	b.put_u32(m.eid)
	b.put_u8(slot)
	b.put_u32(target.eid)
	b.put_u8(m.dir)
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			for e: ServerEntity in aoi.bucket(m.cell + Vector2i(dx, dy)).values():
				var vc: Conn = _players_by_eid.get(e.eid)
				if vc and vc.state == ConnState.IN_WORLD and (vc.known.has(m.eid) or e == target):
					_send(vc, b)

# ---------------------------------------------------------------- kết nối

func _key(p: MultiplayerPeer, id: int) -> String:
	return ("e:" if p == _enet else "w:") + str(id)

func _on_peer_connected(id: int, p: MultiplayerPeer) -> void:
	if p == _enet:
		NetProto.tune_enet_peer(_enet.get_peer(id))
	var c := Conn.new()
	c.key = _key(p, id)
	c.peer = p
	c.peer_id = id
	c.since = _now
	_conns[c.key] = c

func _on_peer_disconnected(id: int, p: MultiplayerPeer) -> void:
	var c: Conn = _conns.get(_key(p, id))
	if c:
		_drop(c)

func _drop(c: Conn) -> void:
	c.gone = true
	if not c.pending_profile.is_empty():
		_apply_profile(c, c.pending_profile, c.pending_ack)
	if c.entity:
		social.on_leave(c)
		relation.on_leave(c)
		rps.on_leave(c)
		if battle:
			battle.on_leave(c)
		if arena:
			arena.on_leave(c)
		if field:
			field.on_leave(c)
		if market:
			market.on_leave(c)
		if auction:
			auction.on_leave(c)
		if pubg:
			pubg.on_leave(c)
		if lonxon:
			lonxon.on_leave(c)
	_conns.erase(c.key)
	if c.entity and c.character_id != 0:
		c.dirty = true   ## vị trí lúc thoát luôn phải lưu
	if c.dirty and c.character_id != 0:
		_save(c)   ## lưu lần cuối (chạy nền, không cần kết nối còn sống)
	elif c.save_queued == false and c.saving and c.character_id != 0:
		c.save_queued = c.dirty
	if c.character_id != 0 and _by_character.get(c.character_id) == c:
		_by_character.erase(c.character_id)
	if c.account_id != 0 and _by_account.get(c.account_id) == c:
		_by_account.erase(c.account_id)
	if c.entity:
		aoi.remove(c.entity)
		_entities.erase(c.entity.eid)
		_players_by_eid.erase(c.entity.eid)
		print("Rời map: %s (%s)" % [c.entity.name, c.username])

func _send(c: Conn, b: StreamPeerBuffer, channel := NetProto.CH_RELIABLE) -> void:
	if c.gone:
		return
	_m_bytes += b.data_array.size()
	_m_packets += 1
	var p := c.peer
	if p == null:
		return
	p.set_target_peer(c.peer_id)
	p.transfer_channel = channel
	p.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE if channel == NetProto.CH_RELIABLE \
		else MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED
	p.put_packet(b.data_array)

## Gửi lỗi rồi ngắt (chờ chút cho gói lỗi kịp đi).
func _kick(c: Conn, code: String, message: String) -> void:
	if c.state == ConnState.CLOSING:
		return
	print("Đá kết nối: %s (%s) — %s: %s" % [c.entity.name if c.entity else "-", c.username, code, message])
	var b := NetProto.writer(NetProto.S_ERROR)
	NetProto.put_str(b, code)
	NetProto.put_str(b, message)
	_send(c, b)
	if c.entity and c.state == ConnState.IN_WORLD:
		social.on_leave(c)   ## huỷ giao dịch, rời đội trước khi mất thực thể
		relation.on_leave(c)
		rps.on_leave(c)
		if field:
			field.on_leave(c)   ## chủ phòng bị đá -> đóng phòng
	c.state = ConnState.CLOSING
	if c.entity:
		aoi.remove(c.entity)
		_entities.erase(c.entity.eid)
		_players_by_eid.erase(c.entity.eid)
		c.entity = null
	var peer := c.peer
	var id := c.peer_id
	var key := c.key
	get_tree().create_timer(0.3).timeout.connect(func() -> void:
		if _conns.has(key):   ## còn kết nối (chưa tự ngắt) thì ngắt
			peer.disconnect_peer(id))

# ---------------------------------------------------------------- gói tin

func _on_packet(c: Conn, pkt: PackedByteArray) -> void:
	if pkt.is_empty() or c.state == ConnState.CLOSING:
		return
	## Chặn gửi dồn dập.
	if _now - c.packets_window > 1.0:
		c.packets_window = _now
		c.packets = 0
		c.packet_types.clear()
	c.packets += 1
	var type := pkt[0]
	c.packet_types[type] = int(c.packet_types.get(type, 0)) + 1
	if c.packets > MAX_PACKETS_PER_SEC:
		print("Gói/giây theo loại (loại: số): %s" % c.packet_types)
		_kick(c, "flood", "Gửi dữ liệu quá nhanh")
		return
	var b := NetProto.reader(pkt)
	b.get_u8()
	if c.hub and not HUB_ALLOWED.has(type):
		return
	if c.pubg_match != 0 and not PubgServer.MATCH_ALLOWED.has(type):
		return   ## trong trận PUBG: không giao dịch / chợ / bày bán / mua / chế tạo (đồ hồ sơ tạm không được lọt ra)
	if c.lonxon_host != 0 and not LonXonServer.MATCH_ALLOWED.has(type):
		return   ## trong host Lộn Xộn: như PUBG
	match type:
		NetProto.C_HELLO:
			if c.state == ConnState.WAIT_HELLO:
				_on_hello(c, b)
		NetProto.C_MOVE:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 12:
				_on_move(c, b)
		NetProto.C_CAST:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 14:
				_on_cast(c, b)
		NetProto.C_DAMAGE:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 9:
				_on_damage(c, b)
		NetProto.C_DAMAGE_BATCH:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 1:
				_on_damage_batch(c, b)
		NetProto.C_PROFILE:
			if c.state == ConnState.IN_WORLD:
				_on_profile(c, b)
		NetProto.C_TRADE_REQ:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 4:
				social.on_trade_request(c, b.get_u32())
		NetProto.C_TRADE_REQ_ID:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 4:
				social.on_trade_request_id(c, b.get_u32())
		NetProto.C_MARKET:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 2 and market:
				market.on_market(c, b)
		NetProto.C_AUCTION:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 2 and auction:
				auction.on_auction(c, b)
		NetProto.C_TRADE_ANSWER:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 5:
				var from := b.get_u32()
				social.on_trade_answer(c, from, b.get_u8() != 0)
		NetProto.C_TRADE_OP:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 1:
				social.on_trade_op(c, b)
		NetProto.C_STALL:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 1:
				social.on_stall(c, b)
		NetProto.C_SECURITY:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 5:
				social.on_security(c, b)
		NetProto.C_GUILD:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 3:
				guild.on_guild(c, b)
		NetProto.C_FRIEND:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 8:
				relation.on_friend(c, b)
		NetProto.C_ENMITY:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 4:
				relation.on_enmity(c, b.get_u32())
		NetProto.C_PVP_FROM:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 4:
				relation.on_pvp_from(c, b.get_u32())
		NetProto.C_PVP_HIT:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 8:
				var target := b.get_u32()
				var n := b.get_u32()
				if n <= PvpHit.MAX_BYTES and n <= b.get_available_bytes():
					var r := b.get_data(n)
					relation.on_pvp_hit(c, target, r[1])
		NetProto.C_RPS:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 2:
				var rd: Variant = JSON.parse_string(NetProto.get_str(b, 256))
				if rd is Dictionary:
					rps.on_rps(c, rd)
		NetProto.C_VIEW_EQUIP:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 4:
				relation.on_view_equip(c, b.get_u32())
		NetProto.C_CHAT:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 3:
				chat.on_chat(c, b)
		NetProto.C_TEAM:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 1:
				social.on_team(c, b)
		NetProto.C_PICKUP:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 4:
				_on_pickup(c, b.get_u32())
		NetProto.C_DISCARD:
			if c.state == ConnState.IN_WORLD:
				_on_discard(c, NetProto.get_str(b, 64))
		NetProto.C_LOOK:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 2 * NetProto.LOOK_RES_KEYS.size():
				_on_look(c, b)
		NetProto.C_REVIVE:
			if c.state == ConnState.IN_WORLD:
				_on_revive(c)
		NetProto.C_SHOP_BUY:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 3:
				var mid := NetProto.get_str(b, 32)
				var r := PotionShop.buy(c.profile, mid, b.get_u8() if b.get_available_bytes() >= 1 else 1)
				if r["ok"]:
					profile_changed(c)
					_save(c)
				notice(c, str(r["message"]))
		NetProto.C_CRAFT:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 3:
				if c.trade != null:
					notice(c, "Đang giao dịch, không thể chế tạo.")
					return
				if c.profile != null and c.profile.stall_open:
					notice(c, "Đang bày bán, không thể chế tạo.")
					return
				var a = JSON.parse_string(NetProto.get_str(b, 2048))
				if a is Dictionary:
					var r := Compound.run(c.profile, int(a.get("op", -1)), _str_list(a.get("uids", []), 6),
						_str_list(a.get("alt", []), Compound.MAX_ALT))
					if r["ok"]:
						profile_changed(c)
						_save(c)
					notice(c, str(r["message"]))
		NetProto.C_EVENT:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 3:
				_on_seasonal_event(c, NetProto.get_str(b, 4096))
		NetProto.C_SONGJIN:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 2:
				_on_songjin(c, NetProto.get_str(b, 256))
		NetProto.C_ITEM_OP:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 2:
				_on_item_op(c, NetProto.get_str(b, 256))
		NetProto.C_REPAIR:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 3:
				_on_repair(c, NetProto.get_str(b, 64), b.get_u8() if b.get_available_bytes() >= 1 else NetProto.REPAIR_NORMAL)
		NetProto.C_DA_TAU:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 2:
				_on_da_tau(c, NetProto.get_str(b, 4096))
		NetProto.C_MSTATE:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 10:
				_on_mstate(c, b)
		NetProto.C_MSTATE_BATCH:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 1:
				for i in b.get_u8():
					if b.get_available_bytes() < 10:
						break
					_on_mstate(c, b)
		NetProto.C_HP:
			## Máy người chơi báo % máu của mình: chỉ để VẼ (thanh máu tổ đội, thanh máu trên đầu người khác) — không dùng tính sát thương.
			if c.state == ConnState.IN_WORLD and c.entity and b.get_available_bytes() >= 1:
				c.entity.hp = mini(b.get_u8(), 100)
		NetProto.C_UY_THAC:
			if c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 2:
				_on_uy_thac(c, NetProto.get_str(b, 512))
		NetProto.C_BATTLE:
			if battle and c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 3:
				battle.on_battle(c, b)
		NetProto.C_ARENA:
			if arena and c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 3:
				arena.on_arena(c, b)
		NetProto.C_FIELD:
			if field and c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 3:
				field.on_field(c, b)
		NetProto.C_PUBG:
			if pubg and c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 3:
				pubg.on_pubg(c, b)
		NetProto.C_LONXON:
			if lonxon and c.state == ConnState.IN_WORLD and b.get_available_bytes() >= 3:
				lonxon.on_lonxon(c, b)
		NetProto.C_PING:
			if b.get_available_bytes() >= 4:
				var r := NetProto.writer(NetProto.S_PONG)
				r.put_u32(b.get_u32())
				r.put_u32(Time.get_ticks_msec())
				_send(c, r)

func _on_hello(c: Conn, b: StreamPeerBuffer) -> void:
	var version := b.get_u16()
	var token := NetProto.get_str(b, 2048)
	var character_id := b.get_u32() if b.get_available_bytes() >= 4 else 0
	var mode := b.get_u8() if b.get_available_bytes() >= 1 else NetProto.HELLO_WORLD
	if mode == NetProto.HELLO_HUB and (battle or arena or field):
		_kick(c, "bad_mode", "Máy chủ này không nhận kết nối từ sảnh")
		return
	c.hub = mode == NetProto.HELLO_HUB
	if version != NetProto.VERSION:
		_kick(c, "version", "Phiên bản game (giao thức v%d) không khớp máy chủ (v%d) — hãy cập nhật" % [version, NetProto.VERSION])
		return
	if _by_character.size() >= max_players:
		_kick(c, "full", "Máy chủ đã đầy, vui lòng thử lại sau")
		return
	if draining:
		_kick(c, "maintenance", "Máy chủ đang khởi động lại, vui lòng vào lại sau ít phút")
		return
	c.state = ConnState.AUTH
	## Nhân vật vừa thoát và đang lưu lần cuối: chờ lưu xong rồi mới nạp (không thì nạp bản cũ, lần lưu sau bị lệch version).
	var waited := 0.0
	while _saving_chars.has(character_id) and not _by_character.has(character_id) and waited < 8.0:
		await get_tree().create_timer(0.1).timeout
		waited += 0.1
	var r: Dictionary = await account.join(token, character_id)
	if not _conns.has(c.key) or c.state != ConnState.AUTH:
		return   ## đã ngắt trong lúc chờ
	if not r.ok:
		_kick(c, r.code, r.message)
		return
	var acc: Dictionary = r.account
	var ch: Dictionary = r.character
	var acc_id := int(acc.id)

	## Tài khoản đang online ở phiên khác -> đá phiên cũ ngay lập tức
	var old_acc: Conn = _by_account.get(acc_id)
	if old_acc and old_acc != c:
		old_acc.character_id = 0
		_kick(old_acc, "logged_in_elsewhere", "Tài khoản vừa đăng nhập ở thiết bị khác")

	## Nhân vật đang online ở nơi khác -> đá phiên cũ.
	var old: Conn = _by_character.get(character_id)
	var take_over: Conn = null
	if old and old != c and old.profile != null:
		take_over = old
		old.character_id = 0      ## phiên cũ không tự lưu nữa
		old.handoff = c
		_kick(old, "logged_in_elsewhere", "Nhân vật vừa đăng nhập ở nơi khác")
	elif old and old != c:
		_kick(old, "logged_in_elsewhere", "Nhân vật vừa đăng nhập ở nơi khác")
	c.account_id = acc_id
	_by_account[acc_id] = c
	c.muted_until = _unix_of(acc.get("muted_until"))
	c.username = str(acc.username)
	c.is_gm = bool(acc.get("is_gm", false))
	c.trusted_device = bool(acc.get("trusted_device", true))
	if not c.is_gm:
		var gm_list := _env("GM_ACCOUNTS", "").split(",")
		for gm_name in gm_list:
			var trimmed := gm_name.strip_edges()
			if trimmed != "" and trimmed.to_lower() == c.username.to_lower():
				c.is_gm = true
				break
	c.character_id = character_id
	_by_character[character_id] = c
	var data: Dictionary = ch.get("data", {}) if ch.get("data") is Dictionary else {}
	var new_character := int(data.get("server_seen", 0)) == 0
	if new_character:
		if dev_trust_client or c.is_gm:   ## GM hoặc phát triển: giữ cấp / đồ đã TEST ở Hub trước lần vào map đầu tiên
			data["server_seen"] = 1
		else:
			data = ProfileGuard.sanitize_new(data)
	c.profile = PlayerProfile.from_dict(data)
	if acc.has("xu"):
		c.profile.xu = int(acc.get("xu", c.profile.xu))
	## Nhân vật mới: quà tân thủ (cấp khởi đầu + đồ) do server sinh -> uid đồ là của server, qua được ProfileGuard.
	var starter_items := 0
	if new_character and not c.is_gm:
		starter_items = StarterKit.apply(c.profile)
		if StarterKit.give_sect_weapon(c.profile) != null:   ## đã chọn phái ở Hub trước lần vào map đầu
			starter_items += 1
	var admin_items := c.profile.apply_admin_grants()   ## đồ web Admin tặng: sinh thành món thật (lưu ngay ở lần lưu tới)
	var expired := c.profile.remove_expired_items()     ## đồ hết hạn sử dụng (ItemInstance.expire_at) trong lúc offline
	c.data = c.profile.to_dict()   ## gán uid cho đồ cũ chưa có — rồi gửi bản chuẩn này xuống game (S_PROFILE)
	c.dirty = true
	c.char_version = int(ch.get("version", 0))
	if take_over and (take_over.pubg_match != 0 or take_over.lonxon_host != 0):
		take_over = null   ## phiên cũ đang trong trận PUBG: dữ liệu RAM là hồ sơ TẠM — không chép sang (bản thật nằm ở DB)
	if take_over:   ## dữ liệu trong RAM của phiên cũ mới nhất (có thể chưa kịp lưu)
		c.data = take_over.data
		c.profile = take_over.profile
		c.char_version = take_over.char_version
		c.grant_seq = take_over.grant_seq
		c.seen_web_grants = take_over.seen_web_grants
		c.unsaved_web_grants = take_over.unsaved_web_grants
	var in_pubg := pubg != null and not c.hub and pubg.on_hello(c)   ## đã ghép trận PUBG: thay bằng hồ sơ tạm cấp 200
	var in_lonxon := lonxon != null and not c.hub and not in_pubg and lonxon.on_hello(c)   ## đã giữ chỗ Lộn Xộn: hồ sơ tạm cấp 50
	## Ủy thác: cộng EXP thời gian rời game theo giờ SERVER (hồ sơ thật, không phải hồ sơ tạm PUBG / Lộn Xộn).
	var uy_thac := {}
	if not take_over and not in_pubg and not in_lonxon:
		uy_thac = UyThac.settle(c.profile, int(Time.get_unix_time_from_system()))
		c.data = c.profile.to_dict()
	c.last_save = _now
	_last_status_poll = -INF   ## hỏi ngay quà chờ (nạp thẻ trên web) cho nhân vật vừa vào
	c.max_hit = ProfileGuard.max_hit(c.profile)
	c.max_speed = ProfileGuard.max_speed(c.profile)
	ProfileGuard.refresh_cast_speed(c)
	var e := ServerEntity.new()
	e.eid = _next_eid
	_next_eid += 1
	e.kind = NetProto.KIND_PLAYER
	e.name = str(ch.get("name", "?"))
	e.level = c.profile.level   ## (cột level của bảng nhân vật có thể cũ: quà tân thủ vừa nâng cấp ở trên, chưa lưu)
	e.camp = c.profile.get_current_camp()
	e.nation = Nation.Type.NONE   ## phe Tống / Kim chỉ có trong trận (refresh_camp)
	e.look = look_from_profile(c.data if in_pubg or in_lonxon else data)   ## PUBG / Lộn Xộn: tay trắng như hồ sơ tạm
	e.flags = NetProto.FLAG_RIDING if int(e.look.horse) >= 0 else 0
	if battle:   ## chiến trường: chưa có phe thì đứng tạm ở điểm xuất phát (vị trí đã lưu là vị trí ngoài thế giới)
		e.pos = grid.open_spawn_near(grid.default_center())
	elif arena:   ## đấu trường PK: chưa vào phòng thì đứng ở chỗ người xem (không ai thấy cho tới khi vào phòng)
		e.pos = arena.entry_pos()
	elif field:   ## phòng train chung: đứng ở sảnh (không thấy ai) tới khi tạo / vào phòng (C_FIELD)
		e.pos = field.entry_pos()
	else:
		e.pos = take_over.entity.pos if take_over and take_over.entity else saved_pos(data)
	c.entity = e
	if in_pubg:
		pubg.place(c)   ## vào phòng của trận + điểm thả của đội
	if in_lonxon:
		lonxon.place(c)   ## vào phòng của host + chỗ ngẫu nhiên trong khung
	_players_by_eid[e.eid] = c
	if c.hub:
		e.room_id = -1   ## sảnh: không vào lưới tầm nhìn, không "gần" ai (GameServer.near so room_id)
	else:
		_entities[e.eid] = e
		aoi.update(e)
	c.state = ConnState.IN_WORLD
	c.move_budget = c.max_speed * MOVE_BUDGET_CAP
	c.last_move_at = _now
	var w := NetProto.writer(NetProto.S_WELCOME)
	w.put_u32(e.eid)
	w.put_float(e.pos.x)
	w.put_float(e.pos.y)
	NetProto.put_str(w, e.name)
	w.put_u32(int(Time.get_unix_time_from_system()))   ## giờ Unix server: WorldClock (ngày / đêm, mùa) mọi máy cùng giờ
	_send(c, w)
	guild.on_join(c)
	if market:
		market.on_join(c)
	if auction:
		auction.on_join(c)
	send_profile(c)
	_send_event_times(c)
	_send_world_env(c)
	if admin_items > 0 and not take_over:
		notice(c, "Nhận %d vật phẩm từ Quản trị viên (xem hành trang)." % admin_items)
	if starter_items > 0 and not take_over:
		notice(c, "Nhận quà tân thủ: %d vật phẩm (xem hành trang)." % starter_items)
	if not uy_thac.is_empty():
		notice(c, UyThac.format_notice(uy_thac))
	if not expired.is_empty():
		notice(c, "Vật phẩm hết hạn sử dụng đã bị thu hồi: %s" % ", ".join(expired))
	if (admin_items > 0 or starter_items > 0 or not uy_thac.is_empty() or not expired.is_empty()) and not take_over:
		_save(c)
	if battle:
		battle.on_join_world(c)
	if in_pubg:
		pubg.on_entered(c)
	if in_lonxon:
		lonxon.on_entered(c)
	print("%s: %s (%s) eid %d — online %d" % ["Vào sảnh" if c.hub else "Vào map", e.name, c.username, e.eid, _by_character.size()])

## Chỗ đứng lúc thoát (khoá "pos" do _save ghi). Chưa có / ra ngoài map / kẹt trong vùng kín -> điểm xuất phát thông thoáng;
## rơi vào vật cản (map đổi) -> ô trống gần đó.
func saved_pos(data: Dictionary) -> Vector2:
	var v = data.get("pos")
	if v is Array and v.size() == 2:
		var p := Vector2(float(v[0]), float(v[1]))
		if grid.in_bounds(p):
			var at := p if not grid.is_blocked(p) else grid.free_near(p)
			if grid.is_open_area(at):
				return at   ## (kẹt trong vùng kín giữa vật cản — VD khối đá giữa map — thì về chỗ thông thoáng)
	return grid.open_spawn_near(grid.default_center())

## Hào quang trong ngoại hình (máy đồng đội dựa vào đây để nhận buff hào quang): chỉ nhận hào quang của PHÁI nhân vật, cấp không
## vượt cấp đã học + dư cho cộng cấp kỹ năng từ trang bị (server chưa tính) — sai thì coi như không bật.
const AURA_LEVEL_SLACK := 10

func _set_look_aura(c: Conn, look: Dictionary, vltk_id: int, level: int) -> void:
	var skill: SkillDefinition = ProfileGuard.skill_by_vltk_id(c.profile, vltk_id) if c.profile else null
	if skill == null or not skill.is_aura or level <= 0:
		look["aura_skill"] = 0
		look["aura_level"] = 0
		return
	look["aura_skill"] = vltk_id
	look["aura_level"] = mini(level, c.profile.get_skill_level(skill.id) + AURA_LEVEL_SLACK)

## Ngoại hình từ dữ liệu nhân vật (PlayerProfile.to_dict) — cùng cách Player.refresh_appearance().
static func look_from_profile(data: Dictionary) -> Dictionary:
	var profile := PlayerProfile.from_dict(data)
	var gender_key := "female" if profile.gender == PlayerProfile.Gender.FEMALE else "male"
	var look := Equipment.get_appearance(profile.equipment, gender_key, profile.riding, profile.show_mask)
	var final_gender: String = str(look.get("gender", gender_key))
	look["gender"] = 1 if final_gender == "female" else 0
	look["mask_particular"] = int(look.get("mask_particular", -1))
	var state_id := 0
	look["aura_skill"] = 0
	look["aura_level"] = 0
	if profile.active_aura_id != "":
		var sect := SectRegistry.get_by_id(profile.sect_id)
		if sect:
			for skill in sect.skills:
				if skill.id == profile.active_aura_id:
					look["aura_skill"] = skill.vltk_skill_id
					look["aura_level"] = profile.get_skill_level(skill.id)
					break
	## aura_state = lớp hào quang KHÁC (GM gán); hào quang skill máy người xem tự suy từ aura_skill -> 2 lớp chồng nhau.
	state_id = maxi(profile.gm_aura_state, 0)
	look["aura_state"] = state_id
	return look

func _on_move(c: Conn, b: StreamPeerBuffer) -> void:
	var p := Vector2(b.get_float(), b.get_float())
	var dir := b.get_u8() & 7
	var action := clampi(b.get_u8(), 0, NetProto.ACTIONS.size() - 1)
	var z := b.get_u8()
	var flags := (b.get_u8() & NetProto.CLIENT_FLAGS) | (c.entity.flags & ~NetProto.CLIENT_FLAGS)
	## Giờ lấy mẫu (giờ server theo đồng hồ đã đồng bộ của game) — chặn trong [nhận - 300ms, nhận] để không giả được.
	var recv_ms := Time.get_ticks_msec()
	var sample_ms := recv_ms
	if b.get_available_bytes() >= 4:
		var t := b.get_u32()
		var lag := (recv_ms - t) & 0xFFFFFFFF   ## u32 quay vòng
		if lag >= 0x80000000:
			lag = 0   ## dấu giờ ở "tương lai" (đồng hồ game lệch) -> coi như vừa lấy
		sample_ms = recv_ms - mini(lag, 300)
	var e := c.entity
	var grid := grid_of(e)
	## GM tăng tốc chạy ở bảng GM (GmManager.speed_mult, server không được báo) -> nới trần riêng cho GM, không thì bị kéo về liên tục.
	var speed_cap := c.max_speed * (GM_SPEED_HEADROOM if c.is_gm else 1.0)
	c.move_budget = minf(c.move_budget + (_now - c.last_move_at) * speed_cap, speed_cap * MOVE_BUDGET_CAP)
	c.last_move_at = _now
	var dist := e.pos.distance_to(p)
	var jumping := (flags & NetProto.FLAG_JUMPING) != 0
	var bad := not is_finite(p.x) or not is_finite(p.y) or not grid.in_bounds(p) or dist > c.move_budget + 16.0
	if not bad and grid.is_blocked(p) and not (jumping and grid.is_jumpable(p)) and not grid.is_blocked(e.pos):
		bad = true
	if not bad and battle and not battle.allows_pos(c, p):
		bad = true   ## chưa khai chiến / mới hồi sinh: không được rời doanh trại
	if bad:
		var r := NetProto.writer(NetProto.S_CORRECT)
		r.put_float(e.pos.x)
		r.put_float(e.pos.y)
		_send(c, r)
		return
	c.move_budget -= dist
	if (flags & NetProto.FLAG_DEAD) != 0 and (e.flags & NetProto.FLAG_DEAD) == 0:
		if battle:
			battle.on_died(c)
		if arena:
			arena.on_died(c)
		if c.pubg_match != 0:
			pubg.on_died(c)   ## PUBG: bị loại (không tính trị PK)
		elif c.lonxon_host != 0:
			lonxon.on_died(c, _recent_pvp_killer(c))   ## Lộn Xộn: rớt hết đồ + Lệnh Bài, chờ hồi sinh (không tính trị PK)
		else:
			relation.on_died(c)
			## KNpc::DeathPunish gốc: chết ngoài thế giới (không phải chiến trường / đấu trường) -> đồ phòng thủ tụt + % theo trị PK.
			if battle == null and arena == null:
				_apply_abrade(c, ItemDurability.Kind.DEFEND)
	## Bày bán = ngồi yên tại chỗ: rời chỗ / lên ngựa / nhảy / chết thì tự dọn quầy, còn lại người khác luôn thấy đang ngồi.
	if c.stall_open:
		if dist > 1.0 or (flags & (NetProto.FLAG_RIDING | NetProto.FLAG_JUMPING | NetProto.FLAG_DEAD)) != 0:
			social.close_stall(c)   ## game tự báo "Đã đứng dậy" (Player._tick_stall)
			flags = (flags & NetProto.CLIENT_FLAGS) | (c.entity.flags & ~NetProto.CLIENT_FLAGS)
		else:
			action = NetProto.action_index("sit")
			flags |= NetProto.FLAG_SITTING
	if dist > 2.0:
		e.has_moved = true
	var region := ItemDurability.region_of(p)
	if region != c.abrade_region:
		var first := c.abrade_region == Vector2i(1 << 30, 1 << 30)
		c.abrade_region = region
		if not first:
			_apply_abrade(c, ItemDurability.Kind.MOVE)   ## đổi vùng bản đồ (PlayerChangeRegion gốc): giày / ngựa tụt độ bền
	if p != e.pos or dir != e.dir or action != e.action or z != e.z or flags != e.flags:
		e.pos_ms = sample_ms
		e.pos = p
		e.dir = dir
		e.action = action
		e.z = z
		var old_pk := (e.flags & NetProto.FLAG_PK) != 0
		var new_pk := (flags & NetProto.FLAG_PK) != 0
		e.flags = flags
		e.touch()
		aoi.update(e)
		if old_pk != new_pk:
			refresh_camp(c)
		if battle:
			battle.on_moved(c, p)   ## ô cổng doanh trại chiến trường

## Chết rồi bấm "Về thành dưỡng sức": về điểm xuất phát của map. Chỉ nhận khi đang chết (cờ FLAG_DEAD) -> không dùng để dịch chuyển tự do.
func _on_revive(c: Conn) -> void:
	var e := c.entity
	if (e.flags & NetProto.FLAG_DEAD) == 0:
		return
	if pubg and pubg.on_revive(c):   ## PUBG: đã bị loại, không hồi sinh
		return
	if lonxon and lonxon.on_revive(c):   ## Lộn Xộn: đủ 5 giây mới hồi sinh, chỗ ngẫu nhiên trong khung
		return
	e.flags &= ~NetProto.FLAG_DEAD
	if battle and battle.on_revive(c):   ## chiến trường: về hậu doanh phe mình
		return
	if arena and arena.on_revive(c):     ## đấu trường PK: đứng lại chỗ của mình trong phòng
		return
	if field and field.on_revive(c):     ## phòng train chung: về điểm xuất phát của map phòng
		return
	e.pos = grid.open_spawn_near(grid.default_center())
	e.touch()
	aoi.update(e)
	c.move_budget = c.max_speed * MOVE_BUDGET_CAP
	c.last_move_at = _now
	var r := NetProto.writer(NetProto.S_CORRECT)
	r.put_float(e.pos.x)
	r.put_float(e.pos.y)
	_send(c, r)

## Sát thương người chơi gây cho quái (tính ở máy người đánh bằng pipeline chiêu hiện có). Server kiểm tra: quái còn sống,
## đủ gần, không vượt trần sát thương của chính nhân vật (ProfileGuard.max_hit), không gửi dồn dập.
## Người chơi ra chiêu: chuyển cho người đang thấy họ để VẼ lại (sát thương vẫn đi đường C_DAMAGE riêng).
const MAX_CASTS_PER_SEC := 12

func _on_cast(c: Conn, b: StreamPeerBuffer) -> void:
	if _now - c.cast_window > 1.0:
		c.cast_window = _now
		c.cast_msgs = 0
	c.cast_msgs += 1
	if c.cast_msgs > MAX_CASTS_PER_SEC or (c.entity.flags & NetProto.FLAG_DEAD) != 0:
		return
	var skill_id := b.get_u16()
	var level := clampi(b.get_u8(), 1, 63)
	var cast_flags := b.get_u8() & NetProto.CAST_SUPPORT
	if not _cast_allowed(c, skill_id, level, cast_flags != 0):
		return
	_hide_on_cast(c, skill_id, level)
	var target_eid := b.get_u32()
	var aim := NetProto.get_state_pos(b)
	if aim.distance_to(c.entity.pos) > NetProto.AOI_CELL * 1.5:
		aim = c.entity.pos
	## Byte cuối (máy mới): thời gian chờ bắn đạn 1/100 giây — chỉ để máy người xem vẽ đạn đúng lúc, không ảnh hưởng đòn.
	var fire_cs := mini(b.get_u8(), NetProto.CAST_FIRE_DELAY_MAX_CS) if b.get_available_bytes() >= 1 else 0
	broadcast_cast(c.entity, skill_id, level, cast_flags, target_eid, aim, fire_cs, _read_cast_pvp(c, b, cast_flags))
	if bots:
		bots.on_cast_seen(c.entity, skill_id, target_eid, aim)   ## bot ở gần thấy để né
	_apply_abrade(c, ItemDurability.Kind.ATTACK)   ## KNpc::DoSkill gốc: mỗi lần ra chiêu vũ khí có thể tụt độ bền

## ĐỘ BỀN (ItemDurability) — server trừ trên hồ sơ của nó rồi báo máy người chơi (S_ITEM_DUR + câu báo; món hỏng bị tháo -> S_PROFILE).
## Hồ sơ tạm của trận PUBG / host Lộn Xộn không tụt (không bao giờ được lưu).
func _apply_abrade(c: Conn, kind: int) -> void:
	if c.profile == null or c.hub or c.pubg_match != 0 or c.lonxon_host != 0:
		return
	var changes := ItemDurability.abrade(c.profile, kind)
	if changes.is_empty():
		return
	var out := NetProto.writer(NetProto.S_ITEM_DUR)
	out.put_u8(mini(changes.size(), 255))
	var broke := false
	for ch in changes:
		var item: ItemInstance = ch["item"]
		NetProto.put_str(out, item.ensure_uid())
		out.put_16(int(ch["new"]))
		broke = broke or bool(ch["broke"])
	_send(c, out)
	for ch in changes:
		var msg := ItemDurability.change_message(ch)
		if msg != "":
			notice(c, msg)
	if broke:
		profile_changed(c)   ## món hỏng đã về hành trang: gửi hồ sơ chuẩn + dựng lại trần sát thương / ngoại hình
		_save(c)
	else:
		c.data = c.profile.to_dict()
		c.dirty = true

## Thợ rèn: sửa 1 món (uid) hoặc sửa hết (uid ""), hoặc sửa món đã hỏng hẳn (50 vạn lượng / xu) — tính trên hồ sơ server.
func _on_repair(c: Conn, uid: String, mode: int) -> void:
	if c.profile == null or c.pubg_match != 0 or c.lonxon_host != 0:
		return
	if c.trade != null:
		notice(c, "Đang giao dịch, không thể sửa trang bị.")
		return
	var r: Dictionary
	if uid == "" and mode == NetProto.REPAIR_NORMAL:
		r = ItemDurability.repair_all(c.profile)
	else:
		var item := ItemDurability.find_by_uid(c.profile, uid)
		if mode == NetProto.REPAIR_NORMAL:
			r = ItemDurability.repair(c.profile, item)
		else:
			r = ItemDurability.repair_broken(c.profile, item, mode == NetProto.REPAIR_BROKEN_XU)
	if r["ok"]:
		profile_changed(c)
		_save(c)
	notice(c, str(r["message"]))

## ẨN THÂN (HideSkill): server quyết — cờ FLAG_HIDE trên thực thể. Có cờ thì quái / bot không chọn làm mục tiêu, máy người
## khác không vẽ (chính chủ vẽ mờ). Gỡ khi hết giờ, khi chết, hoặc khi ra chiêu khác (KNpc::DoSkill gốc: `m_HideState.nTime = 0`).
var _hidden: Dictionary = {}   ## eid -> giờ (_now) hết ẩn

func _hide_on_cast(c: Conn, skill_id: int, level: int) -> void:
	var secs := _hide_seconds(c, skill_id, level)
	if secs > 0.0:
		set_hidden(c.entity, secs)
		return
	var skill: SkillDefinition = ProfileGuard.skill_by_vltk_id(c.profile, skill_id) if c.profile else null
	if skill != null and skill.is_aura:
		return   ## bật / tắt hào quang không phải thi triển võ công
	set_hidden(c.entity, 0.0)

## Thời gian ẩn (giây) mà chiêu `skill_id` cho nhân vật của `c` — 0 nếu không phải chiêu ẩn thân / không hợp lệ.
func _hide_seconds(c: Conn, skill_id: int, level: int) -> float:
	if c.profile == null:
		return 0.0
	if skill_id == HideSkill.DUNG_TUYET_VO_TUNG:
		## Chỉ có khi đã học Huyền Băng Vô Tắc, và không nhanh hơn giãn cách tự thi triển gốc (chống báo ẩn thân liên tục).
		var sect := SectRegistry.get_by_id(c.profile.sect_id)
		var hb: SkillDefinition = null
		if sect:
			for s: SkillDefinition in sect.skills:
				if s.id == HideSkill.HUYEN_BANG_VO_TAC_ID:
					hb = s
					break
		var learned := c.profile.get_skill_level(HideSkill.HUYEN_BANG_VO_TAC_ID) if hb else 0
		if learned <= 0 or _now + CAST_SLACK < c.hide_reply_ready_at:
			return 0.0
		var lv := clampi(level, 1, 20)
		c.hide_reply_ready_at = _now + float(HideSkill.auto_reply(hb, lv)["wait"]) * CAST_RATE_TOLERANCE
		return HideSkill.dung_tuyet_seconds(lv)
	var skill: SkillDefinition = ProfileGuard.skill_by_vltk_id(c.profile, skill_id)
	return minf(HideSkill.seconds_of(skill, level), HideSkill.MAX_SECONDS)

## Đặt / gỡ ẩn thân (`seconds` <= 0 = gỡ). Bot server cũng dùng được.
func set_hidden(e: ServerEntity, seconds: float) -> void:
	if e == null:
		return
	if seconds > 0.0:
		_hidden[e.eid] = _now + seconds
		if (e.flags & NetProto.FLAG_HIDE) == 0:
			e.flags |= NetProto.FLAG_HIDE
			e.touch()
		return
	_hidden.erase(e.eid)
	if (e.flags & NetProto.FLAG_HIDE) != 0:
		e.flags &= ~NetProto.FLAG_HIDE
		e.touch()

func _tick_hidden() -> void:
	if _hidden.is_empty():
		return
	for eid: int in _hidden.keys():
		var e := entity_of(eid)
		if e == null:
			_hidden.erase(eid)
		elif _now >= float(_hidden[eid]) or (e.flags & NetProto.FLAG_DEAD) != 0:
			set_hidden(e, 0.0)

## Gói đòn PvP kèm C_CAST (u32 n + n byte PvpHit): giải, cắt theo trần sát thương của người đánh, đóng lại. Rỗng nếu
## không kèm / hỏng / chiêu hỗ trợ.
func _read_cast_pvp(c: Conn, b: StreamPeerBuffer, cast_flags: int) -> PackedByteArray:
	if b.get_available_bytes() < 4:
		return PackedByteArray()
	var n := b.get_u32()
	if n == 0 or n > PvpHit.MAX_BYTES or n > b.get_available_bytes() or (cast_flags & NetProto.CAST_SUPPORT) != 0:
		return PackedByteArray()
	var hit := PvpHit.decode(b.get_data(n)[1])
	if hit.is_empty():
		return PackedByteArray()
	PvpHit.sanitize(hit, c.max_hit)
	var mods: Dictionary = hit["mods"]
	mods.erase("victim_side")
	return var_to_bytes(hit)

## Chiêu của thực thể `e` (người chơi / bot) cho người quanh đó. Không gửi ngay: ghi 1 lần vào khối của ô AOI, cuối nhịp
## _flush_casts ghép 9 khối cho mỗi người — hàng trăm người đánh cùng lúc vẫn chỉ 1 gói / người / nhịp (như _send_snapshots).
## `pvp` (gói đòn của người chơi): gửi riêng qua S_CAST_TPL khi đổi; máy người bị đánh tự quyết có áp không (người ra chiêu
## có phải đối thủ PK của mình) và báo lại bằng C_PVP_FROM.
const MAX_TPLS_PER_ENTITY := 24
var _cast_blobs: Dictionary = {}   ## ô -> StreamPeerBuffer các chiêu trong nhịp này
var _cast_counts: Dictionary = {}  ## ô -> số chiêu

func broadcast_cast(e: ServerEntity, skill_id: int, level: int, cast_flags: int, target_eid: int, aim: Vector2, fire_cs := 0,
		pvp := PackedByteArray()) -> void:
	var tpl := _cast_tpl(e, skill_id, pvp) if not pvp.is_empty() else 0
	var buf: StreamPeerBuffer = _cast_blobs.get(e.cell)
	if buf == null:
		buf = StreamPeerBuffer.new()
		_cast_blobs[e.cell] = buf
		_cast_counts[e.cell] = 0
	buf.put_u32(e.eid)
	buf.put_u16(skill_id)
	buf.put_u8(level)
	buf.put_u8(cast_flags)
	buf.put_u32(target_eid)
	NetProto.put_state_pos(buf, aim)
	buf.put_u8(fire_cs)
	buf.put_u8(tpl)
	_cast_counts[e.cell] += 1

## Số hiệu gói đòn của chiêu; đổi nội dung (chỉ số / cấp / bùa) thì cấp số mới và gửi cho người đang thấy `e`.
func _cast_tpl(e: ServerEntity, skill_id: int, pvp: PackedByteArray) -> int:
	var cur: Array = e.cast_tpls.get(skill_id, [])
	if not cur.is_empty() and cur[1] == pvp:
		return cur[0]
	if cur.is_empty() and e.cast_tpls.size() >= MAX_TPLS_PER_ENTITY:
		e.cast_tpls.erase(e.cast_tpls.keys()[0])
	e.next_tpl = e.next_tpl % 255 + 1
	e.cast_tpls[skill_id] = [e.next_tpl, pvp]
	var pkt := _tpl_packet(e, e.next_tpl, pvp)
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			for v: ServerEntity in aoi.bucket(e.cell + Vector2i(dx, dy)).values():
				var vc: Conn = _players_by_eid.get(v.eid)
				if vc and vc.entity != e and vc.known.has(e.eid):
					_send(vc, pkt)
	return e.next_tpl

func _tpl_packet(e: ServerEntity, tpl: int, pvp: PackedByteArray) -> StreamPeerBuffer:
	var out := NetProto.writer(NetProto.S_CAST_TPL)
	out.put_u32(e.eid)
	out.put_u8(tpl)
	out.put_u32(pvp.size())
	out.put_data(pvp)
	return out

func _flush_casts() -> void:
	if _cast_blobs.is_empty():
		return
	for c: Conn in _conns.values():
		if c.state != ConnState.IN_WORLD or c.entity == null or c.hub:
			continue
		var center := c.entity.cell
		var out := NetProto.writer(NetProto.S_CASTS)
		out.put_u16(0)
		var n := 0
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				var buf: StreamPeerBuffer = _cast_blobs.get(center + Vector2i(dx, dy))
				if buf != null:
					out.put_data(buf.data_array)
					n += _cast_counts[center + Vector2i(dx, dy)]
		if n > 0:
			out.seek(1)
			out.put_u16(mini(n, 65535))
			_send(c, out)
	_cast_blobs.clear()
	_cast_counts.clear()

## NHỊP RA CHIÊU như VLTK gốc (SectSkillController): chiêu đánh phải chờ hết động tác chiêu trước (18 frame ngoại công / 20 frame
## nội công theo tốc độ đánh), skill có hồi chiêu riêng (TimePerCast / skill_mintimepercast_v) phải chờ hết hồi. Gói đến sớm bị
## bác -> người xung quanh không thấy chiêu. Chừa CAST_SLACK giây cho trễ mạng / gói dồn và chỉ đòi CAST_RATE_TOLERANCE nhịp
## (buff tạm tăng tốc đánh server chưa biết). Mốc sau tính từ mốc trước nên gói dồn không làm tăng nhịp trung bình.
## Sát thương lên quái (C_DAMAGE / C_DAMAGE_BATCH) không gắn với chiêu nào (độc, phản đòn, hào quang cũng gửi) nên không bác theo
## từng chiêu mà trừ vào ngân sách nạp theo nhịp ra chiêu (DamageBudget).
const CAST_SLACK := 0.25
const CAST_RATE_TOLERANCE := 0.8
const CAST_REJECT_LOG_SECONDS := 30.0

func _cast_allowed(c: Conn, skill_id: int, level: int, support: bool) -> bool:
	var skill: SkillDefinition = ProfileGuard.skill_by_vltk_id(c.profile, skill_id) if c.profile else null
	var cooldown := skill.get_cooldown_at_level(level) if skill else 0.0
	var ok := true
	if cooldown > 0.0 and _now + CAST_SLACK < float(c.skill_ready_at.get(skill_id, 0.0)):
		ok = false
	## Buff / bùa / hào quang chạy nền ở game (không khoá động tác) -> chỉ xét hồi chiêu riêng.
	if not support and _now + CAST_SLACK < c.next_action_at:
		ok = false
	if not ok:
		c.cast_rejects += 1
		if _now - c.cast_reject_logged_at >= CAST_REJECT_LOG_SECONDS:
			c.cast_reject_logged_at = _now
			push_warning("Nhân vật %d ra chiêu nhanh hơn nhịp gốc (skill %d) — đã bác %d gói" % [c.character_id, skill_id, c.cast_rejects])
		return false
	if cooldown > 0.0:
		c.skill_ready_at[skill_id] = _now + cooldown * CAST_RATE_TOLERANCE
	if not support:
		var physical := skill.is_physical() if skill else true   ## skill lạ: dùng nhịp ngắn nhất (18 frame)
		var action := SectSkillController.action_seconds_at_speed(physical, c.attack_speed if physical else c.cast_speed)
		c.next_action_at = maxf(c.next_action_at, _now) + action * CAST_RATE_TOLERANCE
		c.damage_budget.on_cast()
	return true

## Bùa người chơi vừa áp lên quái (C_MSTATE): server chỉ nhớ để báo hình cho người khác đang thấy quái (không tính thuộc tính).
const MAX_MSTATE_PER_SEC := 200   ## số MỤC bùa/giây (C_MSTATE_BATCH gom nhiều mục / gói): bùa cả vùng trúng hàng chục quái / lần
const MAX_MSTATE_SECONDS := 60.0
const MAX_FREEZE_SECONDS := 15.0
const MAX_STUN_SECONDS := 10.0     ## choáng dài nhất server nhận   ## Băng sát dài nhất server nhận (skill + băng sát đồ + coldenhance thực tế < 10 giây)

func _on_mstate(c: Conn, b: StreamPeerBuffer) -> void:
	var m_eid := b.get_u32()
	var sid := b.get_u32()
	var sec := clampf(float(b.get_u16()) / 10.0, 0.1, MAX_MSTATE_SECONDS)
	if _now - c.mstate_window > 1.0:
		c.mstate_window = _now
		c.mstate_msgs = 0
	c.mstate_msgs += 1
	if c.mstate_msgs > MAX_MSTATE_PER_SEC or sid <= 0 or sid >= 1000000:
		return
	var m := _entities.get(m_eid) as ServerMonster
	if m == null or m.is_dead() or (c.entity.flags & NetProto.FLAG_DEAD) != 0 or not near(m, c.entity, MAX_HIT_DISTANCE):
		return
	if sid == NetProto.MSTATE_FREEZE:
		## Băng sát: đang chậm thì không làm mới (ReceiveDamage gốc: `if (m_FreezeState.nTime <= 0)`); trần thời gian chống
		## máy gian báo chậm mãi.
		if m.is_frozen(_now):
			return
		sec = minf(sec, MAX_FREEZE_SECONDS)
	elif sid == NetProto.MSTATE_STUN:
		## Choáng: đang choáng thì không làm mới (ReceiveDamage gốc `if (m_StunState.nTime <= 0)`).
		if m.is_stunned(_now):
			return
		sec = minf(sec, MAX_STUN_SECONDS)
	m.vis_states[sid] = maxf(float(m.vis_states.get(sid, 0.0)), _now + sec)
	var pkt := _mstate_packet(m, sid)
	if pkt == null:
		return
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			for e: ServerEntity in aoi.bucket(m.cell + Vector2i(dx, dy)).values():
				var vc: Conn = _players_by_eid.get(e.eid)
				if vc and vc != c and vc.state == ConnState.IN_WORLD and vc.known.has(m.eid):
					_send(vc, pkt)

## Gói S_MSTATE của quái: `only_sid` > 0 = chỉ 1 bùa vừa áp, 0 = mọi bùa còn hạn (gửi người mới thấy quái). null nếu không có gì.
func _mstate_packet(m: ServerMonster, only_sid := 0) -> StreamPeerBuffer:
	var list := []
	for sid: int in m.vis_states.keys():
		var left := float(m.vis_states[sid]) - _now
		if left <= 0.0:
			m.vis_states.erase(sid)
		elif only_sid == 0 or sid == only_sid:
			list.append([sid, left])
	if list.is_empty():
		return null
	var b := NetProto.writer(NetProto.S_MSTATE)
	b.put_u32(m.eid)
	b.put_u8(mini(list.size(), 255))
	for i in mini(list.size(), 255):
		b.put_u32(int(list[i][0]))
		b.put_u16(clampi(int(ceil(float(list[i][1]) * 10.0)), 1, 600))
	return b

func _on_damage(c: Conn, b: StreamPeerBuffer) -> void:
	var m_eid := b.get_u32()
	var amount := float(b.get_u32())
	_apply_client_damage(c, m_eid, amount, b.get_u8())

## C_DAMAGE_BATCH: nhiều quái trong 1 gói, mỗi mục đã gộp nhiều đòn (NetClient._flush_damage).
func _on_damage_batch(c: Conn, b: StreamPeerBuffer) -> void:
	var n := b.get_u8()
	for i in n:
		if b.get_available_bytes() < 9:
			return
		var m_eid := b.get_u32()
		var amount := float(b.get_u32())
		_apply_client_damage(c, m_eid, amount, b.get_u8())

## 1 mục sát thương người chơi báo lên: `flags` bit0 = khựng, bit1..7 = số đòn gộp (0 = 1 đòn, gói C_DAMAGE cũ).
## Chống gian: mỗi đòn tối đa c.max_hit (nhịp rút độc — cờ DAMAGE_POISON — được x POISON_HIT_MULT), tổng số đòn mỗi giây tối
## đa MAX_DAMAGE_PER_SEC, và tổng sát thương theo ngân sách DamageBudget (GM / chế độ dev không bị).
func _apply_client_damage(c: Conn, m_eid: int, amount: float, flags: int) -> void:
	var staggers := (flags & 1) != 0
	var hits := clampi(flags >> NetProto.DAMAGE_HITS_SHIFT, 1, NetProto.DAMAGE_MAX_HITS)
	if _now - c.damage_window > 1.0:
		c.damage_window = _now
		c.damage_msgs = 0
	var allowed := mini(hits, MAX_DAMAGE_PER_SEC - c.damage_msgs)
	if allowed <= 0:
		return
	c.damage_msgs += allowed
	if allowed < hits:
		amount = amount * allowed / hits
	var m := _entities.get(m_eid) as ServerMonster
	if m == null or m.is_dead() or (c.entity.flags & NetProto.FLAG_DEAD) != 0:
		return
	if not near(m, c.entity, MAX_HIT_DISTANCE):   ## (khác phòng train chung = không đánh được dù cùng toạ độ)
		return
	if m.battle_side != "" and (battle == null or not battle.can_hit_monster(c, m)):
		return   ## Nguyên Soái: chỉ người phe kia đánh được
	var per_hit := c.max_hit
	if (flags & NetProto.DAMAGE_POISON) != 0:   ## cờ do máy người chơi đặt -> vẫn phải có trần
		per_hit *= DamageBudget.POISON_HIT_MULT
	amount = minf(amount, per_hit * allowed)
	amount = _limit_damage(c, m_eid, amount)
	if amount <= 0.0:
		return
	## Khi quái bị khựng: ép trạng thái "hurt" ngay vào entity để S_STATE tiếp theo broadcast cho mọi người thấy
	if staggers and not m.is_dead():
		var hurt_action := NetProto.monster_action_index("hurt")
		if m.hp > 0 and m.action != hurt_action:
			m.action = hurt_action
			m.touch()
	if m.receive_damage(c.entity.eid, amount, staggers):
		_on_monster_killed(m)

## Cắt `amount` theo ngân sách sát thương. GAME_DAMAGE_BUDGET=0: chỉ ghi log, không cắt (dùng khi nghi cắt nhầm người chơi thật).
func _limit_damage(c: Conn, m_eid: int, amount: float) -> float:
	if c.is_gm or dev_trust_client or c.max_hit <= 0.0:
		return amount
	var want := amount / c.max_hit
	var got := c.damage_budget.take(m_eid, want, _now)
	if got >= want - 0.001:
		return amount
	c.damage_cuts += 1
	if _now - c.damage_cut_logged_at >= CAST_REJECT_LOG_SECONDS:
		c.damage_cut_logged_at = _now
		push_warning("Nhân vật %d báo sát thương vượt ngân sách — đã %s %d lần" % [c.character_id,
				"cắt" if damage_budget_enforced else "ghi nhận (không cắt)", c.damage_cuts])
	return got * c.max_hit if damage_budget_enforced else amount

## Quái chết: thưởng cho người đánh (kinh nghiệm theo phần sát thương; rớt đồ cho người hạ đòn cuối), hẹn giờ ẩn xác + hồi sinh.
func _on_monster_killed(m: ServerMonster) -> void:
	m.dead_at = _now
	var total := 0.0
	for v in m.contributors.values():
		total += float(v)
	## Kinh nghiệm: đội của người hạ đòn cuối chia theo luật tổ đội; người góp sức ngoài đội nhận theo phần sát thương.
	var killer_conn: Conn = _players_by_eid.get(m.last_hitter)
	if battle and m.battle_side != "":
		battle.on_monster_killed(m, killer_conn)
	var team_got: Dictionary = {}
	if killer_conn:
		team_got = social.team_exp(killer_conn, m.pos, MonsterData.stat_at_level(m.data, "exp", m.level), m.level)
	for c: Conn in team_got:
		_give_exp(c, _with_exp_enhance(c, int(team_got[c])))
	for eid in m.contributors:
		var c: Conn = _players_by_eid.get(eid)
		if c == null:
			continue
		var share := clampi(roundi(float(m.contributors[eid]) / maxf(total, 1.0) * 100.0), 0, 100)
		var b := NetProto.writer(NetProto.S_KILL)
		b.put_u32(m.eid)
		b.put_u16(m.monster_id)
		b.put_u16(m.level)
		b.put_u8(m.series)
		b.put_u8(1 if m.blue_boss else 0)
		b.put_float(m.pos.x)
		b.put_float(m.pos.y)
		b.put_u8(share | (0x80 if eid == m.last_hitter else 0))
		_send(c, b)
		if not team_got.has(c):
			_grant_exp(c, m, share)
	## Rớt đồ: server tung xúc xắc theo bảng gốc, đồ thuộc người hạ đòn cuối (DROP_OWNER_SECONDS giây đầu).
	## Đồ Hoàng Kim / thuốc / ngựa CHỈ rơi trong PUBG và Lộn Xộn (bảng riêng, kể cả boss trong trận);
	## mọi map / chế độ khác dùng bảng gốc DropTable.
	var killer: Conn = _players_by_eid.get(m.last_hitter)
	var killer_luck := killer.profile.get_lucky_v() if (killer and killer.profile) else 0
	var rolls: Array
	if pubg and pubg.has_room(m.room_id):   ## quái trong trận PUBG
		rolls = PubgServer.roll_drops()
	elif lonxon and lonxon.has_room(m.room_id):   ## quái trong host Lộn Xộn: theo cấp người hạ + người hạ +5 cấp
		rolls = lonxon.roll_drops(killer)
		lonxon.on_monster_killed(killer)
	elif m.is_boss or bool(m.data.get("is_boss", false)):
		var bt := str(m.data.get("boss_type", "gold"))
		if bt == "small_gold":
			rolls = DropTable.roll_small_gold_boss(m.level, m.series)
		elif bt == "killer":
			rolls = DropTable.roll_killer_boss(m.level, m.series)
		else:
			rolls = DropTable.roll_gold_boss(m.level, m.series)
	elif m.hell_stars > 0:   ## quái phòng Địa Ngục
		rolls = DropTable.roll_hell(m.level, m.series, m.hell_stars, m.blue_boss)
	else:
		rolls = DropTable.roll_blue_boss(m.level, m.series, killer_luck) if m.blue_boss else DropTable.roll(m.level, m.series, killer_luck)
	## Sự kiện năm đang diễn ra: mọi quái (trừ PUBG / Lộn Xộn) rơi Hộp sự kiện — CHỈ online, offline không rơi.
	if not (pubg and pubg.has_room(m.room_id)) and not (lonxon and lonxon.has_room(m.room_id)):
		rolls = rolls + SeasonalEvents.roll_monster_drops()
	var placed: Array = []
	for i in rolls.size():
		var off := Vector2(randf_range(-22, 22), randf_range(-8, 8)) * (1.0 if rolls.size() > 1 else 0.4)
		var d: Dictionary = rolls[i]
		placed.append(_add_drop(m.pos + off, m.last_hitter, int(d.get("amount", 0)) if str(d.type) == "money" else 0,
			(d.item as ItemInstance).to_dict() if str(d.type) == "item" else {}, m))
	if test_mode and killer and killer.entity:   ## kiểm thử: luôn có 1 túi tiền + 1 món đồ ngay dưới chân người hạ quái
		placed.append(_add_drop(killer.entity.pos, m.last_hitter, 7, {}, m))
		placed.append(_add_drop(killer.entity.pos, m.last_hitter, 0, ItemGenerator.random_equipment(maxi(1, m.level)).to_dict(), m))
	_broadcast_drops(m.pos, placed, m.cell_base)

## Kinh nghiệm do server cộng vào bản nhân vật của server rồi báo game (S_PROGRESS).
func _grant_exp(c: Conn, m: ServerMonster, share: int) -> void:
	if c.profile == null or c.pubg_match != 0 or c.lonxon_host != 0:   ## PUBG / Lộn Xộn: cấp do luật trận, không nhận kinh nghiệm
		return
	_give_exp(c, _with_exp_enhance(c, ProfileGuard.exp_for_kill(c.profile.level, m.data, m.level, share)))

## Cộng % kinh nghiệm của đồ đang mặc + thuốc — gốc áp trong KPlayer::AddSelfExp nên đi một mình hay chia tổ đội đều được cộng.
func _with_exp_enhance(c: Conn, got: int) -> int:
	if c.profile == null or got <= 0:
		return got
	var exp_p := c.profile.get_exp_enhance_p()
	if exp_p > 0:
		got = int(round(got * (1.0 + float(exp_p) / 100.0)))
	return got

## kill = EXP hạ quái: nhân hệ số exp_mult của web Admin.
func _give_exp(c: Conn, got: int, kill := true) -> void:
	if got <= 0 or c.profile == null or c.pubg_match != 0 or c.lonxon_host != 0 or c.profile.level >= PlayerProfile.MAX_LEVEL:
		return
	if kill:
		got = int(got * exp_mult)
	var before := c.profile.level
	c.profile.add_exp(got)
	c.data["level"] = c.profile.level
	c.data["exp"] = c.profile.current_exp
	c.data["skill_points"] = c.profile.skill_points
	c.data["potential_points"] = c.profile.potential_points
	c.data["max_stamina"] = c.profile.max_stamina
	c.data["stamina"] = c.profile.stamina
	c.dirty = true
	if c.profile.level != before and c.entity:
		c.entity.level = c.profile.level
		c.entity.touch()
		c.max_hit = ProfileGuard.max_hit(c.profile)
		c.max_speed = ProfileGuard.max_speed(c.profile)
		ProfileGuard.refresh_cast_speed(c)
		refresh_camp(c)
	var b := NetProto.writer(NetProto.S_PROGRESS)
	b.put_u32(got)
	b.put_u16(c.profile.level)
	b.put_64(c.profile.current_exp)
	_send(c, b)

## Game gửi bản nhân vật mới (đổi trang bị, cộng điểm, túi đồ...): gộp theo luật ProfileGuard.
func _on_profile(c: Conn, b: StreamPeerBuffer) -> void:
	var ack := b.get_u32() if b.get_available_bytes() >= 4 else 0
	var client := NetProto.get_json(b)
	if client.is_empty():
		return
	## Đang giao dịch: đồ đang nằm trong phòng giao dịch ở server -> bỏ qua bản game gửi (xong giao dịch server gửi bản chuẩn).
	if c.trade != null or ack < c.min_ack:
		return
	if _now - c.last_profile_at < 1.0 / MAX_PROFILE_PER_SEC:
		c.pending_profile = client
		c.pending_ack = ack
		return
	_apply_profile(c, client, ack)

func _apply_profile(c: Conn, client: Dictionary, ack: int) -> void:
	c.last_profile_at = _now
	c.pending_profile = {}
	## Quà game chưa xác nhận (seq > ack): cộng lại vào bản gộp.
	var pending: Array = []
	var pending_gold := 0
	for g in c.grants:
		if int(g.seq) > ack:
			pending.append(g)
			pending_gold += int(g.amount)
	c.grants = pending
	if not c.traded_away.is_empty():
		client = ProfileGuard.strip_items(client, c.traded_away, ProfileGuard.items_by_uid(c.data))
	var trust := dev_trust_client or c.is_gm
	var merged := ProfileGuard.merge(c.data, client, pending_gold, trust)
	var money_from_server: bool = merged.get("_money_from_server", false)
	merged.erase("_money_from_server")
	var locked_reverted: bool = merged.get("_locked_reverted", false)
	merged.erase("_locked_reverted")
	var p := PlayerProfile.from_dict(merged)
	## Vừa gia nhập phái (server nhận ở ProfileGuard._guard_sect): phát vũ khí tân thủ đúng loại phái rồi gửi bản chuẩn xuống game.
	var weapon: ItemInstance = null
	if str(c.data.get("sect_id", "")) == "" and p.has_sect():
		weapon = StarterKit.give_sect_weapon(p)
		if weapon != null:
			merged = p.to_dict()
	if not pending.is_empty():
		var have := ProfileGuard.items_by_uid(merged)
		for g in pending:
			if int(g.amount) > 0:
				if not money_from_server:   ## tiền server đã gồm khoản này
					p.gold += int(g.amount)
			elif not have.has(str(g.item.get("uid", ""))):
				p.add_item(ItemInstance.from_dict(g.item))
		merged = p.to_dict()
	c.data = merged
	c.profile = p
	c.max_hit = ProfileGuard.max_hit(c.profile)
	c.max_speed = ProfileGuard.max_speed(c.profile)
	ProfileGuard.refresh_cast_speed(c)
	c.dirty = true
	if c.entity:
		var new_look := look_from_profile(c.data)
		if new_look != c.entity.look:
			c.entity.look = new_look
			c.entity.look_dirty = true
			if not _look_dirty.has(c.entity):
				_look_dirty.append(c.entity)
	refresh_camp(c)
	if locked_reverted:
		send_profile(c)
		notice(c, SecurityLock.MSG_STORAGE_LOCKED)
	if weapon != null:
		send_profile(c)
		notice(c, "Môn phái tặng vũ khí tân thủ: %s (xem hành trang)." % weapon.get_base().get("name", "?"))

## Đồ hết hạn sử dụng (ItemInstance.expire_at) của người đang online: xoá trên bản chuẩn của server, gửi bản mới xuống + báo.
## Bỏ qua hồ sơ TẠM của trận PUBG / Lộn Xộn (không phải bản thật).
func _check_expired_items() -> void:
	var t := int(Time.get_unix_time_from_system())
	for c: Conn in _conns.values():
		if c.state != ConnState.IN_WORLD or c.profile == null or c.pubg_match != 0 or c.lonxon_host != 0:
			continue
		var gone := c.profile.remove_expired_items(t)
		if gone.is_empty():
			continue
		c.data = c.profile.to_dict()
		c.dirty = true
		send_profile(c)
		notice(c, "Vật phẩm hết hạn sử dụng đã bị thu hồi: %s" % ", ".join(gone))

## Gửi bản nhân vật chuẩn của server xuống game.
func send_profile(c: Conn) -> void:
	c.grants.clear()   ## game sẽ chép nguyên bản này -> mọi quà đã nằm trong đó
	c.grant_seq += 1
	c.min_ack = c.grant_seq
	var b := NetProto.writer(NetProto.S_PROFILE)
	b.put_u32(c.grant_seq)
	NetProto.put_json(b, c.data)
	_send(c, b)
	if c.entity and c.profile and not c.profile.guild.is_empty():
		guild.send_guild(c)   ## bản bang có cờ "của mình" (S_PROFILE chép bản chung)

func notice(c: Conn, text: String) -> void:
	var b := NetProto.writer(NetProto.S_NOTICE)
	NetProto.put_str(b, text)
	_send(c, b)

## Ủy thác: mua / dùng Bạch Câu Hoàn trên hồ sơ chuẩn của server rồi gửi S_PROFILE + lưu DB.
func _on_uy_thac(c: Conn, raw: String) -> void:
	if c.profile == null or c.pubg_match != 0 or c.lonxon_host != 0:
		return   ## hồ sơ tạm PUBG / Lộn Xộn: không đụng
	if c.trade != null or c.profile.stall_open:
		notice(c, "Đang giao dịch / bày bán, không thể dùng.")
		return
	if not c.pending_profile.is_empty():
		_apply_profile(c, c.pending_profile, c.pending_ack)
	var a = JSON.parse_string(raw)
	if not (a is Dictionary):
		return
	var r := {}
	match str(a.get("op", "")):
		"buy":
			r = UyThac.buy(c.profile, str(a.get("mid", "")), int(a.get("n", 1)))
		"use":
			r = UyThac.use(c.profile, str(a.get("uid", "")))
		_:
			return
	if r.get("ok", false):
		profile_changed(c)
		_save(c)
	notice(c, str(r.get("message", "")))

## Dã Tẩu: trao thưởng nhiệm vụ / mốc tích lũy trên hồ sơ chuẩn của server rồi gửi S_PROFILE + lưu DB.
func _on_da_tau(c: Conn, raw: String) -> void:
	if c.profile == null:
		return
	if not c.pending_profile.is_empty():
		_apply_profile(c, c.pending_profile, c.pending_ack)
	var a = JSON.parse_string(raw)
	if not (a is Dictionary):
		return
	var d := a as Dictionary
	var op := str(d.get("op", ""))
	match op:
		"claim_option":
			var idx := int(d.get("idx", -1))
			if not DaTauManager.check_quest_complete(c.profile):
				notice(c, "Nhiệm vụ Dã Tẩu chưa hoàn thành.")
				return
			DaTauManager.validate_pending_options(c.profile)
			var res := DaTauManager.claim_reward_option(c.profile, idx)
			if str(res.get("error", "")) == "inventory_full":
				notice(c, "⚠️ Hành trang không đủ chỗ trống! Hãy dọn bớt ô trống rồi chọn thưởng lại.")
				return
			if res.get("ok", false):
				profile_changed(c)
				_save(c)
				notice(c, DaTauManager.format_reward_option_notice(res))
			else:
				notice(c, "Không thể nhận phần thưởng Dã Tẩu.")
		"claim_milestone":
			var idx := int(d.get("idx", -1))
			var res := DaTauManager.claim_milestone(c.profile, idx)
			if str(res.get("error", "")) == "inventory_full":
				notice(c, "⚠️ Hành trang không đủ chỗ trống! Hãy dọn bớt ô trống rồi bấm Nhận Thưởng lại.")
				return
			if res.get("ok", false):
				profile_changed(c)
				_save(c)
				notice(c, DaTauManager.format_milestone_notice(res))
			else:
				notice(c, "Không thể nhận thưởng mốc Dã Tẩu.")

# ---------------------------------------------------------------- đồ rơi

## `where` = thực thể ở chỗ rơi (quái / người vứt) — đồ thuộc phòng train chung của nó.
func _add_drop(pos: Vector2, owner_eid: int, amount: int, item: Dictionary, where: ServerEntity) -> int:
	var id := _next_drop
	_next_drop += 1
	var cell: Vector2i = aoi.cell_of(pos, where.cell_base)
	_drops[id] = {"pos": pos, "owner": owner_eid, "free_at": _now + DROP_OWNER_SECONDS, "until": _now + DROP_LIFETIME,
		"amount": amount, "item": item, "room": where.room_id, "base": where.cell_base, "cell": cell}
	if not _drops_by_cell.has(cell):
		_drops_by_cell[cell] = {}
	_drops_by_cell[cell][id] = true
	return id

## Gửi danh sách đồ rơi cụ thể cho 1 kết nối (dùng khi bước vào ô AOI có đồ rơi từ trước).
func _send_drops_to_conn(c: Conn, ids: Array) -> void:
	if ids.is_empty():
		return
	var valid: Array = []
	for id in ids:
		var d: Dictionary = _drops.get(id, {})
		if not d.is_empty():
			valid.append(id)
	if valid.is_empty():
		return
	var b := NetProto.writer(NetProto.S_DROPS)
	b.put_u16(valid.size())
	for id in valid:
		var d: Dictionary = _drops[id]
		b.put_u32(id)
		b.put_float(d.pos.x)
		b.put_float(d.pos.y)
		b.put_u32(int(d.owner))
		if int(d.amount) > 0:
			b.put_u8(0)
			b.put_u32(int(d.amount))
		else:
			b.put_u8(1)
			NetProto.put_str(b, JSON.stringify(d.item))
	_send(c, b)

## Báo đồ rơi cho mọi người đang ở gần (3x3 ô AOI quanh chỗ rơi, trong vùng ô `base` của phòng).
func _broadcast_drops(at: Vector2, ids: Array, base := Vector2i.ZERO) -> void:
	if ids.is_empty():
		return
	var valid: Array = []
	for id in ids:
		var d: Dictionary = _drops.get(id, {})
		if not d.is_empty():
			valid.append(id)
	if valid.is_empty():
		return
	var b := NetProto.writer(NetProto.S_DROPS)
	b.put_u16(valid.size())
	for id in valid:
		var d: Dictionary = _drops[id]
		b.put_u32(id)
		b.put_float(d.pos.x)
		b.put_float(d.pos.y)
		b.put_u32(int(d.owner))
		if int(d.amount) > 0:
			b.put_u8(0)
			b.put_u32(int(d.amount))
		else:
			b.put_u8(1)
			NetProto.put_str(b, JSON.stringify(d.item))
	for e in aoi.around(at, base):
		var c: Conn = _players_by_eid.get(e.eid)
		if c:
			for id in valid:
				c.known_drops[id] = true
			_send(c, b)

## Rải `list` ([{item: dict, ...trường thêm của đồ rơi (lifetime = giây nằm đất)}]) quanh `where` thành đồ rơi không chủ (ai cũng
## nhặt ngay) rồi báo người ở gần. Dùng cho Lộn Xộn (chết rớt hết đồ + Lệnh Bài).
func scatter_drops(where: ServerEntity, list: Array, radius: float) -> Array:
	var ids: Array = []
	var n := list.size()
	for i in n:
		var entry: Dictionary = list[i]
		var ang := TAU * float(i) / maxf(1.0, float(n)) + randf_range(-0.2, 0.2)
		var r := radius * (0.35 + 0.65 * randf()) if n > 1 else 0.0
		var p := where.pos + Vector2(cos(ang), sin(ang) * 0.5) * r
		var id := _add_drop(p, 0, int(entry.get("amount", 0)), entry.get("item", {}), where)
		var d: Dictionary = _drops[id]
		for k in entry:
			if k == "lifetime":
				d.until = _now + float(entry[k])
			elif k != "item":
				d[k] = entry[k]
		ids.append(id)
	_broadcast_drops(where.pos, ids, where.cell_base)
	return ids

## Tên người vừa đánh `c` (trong KILL_CREDIT_SECONDS giây) — "" nếu không có.
func _recent_pvp_killer(c: Conn) -> String:
	if c.last_pvp_from == 0 or _now - c.last_pvp_at > RelationServer.KILL_CREDIT_SECONDS:
		return ""
	var k: Conn = conn_of_eid(c.last_pvp_from)
	return k.entity.name if k and k.entity else ""

func _drop_gone(id: int) -> void:
	var d: Dictionary = _drops.get(id, {})
	_drops.erase(id)
	if d.is_empty():
		return
	var cell: Vector2i = d.get("cell", Vector2i(1 << 30, 1 << 30))
	if _drops_by_cell.has(cell):
		_drops_by_cell[cell].erase(id)
		if _drops_by_cell[cell].is_empty():
			_drops_by_cell.erase(cell)
	var b := NetProto.writer(NetProto.S_DROP_GONE)
	b.put_u32(id)
	for c: Conn in _conns.values():
		if c.known_drops.has(id):
			c.known_drops.erase(id)
			_send(c, b)

func _prune_drops() -> void:
	for id in _drops.keys():
		if _now > float(_drops[id].until):
			_drop_gone(id)

func _on_pickup(c: Conn, id: int) -> void:
	var d: Dictionary = _drops.get(id, {})
	if d.is_empty() or int(d.get("room", 0)) != c.entity.room_id:
		return
	if c.entity.pos.distance_to(d.pos) > PICKUP_REACH:
		notice(c, "Đứng gần hơn mới nhặt được")
		return
	## Trong DROP_OWNER_SECONDS đầu: cùng đội với chủ đồ thì theo luật nhặt của đội; người ngoài thì chỉ chủ được nhặt.
	if int(d.owner) != 0 and _now < float(d.free_at):
		var owner: Conn = conn_of_eid(int(d.owner))
		if owner and owner.team and owner.team == c.team:
			if social and not social.team_can_pick(c, int(d.owner)):
				notice(c, "Theo luật nhặt đồ của tổ đội, chưa tới lượt bạn nhặt.")
				return
		elif int(d.owner) != c.entity.eid:
			notice(c, "Đồ này của người khác, chưa nhặt được")
			return
	if lonxon and c.lonxon_host != 0:
		var lx := lonxon.on_pickup(c, d)   ## Lệnh Bài: cộng bộ đếm, không vào túi
		if lx == "ok":
			_drop_gone(id)
			return
		if lx != "":
			notice(c, lx)
			return
	var b := NetProto.writer(NetProto.S_PICKED)
	c.grant_seq += 1
	b.put_u32(c.grant_seq)
	b.put_u32(id)
	if int(d.amount) > 0:
		c.profile.gold += int(d.amount)
		c.grants.append({"seq": c.grant_seq, "amount": int(d.amount), "item": {}})
		b.put_u8(0)
		b.put_u32(int(d.amount))
	else:
		var item := ItemInstance.from_dict(d.item)
		if item.misc_id in ["6_1_206", "6_1_213"]:
			var cur_map_id := field.map_id_of_room(c.entity.room_id) if field else -1
			DaTauManager.try_collect_picked_scroll(c.profile, item.misc_id, cur_map_id)
			b.put_u8(1)
			NetProto.put_str(b, JSON.stringify(item.to_dict()))
		else:
			## Nguyên liệu / vật phẩm chồng được: gộp vào chồng cùng loại trước (PlayerProfile.add_item_stacked). Đã gộp thì uid món nhặt
			## không còn nguyên -> không dùng "quà chờ xác nhận" (sẽ cộng trùng) mà gửi luôn bản chuẩn (send_profile) sau S_PICKED.
			var picked_dict := item.to_dict()
			var before_n := item.count
			var ok_all := c.profile.add_item_stacked(item)
			var merged := item.count != before_n or not c.profile.inventory.has(item)
			if not ok_all and not merged:
				c.grant_seq -= 1
				notice(c, "Hành trang đã đầy")
				return
			if not ok_all:   ## gộp được 1 phần, túi đầy: phần còn lại nằm lại dưới đất
				d.item = item.to_dict()
				c.data = c.profile.to_dict()
				c.dirty = true
				send_profile(c)
				notice(c, "Hành trang đã đầy — còn %d %s dưới đất." % [item.count, item.get_display_name()])
				return
			if not merged:
				c.grants.append({"seq": c.grant_seq, "amount": 0, "item": item.to_dict()})
			b.put_u8(1)
			NetProto.put_str(b, JSON.stringify(item.to_dict() if not merged else picked_dict))
	c.data = c.profile.to_dict()
	c.dirty = true
	_send(c, b)
	_drop_gone(id)
	if social:
		social.team_picked(c)
	send_profile(c)

## Vứt món trong túi xuống đất: server bỏ khỏi hồ sơ rồi đặt thành đồ rơi ai cũng nhặt được.
func _on_discard(c: Conn, uid: String) -> void:
	var blocked := SecurityLock.check(c.profile, SecurityLock.A_DROP_ITEM)
	if blocked != "":
		notice(c, blocked)
		send_profile(c)   ## máy đã bỏ món khỏi túi trước -> trả lại bản chuẩn
		return
	for i in c.profile.inventory.size():
		var it: ItemInstance = c.profile.inventory[i]
		if it.uid == uid:
			if not it.can_drop():   ## khoá bảo hiểm / vật phẩm khoá (bLockDrop)
				return
			## Đồ Hoàng Kim chỉ vứt được trong trận PUBG / Lộn Xộn (hồ sơ tạm) — ngoài trận luôn chặn (không tin client).
			if PubgManager.discard_block_reason(it, c.pubg_match != 0 or c.lonxon_host > 0) != "":
				return
			c.profile.inventory.remove_at(i)
			c.data = c.profile.to_dict()
			c.dirty = true
			it.room_x = -1
			it.room_y = -1
			var id := _add_drop(c.entity.pos + Vector2(randf_range(-14, 14), 6), 0, 0, it.to_dict(), c.entity)
			_broadcast_drops(c.entity.pos, [id], c.entity.cell_base)
			return

## Phe (màu tên) / phe Tống-Kim đổi: báo người đang thấy + chính mình. Phe chỉ nằm trong gói xuất hiện nên phải báo riêng.
func refresh_camp(c: Conn) -> void:
	if c.entity == null or c.profile == null:
		return
	## Đồ Sát KHÔNG đổi phe / màu tên (chỉ cho đánh người khác màu phe — RelationServer.on_pvp_hit).
	var nc := c.profile.get_current_camp()
	var nation := battle.nation_of(c) if battle else Nation.Type.NONE   ## phe Tống / Kim chỉ có trong trận chiến trường
	## Trong trận Tống Kim: phe = phe trận (Tống cam / Kim tím, BattleServer.CAMP_OF), chỉ trên entity — hồ sơ giữ phe cũ.
	var bc: int = battle.battle_camp(c) if battle else -1
	if bc >= 0:
		nc = bc
	if nc == c.entity.camp and nation == c.entity.nation:
		return
	c.entity.camp = nc
	c.entity.nation = nation
	var b := NetProto.writer(NetProto.S_CAMP)
	b.put_u32(c.entity.eid)
	b.put_8(nc)
	b.put_u8(c.entity.nation)
	send_to_viewers(c, b)

func _guild_packet(e: ServerEntity) -> StreamPeerBuffer:
	var b := NetProto.writer(NetProto.S_PLAYER_GUILD)
	b.put_u32(e.eid)
	NetProto.put_str(b, e.guild_name)
	b.put_u16(e.guild_emblem)
	return b

func send_player_guild(c: Conn) -> void:
	if c == null or c.entity == null:
		return
	send_to_viewers(c, _guild_packet(c.entity))

## Gửi gói cho chính `c` + mọi người đang thấy `c` (dùng cho thông tin chỉ nằm trong gói xuất hiện: phe, biển quầy...).
func send_to_viewers(c: Conn, b: StreamPeerBuffer) -> void:
	_send(c, b)
	for v: Conn in _conns.values():
		if v != c and v.state == ConnState.IN_WORLD and v.known.has(c.entity.eid):
			_send(v, b)

## Hồ sơ server vừa đổi (giao dịch, mua bán...): chụp lại dữ liệu, đánh dấu lưu, gửi bản chuẩn xuống game.
func profile_changed(c: Conn) -> void:
	c.data = c.profile.to_dict()
	c.dirty = true
	c.max_hit = ProfileGuard.max_hit(c.profile)
	c.max_speed = ProfileGuard.max_speed(c.profile)
	ProfileGuard.refresh_cast_speed(c)
	if c.entity:
		var new_look := look_from_profile(c.data)
		if new_look != c.entity.look:
			c.entity.look = new_look
			c.entity.look_dirty = true
			if not _look_dirty.has(c.entity):
				_look_dirty.append(c.entity)
	if _conns.has(c.key) and c.state == ConnState.IN_WORLD:
		send_profile(c)
		refresh_camp(c)

func in_world_conns() -> Array:
	var out := []
	for c: Conn in _conns.values():
		if c.state == ConnState.IN_WORLD and c.entity:
			out.append(c)
	return out

func conn_of_eid(eid: int) -> Conn:
	var c: Conn = _players_by_eid.get(eid)
	return c if c and c.state == ConnState.IN_WORLD and _conns.has(c.key) else null

## Đặt nhân vật về `p` (server quyết định) và báo game kéo về.
func teleport(c: Conn, p: Vector2) -> void:
	var e := c.entity
	e.pos = p
	e.has_moved = false
	e.touch()
	aoi.update(e)
	c.move_budget = c.max_speed * MOVE_BUDGET_CAP
	c.last_move_at = _now
	var r := NetProto.writer(NetProto.S_CORRECT)
	r.put_float(p.x)
	r.put_float(p.y)
	_send(c, r)

## Thêm / bỏ quái lúc đang chạy (chiến trường: Nguyên Soái). Người đang thấy tự nhận xuất hiện / biến mất qua lưới tầm nhìn.
func add_monster(m: ServerMonster) -> void:
	m.eid = _next_eid
	_next_eid += 1
	_monsters.append(m)
	_entities[m.eid] = m
	aoi.update(m)

func remove_monster(m: ServerMonster) -> void:
	aoi.remove(m)
	_entities.erase(m.eid)
	_monsters.erase(m)

func kick(c: Conn, code: String, message: String) -> void:
	_kick(c, code, message)

func now() -> float:
	return _now

## Người đang trong map có mã nhân vật này (null = không online / chưa vào map).
func conn_of_character(character_id: int) -> Conn:
	var c: Conn = _by_character.get(character_id)
	return c if c and c.state == ConnState.IN_WORLD and c.entity and _conns.has(c.key) else null

## Mọi người chơi đã vào (trong map + ở Sảnh), bỏ bot — bảng GM tìm theo ID nhân vật.
func all_player_conns() -> Array:
	var out := []
	for c: Conn in _conns.values():
		if c.state == ConnState.IN_WORLD and c.profile != null and c.character_id != 0:
			out.append(c)
	return out

func is_connected_conn(c: Conn) -> bool:
	return c != null and c.state == ConnState.IN_WORLD and _conns.has(c.key)

## Tên tiến trình server này (bảng GM ghi "đang ở đâu").
func process_label() -> String:
	if battle:
		return "Chiến trường Tống Kim"
	if arena:
		return "Đấu trường PK"
	if field:
		return "Phòng train chung"
	return "Thế giới"

func send_gm(c: Conn, d: Dictionary) -> void:
	var w := NetProto.writer(NetProto.S_GM)
	NetProto.put_json(w, d)
	_send(c, w)

## GM đổi phe (màu tên) người chơi: hồ sơ + thực thể + báo người đang thấy (S_CAMP) + lưu.
func set_camp(c: Conn, camp_id: int) -> void:
	c.profile.camp = camp_id
	c.data["camp"] = camp_id
	if c.entity:
		c.entity.camp = camp_id
		var w := NetProto.writer(NetProto.S_CAMP)
		w.put_u32(c.entity.eid)
		w.put_8(camp_id)
		w.put_u8(c.entity.nation)
		send_to_viewers(c, w)
	profile_changed(c)

func conn_of_name(character_name: String) -> Conn:
	var key := character_name.strip_edges().to_lower()
	for c: Conn in _conns.values():
		if c.state == ConnState.IN_WORLD and c.entity and c.entity.name.to_lower() == key:
			return c
	return null

## Thời điểm RFC3339 (JSON từ server tài khoản) -> giây unix; null / rỗng -> 0.
static func _unix_of(v: Variant) -> float:
	if v == null or str(v) == "":
		return 0.0
	return float(Time.get_unix_time_from_datetime_string(str(v).left(19))) - _tz_offset(str(v))

static func _tz_offset(s: String) -> float:
	## "...+07:00" / "...Z": Time.get_unix_time_from_datetime_string coi chuỗi là UTC -> trừ độ lệch múi giờ.
	if s.ends_with("Z") or s.length() < 6:
		return 0.0
	var tail := s.right(6)
	if tail[0] != "+" and tail[0] != "-":
		return 0.0
	var secs := int(tail.substr(1, 2)) * 3600 + int(tail.substr(4, 2)) * 60
	return float(secs if tail[0] == "+" else -secs)

## Áp ngay lệnh khoá / cấm chat từ web Admin cho người đang online.
func _poll_status() -> void:
	if _status_polling:
		return
	var ids := []
	var char_ids := []
	for c: Conn in _conns.values():
		if c.state == ConnState.IN_WORLD and c.account_id != 0:
			ids.append(c.account_id)
			char_ids.append(c.character_id)
	if ids.is_empty():
		return
	_status_polling = true
	var r: Dictionary = await account.status(ids, char_ids)
	_status_polling = false
	if not r.ok:
		return
	var st: Dictionary = r.get("statuses", {})
	for c: Conn in _conns.values():
		var s: Variant = st.get(str(c.account_id))
		if not s is Dictionary or c.state != ConnState.IN_WORLD:
			continue
		c.muted_until = _unix_of(s.get("muted_until"))
		if bool(s.get("banned", false)):
			if auction:
				auction.on_account_banned(c.account_id)
			_kick(c, "banned", str(s.get("ban_message", "Tài khoản đã bị khoá")))
	## Web Admin vừa sửa dữ liệu nhân vật: đá ra KHÔNG lưu (bản trong RAM đã cũ — lưu sẽ bị từ chối), vào lại là nạp bản mới.
	var reload: Variant = r.get("reload", [])
	if reload is Array:
		for id in reload:
			var rc: Conn = _by_character.get(int(id))
			if rc == null or rc.state != ConnState.IN_WORLD:
				continue
			_by_character.erase(rc.character_id)
			rc.character_id = 0   ## không lưu lần cuối, không cho phiên mới lấy dữ liệu RAM cũ
			rc.dirty = false
			_kick(rc, "admin_edit", "Nhân vật vừa được Quản trị viên cập nhật — hãy vào lại game.")
	var gr: Variant = r.get("grants", {})
	if gr is Dictionary:
		for c: Conn in _conns.values():
			if c.state == ConnState.IN_WORLD and c.pubg_match == 0 and c.lonxon_host == 0 and gr.has(str(c.character_id)):   ## PUBG / Lộn Xộn: nhận khi về Hub
				_apply_web_grants(c, gr[str(c.character_id)])

## Nguyên bảo đổi từ Xu trên web: cộng vào bản nhân vật của server, gửi bản chuẩn xuống game, lưu ngay (kèm id quà để đánh dấu).
func _apply_web_grants(c: Conn, list: Variant) -> void:
	if not list is Array or c.profile == null:
		return
	var got := 0
	var got_xu := 0
	for g in list:
		var id := int(g.get("id", 0))
		var jade := int(g.get("jade", 0))
		var xu := int(g.get("xu", 0))
		if id <= 0 or (jade <= 0 and xu <= 0) or c.seen_web_grants.has(id):
			continue
		c.seen_web_grants[id] = true
		c.unsaved_web_grants.append(id)
		if jade > 0:
			c.profile.jade += jade
			got += jade
		if xu > 0:
			c.profile.xu += xu
			got_xu += xu
	if got > 0 or got_xu > 0:
		profile_changed(c)
		if got > 0:
			notice(c, "Nhận %d Nguyên bảo từ Ví Xu." % got)
		if got_xu > 0:
			notice(c, "Nhận %d Tiền Xu vào nhân vật." % got_xu)
		_save(c)

func send(c: Conn, b: StreamPeerBuffer) -> void:
	_send(c, b)

## Lưu nhân vật ngay (sau khi đồ / tiền đổi chủ ở chợ) thay vì chờ SAVE_INTERVAL.
func save_now(c: Conn) -> void:
	if _conns.has(c.key) and c.state == ConnState.IN_WORLD:
		_save(c)

func _save_due() -> void:
	for c: Conn in _conns.values():
		if c.state == ConnState.IN_WORLD and not c.saving and ((c.dirty and _now - c.last_save >= SAVE_INTERVAL)
				or _now - c.last_save >= UY_THAC_HEARTBEAT):
			_save(c)

## Lưu tuần tự: đang có lần lưu chạy thì xếp hàng, lưu xong sẽ lưu tiếp bản mới nhất (2 lần lưu chồng nhau cùng version
## thì 1 lần bị từ chối -> mất dữ liệu).
func _save(c: Conn) -> void:
	if c.pubg_match != 0 or c.lonxon_host != 0:
		c.dirty = false   ## hồ sơ tạm của trận PUBG / host Lộn Xộn: không bao giờ ghi đè nhân vật thật
		return
	if c.saving:
		c.save_queued = true
		return
	c.saving = true
	c.dirty = false
	if c.entity and not c.hub and battle == null and arena == null and field == null:   ## vị trí do server giữ (sảnh: không đổi chỗ đứng) (game không được tự ghi "pos"); chiến trường giữ vị trí ngoài thế giới
		c.data["pos"] = [snappedf(c.entity.pos.x, 0.1), snappedf(c.entity.pos.y, 0.1)]
	c.data["uy_thac_seen"] = int(Time.get_unix_time_from_system())   ## nhân vật còn trong game tới lúc này (UyThac)
	if c.profile:
		c.profile.uy_thac_seen = int(c.data["uy_thac_seen"])
	c.last_save = _now
	var char_id := c.character_id
	_saving_chars[char_id] = int(_saving_chars.get(char_id, 0)) + 1
	var sent_grants: Array = c.unsaved_web_grants.duplicate()
	var r: Dictionary = await account.save_character(char_id, c.char_version, c.data, sent_grants)
	if r.ok:
		for id in sent_grants:
			c.unsaved_web_grants.erase(id)
	_saving_chars[char_id] = int(_saving_chars[char_id]) - 1
	if int(_saving_chars[char_id]) <= 0:
		_saving_chars.erase(char_id)
	c.saving = false
	if r.ok and c.handoff:
		c.handoff.char_version = int(r.version)   ## phiên mới (đã nhận dữ liệu) lưu tiếp bằng version mới
	if c.save_queued:
		c.save_queued = false
		if r.ok:
			c.char_version = int(r.version)
		else:
			c.dirty = true
		char_saved.emit(c)   ## (người chờ có thể khoá lưu ngay lúc này — lần lưu xếp hàng dưới đây sẽ tự xếp hàng tiếp)
		_save(c)
		return
	if r.ok:
		c.char_version = int(r.version)
		if _conns.has(c.key) and c.state == ConnState.IN_WORLD:
			var b := NetProto.writer(NetProto.S_SAVED)
			b.put_u32(c.char_version)
			_send(c, b)
	else:
		c.dirty = true
		push_warning("Lưu nhân vật %d lỗi: %s" % [c.character_id, r.get("message", "")])
	char_saved.emit(c)

## Lưu ngay nếu hồ sơ đang có thay đổi chưa lưu, chờ tới khi DB khớp RAM (không đang lưu, không bẩn). true = đã khớp.
## Đấu Giá dùng trước mỗi thao tác đổi tiền / đồ: DB phải đúng bằng RAM thì mới đối chiếu "tiền đang lưu + khoản đổi" được.
func flush_save(c: Conn) -> bool:
	var deadline := Time.get_ticks_msec() + 15000
	while true:
		if not _conns.has(c.key) or c.state != ConnState.IN_WORLD:
			return false
		if not c.saving and not c.dirty:
			return true
		if Time.get_ticks_msec() > deadline:
			return false
		if not c.saving:
			_save(c)
		if c.saving:
			await char_saved   ## tín hiệu chung mọi nhân vật — vòng lặp kiểm tra lại đúng nhân vật này
	return false

## Đấu Giá ghi hồ sơ qua lệnh riêng (cùng transaction với phiên / Hòm): giữ "đang lưu" để lần lưu định kỳ xếp hàng chờ
## (không có 2 lần ghi chồng nhau cùng version) và người vào lại phải chờ lệnh này xong.
func lock_save(c: Conn) -> void:
	c.saving = true
	_saving_chars[c.character_id] = int(_saving_chars.get(c.character_id, 0)) + 1

## Lệnh Đấu Giá xong: version > 0 = đã ghi (cập nhật version, báo game); 0 = không ghi. Chạy lần lưu đã xếp hàng nếu có.
func unlock_save(c: Conn, char_id: int, version: int) -> void:
	_saving_chars[char_id] = int(_saving_chars.get(char_id, 1)) - 1
	if int(_saving_chars[char_id]) <= 0:
		_saving_chars.erase(char_id)
	c.saving = false
	if version > 0:
		c.char_version = version
		if c.handoff:
			c.handoff.char_version = version
		if _conns.has(c.key) and c.state == ConnState.IN_WORLD:
			var b := NetProto.writer(NetProto.S_SAVED)
			b.put_u32(c.char_version)
			_send(c, b)
	if c.save_queued:
		c.save_queued = false
		_save(c)
	char_saved.emit(c)

## Đá người chơi ra để vào lại nạp bản DB (dùng khi bản trong RAM có thể đã lệch).
func kick_reload(c: Conn, message: String) -> void:
	_kick(c, "reload", message)

func _on_look(c: Conn, b: StreamPeerBuffer) -> void:
	## B1: ngoại hình do game báo (đổi trang bị / lên ngựa). Bước B3 server tự tính từ dữ liệu nhân vật.
	var e := c.entity
	var look := {"gender": e.look.get("gender", 0)}
	for k in NetProto.LOOK_RES_KEYS:
		look[k] = clampi(b.get_16(), -1, 4096)
	if b.get_available_bytes() >= 7:
		look["gender"] = b.get_u8()
		look["mask_particular"] = b.get_16()
		look["aura_state"] = b.get_32()
		look["states"] = NetProto.get_states(b)
		var aura := {}
		if b.get_available_bytes() >= 3:
			NetProto.get_aura(b, aura)
		_set_look_aura(c, look, int(aura.get("aura_skill", 0)), int(aura.get("aura_level", 0)))
	else:
		look["mask_particular"] = int(e.look.get("mask_particular", -1))
		look["aura_state"] = int(e.look.get("aura_state", 0))
		look["states"] = e.look.get("states", [])
		look["aura_skill"] = int(e.look.get("aura_skill", 0))
		look["aura_level"] = int(e.look.get("aura_level", 0))
	## KHÔNG lưu aura_state của gói ngoại hình vào gm_aura_state: trước đây hình hào quang skill (Lưu Thủy 39...) / hộ thể tân thủ
	## bị ghi thành "hào quang GM" vĩnh viễn. Hào quang GM chỉ gán qua lệnh /aura (ChatServer) / web Admin.
	if look != e.look:
		e.look = look
		e.touch()
		if not e.look_dirty:
			e.look_dirty = true
			_look_dirty.append(e)

# ---------------------------------------------------------------- vận hành (web Admin › Máy chủ)

func process_kind() -> String:
	if battle:
		return "battle"
	if arena:
		return "arena"
	if field:
		return "field"
	return "world"

## Gửi trạng thái tiến trình; câu trả lời mang thông số game + lệnh admin (khởi động lại êm). Không chồng 2 lần gửi.
func _heartbeat() -> void:
	if _hb_busy or account == null:
		return
	_hb_busy = true
	var rooms := field.rooms.size() if field else (arena.rooms.size() if arena else 0)
	var state := {"server_id": account.server_id, "kind": process_kind(), "index": field.index if field else 0,
		"host": _env("GAME_PUBLIC_HOST", "127.0.0.1"), "port": int(_env("GAME_ENET_PORT", "7777")), "build": build_info,
		"online": _by_character.size(), "rooms": rooms, "monsters": _monsters.size(), "tick_avg_ms": snappedf(_last_tick_avg, 0.01),
		"tick_max_ms": snappedf(_last_tick_max, 0.01), "send_kbs": snappedf(_last_kbs, 0.1),
		"uptime_sec": int(Time.get_unix_time_from_system()) - _started_unix, "draining": draining,
		"drain_left": maxi(0, ceili(_drain_until - _now)) if draining else 0, "ack_command": _ack_command}
	var r: Dictionary = await account.heartbeat(state)
	_hb_busy = false
	if not r.ok:
		return
	var st: Variant = r.get("settings")
	if st is Dictionary:
		_apply_settings(st)
	if r.has("event_overrides"):
		_apply_event_overrides(r["event_overrides"])
	if r.has("event_use_limits"):
		_apply_event_use_limits(r["event_use_limits"])
	if r.has("world_env"):
		_apply_world_env(r["world_env"])
	var cmd: Variant = r.get("command")
	if cmd is Dictionary and int(cmd.get("id", 0)) > _ack_command:
		_ack_command = int(cmd.get("id", 0))
		if str(cmd.get("action", "")) == "restart":
			start_drain(clampi(int(cmd.get("seconds", 60)), 10, 1800), str(cmd.get("message", "")).left(200), str(cmd.get("by", "")))

## Lịch sự kiện năm GM đặt (server tài khoản gửi trong heartbeat / sau khi GM đổi): áp vào SeasonalEvents (quái rơi hộp, ép, mở đồ
## đều theo lịch này) và báo mọi người đang kết nối nếu khác bản đang dùng.
func _apply_event_overrides(raw: Variant) -> void:
	var before := JSON.stringify(SeasonalEvents.overrides())
	SeasonalEvents.apply_remote_overrides(raw)
	if JSON.stringify(SeasonalEvents.overrides()) == before:
		return
	print("Lịch sự kiện năm (GM): ", SeasonalEvents.overrides())
	for c: Conn in _conns.values():
		if c.state == ConnState.IN_WORLD:
			_send_event_times(c)

func _send_event_times(c: Conn) -> void:
	var w := NetProto.writer(NetProto.S_EVENT_TIMES)
	var payload := SeasonalEvents.overrides().duplicate()
	payload[SeasonalEvents.USE_LIMITS_KEY] = SeasonalEvents.use_limits()
	NetProto.put_str(w, JSON.stringify(payload))
	_send(c, w)

## Giới hạn dùng vật phẩm sự kiện GM đặt (server tài khoản gửi trong heartbeat / sau khi GM đổi): áp vào SeasonalEvents + báo mọi người
## đang kết nối nếu khác bản đang dùng.
func _apply_event_use_limits(raw: Variant) -> void:
	var before := JSON.stringify(SeasonalEvents.use_limits())
	SeasonalEvents.apply_remote_use_limits(raw)
	if JSON.stringify(SeasonalEvents.use_limits()) == before:
		return
	print("Giới hạn dùng vật phẩm sự kiện (GM): ", SeasonalEvents.use_limits())
	for c: Conn in _conns.values():
		if c.state == ConnState.IN_WORLD:
			_send_event_times(c)

## GM đặt / xoá lịch 1 sự kiện: ghi ở server tài khoản (mọi tiến trình nhận qua heartbeat), áp ngay ở đây.
func _gm_event_time(c: Conn, a: Dictionary, reset: bool) -> void:
	if not c.is_gm:
		notice(c, "Chỉ GM mới đổi được lịch sự kiện.")
		return
	var ev_id := str(a.get("ev", "")).left(40)
	if SeasonalEvents.get_event(ev_id).is_empty():
		notice(c, "Sự kiện không tồn tại.")
		return
	var st := 0 if reset else int(a.get("start", 0))
	var en := 0 if reset else int(a.get("end", 0))
	if not reset:
		var bad := SeasonalEvents.set_override(ev_id, st, en, false)   ## chỉ để kiểm tra hợp lệ
		SeasonalEvents.clear_override(ev_id, false)
		if bad != "":
			notice(c, bad)
			return
	var who := c.entity.name if c.entity else str(c.character_id)
	var r: Dictionary = await account.set_event_override(ev_id, st, en, who)
	if not r.get("ok", false):
		notice(c, "Không lưu được lịch sự kiện: %s" % str(r.get("message", "máy chủ tài khoản lỗi")))
		return
	_apply_event_overrides(r.get("event_overrides", {}))
	var ev_name := str(SeasonalEvents.get_event(ev_id).get("name", ev_id))
	notice(c, ("%s: về lịch mặc định." % ev_name) if reset else ("%s: GM đặt %s – %s." % [ev_name,
		SeasonalEvents.format_date(st), SeasonalEvents.format_date(en)]))

## GM chỉnh giới hạn số lần dùng / mở 1 vật phẩm sự kiện năm (mỗi tài khoản / kỳ). Server game tự giữ trong file của nó
## (user://seasonal_use_limit_override.json) và là bên chặn thật; mất file thì về "limit" trong data.
func _gm_use_limit(c: Conn, a: Dictionary, reset: bool) -> void:
	if not c.is_gm:
		notice(c, "Chỉ GM mới đổi được giới hạn sự kiện.")
		return
	var mid := str(a.get("item", "")).left(32)
	if not SeasonalEvents.is_usable(mid):
		notice(c, "Vật phẩm này không thuộc sự kiện năm.")
		return
	var nm := SeasonalEvents.item_name(mid)
	var n := -1
	if not reset:
		n = int(a.get("limit", -1))
		if n < 0 or n > SeasonalEvents.LIMIT_MAX:
			notice(c, "Giới hạn phải từ 0 đến %d." % SeasonalEvents.LIMIT_MAX)
			return
	var who := c.entity.name if c.entity else str(c.character_id)
	var r: Dictionary = await account.set_event_use_limit(mid, n, who)
	if not r.get("ok", false):
		notice(c, "Không lưu được giới hạn: %s" % str(r.get("message", "máy chủ tài khoản lỗi")))
		return
	_apply_event_use_limits(r.get("event_use_limits", {}))
	notice(c, ("%s: về giới hạn mặc định (%d lần)." % [nm, SeasonalEvents.use_limit_of(mid)]) if reset
		else "%s: GM đặt tối đa %d lần / tài khoản / đợt." % [nm, SeasonalEvents.use_limit_of(mid)])

## Trời GM chỉnh (server tài khoản gửi trong heartbeat / sau khi GM đổi): áp vào WorldClock + gửi NGAY mọi người đang kết nối.
func _apply_world_env(raw: Variant) -> bool:
	var before := JSON.stringify(WorldClock.config())
	WorldClock.apply_config(raw)
	if JSON.stringify(WorldClock.config()) == before:
		return false
	print("Trời trong game (GM): ", WorldClock.config())
	for c: Conn in _conns.values():
		if c.state == ConnState.IN_WORLD:
			_send_world_env(c)
	return true

func _send_world_env(c: Conn) -> void:
	var w := NetProto.writer(NetProto.S_WORLD_ENV)
	NetProto.put_str(w, JSON.stringify(WorldClock.config()))
	_send(c, w)

## GM bảng Trời & Thời tiết: {enabled, weather (-1 | 0..4), phase (-1 giữ nguyên | WorldClock.Phase)}. Lệch đồng hồ tính
## theo giờ SERVER (mọi máy cùng mốc). Lưu ở server tài khoản (mọi tiến trình nhận qua heartbeat ~5 giây), áp ngay ở đây.
func _gm_world_env(c: Conn, a: Dictionary) -> void:
	if not c.is_gm:
		notice(c, "Chỉ GM mới chỉnh được trời / thời tiết.")
		return
	var cur := WorldClock.config()
	var wm := int(cur.get("weather_mask", -1))
	var w := int(cur["weather"])
	var s := clampi(int(a.get("season", cur.get("season", -1))), -1, WorldClock.Weather.DONG)
	if a.has("weather_mask"):
		wm = clampi(int(a["weather_mask"]), -1, WorldClock.MASK_ALL)
		w = -1 if wm < 0 else int(WorldClock.primary_weather_of_mask(wm))
	elif a.has("weather"):
		w = clampi(int(a["weather"]), -1, WorldClock.WEATHER_COUNT - 1)
		if w >= WorldClock.Weather.XUAN and w <= WorldClock.Weather.DONG:
			if not a.has("season"):
				s = w
			wm = 0
			w = WorldClock.Weather.TROI_QUANG
		else:
			wm = -1 if w < 0 else WorldClock.flag_of_weather(w)
	var cfg := {"enabled": bool(a.get("enabled", cur["enabled"])),
		"season": s,
		"weather": w,
		"weather_mask": wm,
		"shift": int(cur["shift"])}
	var ph := int(a.get("phase", -1))
	if a.has("shift"):   ## "Về mặc định": đồng hồ theo giờ thật
		cfg["shift"] = posmod(int(a["shift"]), WorldClock.CYCLE_SEC)
	if WorldClock.PHASE_START_MIN.has(ph):
		cfg["shift"] = WorldClock.shift_for_phase(ph)
	var who := c.entity.name if c.entity else str(c.character_id)
	if account != null:
		var r: Dictionary = await account.set_world_env(cfg, who)
		if not r.get("ok", false):
			notice(c, "Không lưu được trời / thời tiết: %s" % str(r.get("message", "máy chủ tài khoản lỗi")))
			return
		var saved: Variant = r.get("world_env", null)
		if saved is Dictionary:
			var merged: Dictionary = saved.duplicate()
			if not merged.has("season"):
				merged["season"] = cfg["season"]
			if not merged.has("weather_mask"):
				merged["weather_mask"] = cfg["weather_mask"]
			cfg = merged
	_apply_world_env(cfg)
	var cf := WorldClock.config()
	var msg := "GM đã tắt hiệu ứng trời." if not cf["enabled"] else "GM đổi trời: %s · %s%s" % [WorldClock.phase_name(),
		WorldClock.combo_name(), "" if (int(cf.get("season", -1)) >= 0 and int(cf.get("weather_mask", -1)) >= 0) else " (ngẫu nhiên mỗi 4 tiếng)"]
	for o: Conn in _conns.values():
		if o.state == ConnState.IN_WORLD:
			notice(o, msg)
	if c.state != ConnState.IN_WORLD:
		notice(c, msg)

## Thông số game từ web Admin — kẹp lại trong khoảng cho phép dù server tài khoản đã kiểm.
func _apply_settings(st: Dictionary) -> void:
	var e := clampf(float(st.get("exp_mult", 1.0)), 1.0, EXP_MULT_MAX)
	if not is_equal_approx(e, exp_mult):
		print("Thông số game: kinh nghiệm x%.2f" % e)
	exp_mult = e
	var item := float(st.get("drop_item_mult", 1.0))
	var money := float(st.get("drop_money_mult", 1.0))
	if not is_equal_approx(clampf(item, 1.0, DropTable.ITEM_RATE_MAX), DropTable.item_rate_mult) \
			or not is_equal_approx(clampf(money, 1.0, DropTable.MONEY_RATE_MAX), DropTable.money_rate_mult):
		print("Thông số game: rơi trang bị x%.2f, tiền x%.2f" % [clampf(item, 1.0, DropTable.ITEM_RATE_MAX), clampf(money, 1.0, DropTable.MONEY_RATE_MAX)])
	DropTable.set_rates(item, money)

## Bắt đầu khởi động lại êm: còn `seconds` giây (báo người chơi), không nhận người mới.
func start_drain(seconds: int, message: String, by := "") -> void:
	if draining:
		return
	draining = true
	_drain_until = _now + seconds
	_drain_message = message
	_drain_next_notice = 0.0
	print("KHỞI ĐỘNG LẠI ÊM sau %d giây (lệnh của %s): %s" % [seconds, by, message])

func _tick_drain() -> void:
	if _shutting_down:
		return
	var left := _drain_until - _now
	if left <= 0.0:
		_shutdown()
		return
	if _now >= _drain_next_notice:
		var text := "[Hệ thống] Máy chủ sẽ khởi động lại sau %d giây%s — hãy tìm chỗ an toàn, dữ liệu được lưu tự động." % [ceili(left),
			(": " + _drain_message) if _drain_message != "" else ""]
		for c: Conn in _conns.values():
			if c.state == ConnState.IN_WORLD:
				notice(c, text)
		## Báo dày dần: mỗi phút -> mỗi 10 giây (dưới 1 phút) -> mỗi giây (10 giây cuối).
		_drain_next_notice = _now + (60.0 if left > 75.0 else (10.0 if left > 12.0 else 1.0))

## Hết giờ: lưu MỌI nhân vật (chờ tối đa 20 giây), mời mọi người ra, rồi thoát (Docker restart: unless-stopped bật lại tiến trình).
func _shutdown() -> void:
	_shutting_down = true
	print("Khởi động lại: lưu %d nhân vật..." % _by_character.size())
	for c: Conn in _conns.values():
		if c.state == ConnState.IN_WORLD and c.character_id != 0 and c.profile != null:
			c.dirty = true
			_save(c)
	var waited := 0.0
	while not _saving_chars.is_empty() and waited < 20.0:
		await get_tree().create_timer(0.2).timeout
		waited += 0.2
	if not _saving_chars.is_empty():
		push_warning("Khởi động lại: %d nhân vật lưu chưa xong sau 20 giây" % _saving_chars.size())
	for c: Conn in _conns.values():
		if c.state == ConnState.IN_WORLD:
			c.dirty = false   ## vừa lưu — _drop không lưu lại lần nữa
			_kick(c, "maintenance", "Máy chủ đang khởi động lại, vui lòng vào lại sau ít phút")
	await get_tree().create_timer(1.0).timeout
	print("Khởi động lại: thoát tiến trình")
	get_tree().quit(0)

# ---------------------------------------------------------------- gửi trạng thái theo AOI

## Mỗi ô AOI mã hoá 1 lần các thực thể đổi trạng thái từ lượt trước; người xem đứng yên trong ô chỉ ghép 9 khối đó
## (không duyệt từng thực thể). Chỉ khi người xem sang ô khác mới quét lại toàn bộ 3x3 để tính vào/rời tầm.
## Bất biến: c.known chỉ chứa thực thể ở 3x3 ô quanh c.view_cell tính tới lượt gửi trước.
## GỬI THƯA THEO KHOẢNG CÁCH khi đông (hơn FAR_RATE_MIN_PLAYERS người trong tầm nhìn): chia thêm lưới FAR_SUB px, người chơi
## cách 0-1 ô nhỏ (tối thiểu 640 px quanh mình) gửi mỗi nhịp, 2 ô gửi mỗi MID_EVERY nhịp (6 lần/giây), xa hơn mỗi FAR_EVERY
## nhịp (3 lần/giây). Lượt thưa gửi MỌI người đổi từ lượt thưa trước (kể cả đã đứng lại) nên không ai bị kẹt vị trí cũ.
## Người cùng ô nhỏ dùng chung 1 gói. Quái luôn gửi mỗi nhịp.
const FAR_SUB := 640.0
const MID_EVERY := 3
const FAR_EVERY := 6
var far_rate_min_players := 50   ## (biến để bài đo so với gửi đủ)
var _snap_n := 0
var _pend_mid: Dictionary = {}   ## eid -> người chơi đổi từ lượt MID trước
var _pend_far: Dictionary = {}   ## eid -> người chơi đổi từ lượt FAR trước

static func _sub_of(pos: Vector2) -> Vector2i:
	return Vector2i(floori(pos.x / FAR_SUB), floori(pos.y / FAR_SUB))

## Thêm bản ghi của `e` vào cells[ô][ô nhỏ] = [StreamPeerBuffer, số bản ghi].
static func _add_record(cells: Dictionary, e: ServerEntity, now_ms: int) -> void:
	var subs: Dictionary = cells.get_or_add(e.cell, {})
	var sub := _sub_of(e.pos)
	var rec: Array = subs.get(sub, [])
	if rec.is_empty():
		rec = [StreamPeerBuffer.new(), 0]
		subs[sub] = rec
	e.write_state(rec[0], now_ms)
	rec[1] += 1

## Ghép vào `out` bản ghi trong 3x3 ô quanh `center`, chỉ ô nhỏ cách `sub` trong khoảng [min_d, max_d]. Trả về số bản ghi.
static func _append_records(out: StreamPeerBuffer, cells: Dictionary, center: Vector2i, sub := Vector2i.ZERO,
		min_d := 0, max_d := 1 << 30) -> int:
	var n := 0
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var subs: Dictionary = cells.get(center + Vector2i(dx, dy), {})
			for s: Vector2i in subs:
				var d := maxi(absi(s.x - sub.x), absi(s.y - sub.y)) if max_d < (1 << 30) or min_d > 0 else 0
				if d >= min_d and d <= max_d:
					out.put_data((subs[s][0] as StreamPeerBuffer).data_array)
					n += subs[s][1]
	return n

func _send_snapshots() -> void:
	var now_ms := Time.get_ticks_msec()
	_snap_n += 1
	var far_tick := _snap_n % FAR_EVERY == 0
	var mid_tick := _snap_n % MID_EVERY == 0
	var blob := {}     ## ô -> ô nhỏ -> bản ghi mọi thực thể đổi trong nhịp này
	var mobs := {}     ## như trên, chỉ quái
	var people := {}   ## như trên, chỉ người chơi
	for e: ServerEntity in _entities.values():
		if e.snap_ver == e.version:
			continue
		e.snap_ver = e.version
		_add_record(blob, e, now_ms)
		if e.kind == NetProto.KIND_PLAYER:
			_add_record(people, e, now_ms)
			_pend_mid[e.eid] = e
			_pend_far[e.eid] = e
		else:
			_add_record(mobs, e, now_ms)
	var mid := {}
	var far := {}
	if mid_tick:
		for e: ServerEntity in _pend_mid.values():
			if _entities.has(e.eid):
				_add_record(mid, e, now_ms)
		_pend_mid.clear()
	if far_tick:
		for e: ServerEntity in _pend_far.values():
			if _entities.has(e.eid):
				_add_record(far, e, now_ms)
		_pend_far.clear()
	var crowded := {}   ## ô tâm -> có đông người trong 3x3 không
	var shared := {}    ## [ô tâm, ô nhỏ] -> [gói S_STATE, số bản ghi]
	for c: Conn in _conns.values():
		if c.state != ConnState.IN_WORLD or c.entity == null or c.hub:
			continue
		var me := c.entity
		var known := c.known
		var center := me.cell
		## Thực thể mới vào tầm / rời tầm: gộp vào 1 gói mỗi loại (vào map gặp ~50 quái = 1 gói thay vì 50).
		var spawns := NetProto.writer(NetProto.S_SPAWNS)
		spawns.put_u16(0)
		var n_spawn := 0
		var spawned_guilds: Array[ServerEntity] = []
		var spawned_armed: Array[ServerEntity] = []
		var gone: Array[int] = []
		if center != c.view_cell:
			c.view_cell = center
			for dx in range(-1, 2):
				for dy in range(-1, 2):
					for e: ServerEntity in aoi.bucket(center + Vector2i(dx, dy)).values():
						if e != me and not known.has(e.eid) and can_see(c, e):
							known[e.eid] = 0
							e.write_spawn(spawns)
							n_spawn += 1
							if not e.cast_tpls.is_empty():
								spawned_armed.append(e)
							if e.kind == NetProto.KIND_PLAYER and e.guild_name != "":
								spawned_guilds.append(e)
							elif e is ServerMonster and not (e as ServerMonster).vis_states.is_empty():
								spawned_guilds.append(e)
			for eid: int in known:
				if not _in_view(c, eid, center):
					gone.append(eid)
		else:
			for dx in range(-1, 2):
				for dy in range(-1, 2):
					var cell := center + Vector2i(dx, dy)
					for e: ServerEntity in aoi.entered_in(cell):
						if e != me and not known.has(e.eid) and _in_view(c, e.eid, center):
							known[e.eid] = 0
							e.write_spawn(spawns)
							n_spawn += 1
							if not e.cast_tpls.is_empty():
								spawned_armed.append(e)
							if e.kind == NetProto.KIND_PLAYER and e.guild_name != "":
								spawned_guilds.append(e)
							elif e is ServerMonster and not (e as ServerMonster).vis_states.is_empty():
								spawned_guilds.append(e)
					for eid: int in aoi.left_from(cell):
						if known.has(eid) and not _in_view(c, eid, center):
							gone.append(eid)
		## Đồng bộ đồ rơi theo AOI: gửi đồ trong 3x3 ô quanh tâm cho mọi kết nối, dọn đồ đã ngoài tầm
		var new_drops: Array = []
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				var cell: Vector2i = center + Vector2i(dx, dy)
				var cell_drops: Dictionary = _drops_by_cell.get(cell, {})
				for did: int in cell_drops:
					if not c.known_drops.has(did):
						var d: Dictionary = _drops.get(did, {})
						if not d.is_empty() and int(d.get("room", 0)) == me.room_id:
							c.known_drops[did] = true
							new_drops.append(did)
		if not new_drops.is_empty():
			_send_drops_to_conn(c, new_drops)
		for did: int in c.known_drops.keys():
			var d: Dictionary = _drops.get(did, {})
			var d_cell: Vector2i = d.get("cell", Vector2i(1 << 30, 1 << 30))
			if d.is_empty() or int(d.get("room", 0)) != me.room_id or abs(d_cell.x - center.x) > 1 or abs(d_cell.y - center.y) > 1:
				c.known_drops.erase(did)
				var bg := NetProto.writer(NetProto.S_DROP_GONE)
				bg.put_u32(did)
				_send(c, bg)
		if not gone.is_empty():
			var d := NetProto.writer(NetProto.S_DESPAWNS)
			d.put_u16(gone.size())
			for eid: int in gone:
				known.erase(eid)
				d.put_u32(eid)
			_send(c, d)
		if n_spawn > 0:
			spawns.seek(1)
			spawns.put_u16(n_spawn)
			_send(c, spawns)
		for ae: ServerEntity in spawned_armed:
			for entry: Array in ae.cast_tpls.values():
				_send(c, _tpl_packet(ae, entry[0], entry[1]))
		## Người chơi mới vào tầm: tên bang; quái mới vào tầm: hình bùa còn hạn.
		for ge: ServerEntity in spawned_guilds:
			if ge is ServerMonster:
				var mp := _mstate_packet(ge as ServerMonster)
				if mp != null:
					_send(c, mp)
			else:
				_send(c, _guild_packet(ge))
		if not crowded.has(center):
			var players := 0
			for dx in range(-1, 2):
				for dy in range(-1, 2):
					players += aoi.player_bucket(center + Vector2i(dx, dy)).size()
			crowded[center] = players > far_rate_min_players
		var sub := _sub_of(me.pos) if crowded[center] else Vector2i.ZERO
		var key := [center, sub]
		var pack: Array = shared.get(key, [])
		if pack.is_empty():
			var states := NetProto.writer(NetProto.S_STATE)
			states.put_u32(now_ms)
			states.put_u16(0)   ## số mục — ghi lại sau
			var n := 0
			if far_tick:   ## lượt thưa: mọi người đổi trong FAR_EVERY nhịp qua (gồm cả vừa đứng lại)
				n = _append_records(states, mobs, center) + _append_records(states, far, center)
			elif not crowded[center]:
				n = _append_records(states, blob, center)
			else:
				n = _append_records(states, mobs, center) + _append_records(states, people, center, sub, 0, 1)
				if mid_tick:
					n += _append_records(states, mid, center, sub, 2, 2)
			states.seek(5)
			states.put_u16(n)
			pack = [states, n]
			shared[key] = pack
		if pack[1] > 0:
			_send(c, pack[0], NetProto.CH_STATE)
	aoi.entered.clear()
	aoi.left.clear()
	## Ngoại hình đổi: báo cho người đang thấy (thực thể mới vào tầm đã nhận ngoại hình trong gói xuất hiện).
	for e: ServerEntity in _look_dirty:
		var l := NetProto.writer(NetProto.S_LOOK)
		l.put_u32(e.eid)
		NetProto.put_look(l, e.look)
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				for v: ServerEntity in aoi.bucket(e.cell + Vector2i(dx, dy)).values():
					var vc: Conn = _players_by_eid.get(v.eid)
					if vc and vc.known.has(e.eid):
						_send(vc, l)
		e.look_dirty = false
	_look_dirty.clear()

func _in_view(viewer: Conn, eid: int, center: Vector2i) -> bool:
	var e: ServerEntity = _entities.get(eid)
	return e != null and absi(e.cell.x - center.x) <= 1 and absi(e.cell.y - center.y) <= 1 and can_see(viewer, e)

## Người xem `viewer` có được thấy thực thể `e` không — đấu trường PK: chỉ người cùng phòng (ArenaServer.can_see); phòng train chung:
## chỉ thực thể cùng phòng (sảnh không thấy ai); nơi khác luôn thấy.
func can_see(viewer: Conn, e: ServerEntity) -> bool:
	if field:
		return viewer.entity.room_id != 0 and viewer.entity.room_id == e.room_id
	return arena == null or arena.can_see(viewer, e)

## Bản đồ vật cản nơi thực thể đứng: map phòng PK/train chung của nó, không thì map của tiến trình.
## ---------------------------------------------------------------- bot người chơi (BotManager)

## eid mới cho thực thể do server tạo (bot).
func alloc_eid() -> int:
	var id := _next_eid
	_next_eid += 1
	return id

func entity_of(eid: int) -> ServerEntity:
	return _entities.get(eid)

## Thực thể (người, bot, quái còn sống) cách `feet` không quá `radius` px trong cùng phòng — quét 3x3 ô AOI quanh đó.
func entities_near(feet: Vector2, radius: float, room_id: int, base := Vector2i.ZERO) -> Array:
	var out: Array = []
	var center := aoi.cell_of(feet, base)
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			for e: ServerEntity in aoi.bucket(center + Vector2i(dx, dy)).values():
				if e.room_id == room_id and e.pos.distance_to(feet) <= radius and (e.flags & NetProto.FLAG_DEAD) == 0:
					out.append(e)
	return out

## Bot vào thế giới: là 1 thực thể KIND_PLAYER trong AOI (người thật thấy như người chơi khác), không có kết nối.
func add_bot_entity(b: ServerBot) -> void:
	_entities[b.eid] = b
	aoi.update(b)

func remove_bot_entity(b: ServerBot) -> void:
	aoi.remove(b)
	_entities.erase(b.eid)

## Đòn của bot `attacker_eid` tới máy người chơi `c` (máy đó tự né / kháng / trừ máu như PvP thường).
func send_pvp_hit(c: Conn, attacker_eid: int, raw: PackedByteArray) -> void:
	var out := NetProto.writer(NetProto.S_PVP_HIT)
	out.put_u32(attacker_eid)
	out.put_u32(raw.size())
	out.put_data(raw)
	_send(c, out)

## Bot đánh quái (như C_DAMAGE của người chơi): khựng, trừ máu, quái chết thì thưởng / rơi đồ như thường.
func bot_damage_monster(b: ServerBot, m: ServerMonster, amount: float) -> void:
	if m.is_dead() or not near(m, b, MAX_HIT_DISTANCE):
		return
	var hurt_action := NetProto.monster_action_index("hurt")
	if m.hp > 0 and m.action != hurt_action:
		m.action = hurt_action
		m.touch()
	if m.receive_damage(b.eid, amount, true):
		_on_monster_killed(m)

func grid_of(e: ServerEntity) -> MapGrid:
	if arena:
		var ag: MapGrid = arena.grid_of(e)
		if ag != null:
			return ag
	if pubg and e.room_id != 0 and pubg.has_room(e.room_id):
		return pubg.grid_of_room(e.room_id)
	if lonxon and e.room_id != 0 and lonxon.has_room(e.room_id):
		return lonxon.grid_of_room(e.room_id)
	return field.grid_of_room(e.room_id) if field and e.room_id != 0 else grid

## 2 thực thể cùng chỗ (cùng phòng train chung) và cách nhau không quá `dist` px — dùng cho mọi kiểm tra "đứng gần".
static func near(a: ServerEntity, b: ServerEntity, dist: float) -> bool:
	return a.room_id == b.room_id and a.pos.distance_to(b.pos) <= dist

## Bỏ mọi đồ rơi của phòng `room_id` (phòng đóng — người trong phòng đã bị mời ra nên không cần báo).
func clear_room_drops(room_id: int) -> void:
	for id in _drops.keys():
		if int(_drops[id].get("room", 0)) == room_id:
			var cell: Vector2i = _drops[id].get("cell", Vector2i(1 << 30, 1 << 30))
			if _drops_by_cell.has(cell):
				_drops_by_cell[cell].erase(id)
				if _drops_by_cell[cell].is_empty():
					_drops_by_cell.erase(cell)
			_drops.erase(id)

func online_count() -> int:
	return _by_character.size()

## Mảng chữ từ JSON của game (tối đa `limit` phần tử, mỗi phần tử tối đa 32 ký tự) — chống gói lạ.
## Sự kiện năm: ép / mở vật phẩm trên hồ sơ của server (giờ server quyết định sự kiện có đang diễn ra không).
## Thao tác hành trang trên hồ sơ server: "split" = tách n cái khỏi 1 chồng thành chồng mới (PlayerProfile.split_stack);
## "merge" = kéo chồng `from` thả lên chồng cùng loại `to` (PlayerProfile.merge_stack).
## Quân Nhu Quan (điểm báo danh Tống Kim): đổi điểm tích lũy — EXP / đạo cụ / An Bang Định Quốc / Nhạc Vương Kiếm / thưởng top tuần.
## Thưởng top hỏi server tài khoản hạng TUẦN TRƯỚC của nhân vật (bảng vô song mãnh tướng).
var _songjin_busy := {}   ## character_id -> true khi đang chờ server tài khoản (chống bấm nhận thưởng 2 lần)

func _on_songjin(c: Conn, text: String) -> void:
	if c.profile == null:
		return
	if c.trade != null or c.profile.stall_open:
		notice(c, "Đang giao dịch / bày bán, không thể đổi thưởng.")
		return
	var a = JSON.parse_string(text)
	if not a is Dictionary:
		return
	var now := int(Time.get_unix_time_from_system())
	var r := {}
	match str(a.get("op", "")):
		"exp":
			r = SongjinExchange.exchange_exp(c.profile, clampi(int(a.get("points", 0)), 0, 100_000_000), now)
		"buy":
			r = SongjinExchange.buy(c.profile, str(a.get("mid", "")).left(32), int(a.get("n", 1)))
		"gold":
			r = SongjinExchange.exchange_gold(c.profile, int(a.get("i", -1)))
		"sword":
			r = SongjinExchange.forge_sword(c.profile)
		"claim":
			var cid := c.character_id
			if _songjin_busy.has(cid):
				return
			_songjin_busy[cid] = true
			var top: Dictionary = await account.songjin_top()
			_songjin_busy.erase(cid)
			if c.profile == null or _by_character.get(cid) != c:   ## đã thoát trong lúc chờ
				return
			if not top.get("ok", false):
				notice(c, "Chưa lấy được bảng xếp hạng, xin thử lại sau.")
				return
			var rank := 0
			var list: Array = top.get("last_week", [])
			for i in mini(list.size(), SongjinExchange.TOP_EXP.size()):
				if int(list[i].get("character_id", 0)) == cid:
					rank = i + 1
			r = SongjinExchange.claim_top(c.profile, rank, now)
		_:
			return
	if r.get("ok", false):
		profile_changed(c)
		_save(c)
	notice(c, str(r.get("message", "")))

## Ngồi gần đống lửa Sơn Trang (map riêng trên máy người chơi, nối bằng kết nối sảnh): mỗi giây game xin 1 lần. Server không thấy
## vị trí trong Sơn Trang nên khoá theo GIỜ SERVER: gửi dồn cỡ nào cũng tối đa 1 lượt / giây (dư 1 lượt bù lệch nhịp mạng).
const CAMPFIRE_BURST := 2.0

func _on_campfire(c: Conn) -> void:
	if not c.hub:
		return
	c.campfire_budget = minf(CAMPFIRE_BURST, c.campfire_budget + _now - c.campfire_at)
	c.campfire_at = _now
	if c.campfire_budget < 1.0:
		return
	c.campfire_budget -= 1.0
	_give_exp(c, FarmTimeSystem.campfire_exp(), false)

const MeatExchange := preload("res://systems/son_trang/meat_exchange.gd")

## Thu hoạch thú trong Sơn Trang (kết nối sảnh): cất thịt vào hồ sơ server.
func _on_meat_add(c: Conn, id: String, n: int) -> void:
	if not c.hub:
		return
	var err := MeatExchange.deposit(c.profile, id, n, int(Time.get_unix_time_from_system()))
	if err != "":
		notice(c, err)
		send_profile(c)   ## máy đã cộng tạm -> trả về số đúng
		return
	c.data["farm_meat"] = c.profile.farm_meat.duplicate()
	c.dirty = true

## Đổi thịt ở Trù Thần: trừ thịt + trao EXP, lượng, rương trong 1 lần, lưu ngay.
func _on_meat_exchange(c: Conn, id: String, n: int) -> void:
	if not c.hub:
		return
	if not c.pending_profile.is_empty():   ## bản game gửi ngay trước lệnh này: gộp trước, không thì nó đè mất rương vừa trao
		_apply_profile(c, c.pending_profile, c.pending_ack)
	var r := MeatExchange.exchange(c.profile, id, n, int(Time.get_unix_time_from_system()))
	if r["error"] != "":
		notice(c, r["error"])
		return
	_give_exp(c, int(r["exp"]), false)
	profile_changed(c)
	_save(c)
	notice(c, r["text"])   ## sau S_PROFILE: bảng Trù Thần dựa vào thứ tự này

## Mở Rương Bách Thú: server tung thưởng, trừ rương, trao đồ + lượng + EXP, lưu ngay.
func _on_chest_open(c: Conn, uid: String) -> void:
	if c.pubg_match != 0 or c.lonxon_host != 0:
		return   ## hồ sơ tạm
	if not c.pending_profile.is_empty():
		_apply_profile(c, c.pending_profile, c.pending_ack)
	for it in c.profile.inventory:
		if it.uid == uid and uid != "" and it.misc_id == MeatExchange.CHEST_ID:
			var r := ItemConsumer.open_ruong_bach_thu(c.profile, it, false)
			if r["ok"]:
				_give_exp(c, int(r["exp"]), false)
				profile_changed(c)
				_save(c)
			notice(c, str(r["message"]))
			return
	notice(c, "Không tìm thấy Rương Bách Thú trong hành trang.")

func _on_item_op(c: Conn, text: String) -> void:
	if c.profile == null:
		return
	var a = JSON.parse_string(text)
	if not a is Dictionary:
		return
	if str(a.get("op", "")) == "campfire":
		_on_campfire(c)
		return
	if str(a.get("op", "")) == "meat_add":
		_on_meat_add(c, str(a.get("id", "")), int(a.get("n", 0)))
		return
	if c.trade != null or c.profile.stall_open:
		notice(c, "Đang giao dịch / bày bán, không thể sắp xếp hành trang.")
		return
	var err := ""
	match str(a.get("op", "")):
		"split":
			err = c.profile.split_stack(str(a.get("uid", "")).left(32), clampi(int(a.get("n", 0)), 0, 1_000_000))
		"merge":
			err = c.profile.merge_stack(str(a.get("from", "")).left(32), str(a.get("to", "")).left(32))
		"meat_exchange":
			_on_meat_exchange(c, str(a.get("id", "")), int(a.get("n", 0)))
			return
		"chest_open":
			_on_chest_open(c, str(a.get("uid", "")).left(32))
			return
		"mantle":
			## Phi Phong 6-1-15 ép vào áo đang mặc (KItemList::Mantle gốc) — đổi trang bị nên tính lại ngoại hình + lưu ngay.
			var r := MantlePress.apply(c.profile, str(a.get("uid", "")).left(32))
			if r.get("ok", false):
				profile_changed(c)
				_save(c)
			notice(c, str(r.get("message", "")))
			return
		_:
			return
	if err != "":
		notice(c, err)
		return
	c.data = c.profile.to_dict()
	c.dirty = true
	send_profile(c)

func _on_seasonal_event(c: Conn, text: String) -> void:
	if c.profile == null:
		return
	var g = JSON.parse_string(text)
	if g is Dictionary and gm.on_event(c, g):
		return
	if g is Dictionary and str(g.get("op", "")) in ["gm_time", "gm_reset"]:
		_gm_event_time(c, g, str(g["op"]) == "gm_reset")
		return
	if g is Dictionary and str(g.get("op", "")) in ["gm_limit", "gm_limit_reset"]:
		_gm_use_limit(c, g, str(g["op"]) == "gm_limit_reset")
		return
	if g is Dictionary and str(g.get("op", "")) == "gm_world_env":
		_gm_world_env(c, g)
		return
	if c.trade != null:
		notice(c, "Đang giao dịch, không thể dùng sự kiện.")
		return
	if c.profile.stall_open:
		notice(c, "Đang bày bán, không thể dùng sự kiện.")
		return
	var a = JSON.parse_string(text)
	if not a is Dictionary:
		return
	var r: Dictionary
	match str(a.get("op", "")):
		"craft":
			var items := {}
			var raw: Variant = a.get("items", {})
			if raw is Dictionary:
				for uid in (raw as Dictionary).keys().slice(0, 40):
					items[str(uid).left(32)] = clampi(int(raw[uid]), 0, 1_000_000)
			r = SeasonalEvents.craft(c.profile, str(a.get("ev", "")).left(40), str(a.get("recipe", "")).left(16), items,
				clampi(int(a.get("times", -1)), -1, SeasonalEvents.MAX_BATCH))
		"open":
			r = SeasonalEvents.open_item(c.profile, str(a.get("uid", "")).left(32))
		"hh_eat":
			r = HuyHoang.use(c.profile, str(a.get("uid", "")).left(32))
		_:
			return
	if r.get("ok", false):
		SeasonalEvents.prune_counters(c.profile)
		profile_changed(c)
		_save(c)
	notice(c, str(r.get("message", "")))

static func _str_list(v: Variant, limit: int) -> Array:
	var out := []
	if v is Array:
		for x in (v as Array).slice(0, limit):
			out.append(str(x).left(32))
	return out
