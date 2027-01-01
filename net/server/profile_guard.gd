class_name ProfileGuard
extends RefCounted
## Luật server cho dữ liệu nhân vật khi chơi online (B3):
##   - CẤP + KINH NGHIỆM do server tính (giết quái) — game gửi gì cũng không đổi được.
##   - ĐIỂM TIỀM NĂNG / ĐIỂM KỸ NĂNG: game được cộng điểm, nhưng tổng điểm đã dùng + điểm còn lại không được vượt số điểm cấp
##     hiện tại cho phép; sai thì giữ bản của server.
##   - Trần sát thương 1 đòn = sát thương tối đa của skill mạnh nhất nhân vật đã học (tính bằng đúng công thức chiêu của game)
##     x chí mạng x dư 20% — số báo lên vượt trần bị cắt.
##   - ĐỒ: mỗi món có uid; game chỉ được sắp xếp / mặc / tháo / cất rương / khoá / đặt giá những món server đã biết
##     (chỉ số món giữ đúng bản server), được bỏ bớt món, KHÔNG được thêm món lạ hay nhân bản (1 uid xuất hiện 2 lần).
##   - TIỀN: lượng + tiền rương không được nhiều hơn bản server; nguyên bảo không tăng. Tiền / đồ mới chỉ đến từ server
##     (nhặt đồ rơi, giao dịch, bày bán).
## Phần còn lại (thanh skill, cài đặt, khoá bảo vệ...) tin game.

## Chí mạng VLTK x2; để dư thêm cho các hệ số chưa tính (đòn chí tử, cộng dồn hiệu ứng).
const CRIT_MULT := 3.0
const TOLERANCE := 1.2
const MIN_CAP := 300.0

