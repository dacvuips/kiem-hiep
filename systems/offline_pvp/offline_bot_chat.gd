extends Node
class_name OfflineBotChat
## Bot Offline NÓI CHUYỆN qua khung chat của game (kênh Gần, chỉ hiện ở máy mình — không gửi gì lên mạng):
##   - Câu ngắn theo tình huống + tính cách (OfflineBot.Style): chào đầu trận, khiêu khích khi hạ ai, kêu khi trúng đòn nặng,
##     cầu cứu / mắng nhẹ khi rút lui, "gg" khi chết, chúc mừng người thắng.
##   - Không spam: mỗi bot nghỉ BOT_GAP giây giữa 2 câu, cả trận cách nhau ít nhất GLOBAL_GAP giây, tổng tối đa MAX_LINES câu
##     (câu trả lời người chơi có hạn mức riêng REPLY_MAX để người chơi luôn được đáp).
##   - Người chơi gõ kênh Gần: bot được gọi tên (hoặc bot gần nhất) trả lời theo từ khoá (chào / thách đấu / xin tha / khen / chê /
##     rủ hợp sức), trễ như người đang gõ. Thách đấu -> bot nhắm người chơi; xin tha -> bot hiền có thể tha một lúc.
## Người chơi gõ được đọc từ ChatBox._messages (không sửa ChatBox). Lời lẽ không tục, không tên tiếng Trung.
## Thiết kế của game này.

static var current: OfflineBotChat = null

const BOT_GAP := Vector2(14.0, 24.0)
const GLOBAL_GAP := 1.6
const MAX_LINES := 70
const REPLY_MAX := 40
const NEAR_PX := 900.0

## Câu theo tình huống. Khoá tính cách: 0 Hiếu chiến, 1 Cẩn thận, 2 Thả diều, 3 Cơ hội; "*" = dùng chung.
const LINES := {
	"greet": {
		0: ["Hôm nay ai lên bảng trước đây?", "Tới đây, đánh cho đã tay!", "Đứng gần ta là xui đấy."],
		1: ["Chào chư vị, xin chỉ giáo.", "Mong mọi người nương tay.", "Chào cả nhà, đánh vui nhé."],
		2: ["Bắt được ta thì hẵng nói chuyện.", "Ta chạy nhanh lắm đấy nhé.", "Chào, hẹn gặp ở xa xa."],
		3: ["Cứ đánh nhau đi, ta xem.", "Chào... ta chỉ đi ngang thôi.", "Ai yếu thì cẩn thận nhé."],
	},
	"kill": {
		0: ["Quá dễ!", "Người tiếp theo!", "Về luyện thêm đi {v}!", "Một chiêu là đủ."],
		1: ["Đắc tội rồi, {v}.", "May mắn thôi.", "Thừa nhận, thừa nhận."],
		2: ["Đuổi theo ta làm gì, {v}?", "Thả diều là nghệ thuật!", "Chưa chạm được vạt áo ta đâu."],
		3: ["Cảm ơn đã đánh hộ nhé.", "Ngư ông đắc lợi!", "Nhặt mạng ngon ơ."],
	},
	"hurt": {
		0: ["Đau đấy!", "Được lắm, chờ đó!", "Có thế thôi à?"],
		1: ["Ối!", "Đòn nặng quá...", "Phải cẩn thận hơn."],
		2: ["Trúng rồi... lùi thôi.", "Ui da!", "Suýt nữa thì toi."],
		3: ["Ai đánh lén đấy?", "Đánh lén à, hèn thế!", "Ghi sổ rồi nhé."],
	},
	"retreat": {
		0: ["Đợi ta bơm máu rồi tính tiếp!", "Ta sẽ quay lại!", "Chạy chút thôi, đừng mừng."],
		1: ["Cứu với!", "Rút trước đã...", "Ai giúp ta với!"],
		2: ["Theo kịp thì giỏi.", "Tạm biệt nhé!", "Gió thổi, ta bay."],
		3: ["Đông quá, không chơi nữa.", "Đánh hội đồng à, chả đẹp.", "Để lần sau."],
	},
	"die": {
		"*": ["gg", "gg wp", "Thua rồi...", "Hẹn ván sau!", "Lần sau sẽ khác."],
	},
	"congrats": {
		"*": ["Chúc mừng {w}!", "gg, {w} giỏi thật.", "{w} xứng đáng thắng.", "Phục rồi, {w}."],
	},
	"winner": {
		"*": ["Còn mỗi ta đứng vững!", "gg cả nhà.", "Hẹn ván sau nhé mọi người."],
	},
}

