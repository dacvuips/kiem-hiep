# Kịch bản: Đấu Giá — chỉ ONLINE (tab ngay sau Giao Thương trong Chợ)

> Trạng thái: **bản thiết kế, chưa code**. Dựa trên chợ online hiện có (`MarketBook`, `MarketServer`, `MarketWindow`,
> `SecurityLock`, `ProfileGuard`). Mục 14 ghi các quyết định đã chốt (2026-11-28).

---

## 0. Phạm vi

- **Chỉ có ở bản online.** Khi chơi một mình (offline), tab **Đấu Giá** vẫn hiện nhưng mờ, chạm vào thì báo
  *"Đấu Giá chỉ có khi chơi Online."* Không có sàn giả, không lưu gì trên máy.
- **Server quyết định mọi thứ**: giá, thời gian, tiền, đồ. Máy người chơi chỉ gửi *ý muốn* (mã phiên + số tiền muốn trả)
  và hiển thị lại những gì server trả về.
- Dùng chung khung Chợ: bộ lọc Loại / Hệ / Cấp / Thuộc Tính / Tiền / tên, thẻ món, hộp xem đồ, khung `GameUi`.

```
[ Giao Thương ] [ Đấu Giá ] [ Của Tôi ] [ Giao Dịch ]
                 ( Sàn Đấu Giá ) ( Tôi Đang Trả ) ( Tôi Rao Bán ) ( Hòm Nhận ●3 )
```

**Hòm Nhận** là chỗ chứa đồ thắng / tiền bán / tiền hoàn / đồ không bán được đang **chờ người chơi bấm nhận**.
Đây là lời giải cho mọi trường hợp "túi đầy", "tiền vượt trần", "đang offline" (xem mục 6).

---

## 1. Nguyên tắc an toàn (bắt buộc, áp cho mọi thao tác)

1. **Đồ và tiền luôn nằm đúng 1 chỗ.** Rao → đồ rời túi vào phiên. Trả giá → tiền rời túi vào phiên (tiền giữ).
   Không bao giờ có lúc đồ/tiền vừa ở túi vừa ở phiên (nhân bản), hay không ở đâu cả (mất).
2. **Đổi trạng thái trước, `await` sau.** Mọi kiểm tra + trừ tiền + đổi trạng thái phiên làm liền một mạch, không có
   `await` ở giữa (game server Godot chạy 1 luồng, nên đó chính là "khoá"). Lưu DB làm sau.
3. **Tiền giữ và phiên lưu cùng 1 giao dịch DB** ở server tài khoản (repo `kiem-hiep-server`): một endpoint
   `/internal/auction/*` ghi *phiên + sổ tiền giữ + hồ sơ nhân vật* trong cùng transaction. Server game sập giữa chừng
   thì hoặc cả 3 đã ghi, hoặc chưa cái nào.
4. **Sổ cái (ledger)**: mỗi lần tiền/đồ di chuyển ghi 1 dòng `auction_ledger` (ai, phiên nào, loại: phí / giữ / hoàn /
   trả người bán / thuế / giao đồ / trả đồ, số tiền, uid đồ, thời điểm, mã yêu cầu). Khởi động lại thì đối soát:
   *tổng tiền đang giữ trong sổ = tổng `top_bid` của các phiên đang chạy*. Lệch → khoá phiên đó + báo Admin.
5. **`ProfileGuard` biết về đấu giá**: khi game gửi hồ sơ lên lưu, server **không** cho hồ sơ client "lấy lại" tiền đã
   giữ hay món đã rao (uid đang nằm trong phiên/Hòm Nhận = không được có trong túi/rương). Đây là lỗ nhân bản dễ gặp nhất.
6. **Mỗi yêu cầu có `req_id`** (client sinh ngẫu nhiên). Server nhớ `req_id` 60 giây: gửi lại trùng (mạng lag, bấm 2 lần)
   thì trả lại đúng kết quả cũ, không làm lần hai.
7. **Giờ của server**, không bao giờ dùng giờ máy người chơi. Client chỉ đếm ngược để hiển thị theo `until - now` server gửi.
8. **Không tin số từ client**: giá tối thiểu, bước giá, phí, thuế, người dẫn, thời gian còn lại — server tự tính lại.
9. **Mỗi lần lưu tiền: đối chiếu với số đang có rồi LƯU NGAY** (áp cho Ngân lượng, KNB, tiền rương):
   - **Đọc số tiền hiện tại trong DB** (không dùng số nhớ tạm trong RAM hay số client gửi) ngay trong transaction lưu.
   - **Cộng tiền** (nhận từ Hòm, tiền bán, tiền hoàn): số mới phải **= số hiện tại + khoản cộng**, tức là **không được thấp hơn
     số hiện tại**. Nếu tính ra số mới < số hiện tại (vd. RAM đang giữ số cũ, hồ sơ client cũ đè lên) → **huỷ lưu**, không cộng,
     khoản tiền **ở lại Hòm Nhận**, ghi log `money_regress` + báo Admin.
   - **Trừ tiền** (phí rao, trả giá, mua đứt): số hiện tại phải **≥ khoản trừ**; số mới = số hiện tại − khoản trừ, không bao giờ âm.
     Không đủ → từ chối, không đổi gì.
   - Ghi bằng **cập nhật có điều kiện**: `UPDATE ... SET gold = :moi WHERE character_id = :id AND gold = :cu` — nếu trong lúc đó
     tiền đã bị chỗ khác đổi (giao dịch, NPC, nhặt tiền) thì 0 dòng được ghi → đọc lại số mới rồi tính lại, tối đa 3 lần, vẫn lệch thì từ chối.
   - **Tiền nằm trong hồ sơ nhân vật (1 khối JSON có `version`)**, và game server đang lưu cả khối theo `char_version`
     (`GameServer._save` → `account.save_character`). Vì vậy "điều kiện" ở trên thực tế là **`WHERE version = :version_cu`**:
     lệnh đấu giá gửi **hồ sơ đã đổi tiền + version đang giữ**, server tài khoản ghi hồ sơ + phiên + Hòm + ledger trong 1 transaction
     và trả về **version mới** → game server gán ngay `c.char_version`. Nếu không làm vậy, lần lưu định kỳ kế tiếp sẽ bị từ chối
     (lệch version) hoặc tệ hơn là ghi đè số tiền cũ (xem lỗ L1, mục 12).
   - **Lưu ngay** trong cùng transaction với phiên / Hòm / ledger — **không** dồn vào vòng lưu chậm `FLUSH_SECONDS` như chợ thường.
     Chỉ báo "thành công" cho người chơi **sau khi** DB đã ghi xong.
   - Sau khi ghi, server game cập nhật số tiền trong RAM theo **đúng số DB trả về** và gửi xuống client (client không tự cộng/trừ).