## Gộp dữ liệu game gửi lên vào bản của server.
## Khoá bảo vệ (server_data đang khoá): đổi rương thì bác cả phần đồ + tiền (khoá "_locked_reverted" = true, server gửi bản chuẩn
## xuống); món bán cho NPC không được cộng tiền; không nhận đồ Hiệu thuốc mua mới.
## pending_gold = tiền server đã cho (nhặt...) mà game CHƯA xác nhận: game được phép có ít hơn server đúng phần đó.
## Kết quả có khoá "_money_from_server" = true nếu tiền của game bị bác (đã dùng tiền server — server đã gồm mọi khoản cho).
## trust = chế độ phát triển (GAME_DEV_TRUST_CLIENT=1): nhận cấp / đồ / tiền / điểm / phái game gửi (nút TEST lên cấp, tạo đồ) —
## chỉ giữ phần server tự quản (bang, hảo hữu, PK, khoá bảo vệ, tên). KHÔNG bật trên máy chủ thật.
static func merge(server_data: Dictionary, client_data: Dictionary, pending_gold := 0, trust := false) -> Dictionary:
	var merged := client_data.duplicate(true)
	## Đồ web Admin tặng chưa sinh: chỉ server giữ (game không được tự thêm / xoá hàng chờ).
	merged["admin_grants"] = server_data.get("admin_grants", []).duplicate(true)
	## Chợ online nằm ở MarketServer — hàng treo offline trong hồ sơ không được mang lên server.
	merged["market"] = []
	## Giữ custom_avatar: nếu bản gửi lên rỗng mà server đã có ảnh -> giữ bản server (tránh bị xóa nhầm)
	if str(merged.get("custom_avatar", "")).strip_edges() == "" and server_data.has("custom_avatar") and str(server_data["custom_avatar"]).strip_edges() != "":
		merged["custom_avatar"] = server_data["custom_avatar"]
	## Giữ gm_aura_state nếu server đã có mà bản client gửi lên là 0 / rỗng
	if int(merged.get("gm_aura_state", 0)) == 0 and int(server_data.get("gm_aura_state", 0)) > 0:
		merged["gm_aura_state"] = int(server_data["gm_aura_state"])
	## stage_stars: giữ lại và hợp nhất số sao đã đạt của các ải
	if server_data.has("stage_stars") and server_data["stage_stars"] is Dictionary:
		var server_stars: Dictionary = server_data["stage_stars"]
		var client_stars: Dictionary = merged.get("stage_stars", {}) if merged.get("stage_stars") is Dictionary else {}
		var merged_stars := server_stars.duplicate()
		for stage_id in client_stars:
			merged_stars[stage_id] = maxi(int(merged_stars.get(stage_id, 0)), int(client_stars[stage_id]))
		merged["stage_stars"] = merged_stars
	## Ủy thác: mốc giờ + báo cáo chỉ server ghi (kể cả chế độ dev) — game sửa mốc lùi = EXP ủy thác ảo.
	merged["uy_thac_seen"] = int(server_data.get("uy_thac_seen", 0))
	merged["uy_thac_report"] = (server_data["uy_thac_report"] as Dictionary).duplicate() if server_data.get("uy_thac_report") is Dictionary else {}
	merged["uy_thac_bank"] = (server_data["uy_thac_bank"] as Dictionary).duplicate() if server_data.get("uy_thac_bank") is Dictionary else {}
	## Sự kiện năm: bộ đếm số lần dùng / ép (giới hạn + thưởng mốc) chỉ server ghi (gói C_EVENT).
	merged["event_counters"] = (server_data["event_counters"] as Dictionary).duplicate() if server_data.get("event_counters") is Dictionary else {}
	## Quân Nhu Quan đổi điểm Tống Kim: điểm tuần / đã đổi EXP / đã nhận thưởng top chỉ server ghi (gói C_SONGJIN, battle server).
	merged["songjin_week"] = (server_data["songjin_week"] as Dictionary).duplicate() if server_data.get("songjin_week") is Dictionary else {}
	## Thịt Sơn Trang: chỉ server cộng / trừ (MeatExchange, gói C_ITEM_OP meat_add / meat_exchange).
	merged["farm_meat"] = (server_data["farm_meat"] as Dictionary).duplicate() if server_data.get("farm_meat") is Dictionary else {}
	if trust:
		for k in ["name", "server_seen", "starter_kit", "guild", "guild_join_after", "security_hash", "security_locked", "friends", "pk_value", "songjin_points", "pk_points"]:
			if server_data.has(k):
				merged[k] = server_data[k]
		if not client_data.has("camp") and server_data.has("camp"):
			merged["camp"] = server_data["camp"]
		## Phái chỉ thêm, không mất: bản game cũ (nạp danh sách nhân vật trước khi server lưu xong) không được xoá phái đã vào.
		if str(server_data.get("sect_id", "")) != "" and str(merged.get("sect_id", "")) == "":
			for k in ["sect_id", "sect_name", "element"]:
				if server_data.has(k):
					merged[k] = server_data[k]
		merged["_money_from_server"] = false
		return merged
	for k in ["level", "exp", "name", "gender", "lead_level", "lead_exp", "server_seen", "starter_kit",
			"guild", "guild_join_after", "camp", "security_hash", "security_locked", "friends", "pk_value", "songjin_points", "pk_points"]:
		if server_data.has(k):
			merged[k] = server_data[k]
	## Chỉ số TEST (nút TEST, bản debug): máy chủ thật không bao giờ nhận từ người chơi thường.
	merged["test_attribs"] = (server_data.get("test_attribs", {}) as Dictionary).duplicate() if server_data.get("test_attribs") is Dictionary else {}
	var level := clampi(int(server_data.get("level", 1)), 1, PlayerProfile.MAX_LEVEL)
	merged.erase("nation")   ## bỏ phe Tống / Kim cố định (bản lưu cũ còn khoá này)
	_guard_sect(server_data, merged, level)
	var fresh := PlayerProfile.from_dict(merged)
	if not _potential_ok(fresh, level):
		for k in ["strength", "dexterity", "vitality", "energy", "potential_points"]:
			if server_data.has(k):
				merged[k] = server_data[k]
	if not _skills_ok(fresh, level):
		for k in ["skill_levels", "skill_points"]:
			if server_data.has(k):
				merged[k] = server_data[k]
	## Khoá bảo vệ đang bật (theo bản server): rương đóng băng, bán NPC không ra tiền, không nhận đồ mua mới.
	var locked := _security_locked(server_data)
	merged["_locked_reverted"] = false
	if locked and _storage_changed(server_data, merged):
		for k in ["inventory", "equipment", "storage", "gold", "storage_gold", "storage_extra"]:
			if server_data.has(k):
				merged[k] = server_data[k].duplicate(true) if (server_data[k] is Array or server_data[k] is Dictionary) else server_data[k]
		merged["_locked_reverted"] = true
	var sold_gold := _guard_items(server_data, merged, locked)
	if locked:
		sold_gold = 0
	merged["active_states"] = _guard_active_states(server_data, client_data, merged)
	merged["_money_from_server"] = _guard_money(server_data, merged, pending_gold, sold_gold)
	return merged