## Trả lời người chơi theo từ khoá (so trên chữ đã bỏ dấu, chữ thường).
const KEYWORDS := {
	"mercy": ["tha", "dung danh", "xin tha", "tha cho", "dau hang", "hang roi", "ha tay"],
	"challenge": ["solo", "thach", "dam", "ra day", "danh nhau", "chien", "1 vs 1", "1v1", "lai day"],
	"insult": ["ga", "kem", "yeu", "ngu", "do", "non", "cui", "te"],
	"praise": ["gioi", "hay", "pro", "manh", "gg", "dinh", "kha lam"],
	"ally": ["team", "lien minh", "hop suc", "cung danh", "ban be", "ket ban"],
	"greet": ["chao", "hi", "hello", "xin chao", "alo", "hey"],
}
const REPLIES := {
	"greet": ["Chào {p}!", "Chào nhé {p}.", "À {p}, chào chào.", "Chào, đánh vui nha."],
	"challenge": {
		0: ["Tới luôn {p}!", "Được, ta chiều!", "Sợ gì, lên!"],
		1: ["Thôi được, xin chỉ giáo.", "Nếu {p} muốn thì ta tiếp."],
		2: ["Đuổi được ta thì đấu.", "Ra đây mà bắt ta này."],
		3: ["Để ta xem {p} còn bao máu đã...", "Hừm, được thôi."],
	},
	"mercy": {
		0: ["Tha? Không có chữ đó!", "Muộn rồi {p}!"],
		1: ["Thôi được, tha cho lần này.", "Được, ta không làm khó {p}."],
		2: ["Ta bận chạy, không rảnh đánh {p}.", "Đi đi, ta tha."],
		3: ["Tha cũng được... tạm thời.", "Hôm nay ta vui, tha đấy."],
	},
	"insult": ["Nói ít thôi, đánh đi!", "Để kết quả trả lời.", "Rồi sẽ biết ai yếu.", "Hừ, chờ đó."],
	"praise": ["Cảm ơn, {p} cũng khá đấy.", "Quá khen rồi.", "Hehe, luyện mãi mới được."],
	"ally": ["Ở đây ai cũng là địch cả.", "Hợp sức thì được, nhưng cuối cùng vẫn phải đấu.", "Liên minh? Để xem {p} thật lòng không."],
	"other": ["Hả?", "{p} nói gì thế?", "Đang bận, nói sau.", "Ừ ừ."],
}

var lines_total := 0
var replies_total := 0
var log: Array[String] = []          ## mọi câu bot đã nói (test / gỡ lỗi)
var _next_at := {}                    ## instance id bot -> giây được nói tiếp
var _global_next := 0.0
var _time := 0.0
var _seen_msgs := 0
var _pending: Array[Dictionary] = []  ## câu chờ gửi (trễ gõ phím) {at, bot, name, text}

static func ensure(parent: Node) -> OfflineBotChat:
	if current != null and is_instance_valid(current):
		return current
	var c := OfflineBotChat.new()
	c.name = "OfflineBotChat"
	parent.add_child(c)
	return c

func _enter_tree() -> void:
	current = self

func _exit_tree() -> void:
	if current == self:
		current = null

func _process(delta: float) -> void:
	_time += delta
	for i in range(_pending.size() - 1, -1, -1):
		var p: Dictionary = _pending[i]
		if _time >= float(p.at):
			_pending.remove_at(i)
			_emit(p.bot, str(p.name), str(p.text))
	_poll_player_chat()

# ---------------------------------------------------------------- bot nói theo tình huống

## Bot nói 1 câu loại `kind` (xác suất `chance`), có kiểm hạn mức. `vars`: {v: nạn nhân, w: người thắng}.
func event(bot: Node, kind: String, chance: float = 1.0, vars: Dictionary = {}, delay: float = 0.0) -> bool:
	if bot == null or not is_instance_valid(bot) or randf() >= chance:
		return false
	if lines_total >= MAX_LINES or _time < _global_next:
		return false
	var id := bot.get_instance_id()
	if _time < float(_next_at.get(id, 0.0)):
		return false
	var text := _pick(kind, _style_of(bot), vars)
	if text == "":
		return false
	lines_total += 1
	_next_at[id] = _time + randf_range(BOT_GAP.x, BOT_GAP.y)
	_global_next = _time + GLOBAL_GAP
	_queue(bot, _name_of(bot), text, delay)
	return true

