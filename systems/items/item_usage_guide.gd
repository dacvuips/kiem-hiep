extends RefCounted
class_name ItemUsageGuide
## HƯỚNG DẪN "CÁCH DÙNG" cho vật phẩm KHÔNG phải trang bị (thuốc, Tiên Thảo Lộ, Phúc Duyên, Huyền Tinh, khoáng, nguyên liệu
## sự kiện, lệnh bài, rương...) — nút "Cách dùng" trong khung chi tiết (ItemDetailPopup) mở ItemUsageGuidePopup với nội dung này.
## Mục tiêu: người chơi mới bấm vào là biết món này để làm gì, dùng thế nào, kết hợp với gì, lấy ở đâu.
##
## Nguồn nội dung (ghép theo thứ tự, mục sau chỉ bổ sung phần mục trước chưa có):
##   1. data/items/usage_guides.json — viết tay cho món quan trọng (theo đúng luật đang chạy trong game: ItemConsumer, Compound,
##      PotionEffect, UyThac...). Sửa nội dung ở file này, không cần sửa code.
##   2. Sự kiện năm (SeasonalEvents): hộp sự kiện, nguyên liệu (công thức nào dùng), món dùng được, thành phẩm, nguồn rơi.
##   3. Thuốc (effects): công năng từ thuộc tính hiệu ứng; thuốc Tống Kim chỉ dùng trong chiến trường.
##   4. Ép đồ (Compound): món làm vật phẩm phụ, Đồ phổ Hoàng Kim.
##   5. Hành vi dùng thật của ItemConsumer (nút Dùng / nút đặc biệt) và nhóm theo tên / nguồn — món còn lại.
## Luôn kèm phần "Lưu ý" tính theo chính món đó (chồng, bán, khoá, hạn dùng).

const PATH := "res://data/items/usage_guides.json"

const C_HEAD := "f5c842"     ## tiêu đề mục
const C_TEXT := "dcdccc"
const C_MUTED := "8a8f8a"
const C_KEY := "8fd3ff"      ## tên vật phẩm / nút
const C_WARN := "ffa04d"

static var _by_id: Dictionary = {}
static var _loaded := false

static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		push_warning("ItemUsageGuide: thiếu " + PATH)
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if not parsed is Dictionary:
		return
	for g in (parsed as Dictionary).get("groups", []):
		for mid in (g as Dictionary).get("ids", []):
			_by_id[str(mid)] = g

## Món có nút "Cách dùng" không: mọi vật phẩm không phải trang bị.
static func applies(item: ItemInstance) -> bool:
	return item != null and item.is_misc()

## Có hướng dẫn viết tay trong usage_guides.json không (để kiểm thử độ phủ).
static func has_curated(misc_id: String) -> bool:
	_ensure()
	return _by_id.has(misc_id)

## Dữ liệu hướng dẫn: {"category", "effect", "how": [], "combine": [], "source": [], "tips": []}.
static func build_data(item: ItemInstance) -> Dictionary:
	_ensure()
	var g := {"category": "", "effect": "", "how": [], "combine": [], "source": [], "tips": []}
	if not applies(item):
		return g
	var mid := item.misc_id
	var base := item.get_base()
	var item_name := str(base.get("name", mid))
	if _by_id.has(mid):
		_merge(g, _by_id[mid])
	_add_event(g, mid)
	_add_potion(g, item)
	_add_compound(g, item)
	_add_consumer(g, item)
	_add_fallback(g, item)
	_add_notes(g, item)
	## {name} trong nội dung viết tay -> tên món.
	for k in ["effect", "category"]:
		g[k] = str(g[k]).replace("{name}", item_name)
	for k in ["how", "combine", "source", "tips"]:
		var arr: Array = []
		for s in g[k]:
			arr.append(str(s).replace("{name}", item_name))
		g[k] = arr
	return g

## BBCode hiển thị trong ItemUsageGuidePopup.
static func build(item: ItemInstance) -> String:
	var g := build_data(item)
	var out: Array[String] = []
	if str(g["category"]) != "":
		out.append(_c(C_MUTED, "Loại: ") + _c(C_KEY, str(g["category"])))
		out.append("")
	_section(out, "✦ Công năng", [g["effect"]] if str(g["effect"]) != "" else [])
	_section(out, "✦ Cách dùng", g["how"], true)
	_section(out, "✦ Kết hợp với", g["combine"])
	_section(out, "✦ Lấy ở đâu", g["source"])
	_section(out, "✦ Lưu ý", g["tips"])
	while not out.is_empty() and out[out.size() - 1] == "":
		out.pop_back()
	return "\n".join(out)