## Khoá bảo vệ của bản server: có mật khẩu và đang khoá (SecurityLock.is_locked trên dữ liệu thô).
static func _security_locked(data: Dictionary) -> bool:
	return bool(data.get("security_locked", false)) and str(data.get("security_hash", "")) != ""

static func _uid_set(list: Variant) -> Dictionary:
	var out := {}
	if list is Array:
		for it in list:
			if it is Dictionary:
				out[str(it.get("uid", ""))] = true
	return out

## Game gửi lên có đổi rương (đồ cất/lấy, tiền rương, số rương mở rộng) so với bản server không.
static func _storage_changed(server_data: Dictionary, client_data: Dictionary) -> bool:
	if int(client_data.get("storage_gold", 0)) != int(server_data.get("storage_gold", 0)):
		return true
	if int(client_data.get("storage_extra", 0)) != int(server_data.get("storage_extra", 0)):
		return true
	var s := _uid_set(server_data.get("storage", []))
	var c := _uid_set(client_data.get("storage", []))
	return s.size() != c.size() or not s.keys().all(func(u: String) -> bool: return c.has(u))

static func _count_misc_in_inv(data: Dictionary) -> Dictionary:
	var counts := {}
	for it in data.get("inventory", []):
		if it is Dictionary:
			var mid := str(it.get("mid", it.get("misc_id", "")))
			if mid != "":
				counts[mid] = int(counts.get(mid, 0)) + maxi(1, int(it.get("count", 1)))
	return counts

static func _guard_active_states(server_data: Dictionary, client_data: Dictionary, merged: Dictionary) -> Array:
	var server_by_src := {}
	var s_states: Variant = server_data.get("active_states", [])
	if s_states is Array:
		for st in s_states:
			if st is Dictionary and str(st.get("source_id", "")) != "" and float(st.get("time", 0.0)) > 0.0:
				server_by_src[str(st["source_id"])] = st
	var s_counts := _count_misc_in_inv(server_data)
	var m_counts := _count_misc_in_inv(client_data)
	var out: Array = []
	var seen := {}
	var c_states: Variant = merged.get("active_states", [])
	if c_states is Array:
		for st in c_states:
			if not st is Dictionary:
				continue
			var src := str(st.get("source_id", ""))
			var rem := float(st.get("time", 0.0))
			if src == "" or rem <= 0.0 or seen.has(src):
				continue
			if server_by_src.has(src):
				var sst: Dictionary = server_by_src[src]
				var copy := sst.duplicate(true)
				copy["time"] = clampf(rem, 0.0, float(sst.get("time", rem)) + 1.0)
				if float(copy["time"]) > 0.0:
					out.append(copy)
					seen[src] = true
				continue
			var mid := str(st.get("misc_id", ""))
			if not PotionEffect.SPECIAL_ITEM_EFFECTS.has(mid):
				continue
			var cfg: Dictionary = PotionEffect.SPECIAL_ITEM_EFFECTS[mid]
			if not cfg.has("effects"):
				continue
			if int(s_counts.get(mid, 0)) <= int(m_counts.get(mid, 0)):
				continue
			var attribs := {}
			var max_sec := 0.0
			for e in cfg["effects"]:
				attribs[str(e[0])] = [int(e[1]), 0, 0]
				max_sec = maxf(max_sec, float(e[2]) / PotionEffect.GAME_FPS)
			if max_sec <= 0.0 or attribs.is_empty():
				continue
			var rec := ItemDatabase.get_misc(mid)
			out.append({
				"source_id": src,
				"misc_id": mid,
				"attribs": attribs,
				"time": minf(rem, max_sec),
				"duration": max_sec,
				"name": str(rec.get("name", st.get("name", ""))),
				"state_id": int(cfg.get("state_id", 0)),
			})
			seen[src] = true
			s_counts[mid] = int(s_counts[mid]) - 1
	return out