---

## 2. Luật

| Mục | Luật |
|---|---|
| Ô rao | tối đa **5 phiên đang chạy** / nhân vật (tách riêng 10 ô của Giao Thương) |
| Thời gian | **6h / 12h / 24h / 48h** |
| Loại tiền | **Ngân lượng** hoặc **KNB** — chọn lúc rao, cả phiên 1 loại |
| Giá khởi điểm | bắt buộc; Ngân lượng ≥ 1 vạn, KNB ≥ 1; ≤ `MAX_PRICE` |
| Giá mua đứt | không bắt buộc; nếu có phải ≥ khởi điểm × 1,5 và ≤ `MAX_PRICE` |
| Bước giá | lượt đầu ≥ khởi điểm; các lượt sau ≥ giá hiện tại + max(5%, 1 đơn vị), làm tròn lên |
| Trả ≥ giá mua đứt | coi như **Mua Đứt**, chỉ trừ đúng giá mua đứt |
| Phí rao | 1% khởi điểm (tối thiểu 1 vạn / 1 KNB), trả lúc rao, **không hoàn** |
| Thuế | 5% giá chốt, trừ vào tiền người bán nhận |
| Gia hạn phút cuối | có người trả trong **5 phút cuối** → `until` cộng 5 phút, tối đa 6 lần |
| Tiền giữ | trả giá = tiền rời túi ngay; bị vượt = hoàn **vào Hòm Nhận** (và tự vào túi nếu đang online và túi còn chỗ tiền) |
| Huỷ phiên | chỉ khi **chưa có lượt trả nào** |
| Sửa phiên | chỉ sửa **lời rao** khi chưa có lượt trả; giá / thời gian / món **không sửa** (muốn đổi thì huỷ rồi rao lại) |
| Tự trả giá | cấm: cùng nhân vật **và mọi nhân vật cùng tài khoản** |
| Phiên tối đa mỗi người trả | đang dẫn tối đa **20 phiên** cùng lúc (giới hạn tiền giữ treo) |

---

## 3. Vòng đời 1 phiên

```
              rao (trừ phí, đồ vào phiên)
                     │
                     ▼
   huỷ (chưa ai trả) ◄── ĐANG CHẠY ──► có lượt trả trong 5' cuối → cộng 5' (≤ 6 lần)
         │               │      │
         │        hết giờ│      │ Mua Đứt
         │               ▼      ▼
         │       ┌── ĐÓNG PHIÊN (server tự làm, mỗi giây) ──┐
         │       │ có người dẫn            không ai trả     │
         │       ▼                               ▼          │
         │   ĐÃ BÁN                          KHÔNG BÁN       │
         │   • đồ → Hòm Nhận người thắng      • đồ → Hòm Nhận người rao
         │   • tiền - 5% → Hòm Nhận người rao                │
         ▼                                                   │
   đồ → Hòm Nhận người rao (hoặc thẳng vào túi nếu còn chỗ)  │
                     └────────────► phiên ĐÃ KẾT THÚC (lưu 7 ngày để xem lịch sử rồi xoá)
```

Đóng phiên là việc của **server**, không chờ ai bấm. Người chơi chỉ bấm **Nhận** trong Hòm Nhận.

---

## 4. Kịch bản người RAO đấu giá

### 4.1 Rao thành công

**Lâm Phong (Thiếu Lâm, cấp 120) có thanh Hoàng Kim "Phục Ma Đao" không dùng.**

1. Chợ → **Đấu Giá** → **Tôi Rao Bán**. Đầu tab: `Đang rao 0 / 5`. Dưới là hành trang (món không rao được hiện mờ + khoá).
2. Chạm Phục Ma Đao → hộp **Rao Đấu Giá**:
   ```
   ┌ Rao Đấu Giá ──────────────────────────────────┐
   │ [icon] Phục Ma Đao (Hoàng Kim)  ← xem chi tiết  │
   │ Tiền:        (•) Ngân lượng  ( ) KNB            │
   │ Khởi điểm:   [ 500 ] vạn                        │
   │ Mua đứt:     [ 2000 ] vạn   □ Không đặt         │
   │ Thời gian:   ( ) 6h (•) 12h ( ) 24h ( ) 48h     │
   │ Lời rao:     [ Đao 3 dòng, ai cần? ]  (≤100 chữ)│
   │ ─────────────────────────────────────────────── │
   │ Phí rao: 5 vạn (không hoàn)                     │
   │ Nếu bán 500 vạn → thực nhận 475 vạn (thuế 5%)   │
   │                    [ Huỷ ]    [ Rao Bán ]       │
   └─────────────────────────────────────────────────┘
   ```
   Dòng "thực nhận" tự cập nhật khi gõ giá — để người rao không bất ngờ vì thuế.
3. Bấm **Rao Bán** → hộp xác nhận lần 2 (đồ Hoàng Kim/tím hoặc giá ≥ 1000 vạn / 1000 KNB):
   *"Rao Phục Ma Đao, khởi điểm 500 vạn, mua đứt 2000 vạn, 12 giờ. Có người trả giá rồi thì KHÔNG huỷ được. Đồng ý?"*
4. Server kiểm tra (mục 4.2). Đạt → đồ rời túi, trừ 5 vạn, phiên bắt đầu. Báo: *"Đã rao đấu giá Phục Ma Đao."*
   **Không** rao lên kênh Thế giới (kể cả đồ Hoàng Kim / tím) — người mua tự tìm trên Sàn Đấu Giá.
5. Tab **Tôi Rao Bán** hiện thẻ phiên:
   ```
   [icon] Phục Ma Đao   Hiện tại 820 vạn · 7 lượt · Dẫn: Tiểu Vân   Còn 03:12:45
                        [Sửa lời rao] (mờ)  [Huỷ] (mờ)  [Xem lượt trả]
   ```

### 4.2 Rao bị từ chối — server trả lý do