## Nói thay 1 cái tên (bot đã chết / đã bị dọn khỏi map) — VD chúc mừng người thắng cuối trận.
func say_as(speaker_name: String, kind: String, vars: Dictionary = {}, delay: float = 0.0) -> void:
	if lines_total >= MAX_LINES:
		return
	var text := _pick(kind, -1, vars)
	if text == "":
		return
	lines_total += 1
	_queue(null, speaker_name, text, delay)

## Hết trận: vài bot chúc mừng người thắng (người chơi hoặc bot cuối cùng).
func match_over(winner_name: String, speakers: Array, player_won: bool) -> void:
	var n := 0
	speakers.shuffle()
	for sp in speakers:
		if n >= 3:
			break
		var nm := str(sp)
		if nm == winner_name or nm == "":
			continue
		say_as(nm, "congrats", {"w": winner_name}, 0.6 + n * randf_range(0.8, 1.6))
		n += 1
	if not player_won and winner_name != "":
		say_as(winner_name, "winner", {}, 0.3)

func _pick(kind: String, style: int, vars: Dictionary) -> String:
	var table = LINES.get(kind, null)
	if table == null:
		return ""
	var arr: Array = (table as Dictionary).get(style, (table as Dictionary).get("*", []))
	if arr.is_empty():
		arr = (table as Dictionary).values()[0]
	return _fill(str(arr[randi() % arr.size()]), vars)

static func _fill(text: String, vars: Dictionary) -> String:
	for k in vars.keys():
		text = text.replace("{%s}" % k, str(vars[k]))
	return text

static func _style_of(bot: Node) -> int:
	return int(bot.get("style")) if bot != null and is_instance_valid(bot) and bot.get("style") != null else 1

static func _name_of(bot: Node) -> String:
	if bot is PkBot and (bot as PkBot).profile != null:
		return (bot as PkBot).profile.display_name
	return str(bot.name)

func _queue(bot: Node, speaker: String, text: String, delay: float) -> void:
	if delay <= 0.0:
		_emit(bot, speaker, text)
	else:
		_pending.append({"at": _time + delay, "bot": bot, "name": speaker, "text": text})

## Hiện 1 câu: dòng kênh Gần trong khung chat + bong bóng trên đầu bot. Không đụng mạng.
func _emit(bot: Variant, speaker: String, text: String) -> void:
	log.append("%s: %s" % [speaker, text])
	print("[BOT CHAT] %s: %s" % [speaker, text])
	var cb := ChatBox.current
	if cb != null and is_instance_valid(cb) and cb._log != null:
		cb.add_line(ChatBox.format_line(str(ChatServer.NEAR), ChatBox._esc(speaker), ChatBox._esc(text)), false, ChatServer.NEAR)
	if bot != null and is_instance_valid(bot) and bot is Node2D:
		ChatBubble.show_on(bot as Node2D, speaker, text)

# ---------------------------------------------------------------- người chơi gõ -> bot trả lời

## Đọc tin mới của người chơi trong ChatBox (kênh Gần, đúng tên người chơi).
func _poll_player_chat() -> void:
	var cb := ChatBox.current
	if cb == null or not is_instance_valid(cb):
		return
	var msgs: Array = cb._messages
	if msgs.size() < _seen_msgs:
		_seen_msgs = 0
	var me := GameManager.local_profile.display_name if GameManager.local_profile != null else ""
	while _seen_msgs < msgs.size():
		var m: Dictionary = msgs[_seen_msgs]
		_seen_msgs += 1
		if bool(m.get("is_system", false)) or int(m.get("channel", -1)) != ChatServer.NEAR or me == "":
			continue
		var plain := _strip_bbcode(str(m.get("text", "")))
		var prefix := me + ": "
		if not plain.begins_with(prefix):
			continue
		player_said(plain.substr(prefix.length()))