## Môn phái + hệ: game chỉ được GIA NHẬP 1 lần (server thấy Vô Môn Phái + đủ PlayerProfile.NEWBIE_LEVEL + phái đúng hệ đã chọn
## lúc tạo nhân vật); còn lại giữ bản server. Hệ luôn theo server.
static func _guard_sect(server_data: Dictionary, merged: Dictionary, level: int) -> void:
	var s_sect := SectRegistry.get_by_id(str(server_data.get("sect_id", "")))
	var s_element := int(s_sect.element) if s_sect else int(server_data.get("element", -1))
	merged["element"] = s_element
	var want := SectRegistry.get_by_id(str(merged.get("sect_id", "")))
	var gender_ok := want != null and (want.required_gender < 0 or want.required_gender == int(merged.get("gender", server_data.get("gender", 0))))
	var join_ok := s_sect == null and want != null and level >= PlayerProfile.NEWBIE_LEVEL and s_element >= 0 and int(want.element) == s_element and gender_ok
	if join_ok:
		merged["sect_name"] = want.sect_name
		return
	merged["sect_id"] = server_data.get("sect_id", "")
	merged["sect_name"] = server_data.get("sect_name", PlayerProfile.NO_SECT_NAME)

## Bỏ khỏi bản game gửi những món có uid trong `gone` (đã giao đi) mà bản server (`known`) không còn giữ.
## Món đã quay về qua giao dịch khác (server có lại) thì giữ nguyên. Trả bản sao, không sửa `client_data`.
static func strip_items(client_data: Dictionary, gone: Dictionary, known: Dictionary) -> Dictionary:
	var out := client_data.duplicate(true)
	var drop := func(it: Variant) -> bool:
		if not it is Dictionary:
			return false
		var uid := str(it.get("uid", ""))
		return gone.has(uid) and not known.has(uid)
	for key in ["inventory", "storage"]:
		if out.get(key) is Array:
			var list := []
			for it in out[key]:
				if not drop.call(it):
					list.append(it)
			out[key] = list
	if out.get("equipment") is Dictionary:
		var eq := {}
		for k in out.equipment:
			if not drop.call(out.equipment[k]):
				eq[k] = out.equipment[k]
		out["equipment"] = eq
	return out

## Mọi món đồ trong hồ sơ (túi, trang bị, rương) theo uid.
static func items_by_uid(data: Dictionary) -> Dictionary:
	var out := {}
	for it in data.get("inventory", []):
		out[str(it.get("uid", ""))] = it
	var eq = data.get("equipment", {})
	if eq is Dictionary:
		for k in eq:
			out[str(eq[k].get("uid", ""))] = eq[k]
	for it in data.get("storage", []):
		out[str(it.get("uid", ""))] = it
	out.erase("")
	return out