# ---------------------------------------------------------------- ghép nội dung

## Nội dung viết tay là chữ thường (VD "[Uống]" là tên nút) -> thoát ngoặc vuông để RichTextLabel không hiểu nhầm là thẻ BBCode.
static func _merge(g: Dictionary, src: Dictionary) -> void:
	if str(g["category"]) == "" and src.has("category"):
		g["category"] = _esc(str(src["category"]))
	if str(g["effect"]) == "" and src.has("effect"):
		g["effect"] = _esc(str(src["effect"]))
	for k in ["how", "combine", "source", "tips"]:
		for s in src.get(k, []):
			_push(g[k], _esc(str(s)))

static func _esc(s: String) -> String:
	return s.replace("[", "\u0001").replace("]", "\u0002").replace("\u0001", "[lb]").replace("\u0002", "[rb]")

static func _push(arr: Array, s: String) -> void:
	s = s.strip_edges()
	if s != "" and not arr.has(s):
		arr.append(s)

static func _set_if_empty(g: Dictionary, key: String, value: String) -> void:
	if str(g[key]) == "":
		g[key] = value

## SỰ KIỆN NĂM: hộp, nguyên liệu, món dùng được, thành phẩm (data/events/seasonal_events.json).
static func _add_event(g: Dictionary, mid: String) -> void:
	var where := "Trang chính > Sự Kiện > tab Sự kiện Năm"
	for ev in SeasonalEvents.events():
		var ev_name := str(ev.get("name", ""))
		var tag := "sự kiện %s" % ev_name
		var hit := false
		## Hộp sự kiện rơi từ quái
		if str(ev.get("drop_box", "")) == mid:
			hit = true
			_set_if_empty(g, "effect", "Hộp %s — mở ra 1 nguyên liệu ngẫu nhiên của sự kiện." % tag)
			_push(g["how"], "Bấm vào hộp > [lb]Mở Hộp[rb] (hoặc [lb]Sử dụng[rb]) để nhận nguyên liệu.")
			_push(g["how"], "Gom đủ nguyên liệu rồi vào %s > Chế tạo để ghép phần thưởng." % where)
			_push(g["source"], "Mọi quái đều có thể rơi trong thời gian diễn ra %s." % tag)
		## Nguyên liệu của công thức nào
		var is_mat := false
		for r in ev.get("recipes", []):
			for m in r.get("materials", []):
				if not SeasonalEvents.mat_items(m).has(mid):
					continue
				hit = true
				is_mat = true
				var title := str(r.get("title", r.get("name", "")))
				var others: Array[String] = []
				for m2 in r.get("materials", []):
					var ids: Array = SeasonalEvents.mat_items(m2)
					if ids.has(mid):
						continue
					others.append("%d %s" % [int(m2.get("count", 1)), SeasonalEvents.item_name(str(ids[0]))])
				var line := "%s: cần %d món này" % [_c(C_KEY, title), int(m.get("count", 1))]
				if not others.is_empty():
					line += " + " + ", ".join(others)
				if int(r.get("money", 0)) > 0:
					line += " + %s lượng" % _fmt(int(r["money"]))
				_push(g["combine"], line + ".")
				break
		if is_mat:
			_set_if_empty(g, "effect", "Nguyên liệu %s — dùng để ghép phần thưởng sự kiện." % tag)
			_push(g["how"], "Vào %s, chọn %s > Chế tạo, đặt đủ nguyên liệu rồi bấm ghép." % [where, ev_name])
		## Thành phẩm của công thức (chỉ ghi nguồn — món như Tiên Thảo Lộ vẫn là vật phẩm thường, không gắn nhãn sự kiện)
		for r in ev.get("recipes", []):
			if SeasonalEvents.result_items(r.get("result", {})).has(mid):
				_push(g["source"], "Ghép ở %s (%s): %s." % [where, ev_name, str(r.get("title", r.get("name", "")))])
		## Món dùng được (mở / ăn nhận thưởng)
		var usables: Dictionary = ev.get("usables", {})
		if usables.has(mid) and str(ev.get("drop_box", "")) != mid:
			hit = true
			var spec: Dictionary = usables[mid]
			_set_if_empty(g, "effect", "Vật phẩm %s — dùng để nhận thưởng: %s." % [tag, _reward_text(spec.get("result", {}))])
			_push(g["how"], "Mở Hành trang, bấm vào món này > [lb]Sử dụng[rb] để nhận thưởng.")
			if int(spec.get("min_level", 0)) > 0:
				_push(g["tips"], "Cần đạt cấp %d trở lên mới dùng được." % int(spec["min_level"]))
			if int(spec.get("limit", 0)) > 0:
				_push(g["tips"], "Mỗi đợt sự kiện dùng tối đa %s lần." % _fmt(int(spec["limit"])))
		## Bùa / bánh tăng chỉ số
		var buffs: Dictionary = ev.get("buff_items", {})
		if buffs.has(mid):
			hit = true
			_set_if_empty(g, "effect", "Món ăn %s: %s." % [tag, _esc(str((buffs[mid] as Dictionary).get("text", "")))])
		for src in (ev.get("material_sources", {}) as Dictionary).get(mid, []):
			_push(g["source"], _esc(str(src)))
		if hit:
			_set_if_empty(g, "category", "Vật phẩm sự kiện %s" % ev_name)
			_push(g["tips"], "Sự kiện %s chỉ diễn ra theo lịch — xem ngày ở %s." % [ev_name, where])