| Lý do | Câu báo |
|---|---|
| Đã đủ 5 phiên | *"Đang rao đủ 5 phiên — chờ phiên kết thúc hoặc huỷ bớt."* |
| Không đủ tiền phí | *"Không đủ 5 vạn tiền phí rao."* |
| Món khoá nhân vật / khoá giao dịch / Khóa bảo vệ / đang bày bán quầy / đang treo Giao Thương | *"Món này không thể đấu giá."* |
| Món nhiệm vụ, món có hạn dùng sẽ hết trong vòng (thời gian phiên + 7 ngày) | *"Món có hạn dùng, không thể đấu giá."* |
| Món đang mặc trên người | phải tháo ra trước — món đang mặc không hiện trong danh sách |
| Đang giao dịch / bày quầy / đặt cược PK / trong trận Tống Kim, PUBG, Lộn Xộn | *"Đang bận <việc>, không rao được."* |
| Khóa bảo vệ đang bật | hộp nhập mật khẩu khóa như các chức năng khác |
| Giá sai (≤ 0, vượt trần, mua đứt < 1,5 × khởi điểm) | *"Giá không hợp lệ."* |
| Lời rao có link / ký tự lạ / từ cấm | server làm sạch bằng `clean_note`; còn rỗng thì bỏ |
| Hòm Nhận của người rao đã đầy 30 mục | *"Hòm Nhận đầy, hãy nhận đồ trước khi rao."* |

### 4.3 Huỷ phiên

- Nút **Huỷ** chỉ sáng khi `0 lượt trả`. Hộp xác nhận: *"Huỷ phiên Phục Ma Đao? Phí rao 5 vạn không được hoàn."*
- Server kiểm tra lại "chưa ai trả" (có thể ai đó vừa trả trong lúc hộp xác nhận đang mở) → nếu đã có lượt:
  *"Đã có người trả giá, không thể huỷ."*
- Huỷ được → đồ về túi; túi đầy thì vào **Hòm Nhận** (không nhét đại vào rương).
- Phiên còn < 5 phút cũng **không được huỷ** (chống rao mồi rồi rút lúc người khác chuẩn bị trả).

### 4.4 Sửa lời rao

Chỉ khi chưa có lượt trả. Sau lượt trả đầu, lời rao bị chốt — tránh người rao đổi lời rao sau khi người khác đã trả theo nó.

### 4.5 Kết thúc — người rao nhận gì

| Kết quả | Người rao nhận | Thông báo |
|---|---|---|
| Bán được 820 vạn | 779 vạn vào Hòm Nhận (online + túi còn chỗ tiền thì vào túi luôn) | *"Phục Ma Đao bán cho Tiểu Vân giá 820 vạn, thực nhận 779 vạn (thuế 5%)."* |
| Bị Mua Đứt 2000 vạn | 1900 vạn | *"Phục Ma Đao đã bị mua đứt 2000 vạn, thực nhận 1900 vạn."* |
| Không ai trả | đồ vào Hòm Nhận, nút **Nhận** + nút **Rao lại** (mở hộp rao với giá cũ, phí mới) | *"Phục Ma Đao không có người trả giá."* |
| Người rao đang offline | tất cả nằm trong Hòm Nhận; lúc vào game thấy chấm đỏ + thư tóm tắt | 1 thư gộp, không bắn 10 dòng |

### 4.6 Người rao làm các việc khác giữa phiên

| Việc | Xử lý |
|---|---|
| Thoát game / mất mạng | phiên vẫn chạy bình thường |
| Đổi sang nhân vật khác cùng tài khoản | nhân vật kia **không** trả giá được phiên này |
| Xoá nhân vật | **chặn** xoá nhân vật khi còn phiên đang chạy hoặc Hòm Nhận còn đồ/tiền: *"Còn phiên đấu giá / đồ chờ nhận."* |
| Bị Admin khoá tài khoản | phiên đang chạy bị **tạm dừng** (ẩn khỏi sàn); người đang dẫn được hoàn tiền; đồ vào Hòm Nhận người rao. Admin quyết sau |
| Chuyển server / vào chiến trường | phiên vẫn chạy; thao tác chỉ được khi ở Hub nhân vật trên server thế giới (xem 8.6) |

---

## 5. Kịch bản người TRẢ GIÁ

**Tiểu Vân (Nga Mi) và Hắc Long (Thiên Vương) cùng muốn Phục Ma Đao.**

1. **Sàn Đấu Giá**: bộ lọc như Giao Thương + **Sắp xếp**: `Sắp hết giờ` (mặc định) / `Mới rao` / `Giá thấp` / `Giá cao` / `Nhiều lượt`.
   Thẻ món: `[icon] Phục Ma Đao · Hiện tại 500 vạn (khởi điểm) · Mua đứt 2000 vạn · Còn 11:58:02 · 0 lượt`.
   Còn < 5 phút: đồng hồ đỏ nhấp nháy. Phiên của chính mình có nhãn `Của bạn` và không có nút trả.
2. Chạm thẻ → hộp chi tiết (chỉ số đồ lấy từ **dữ liệu món thật server gửi**, không từ lời rao) + khung trả giá:
   ```
   Giá hiện tại: 500 vạn   Người dẫn: —        Còn 11:57:40
   Trả tối thiểu: 500 vạn
   Bạn trả: [ 500 ]  [+5%] [+10%] [+50%]       Túi: 1.234 vạn
            [ Trả Giá ]      [ Mua Đứt 2000 vạn ]
   Tiền trả sẽ bị giữ tới khi bạn bị trả vượt (hoàn lại) hoặc phiên kết thúc.
   ```
3. Tiểu Vân trả **600 vạn** → hộp xác nhận *"Trả 600 vạn cho Phục Ma Đao? Tiền sẽ bị giữ."* → 600 vạn rời túi.
4. Hắc Long trả **700 vạn** (≥ 600 + 5% = 630). Tiểu Vân:
   - 600 vạn **hoàn lại** (vào túi nếu đang online và chưa chạm trần 2 tỷ, không thì Hòm Nhận),
   - thông báo đỏ: *"Bạn bị trả vượt ở Phục Ma Đao (700 vạn). [Trả tiếp]"*.