## Giữ lại món server biết (lấy chỉ số từ bản server, chỉ nhận vị trí / khoá / giá từ game), bỏ món lạ / trùng uid.
## Trả về tổng giá trị tiền Lượng bán được (sold_gold) từ những món hợp lệ đã bị người chơi bán/xóa khỏi túi.
static func _guard_items(server_data: Dictionary, merged: Dictionary, locked := false) -> int:
	var known := items_by_uid(server_data)
	var seen := {}
	var fix := func(it: Variant) -> Variant:
		if not it is Dictionary:
			return null
		var uid := str(it.get("uid", ""))
		if uid == "":
			uid = ItemInstance.new_uid()
			it["uid"] = uid
		if seen.has(uid):
			return null
		seen[uid] = true
		if not known.has(uid):
			var mid := str(it.get("mid", it.get("misc_id", "")))
			if not locked and mid != "" and PotionShop.all_items().has(mid):   ## khoá bảo vệ: không nhận đồ mua mới
				var gen := ItemGenerator.generate_misc(mid)
				if gen != null:
					var out: Dictionary = gen.to_dict()
					out["uid"] = uid
					out["count"] = clampi(int(it.get("count", 1)), 1, ItemDatabase.max_stack(mid))
					for k in ItemInstance.OWNER_FIELDS:
						if it.has(k):
							out[k] = it[k]
					_guard_lock({}, out)
					return out
			return null
		var out: Dictionary = (known[uid] as Dictionary).duplicate(true)
		for k in ItemInstance.OWNER_FIELDS:
			if it.has(k):
				out[k] = it[k]
		_guard_lock(known[uid], out)
		if int(out.get("bind", 0)) & 1:   ## vật phẩm khoá giao dịch: không được đặt giá bày bán
			out["price"] = 0
		return out
	## Đồ đang mặc xét TRƯỚC: uid trùng giữa trang bị và túi thì giữ bản đang mặc, bỏ bản trong túi.
	var eq = merged.get("equipment", {})
	var new_eq := {}
	if eq is Dictionary:
		for k in eq:
			var v = fix.call(eq[k])
			if v != null:
				new_eq[k] = v
	merged["equipment"] = new_eq
	for key in ["inventory", "storage"]:
		var list := []
		for it in merged.get(key, []):
			var v = fix.call(it)
			if v != null:
				list.append(v)
		merged[key] = list
	var sold_value := 0
	for uid in known:
		if not seen.has(uid):
			var it_dict: Dictionary = known[uid]
			var inst := ItemInstance.from_dict(it_dict)
			if inst.can_sell():
				sold_value += inst.get_sale_price()
	return sold_value

## Khoá món đồ (KLockItem): khoá thì được ngay; mở khoá phải chờ đủ ITEM_UNLOCK_SECONDS rồi mới thành tự do; khoá vĩnh viễn /
## gắn nhân vật không đổi được. Game gửi chuyển trạng thái sai thì giữ trạng thái của server.
static func _guard_lock(server_item: Dictionary, out: Dictionary) -> void:
	var s_lock := int(server_item.get("lock", ItemInstance.LOCK_NORMAL))
	var s_at := int(server_item.get("unlock_at", 0))
	var c_lock := int(out.get("lock", s_lock))
	var c_at := int(out.get("unlock_at", 0))
	var now := SecurityLock.now()
	var ok := false
	match s_lock:
		ItemInstance.LOCK_NORMAL:
			ok = c_lock in [ItemInstance.LOCK_NORMAL, ItemInstance.LOCK_LOCKED]
		ItemInstance.LOCK_LOCKED:
			ok = c_lock == ItemInstance.LOCK_LOCKED \
				or (c_lock == ItemInstance.LOCK_UNLOCKING and c_at >= now + SecurityLock.ITEM_UNLOCK_SECONDS - 600)
		ItemInstance.LOCK_UNLOCKING:
			if c_lock == ItemInstance.LOCK_UNLOCKING:
				out["unlock_at"] = s_at       ## không rút ngắn thời gian chờ
				ok = true
			else:
				ok = c_lock == ItemInstance.LOCK_LOCKED or (c_lock == ItemInstance.LOCK_NORMAL and now >= s_at)
	if not ok:
		out["lock"] = s_lock
		out["unlock_at"] = s_at

## Tổng giá mở thêm rương từ `from_extra` lên `to_extra` (StorageService.extra_box_cost).
static func box_cost(from_extra: int, to_extra: int) -> int:
	var cost := 0
	for k in range(from_extra, to_extra):
		cost += StorageService.EXPAND_COST_BASE * (k + 1)
	return cost