static func _strip_bbcode(s: String) -> String:
	var img := RegEx.new()
	img.compile("\\[img[^\\]]*\\].*?\\[/img\\]")   ## biểu tượng kênh: bỏ cả đường dẫn ảnh
	var re := RegEx.new()
	re.compile("\\[(?!lb\\])[^\\]]*\\]")
	return re.sub(img.sub(s, "", true), "", true).replace("[lb]", "[").strip_edges()

## Người chơi nói `text`: bot được gọi tên trả lời (không thì bot gần nhất), tối đa 2 bot.
func player_said(text: String) -> void:
	var player := get_tree().get_first_node_in_group("player") as Node2D
	var norm := fold(text)
	var kind := classify(norm)
	var called: Array = []
	var near: Array = []
	for n in get_tree().get_nodes_in_group(&"enemies"):
		if not (n is OfflineBot) or not is_instance_valid(n) or (n as OfflineBot).is_dead():
			continue
		var b := n as OfflineBot
		var nm := fold(_name_of(b))
		if nm.length() >= 3 and norm.contains(nm):
			called.append(b)
		elif player != null and VltkMath.ground_of(b).distance_to(VltkMath.ground_of(player)) < NEAR_PX:
			near.append(b)
	var responders: Array = called
	if responders.is_empty() and not near.is_empty():
		near.sort_custom(func(a, c): return VltkMath.ground_of(a).distance_to(VltkMath.ground_of(player)) < VltkMath.ground_of(c).distance_to(VltkMath.ground_of(player)))
		responders = [near[0]]
		if near.size() > 1 and kind in ["greet", "challenge"] and randf() < 0.5:
			responders.append(near[1])
	var pname := GameManager.local_profile.display_name if GameManager.local_profile != null else "bạn"
	var i := 0
	for b in responders.slice(0, 2):
		if replies_total >= REPLY_MAX:
			break
		var reply := _reply_text(kind, _style_of(b), pname)
		replies_total += 1
		## trễ như đang gõ: nghĩ 0,6-1,4 giây + ~0,05 giây mỗi chữ
		var delay := randf_range(0.6, 1.4) + reply.length() * 0.05 + i * randf_range(0.6, 1.2)
		_queue(b, _name_of(b), reply, delay)
		_react(b, kind, player)
		i += 1

func _reply_text(kind: String, style: int, pname: String) -> String:
	var t = REPLIES.get(kind, REPLIES["other"])
	var arr: Array = (t as Dictionary).get(style, (t as Dictionary).values()[0]) if t is Dictionary else t
	return _fill(str(arr[randi() % arr.size()]), {"p": pname})

## Lời nói có tác dụng: thách đấu -> bot nhắm người chơi; xin tha -> bot Cẩn thận / Thả diều / Cơ hội tha 15 giây.
static func _react(b: OfflineBot, kind: String, player: Node2D) -> void:
	if player == null:
		return
	if kind == "challenge" and b.goal != OfflineBot.Goal.FLEE:
		b.challenge_until = b._time + 12.0
		b._set_target(player)
	elif kind == "mercy" and b.style != OfflineBot.Style.AGGRESSIVE:
		b.spare_player_until = b._time + 15.0
		if b.target == player:
			b.target = null

static func classify(norm: String) -> String:
	var words := (" " + norm + " ")
	for kind in ["mercy", "challenge", "ally", "insult", "praise", "greet"]:
		for kw in KEYWORDS[kind]:
			var k := str(kw)
			## từ ngắn (ga, do, te, hi...) phải đứng riêng thành 1 từ
			if k.length() <= 3:
				if words.contains(" " + k + " ") or words.contains(" " + k + "?") or words.contains(" " + k + "!"):
					return kind
			elif norm.contains(k):
				return kind
	return "other"

## Bỏ dấu tiếng Việt + chữ thường (người chơi hay gõ không dấu).
static func fold(s: String) -> String:
	const FROM := "àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ"
	const TO := "aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd"
	var low := s.to_lower()
	var out := ""
	for ch in low:
		if ch.unicode_at(0) >= 0x300 and ch.unicode_at(0) <= 0x36F:
			continue   ## dấu tổ hợp (chữ dựng sẵn kiểu NFD)
		var i := FROM.find(ch)
		out += TO[i] if i >= 0 else ch
	return out