5. **Tôi Đang Trả** của Tiểu Vân: `Đang dẫn` (xanh) / `Bị vượt` (đỏ, có nút Trả tiếp) / `Thắng` / `Thua` (ẩn sau 24h).
6. Còn 3 phút, Tiểu Vân trả **820 vạn** → phiên cộng 5 phút, mọi người đang xem phiên thấy *"Phiên được gia hạn 5 phút"*.
7. Hết giờ → Tiểu Vân **thắng**: Phục Ma Đao vào Hòm Nhận; online và túi còn chỗ thì vào thẳng túi.
   Thư: *"Chúc mừng! Bạn đấu giá thành công Phục Ma Đao với 820 vạn."*

**Mua Đứt**: hộp xác nhận ghi rõ số tiền → server kiểm tra phiên còn chạy + chưa ai trả ≥ giá mua đứt → trừ tiền,
đóng phiên ngay, người đang dẫn được hoàn tiền.

**Không rút giá**: đã trả thì không rút lại được (ghi rõ trong hộp xác nhận).

---

## 6. Hòm Nhận — xử lý TÚI ĐẦY và các chỗ "không nhận được"

### 6.1 Vì sao cần

Đồ chỉ giao vào túi khi **chắc chắn vừa**. Không nhét vào ô (0,0) của rương dự phòng, không xếp chồng lên món khác,
không rơi xuống đất. Món chưa vào được thì **nằm yên trong Hòm Nhận trên server** tới khi người chơi dọn túi.

### 6.2 Giao diện

```
Hòm Nhận (3 / 30)                                         [ Nhận tất cả ]
──────────────────────────────────────────────────────────────────────────
[icon] Phục Ma Đao     Thắng đấu giá · 2 giờ trước        cần ô 2×4   [ Nhận ]
[$]    779 vạn lượng   Tiền bán Ngọc Bội Bích Hải          tiền        [ Nhận ]
[$]    600 vạn lượng   Hoàn tiền (bị trả vượt)             tiền        [ Nhận ]
```

### 6.3 Luật nhận

| Tình huống | Xử lý |
|---|---|
| Túi còn chỗ vừa món | **Nhận** → món vào túi, xoá khỏi Hòm |
| Túi **không đủ ô** cho món | nút **Nhận** mờ, chữ đỏ dưới món: *"Hành trang không đủ chỗ (cần ô 2×4). Hãy dọn túi."* Server cũng kiểm tra lại — client sửa nút cũng không lách được |
| Muốn nhận thẳng vào rương | nút phụ **Nhận vào rương** chỉ sáng khi đang đứng cạnh Thủ khố / rương mở và **ngăn rương đã mở khoá** còn chỗ. Không bao giờ đưa vào ngăn Rương Khóa chưa mở |
| **Nhận tất cả** | nhận lần lượt những món vừa; món không vừa ở lại, báo *"Đã nhận 2 / 3, còn 1 món chưa đủ chỗ."* |
| Tiền: túi + tiền nhận > 2 tỷ (trần `MAX_GOLD`) | nhận phần vừa túi, **phần dư ở lại Hòm**, báo *"Túi đầy tiền, còn X lượng trong Hòm Nhận."* (không tự đổ vào rương để người chơi biết tiền ở đâu) |
| KNB chạm trần | như trên |
| Đang giao dịch / bày quầy / Khóa bảo vệ chưa mở | nút Nhận mờ, lý do tương ứng |
| Hòm đầy 30 mục | chặn **rao mới** và **trả giá mới** tới khi dọn; tiền hoàn / đồ thắng **vẫn luôn được thêm vào** (không bao giờ vứt) |
| Để lâu không nhận | giữ **vô thời hạn**, không tự xoá. Mỗi lần vào game có nhắc nếu Hòm còn đồ |
| Tự động nhận khi online | khi một mục mới vào Hòm mà người chơi đang online: tiền → vào túi ngay nếu vừa trần; đồ → vào túi ngay nếu vừa ô; không vừa thì để Hòm + báo |

### 6.4 Món là ngựa / món ghép bộ / món có ô khảm

Giao nguyên dạng `ItemInstance.to_dict()` đã lưu lúc rao (uid giữ nguyên, độ bền, ô khảm, dòng thuộc tính giữ nguyên).
Không "tạo lại" món từ ID — tránh mất dòng hoặc sinh món mới.

---

## 7. Khoá nút — bảng đầy đủ

Mọi nút dưới đây **mờ + có dòng lý do** khi bị khoá; server **luôn kiểm tra lại** dù client có mở nút.
Sau khi bấm, nút chuyển **"Đang xử lý…"** và khoá cho tới khi server trả lời (hoặc hết 8 giây → mở lại, báo *"Mạng chậm, hãy thử lại"*;
lần thử lại dùng **cùng `req_id`** nên không bị làm 2 lần).

| Nút | Khoá khi |
|---|---|
| **Rao Bán** | đủ 5 phiên · không đủ phí · món không rao được · giá sai · đang giao dịch / bày quầy / cược PK / trong trận · Hòm Nhận đầy · Khóa bảo vệ · chưa kết nối server · thiết bị mới < 24 giờ mà món là Hoàng Kim/tím hoặc giá > 5000 vạn / 500 KNB · không ở Hub |
| **Sửa lời rao** | đã có lượt trả · phiên đã kết thúc |
| **Huỷ** (phiên) | đã có lượt trả · còn < 5 phút · phiên đã kết thúc |
| **Rao lại** | như Rao Bán + món không còn trong Hòm |
| **Trả Giá** | phiên của mình / cùng tài khoản · đang là người dẫn · số tiền < tối thiểu · không đủ tiền · phiên đã kết thúc hoặc tạm dừng · đang dẫn 20 phiên · Hòm Nhận đầy · đang bận việc khác · Khóa bảo vệ · gửi lượt trả cho phiên này < 2 giây trước |
| **[+5%] [+10%] [+50%]** | phiên đã kết thúc; ô số tự kẹp trong [tối thiểu, mua đứt, tiền trong túi] |
| **Mua Đứt** | phiên không có giá mua đứt · giá hiện tại ≥ giá mua đứt · không đủ tiền · các lý do chung như Trả Giá |
| **Nhận** / **Nhận tất cả** | không đủ ô / chạm trần tiền · đang giao dịch / bày quầy · Khóa bảo vệ |
| **Nhận vào rương** | không đứng cạnh Thủ khố · ngăn đã mở khoá không đủ chỗ |
| **Trả tiếp** (thông báo bị vượt) | phiên đã kết thúc (mở hộp sẽ báo *"Phiên đã kết thúc"*) |
| Tab **Đấu Giá** | chơi offline · chưa đăng nhập / server đấu giá đang khởi động (*"Đấu giá đang khởi động, thử lại sau."*) |