static func _guard_money(server_data: Dictionary, merged: Dictionary, pending_gold: int, sold_gold: int = 0) -> bool:
	var s_total := int(server_data.get("gold", 0)) + int(server_data.get("storage_gold", 0))
	var gold := int(merged.get("gold", 0))
	var bank := int(merged.get("storage_gold", 0))
	## Mở thêm rương phải trả tiền: số rương tăng thì tổng tiền phải giảm ít nhất bằng giá mở.
	var s_extra := int(server_data.get("storage_extra", 0))
	var c_extra := clampi(int(merged.get("storage_extra", s_extra)), 0, StorageService.MAX_EXTRA_BOXES)
	var cost := box_cost(s_extra, c_extra) if c_extra > s_extra else 0
	if c_extra < s_extra:
		c_extra = s_extra   ## không tự bớt rương (đồ trong rương có thể mất chỗ)
	var max_allowed := s_total - pending_gold - cost + sold_gold
	if gold + bank > max_allowed:
		c_extra = s_extra
		cost = 0
		max_allowed = s_total - pending_gold + sold_gold
	merged["storage_extra"] = c_extra
	var rejected := gold < 0 or bank < 0 or gold > 2_000_000_000 or bank > 2_000_000_000 or gold + bank > max_allowed
	if rejected:
		merged["gold"] = server_data.get("gold", 0)
		merged["storage_gold"] = server_data.get("storage_gold", 0)
	if int(merged.get("jade", 0)) < 0:
		merged["jade"] = 0
	if int(merged.get("xu", 0)) < 0:
		merged["xu"] = 0
	return rejected

## Điểm tiềm năng hợp lệ: đã cộng + còn lại <= điểm khởi đầu + 5 x (cấp - 1), không âm.
static func _potential_ok(p: PlayerProfile, level: int) -> bool:
	var start: Array = p.get_start_stats()
	var spent := (p.strength - int(start[0])) + (p.dexterity - int(start[1])) + (p.vitality - int(start[2])) + (p.energy - int(start[3]))
	var budget := PlayerProfile.new().potential_points + PlayerProfile.POTENTIAL_POINTS_PER_LEVEL * (level - 1)
	return p.potential_points >= 0 and spent >= 0 and spent + p.potential_points <= budget

## Điểm kỹ năng hợp lệ: tổng cấp skill mua bằng điểm + còn lại <= điểm khởi đầu + 1 x (cấp - 1), không vượt cấp tối đa từng skill.
static func _skills_ok(p: PlayerProfile, level: int) -> bool:
	var sect := SectRegistry.get_by_id(p.sect_id)
	if sect == null:
		return p.skill_levels.is_empty()
	var by_id := {}
	for s in sect.skills:
		by_id[s.id] = s
	var spent := 0
	for id in p.skill_levels:
		var skill: SkillDefinition = by_id.get(id)
		var lv := int(p.skill_levels[id])
		if skill == null or lv < 0 or lv > skill.max_level:
			return false
		if not skill.practice_only:
			spent += lv
	var budget := PlayerProfile.new().skill_points + PlayerProfile.SKILL_POINTS_PER_LEVEL * (level - 1)
	return p.skill_points >= 0 and spent + p.skill_points <= budget

## Nhân vật MỚI (chưa qua server lần nào): dữ liệu do game tạo lúc "Tạo nhân vật" — chỉ giữ phần ngoại hình / cài đặt,
## phần kinh tế về đúng khởi đầu (cấp 1, không tiền, không đồ, điểm mặc định). Chặn tạo nhân vật kèm sẵn tiền / đồ.
static func sanitize_new(data: Dictionary) -> Dictionary:
	var src := PlayerProfile.from_dict(data)
	var fresh := PlayerProfile.new()
	fresh.display_name = src.display_name
	fresh.gender = src.gender
	fresh.choose_element(src.get_element())
	## Phái đã chọn ở Character Hub ngay sau khi tạo (nhân vật mới bắt đầu ở StarterKit.START_LEVEL): giữ nếu đúng hệ + nhận giới tính.
	var sect := SectRegistry.get_by_id(src.sect_id)
	if sect != null and sect.element == fresh.get_element() and fresh.gender_fits(sect):
		fresh.set_sect(sect)
	fresh.camp = -1   ## phe do server tính (Tân thủ -> phái -> bang); không nhận phe game tự đặt lúc tạo nhân vật
	fresh.riding = src.riding
	fresh.skill_settings = src.skill_settings
	fresh.gm_aura_state = src.gm_aura_state
	fresh.server_seen = 1
	fresh.da_tau = src.da_tau.duplicate(true)
	return fresh.to_dict()

class _Caster extends Node2D:
	var combat_stats: CombatantStats

