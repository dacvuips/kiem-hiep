class_name MantlePress
extends RefCounted
## ÉP PHI PHONG KIỂU CŨ VÀO ÁO — đúng server bản 15 phái (jx_linux_y: LuaMantle -> KItemList::Mantle, script item/mantle.lua).
##
## Vật phẩm "Phi Phong" (6-1-15), bấm Dùng (web: chuột phải / mobile: chạm -> Sử dụng):
##   1. Lấy món đang MẶC ở ô Áo — ô trống thì không được (không mất vật phẩm).
##   2. Phải là áo (detail 2), mã loại <= 13 (áo thường; 14..27 là bản đã có phi phong -> không ép lại),
##      phẩm chất khác 1 (hoàng kim) và 4 — gốc chặn đúng 2 giá trị này, đồ tím (2) vẫn ép được.
##   3. Tháo áo, mã loại + 14, mặc lại ô Áo: VẪN LÀ CHÍNH CHIẾC ÁO ĐÓ (cấp, hệ, dòng thuộc tính, độ bền, khảm giữ nguyên),
##      chỉ đổi mã loại -> ArmorRes trỏ vào hàng áo 21..41 = có lớp phi phong khi CƯỠI NGỰA.
##   4. Thành công -> mất 1 Phi Phong. Gốc KHÔNG có cách gỡ phi phong ra.
## Online: server làm (C_ITEM_OP "mantle" {uid}) trên hồ sơ của nó rồi gửi S_PROFILE — game không tự đổi.

const ITEM_ID := "6_1_15"
## particular áo thường cao nhất được ép (cmp [item+0xc], 0xd) và số cộng thêm (add [item+0xc], 0xe).
const MAX_PLAIN_PARTICULAR := 13
const CAPE_OFFSET := 14

static func is_item(item: ItemInstance) -> bool:
	return item != null and item.is_misc() and item.misc_id == ITEM_ID

## Áo đang mặc (mã loại 14..27) đã có phi phong chưa.
static func has_cape(armor: ItemInstance) -> bool:
	if armor == null or armor.is_misc() or armor.is_gold():
		return false
	var base := armor.get_base()
	var p := int(base.get("particular", -1))
	return int(base.get("detail", -1)) == ItemDatabase.Detail.ARMOR and p > MAX_PLAIN_PARTICULAR and p <= MAX_PLAIN_PARTICULAR + CAPE_OFFSET

## Lý do không ép được ("" = ép được) — xét đúng thứ tự KItemList::Mantle gốc.
static func block_reason(profile: PlayerProfile) -> String:
	if profile == null:
		return "Thông tin nhân vật không hợp lệ."
	var armor: ItemInstance = profile.equipment.get(Equipment.Part.BODY)
	if armor == null:
		return "Hãy mặc áo rồi mới khoác Phi Phong."
	if armor.is_misc() or armor.get_detail() != ItemDatabase.Detail.ARMOR:
		return "Chỉ khoác Phi Phong lên áo."
	if armor.is_gold():
		return "Áo hoàng kim không khoác Phi Phong được."
	var base := armor.get_base()
	var p := int(base.get("particular", -1))
	if p > MAX_PLAIN_PARTICULAR:
		return "[%s] đã có phi phong." % armor.get_display_name()
	if ItemDatabase.find_base(ItemDatabase.Detail.ARMOR, p + CAPE_OFFSET, int(base.get("level", 1))) < 0:
		return "Áo này không có bản khoác phi phong."
	return ""

## Dùng Phi Phong `uid` trong hành trang: ép vào áo đang mặc. Trả {ok, message}.
static func apply(profile: PlayerProfile, uid: String) -> Dictionary:
	if profile == null or uid == "":
		return {"ok": false, "message": "Thông tin vật phẩm không hợp lệ."}
	var index := -1
	for i in profile.inventory.size():
		var it: ItemInstance = profile.inventory[i]
		if it != null and it.uid == uid:
			index = i
			break
	if index < 0 or not is_item(profile.inventory[index]):
		return {"ok": false, "message": "Phi Phong không còn trong hành trang."}
	var block := block_reason(profile)
	if block != "":
		return {"ok": false, "message": block}
	var armor: ItemInstance = profile.equipment[Equipment.Part.BODY]
	var base := armor.get_base()
	var plain_name := armor.get_display_name()
	armor.base_index = ItemDatabase.find_base(ItemDatabase.Detail.ARMOR, int(base["particular"]) + CAPE_OFFSET, int(base.get("level", 1)))
	var stack: ItemInstance = profile.inventory[index]
	if stack.count > 1:
		stack.count -= 1
	else:
		profile.inventory.remove_at(index)
	profile.equipment_changed.emit()
	return {"ok": true, "message": "Đã khoác Phi Phong lên [%s]. Cưỡi ngựa sẽ thấy phi phong." % plain_name}