Khi đồng hồ phiên về 0 trên màn hình, client khoá ngay Trả Giá / Mua Đứt và hiện *"Đang chốt phiên…"* tới khi server báo kết quả
(có thể phiên vừa được gia hạn — server gửi `until` mới thì mở lại).

---

## 8. Bảo mật & lỗi phải tránh

### 8.1 Nhân bản đồ / tiền

| Lỗ | Cách chặn |
|---|---|
| Rao xong, client gửi hồ sơ cũ (còn món) lên lưu → món quay lại túi, vẫn nằm trong phiên | `ProfileGuard._guard_items`: uid đang ở phiên / Hòm Nhận **không được có** trong hồ sơ client; có thì bỏ ra + ghi log nghi gian lận |
| Trả giá xong, client gửi hồ sơ còn tiền cũ | `_guard_money` coi tiền giữ là "đã tiêu"; server giữ số tiền chuẩn |
| Hoàn tiền 2 lần (bị vượt + đóng phiên cùng lúc) | mỗi khoản hoàn có `ledger_id` duy nhất; chỉ người **đang dẫn** mới có tiền giữ, đổi người dẫn = 1 bước nguyên khối |
| Bấm Nhận 2 lần / mạng lag gửi lại | `req_id` + mục Hòm bị xoá **trước** khi trả lời |
| Sập server sau khi trừ tiền, trước khi lưu phiên | ghi phiên + tiền giữ + hồ sơ **cùng 1 transaction** ở server tài khoản; chỉ trả "thành công" cho client **sau** khi ghi xong |
| 2 server game cùng xử lý 1 phiên | chỉ **1 nơi** quản sổ đấu giá (server thế giới); server khác chỉ chuyển tiếp yêu cầu |
| Huỷ phiên đúng lúc có người trả | cả hai chạy tuần tự trên 1 luồng; ai tới trước thắng, người sau nhận lỗi rõ ràng |
| Món trùng uid ở nơi khác (rương, chợ, quầy) | lúc rao kiểm tra uid chỉ tồn tại 1 nơi trong toàn bộ hồ sơ |

### 8.2 Client sửa dữ liệu gửi lên

- Client chỉ gửi `{op, req_id, id phiên, amount}` (hoặc `uid` + giá + thời gian lúc rao). Mọi thứ khác server tự tính.
- `amount` phải là số nguyên dương, ≤ `MAX_PRICE`, kiểu int64; từ chối số âm / số thực / chuỗi / số khổng lồ (tràn số).
- Tiền trong túi chỉ đổi qua quy tắc lưu tiền (mục 1.9): đọc số DB → so với số hiện tại → ghi có điều kiện → lưu ngay.
  Hồ sơ client gửi lên **không bao giờ** được làm tiền đấu giá tăng hay giảm.
- Thời gian phiên chỉ nhận 1 trong 4 giá trị; giá trị khác → từ chối.
- Chuỗi JSON giới hạn 4 KB như `C_MARKET`; lời rao qua `clean_note`.

### 8.3 Thổi giá / rửa tiền / lừa đảo

| Hành vi | Chặn / phát hiện |
|---|---|
| Dùng nick phụ cùng tài khoản trả giá đồ mình | cấm theo `account_id` |
| Dùng tài khoản khác cùng máy / cùng IP để thổi giá | không chặn cứng (chung nhà, quán net), **gắn cờ** cho Admin khi người rao và người trả trùng IP/thiết bị nhiều lần |
| Rửa tiền: rao đồ rác giá 1 tỷ cho bạn mua đứt | thuế 5% làm việc này tốn; Admin có báo cáo "giá chốt bất thường so với giá trung bình món cùng loại" |
| Rao mồi rồi huỷ phút cuối | cấm huỷ khi có lượt trả và khi còn < 5 phút |
| Lời rao lừa ("3 dòng kháng hoả 50%") | lời rao chốt sau lượt trả đầu; chỉ số hiện từ dữ liệu món thật, lời rao để chữ xám nhỏ + nhãn "Lời người rao" |
| Tên món giả (đặt tên trùng đồ hiếm) | tên hiện theo dữ liệu món, không theo chữ người chơi gõ |
| Cướp giây cuối bằng bot | gia hạn 5 phút + giới hạn 1 lượt / 2 giây / phiên / người |
| Spam yêu cầu | `MIN_OP_GAP` 0,15 giây + `_busy_conns` như chợ; quá 30 yêu cầu / 10 giây → khoá đấu giá 60 giây |
| Bị quấy rối vì lộ tên | đã chốt **hiện đủ tên** người trả giá (minh bạch, chống thổi giá ẩn); người chơi bị quấy dùng chức năng chặn / tố cáo sẵn có |

### 8.4 Khóa bảo vệ & tài khoản bị lấy cắp

- Thêm `SecurityLock.A_AUCTION_LIST`, `A_AUCTION_BID`, `A_AUCTION_CLAIM`. Khóa bật thì phải nhập mật khẩu khóa.
- **Hoàn tiền vào Hòm không cần mở khóa** (là tiền của mình trở về), nhưng **rút từ Hòm ra túi** thì cần — kẻ trộm không dùng đấu giá chuyển đồ đi được.
- Đăng nhập từ thiết bị mới: 24 giờ đầu không được rao đồ Hoàng Kim/tím hoặc đặt giá > 5000 vạn / 500 KNB (đã chốt: có làm).

### 8.5 Thời gian

- Chỉ dùng giờ server. Server tắt / bảo trì: lúc bật lại **cộng bù** thời gian đã tắt cho mọi phiên đang chạy, và nếu phiên lẽ ra hết trong lúc tắt thì cho thêm tối thiểu 10 phút để người chơi kịp vào trả.
- Đóng phiên theo vòng lặp mỗi giây trên server, không phụ thuộc có ai mở tab.

### 8.6 Nhiều server (thế giới / chiến trường / phòng train)