static func _reward_text(node: Variant) -> String:
	var parts: Array[String] = []
	var exp_total := 0
	var items: Array = SeasonalEvents.result_items(node)
	exp_total = _sum_exp(node)
	if exp_total > 0:
		parts.append("kinh nghiệm")
	if not items.is_empty():
		var names: Array[String] = []
		for i in mini(items.size(), 3):
			names.append(SeasonalEvents.item_name(str(items[i])))
		var t := ", ".join(names)
		if items.size() > 3:
			t += "..."
		parts.append("vật phẩm (%s)" % t)
	return " và ".join(parts) if not parts.is_empty() else "phần thưởng ngẫu nhiên"

static func _sum_exp(node: Variant) -> int:
	if not node is Dictionary:
		return 0
	var n := int((node as Dictionary).get("exp", 0))
	for k in ["all", "pick"]:
		for c in (node as Dictionary).get(k, []):
			n = maxi(n, _sum_exp(c)) if k == "pick" else n + _sum_exp(c)
	return n

## THUỐC: công năng theo hiệu ứng.
static func _add_potion(g: Dictionary, item: ItemInstance) -> void:
	var base := item.get_base()
	var src := str(base.get("source", ""))
	var effects: Array = PotionEffect.effects_of(item)
	if effects.is_empty() and src not in ["potion", "songjin"]:
		return
	var lines: Array[String] = []
	for e in effects:
		var attr := str(e[0])
		var val := int(e[1])
		var frames := int(e[2]) if e.size() > 2 else 0
		var text := ""
		match attr:
			"lifepotion_v":
				text = "hồi tổng cộng %s Sinh lực trong %s giây" % [_fmt(val * maxi(1, frames / PotionEffect.UPDATE_FRAMES)), _secs(frames)]
			"manapotion_v":
				text = "hồi tổng cộng %s Nội lực trong %s giây" % [_fmt(val * maxi(1, frames / PotionEffect.UPDATE_FRAMES)), _secs(frames)]
			"heal_v":
				text = "hồi ngay %s Sinh lực" % _fmt(val)
			_:
				var t := ItemText.format_attrib(attr, [val, 0, 0])
				if t != "":
					text = t + (" trong %s" % _duration(frames) if frames > 0 else "")
		if text != "":
			lines.append(text)
	if lines.is_empty() and src not in ["potion", "songjin"]:
		return
	_set_if_empty(g, "category", "Dược phẩm")
	if not lines.is_empty():
		_set_if_empty(g, "effect", "Uống vào: " + "; ".join(lines) + ".")
	if _by_id.has(item.misc_id):
		return   ## đã có hướng dẫn viết tay (Tiên Thảo Lộ, Phúc Duyên...) — không chèn bước / lưu ý chung của thuốc
	var in_shop := PotionShop.all_items().has(item.misc_id)
	_push(g["how"], "Mở Hành trang, bấm vào món này > [lb]Uống[rb].")
	_push(g["how"], "Khi đánh quái: gán vào 4 ô thuốc nhanh trên màn chơi (bấm món này > Gắn vào ô, hoặc kéo thả vào ô) rồi bấm ô / phím 1-4 để uống nhanh.")
	if bool(base.get("songjin_only", false)):
		_push(g["tips"], "Chỉ dùng được trong Chiến trường Tống Kim.")
		if in_shop:
			_push(g["source"], "Hiệu thuốc (nút trong Hành trang) > tab Quân Nhu Tống Kim.")
	else:
		var hp := false
		for e in effects:
			if str(e[0]) in ["lifepotion_v", "manapotion_v"]:
				hp = true
		if hp:
			_push(g["tips"], "Uống chồng nhiều bình cùng loại: tổng lượng hồi giữ nguyên nhưng hồi nhanh hơn.")
		else:
			_push(g["tips"], "Thuốc tăng chỉ số: uống lại cùng loại chỉ làm mới thời gian, không cộng dồn.")
		if in_shop:
			_push(g["source"], "Hiệu thuốc (nút trong Hành trang) > tab Dược Điếm.")