## Tốc chạy gốc của nhân vật (Player.SPEED, px/giây) — server không nạp player.gd nên ghi lại ở đây; đổi bên kia thì đổi theo.
const PLAYER_BASE_SPEED := 150.0
## Dư cho trễ mạng / gói dồn + buff tốc chạy tạm thời (bùa) không nằm trong hồ sơ.
const SPEED_TOLERANCE := 1.3

## Tốc độ di chuyển tối đa server chấp nhận cho nhân vật này (px/giây): tốc chạy thật (trang bị, ngựa, chỉ số TEST — fastwalkrun_p)
## có dư; không thấp hơn GameServer.MAX_SPEED (lao chiêu / nhảy không phụ thuộc tốc chạy).
## Tốc độ đánh / xuất chiêu (attackspeed_v / castspeed_v) của nhân vật -> c.attack_speed / c.cast_speed (GameServer._cast_allowed).
## `c` là GameServer.Conn (để không kiểu tránh phụ thuộc vòng).
static func refresh_cast_speed(c) -> void:
	if c.profile == null:
		return
	var st: CombatantStats = c.profile.get_combat_stats()
	c.attack_speed = st.attack_speed
	c.cast_speed = st.cast_speed

## Skill của phái nhân vật theo SkillId gốc (gói C_CAST gửi vltk_skill_id); null = không có / không phải skill phái.
static func skill_by_vltk_id(profile: PlayerProfile, vltk_id: int) -> SkillDefinition:
	if profile == null or vltk_id <= 0:
		return null
	var sect := SectRegistry.get_by_id(profile.sect_id)
	if sect == null:
		return null
	for skill in sect.skills:
		if skill.vltk_skill_id == vltk_id:
			return skill
	return null

static func max_speed(profile: PlayerProfile) -> float:
	var run := PLAYER_BASE_SPEED * (1.0 + profile.get_combat_stats().move_speed_p / 100.0)
	return maxf(GameServer.MAX_SPEED, run * SPEED_TOLERANCE)

## Sát thương tối đa 1 đòn (đã nhân chí mạng + dư) của nhân vật — dùng làm trần cho C_DAMAGE.
static func max_hit(profile: PlayerProfile) -> float:
	var sect := SectRegistry.get_by_id(profile.sect_id)
	## _resolve_stats đọc hồ sơ qua GameManager.local_profile -> đặt tạm hồ sơ của người này (server chạy 1 luồng).
	var prev := GameManager.local_profile
	GameManager.local_profile = profile
	var ctrl := SectSkillController.new()
	ctrl.setup(sect)
	var caster := _Caster.new()
	caster.combat_stats = profile.get_combat_stats()
	var best := 0.0
	var skills: Array[SkillDefinition] = []
	if sect:
		skills.assign(sect.skills)
	skills.append(load(SectRegistry.BASIC_ATTACK_PATH))          ## Vô Môn Phái vẫn đánh thường
	skills.append(load(SectRegistry.BASIC_ATTACK_RANGED_PATH))
	for skill in skills:
		if skill == null or not ctrl.is_skill_usable(skill):   ## nạp hỏng (thiếu file trong gói server): bỏ qua, không dừng cả hàm
			continue
		var st: ResolvedSkillStats = ctrl._resolve_stats(skill, caster)
		var hit := maxf(st.damage, st.damage_max)
		for v in st.extra_damage_ranges.values():
			hit += float((v as Vector2i).y)
		best = maxf(best, hit)
	GameManager.local_profile = prev
	ctrl.free()
	caster.free()
	return maxf(MIN_CAP, best * CRIT_MULT * TOLERANCE)

## Kinh nghiệm nhận được khi góp `share_percent` sát thương hạ quái (luật KPlayer::AddSelfExp gốc).
static func exp_for_kill(player_level: int, monster_data: Dictionary, monster_level: int, share_percent: int) -> int:
	var base := MonsterData.stat_at_level(monster_data, "exp", monster_level)
	if base <= 0:
		return 0
	var shared := maxi(1, base * clampi(share_percent, 1, 100) / 100)
	return ExpRules.self_exp(player_level, monster_level, shared)