Hồ sơ nhân vật chỉ được 1 server giữ quyền ghi tại một thời điểm. **Đã chốt:** đấu giá đặt ở **server thế giới** và chỉ
thao tác được **trong Hub nhân vật** (màn Hub → nút Giao Dịch → Chợ → tab Đấu Giá), giống cách mở Chợ hiện nay.
Đang ở map đánh quái / chiến trường / phòng train / PUBG / Lộn Xộn thì không mở được Chợ nên không thao tác đấu giá; thông báo
bị vượt / thắng vẫn hiện, bấm vào thì báo *"Hãy về Hub để giao dịch đấu giá."* — tránh 2 server cùng sửa tiền của 1 nhân vật.

### 8.7 Nhật ký & công cụ Admin

- `auction_ledger` ghi mọi lần tiền/đồ di chuyển (không xoá, giữ ≥ 180 ngày).
- Web Admin (repo backend): tìm phiên theo món / người / thời gian; **Tạm dừng phiên** (hoàn người dẫn, đồ về Hòm người rao);
  xem cờ nghi vấn; bảng đối soát tiền giữ.
- Admin **không** được sửa giá phiên đang chạy — chỉ dừng.

---

## 9. Tình huống đặc biệt (tổng hợp)

| # | Tình huống | Xử lý |
|---|---|---|
| 1 | 2 người bấm Trả Giá cùng lúc cùng số tiền | người tới server trước dẫn; người sau báo *"Giá đã đổi, tối thiểu bây giờ là X"*, **không trừ tiền** |
| 2 | Trả giá đúng giây cuối, server nhận sau khi phiên đã đóng | từ chối, *"Phiên đã kết thúc"*, không trừ tiền |
| 3 | Người đang dẫn tự trả cao hơn chính mình | chặn (nút Trả Giá mờ khi đang dẫn) |
| 4 | Người dẫn bị khoá tài khoản giữa phiên | lượt của họ bị huỷ, tiền vào Hòm của họ. Những người bị vượt trước đó đã được hoàn tiền rồi nên không thể "trả lại" cho họ → phiên **về giá khởi điểm, không người dẫn**, cộng thêm 30 phút, báo cho những ai từng trả giá phiên này |
| 5 | Người thắng bị khoá tài khoản sau khi thắng | đồ nằm trong Hòm của họ; Admin quyết |
| 6 | Món hết hạn dùng trong lúc nằm Hòm | đã chặn ngay từ lúc rao (hạn dùng phải còn > thời gian phiên + 7 ngày); nếu vẫn hết thì món vẫn giao, hiện "đã hết hạn" như các nơi khác |
| 7 | Mua Đứt khi đang có người dẫn | được; người dẫn hoàn tiền, phiên đóng |
| 8 | Trả giá ≥ giá mua đứt | tính là Mua Đứt, chỉ trừ đúng giá mua đứt |
| 9 | Người rao đang offline lúc bán | tiền vào Hòm, thư gộp khi vào game |
| 10 | Người thắng túi đầy | đồ vào Hòm, nút Nhận khoá tới khi đủ ô (mục 6) |
| 11 | Tiền nhận làm túi vượt 2 tỷ | nhận phần vừa, phần dư ở lại Hòm |
| 12 | Đổi phái / đổi tên giữa phiên | phiên lưu `character_id`, tên hiện lấy mới nhất |
| 13 | Xoá nhân vật | chặn khi còn phiên / còn mục trong Hòm |
| 14 | Phiên bị lỗi đối soát (tiền giữ lệch) | tự **tạm dừng**, ẩn khỏi sàn, báo Admin; không ai mất gì tới khi Admin xử lý |
| 15 | Server tài khoản (DB) chập chờn | **không** cho rao / trả / nhận (trả lời *"Đấu giá tạm bận"*) — khác chợ thường (lưu sau, thử lại), vì đây là tiền giữ |
| 16 | Client bản cũ chưa có tab Đấu Giá | server không gửi gì; khi cập nhật thì thấy Hòm Nhận như bình thường |
| 17 | Người chơi mở hộp trả giá rồi để đó 10 phút | lúc bấm, server dùng giá mới nhất; client nhận `S_AUCTION` cập nhật giá cho phiên đang mở để tự sửa "trả tối thiểu" |
| 18 | Bị trả vượt quá nhiều lần → spam thông báo | gộp: cùng phiên chỉ 1 dòng, cập nhật số mới |

---

## 10. Phác thảo kỹ thuật

**Game (repo này)**
- `systems/social/auction_book.gd` (`AuctionBook`): luật thuần, Dictionary. Phiên:
  `{id, sid, aid (account), seller, item, cur, start, buyout, top_bid, top_sid, top_aid, top_name, bids:[{sid,name,amt,at}],
  at, until, ext_count, state: on|paused|sold|unsold|cancelled, note, note_locked}`.
  Hàm: `list_item`, `edit_note`, `cancel`, `bid`, `buyout`, `close_due(now)`, `query(filter, sort, page)`.
- `systems/social/auction_inbox.gd`: Hòm Nhận `{id, sid, kind: item|gold|jade, item?, amount?, reason, at}`; `claim(id)`, `claim_all()` kiểm tra ô / trần tiền.
- `net/server/auction_server.gd`: gói **riêng** `C_AUCTION` / `S_AUCTION` (tăng NetProto) vì có đẩy sự kiện (`outbid`, `extended`,
  `closed`, `inbox`) cho người đang xem; `tick()` đóng phiên mỗi giây; `req_id` cache 60 giây.
- `ProfileGuard`: thêm uid trong phiên/Hòm vào danh sách "không được có trong hồ sơ client"; tiền giữ vào phép tính tiền.
- `SecurityLock`: 3 hành động mới.
- UI: `ui/social/auction_panel.gd` gắn vào `MarketWindow` làm tab thứ 2, ngay sau Giao Thương (enum `Tab` thêm `AUCTION` sau `MARKET`; khung từ `GameUi`), ẩn/khoá khi offline.

**Backend (repo `kiem-hiep-server`)** — sửa cùng lúc cho khớp:
- Migration: `auctions`, `auction_inbox`, `auction_ledger`.
- `/internal/auction/*`: mỗi lệnh (rao, trả, mua đứt, đóng, nhận, huỷ) = 1 transaction ghi phiên + hồ sơ + ledger.
- Web Admin: tra cứu, tạm dừng, đối soát, cờ nghi vấn.

---

## 11. Danh sách test (`tests/auction_tests.gd` + test online)