## ÉP ĐỒ: vật phẩm phụ, Đồ phổ Hoàng Kim.
static func _add_compound(g: Dictionary, item: ItemInstance) -> void:
	var mid := item.misc_id
	var name_l := item.get_display_name().to_lower()
	if (Compound.data().get("alt", {}) as Dictionary).has(mid) and not _by_id.has(mid):
		_set_if_empty(g, "category", "Nguyên liệu ép đồ")
		_push(g["combine"], "Làm Vật phẩm phụ trong Chế Tạo (tab Lấy / Khảm nạm / Đồ phổ): tăng giá trị, giúp tỉ lệ và cấp kết quả cao hơn.")
	if "đồ phổ" in name_l:
		_set_if_empty(g, "category", "Đồ phổ Hoàng Kim")
		_set_if_empty(g, "effect", "Bản vẽ chế tạo trang bị Hoàng Kim ghi trên tên đồ phổ.")
		_push(g["how"], "Trang chính > Chế Tạo > tab Đồ phổ: đặt đồ phổ vào ô Đồ phổ, thêm khoáng thạch thuộc tính và sách kỹ năng vào các ô còn lại.")
		_push(g["how"], "Bấm Chế tạo (100.000 lượng).")
		_push(g["combine"], "Khoáng thuộc tính (Huyền Thiết, Khổng Tước, Mật Ngân, Phù Dung, Chu Sa, Chung Nhũ) + 1 sách kỹ năng / bí kíp.")
		_push(g["combine"], "Thêm Huyền Tinh, Thủy Tinh, Thần bí khoáng thạch, Phúc Duyên Lộ vào ô Vật phẩm phụ để tăng tỉ lệ thành công.")
		_push(g["tips"], "Thất bại: giữ lại Đồ phổ nhưng mất các nguyên liệu khác.")

## HÀNH VI DÙNG THẬT (ItemConsumer): nút Dùng + nút đặc biệt của món trong Hành trang.
static func _add_consumer(g: Dictionary, item: ItemInstance) -> void:
	var labels: Array[String] = []
	if ItemConsumer.is_usable(item):
		var lb := ItemConsumer.get_action_label(item)
		if lb != "":
			labels.append(lb)
	for a in ItemConsumer.get_special_actions(item, null, null):
		labels.append(str(a[0]))
	if labels.is_empty():
		return
	if (g["how"] as Array).is_empty():
		var btns: Array[String] = []
		for l in labels:
			btns.append("[lb]%s[rb]" % l)
		_push(g["how"], "Mở Hành trang, bấm vào món này rồi chọn %s." % " hoặc ".join(btns))
	if ItemConsumer.is_chest_or_box(item) and str(g["effect"]) == "":
		g["category"] = g["category"] if str(g["category"]) != "" else "Rương / Lễ hộp"
		g["effect"] = "Mở ra nhận kinh nghiệm, ngân lượng và 1 vật phẩm ngẫu nhiên (Thủy Tinh, Tiên Thảo Lộ hoặc Thiên Sơn Bảo Lộ)."
		_push(g["tips"], "Nên để trống vài ô Hành trang trước khi mở.")