- Bước giá: tối thiểu đúng, làm tròn lên, lượt đầu = khởi điểm.
- Bị vượt → hoàn đúng 1 lần; người dẫn mới bị trừ đúng.
- Gia hạn: trả trong 5' cuối cộng 5', tối đa 6 lần; trả ngoài 5' không cộng.
- Mua Đứt khi có/không có người dẫn; trả ≥ mua đứt = mua đứt.
- Huỷ: được khi 0 lượt; bị chặn khi có lượt / còn < 5'.
- Cấm tự trả giá (cùng nhân vật, cùng tài khoản).
- Hòm Nhận: túi đầy → không nhận được, món còn nguyên; vừa ô → vào đúng; tiền vượt trần → nhận phần vừa.
- **Nhân bản**: rao xong gửi hồ sơ cũ → món không quay lại; trả giá xong gửi hồ sơ cũ → tiền không quay lại.
- `req_id` lặp → làm đúng 1 lần.
- Lưu tiền: nhận tiền khi RAM giữ số cũ thấp hơn DB → không ghi đè số thấp hơn, tiền ở lại Hòm, có log `money_regress`.
- Lưu tiền: tiền bị chỗ khác đổi giữa lúc đọc và ghi → cập nhật có điều kiện thất bại → đọc lại, tính lại đúng.
- Trừ tiền khi DB không đủ (dù RAM/client tưởng đủ) → từ chối, không âm.
- 2 lượt trả cùng tick → 1 thắng, 1 lỗi, không trừ tiền người lỗi.
- Tắt server giữa phiên → bật lại cộng bù, đối soát khớp.
- DB lỗi → từ chối thao tác, không trừ gì.
- Offline → tab khoá, không gửi gói.
- Thiết bị mới < 24 giờ: rao đồ Hoàng Kim/tím hoặc giá vượt mức → bị chặn; sau 24 giờ → được.
- Ngoài Hub (map đánh quái / chiến trường) → không thao tác được.

---

## 12. Rà soát lỗ hổng lần 2 (đã đối chiếu code hiện tại)

| # | Lỗ hổng | Vì sao xảy ra | Cách vá |
|---|---|---|---|
| L1 | **2 nơi cùng ghi tiền** → tiền bị ghi đè số cũ | lệnh đấu giá ghi DB, nhưng RAM `c.data` vẫn số cũ; `_save` định kỳ ghi cả khối hồ sơ đè lên | mọi lệnh đấu giá đổi tiền **đi qua đúng hàng đợi lưu của nhân vật** (`c.saving` / `save_queued`): chờ lần lưu đang chạy xong → đổi tiền trong RAM → lưu ngay kèm phiên/Hòm/ledger theo `char_version` → nhận version mới. Không có đường ghi tiền thứ hai |
| L2 | Lệnh đấu giá chen giữa lúc hồ sơ đang lưu | `_save` có `await`; lệnh đấu giá đổi RAM trong lúc đó → lần lưu đang chạy mang số cũ | khi `c.saving` đang chạy: trả *"Đang lưu nhân vật, thử lại sau giây lát"* hoặc xếp lệnh chờ; không đổi RAM giữa chừng |
| L3 | Hồ sơ đang ở server khác (chiến trường, phòng train, PUBG) | server đó giữ RAM + version riêng | chỉ thao tác trong Hub nhân vật trên server thế giới (mục 8.6). Tiền bán / tiền hoàn chỉ vào **Hòm** (bảng riêng), không ghi vào hồ sơ đang ở server khác |
| L4 | Người rao/người dẫn offline mà vẫn phải cộng tiền | không có RAM, không có kết nối | **không bao giờ ghi thẳng vào hồ sơ người offline**: chỉ thêm dòng vào Hòm Nhận. Tiền vào túi chỉ khi chính họ online và bấm/tự nhận |
| L5 | Phiên tới giờ đóng nhưng DB đang lỗi | vòng đóng phiên không ghi được | phiên sang trạng thái `closing`: **ngừng nhận lượt trả** (đã quá `until`), thử đóng lại mỗi 5 giây; không ai được tiền/đồ cho tới khi ghi xong |
| L6 | `req_id` của 2 người trùng nhau | cache theo `req_id` toàn cục | cache theo **(character_id, req_id)** |
| L7 | Sau 6 lần gia hạn, cướp giây cuối lại được | giới hạn cứng | **đã chốt: dừng hẳn** sau 6 lần (tối đa +30 phút). Sau lần thứ 6, thẻ phiên ghi *"Hết gia hạn — phiên kết thúc đúng giờ"* để mọi người biết trước |
| L8 | Phí rao / tiền trả lấy từ đâu | chợ hiện tại `deduct_tax` lấy **cả túi lẫn rương** | đấu giá **chỉ dùng tiền trong túi** cho mọi khoản trừ (dễ hiểu, tránh rút rương ngầm) |
| L9 | Nhập đơn vị sai (vạn ↔ lượng) | hộp nhập theo "vạn", gói gửi theo "lượng" | client đổi sang lượng trước khi gửi, hộp xác nhận ghi **số lượng đầy đủ** (`8.200.000 lượng`); server kiểm tra lại bước giá theo lượng |
| L10 | Spam kênh Thế giới bằng rao đồ tím rẻ | — | **không còn**: đã chốt không rao lên kênh Thế giới |
| L11 | Món đổi chủ khi đang trong phiên (Admin thu hồi, món bị báo lừa đảo) | — | Admin "Tạm dừng" → món về Hòm người rao, người dẫn hoàn tiền; mọi thứ qua ledger |
| L12 | Rao rồi đổi tên nhân vật để lừa "người bán uy tín" | tên lưu lúc rao | hiện thêm **ID 9 số** của người rao trong hộp chi tiết |
| L13 | Thổi giá bằng nick khác tài khoản rồi tự thắng để "kéo giá thị trường" | không chặn cứng được | lịch sử giá (mục 13) **bỏ qua** phiên có người rao và người thắng trùng IP/thiết bị |
| L14 | Hòm Nhận phình to vô hạn (đồ không bán được, người bỏ game) | giữ vô thời hạn | giữ vô thời hạn nhưng **sau 90 ngày** chuyển sang lưu trữ lạnh (không tải lúc vào game), vào Hòm bấm "Xem đồ cũ" mới tải |
| L15 | Client cũ không biết gói `C_AUCTION` | khác phiên bản | tăng `NetProto` version; client cũ bị yêu cầu cập nhật như các lần trước |

## 13. Cách cho tiện lợi hơn

| Tiện ích | Mô tả | Ghi chú an toàn |
|---|---|---|
| **Rao từ túi đồ** | chạm món trong hành trang → menu có thêm **"Đấu giá"**, mở thẳng hộp rao | cùng các kiểm tra của mục 4.2 |
| **Gợi ý giá** | hộp rao hiện *"Giá chốt gần đây của món cùng loại: 650 – 900 vạn (12 phiên / 30 ngày)"* | chỉ tính phiên đã bán, bỏ phiên nghi thổi giá (L13) |
| **Nhớ lựa chọn lần trước** | loại tiền, thời gian phiên, tỉ lệ mua đứt lần trước tự điền | lưu trên máy (tiện ích cá nhân), không ảnh hưởng server |
| **Theo dõi phiên ★** | bấm sao để theo dõi; tab **Tôi Đang Trả** có thêm mục "Đang theo dõi"; báo khi còn 10 phút | tối đa 50 phiên theo dõi |
| **Bộ lọc nhanh** | nút bật/tắt: `Có mua đứt` · `Còn < 1 giờ` · `Chưa ai trả` · `Hợp phái tôi` | chỉ là lọc phía server |
| **Link món trong chat** | người chơi tự dán link phiên vào chat → bấm mở thẳng phiên (khi đang ở Hub) | link chỉ chứa mã phiên, server tra lại |
| **Trả tiếp 1 chạm** | thông báo bị vượt có nút **Trả tiếp +5%** → hộp xác nhận đã điền sẵn giá tối thiểu mới | vẫn có hộp xác nhận |
| **Chấm đỏ** | tab Đấu Giá và Hòm Nhận có số đỏ (như Nhân Vật ●1) khi có đồ chờ nhận / bị vượt | |
| **Nhận tất cả + tự nhận** | đã có ở mục 6; thêm tuỳ chọn *"Tự nhận vào túi khi còn chỗ"* (mặc định bật) | vẫn qua quy tắc lưu tiền 1.9 |
| **Rao lại 1 chạm** | phiên không bán được → **Rao lại** với giá cũ hoặc **Rao lại −10%** | tính phí rao mới |

## 14. Quyết định đã chốt (2026-11-28)

| # | Điểm | Chốt |
|---|---|---|
| 1 | Con số (5 phiên, 6/12/24/48h, phí 1%, thuế 5%, bước 5%, gia hạn 5' × 6, Hòm 30 mục, dẫn ≤ 20 phiên) | chưa trả lời → **tạm giữ đề xuất**, đổi được lúc code |
| 2 | Rao kênh Thế giới khi rao đồ Hoàng Kim / tím | **Không** |
| 3 | Tên người trả giá | **Hiện đủ tên** |
| 4 | Đấu giá bằng KNB | **Có** (Ngân lượng hoặc KNB, chọn lúc rao) |
| 5 | Nơi thao tác | **Chỉ server thế giới, trong Hub nhân vật** |
| 6 | Người dẫn bị khoá tài khoản | chưa trả lời rõ → **tạm theo đề xuất**: phiên về giá khởi điểm + 30 phút |
| 7 | Giới hạn thiết bị mới 24 giờ | **Có làm** |
| 8 | Trả giá tự động (giá trần) | **Không làm** |
| 9 | Gia hạn phút cuối sau 6 lần | **Dừng hẳn** |
| 10 | Chỉ dùng tiền trong túi cho phí rao và trả giá | **Đồng ý** |

## 15. Trạng thái code (2026-11-28)

**Đã làm**
- Backend (`kiem-hiep-server`): migration `0017_auction.sql` (auctions, auction_inbox, auction_ledger chỉ-thêm),
  `account/auction.go` — `GET /internal/game/auction`, `POST /internal/game/auction/commit` (1 transaction: hồ sơ theo version +
  đối chiếu tiền DB `mới = đang lưu + khoản đổi`, phiên, Hòm, sổ cái; nhận Hòm phải xoá đúng 1 dòng); join trả `trusted_device`
  (IP lần đăng nhập gần nhất đã thấy > 24 giờ); chặn xoá nhân vật còn phiên / đang dẫn / Hòm còn đồ. Build + vet Go đạt (Docker),
  migration đã chạy trên DB dev. Sửa kèm lỗi có sẵn: `/internal/game/status` quét thiếu 2 cột (is_gm, last_login_at) nên lỗi 500 —
  quà KNB / khoá / cấm chat không tới người đang online.
- Game: `AuctionBook` (luật + Hòm Nhận, Change apply/revert), `AuctionServer` (flush_save → lock_save → apply → commit → revert khi
  lỗi; khoá phiên / mục Hòm khi đang ghi; req_id; giới hạn spam; đóng phiên mỗi giây; khoá tài khoản → huỷ lượt dẫn),
  NetProto v8 (`C_AUCTION` 42 / `S_AUCTION` 51), `SecurityLock` thêm 3 hành động, `AuctionPanel` = tab Đấu Giá sau Giao Thương.
- Test online: `tests/auction_online_tests.gd` 35/35 (3 người ở Hub + 1 ở map, KNB nạp giả lập; kiểm KNB đã lưu DB sau mỗi bước,
  req_id lặp, chống nhân bản bằng hồ sơ cũ, mua đứt, Hòm, thuế, chặn xoá nhân vật). Sổ cái khớp, DB chặn sửa sổ.
- Test: `tests/auction_tests.gd` 79/79 (luật, hoàn tiền, gia hạn, mua đứt, huỷ, đóng phiên, túi đầy, trần tiền, hoàn tác, thiết bị mới,
  khoá tài khoản, khoá bảo vệ).

**Chưa làm / chưa kiểm**
- Chưa thử bằng giao diện thật trên máy người chơi; game server Docker dev vẫn bản cũ (NetProto v7) — cần `bash server/dev.sh build`.
- Chưa có: web Admin (tra cứu, tạm dừng phiên, đối soát tiền giữ, cờ trùng IP), theo dõi ★, link phiên trong chat, lưu trữ lạnh Hòm
  > 90 ngày, đối soát tổng tiền giữ khi khởi động.
- Khoá tài khoản chỉ bắt được người đang online (lượt dẫn của người bị khoá lúc offline chưa tự huỷ).