## MÓN CÒN LẠI: phân loại theo tên / nguồn, công năng theo mô tả gốc.
static func _add_fallback(g: Dictionary, item: ItemInstance) -> void:
	var base := item.get_base()
	var src := str(base.get("source", ""))
	var script := str(base.get("script", "")).to_lower()
	var name_l := item.get_display_name().to_lower()
	var intro := ItemText.plain(ItemText.clean_vltk_tags(str(base.get("intro", "")))).strip_edges()
	if str(g["category"]) == "":
		if src == "questkey":
			g["category"] = "Vật phẩm nhiệm vụ"
		elif "mật tịch" in name_l and "đồng hành" in name_l:
			g["category"] = "Mật tịch Đồng hành"
		elif "mảnh" in name_l:
			g["category"] = "Mảnh ghép / sưu tầm"
		elif "lệnh bài" in name_l or "lệnh" in name_l:
			g["category"] = "Lệnh bài / tín vật"
		elif "smeltsystem" in script:
			g["category"] = "Nguyên liệu luyện"
		elif "bí kíp" in name_l or "skillbook" in script:
			g["category"] = "Sách võ công"
		else:
			g["category"] = "Tín vật / nguyên liệu"
	if str(g["effect"]) == "" and intro != "":
		g["effect"] = _esc(intro) if not (g["how"] as Array).is_empty() else "Theo mô tả gốc: " + _esc(intro)
	if str(g["effect"]) == "":
		## Món gốc không có lời mô tả: nói theo nhóm, không bịa công năng.
		match str(g["category"]):
			"Vật phẩm nhiệm vụ":
				g["effect"] = "Vật phẩm nhiệm vụ trong cốt truyện giang hồ."
			"Mảnh ghép / sưu tầm":
				g["effect"] = "Mảnh ghép sưu tầm — gom đủ bộ để đổi thưởng khi tính năng / sự kiện tương ứng mở."
			_:
				g["effect"] = "Tín vật / nguyên liệu của các hoạt động và sự kiện giang hồ."
	if (g["how"] as Array).is_empty():
		## Không có nút dùng nào trong game hiện tại -> nói thật, không hứa công năng chưa có.
		if src == "questkey":
			_push(g["how"], "Vật phẩm nhiệm vụ: không dùng trực tiếp trong Hành trang. Giữ lại cho nhiệm vụ cần đến.")
		else:
			_push(g["how"], "Không dùng trực tiếp trong Hành trang. Đây là tín vật / nguyên liệu — giữ lại cho tính năng hoặc sự kiện cần đến.")
		if item.can_sell():
			_push(g["how"], "Nếu không cần, có thể bán cho cửa hàng để lấy ngân lượng.")

## LƯU Ý tính theo chính món đó.
static func _add_notes(g: Dictionary, item: ItemInstance) -> void:
	var stack := ItemDatabase.max_stack(item.misc_id)
	if stack > 1:
		_push(g["tips"], "Chồng được tối đa %s cái trong 1 ô Hành trang." % _fmt(stack))
	if item.lock_trade:
		_push(g["tips"], "Vật phẩm khoá: không giao dịch / bày bán được.")
	elif item.can_trade():
		_push(g["tips"], "Có thể giao dịch, bày bán hoặc treo Chợ cho người chơi khác.")
	if item.expire_at > 0:
		_push(g["tips"], "Có hạn sử dụng — hết hạn vật phẩm tự biến mất.")

# ---------------------------------------------------------------- định dạng

static func _section(out: Array[String], title: String, lines: Array, numbered := false) -> void:
	if lines.is_empty():
		return
	out.append(_c(C_HEAD, "[b]%s[/b]" % title))
	var i := 0
	for s in lines:
		i += 1
		var bullet := ("%d. " % i) if numbered and lines.size() > 1 else "• "
		out.append(_c(C_TEXT, bullet + str(s)))
	out.append("")

static func _c(hex: String, text: String) -> String:
	return "[color=#%s]%s[/color]" % [hex, text]

static func _fmt(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "." + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out

static func _secs(frames: int) -> String:
	return str(ceili(frames / PotionEffect.GAME_FPS))

static func _duration(frames: int) -> String:
	var secs := ceili(frames / PotionEffect.GAME_FPS)
	if secs >= 3600 and secs % 3600 == 0:
		return "%d giờ" % (secs / 3600)
	if secs >= 60:
		return "%d phút" % (secs / 60)
	return "%d giây" % secs
