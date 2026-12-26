# Plan: các chức năng còn thiếu của App Clan

Lập ngày 2026-12-25, dựa trên mã 0.1.2 cộng phần kéo sắp xếp icon và tiếng Anh.
Cỡ việc: **S** nhỏ, **M** vừa, **L** lớn.

| Giai đoạn | Bản | Nội dung | Cỡ | Cần trước |
|---|---|---|---|---|
| 0 | – | Gom phần chưa commit, thêm GitHub Actions | S | – |
| 1 | 0.2.0 | Tên và màu nhóm, phím tắt, Settings, mở cùng máy, mở cả bộ app | M | 0 |
| 2 | 0.3.0 | App list ngang kiểu tab trình duyệt | L | 0 (nên sau 1) |
| 3 | 0.4.0 | Tìm kiếm, tự thêm cửa sổ, kéo cửa sổ vào nhóm, giữ file trên icon | M–L | 1, 2 |
| 4 | 0.5.0 | Chia đôi hai app trong nhóm | L | 2 |
| 5 | bất kỳ | Notarize, tự cập nhật | M | Tài khoản Apple Developer |
| – | để sau | Xem trước cửa sổ, tự ẩn thanh, thanh ở phải/dưới, lệnh Terminal | – | 2 |

Quy tắc chung:

- Trường mới trong `ClanState` luôn là optional, để file `clan*.json` cũ vẫn mở được.
- Chuỗi mới viết tiếng Anh trong mã và thêm bản dịch vào `Resources/vi.lproj/Localizable.strings`.
- Xong mỗi giai đoạn: `swift test`, xem `--snapshot` sáng và tối, `scripts/build.sh`, cập nhật README.
- Kéo thả thật và hai màn hình do người dùng thử. Không chụp màn hình, không điều khiển chuột của người dùng.

---

## Giai đoạn 0 – Chốt nền

Đã xong trên nhánh `claude/sweet-lederberg-6a357c`: kéo sắp xếp icon, tiếng Anh, nút **+** mới, plan này và
GitHub Actions (`.github/workflows/ci.yml`: test, build, ảnh `--snapshot`). `main` chưa đổi.

Giai đoạn 1 và 2 đã viết xong ngay trên Mac ngày 2026-12-26, mỗi giai đoạn một nhánh, chưa gộp:
`claude/phase-1-settings` (0.2.0) và `claude/phase-2-tabs` (0.3.0, tách từ nhánh trước).
Người dùng thử rồi mới gộp và làm tiếp giai đoạn 3, 4. Kéo bằng chuột thật và hai màn hình chưa được thử.

---

## Giai đoạn 1 – Việc nhỏ, dùng hằng ngày (0.2.0)

### 1.1 Tên và màu nhóm (S)
- `ClanStore.swift`: thêm `name: String?`, `color: String?`; `title` ưu tiên `name`.
- `BarView.swift`, menu **⋯**: **Rename Group…** và menu con **Color** (8 màu hệ thống và "None"). Dùng lại kiểu hộp thoại của `MemberButton.rename()`.
- Màu nhóm thay `accentColor` ở vạch chỉ app đang mở, và ở `MissionStrip`.
- `backdrop.title` dùng tên nhóm, để Mission Control hiện đúng tên khi nhóm trống.

### 1.2 Phím tới/lùi và đổi phím (M)
- `HotKeys.swift`: chuyển từ 9 phím cố định sang bảng `Action → phím`, lưu trong `UserDefaults`; đăng ký lại khi đổi.
- Mặc định: ⌃⌥Tab tới, ⌃⌥⇧Tab lùi, bỏ qua app chưa chạy. Không dùng ⌃⌥←/→ vì trùng phím mặc định của Rectangle.
- Giữ ⌃⌥1–9. Báo ngay trong Settings nếu `RegisterEventHotKey` trả về lỗi.

### 1.3 Cửa sổ Settings, mở cùng máy (S–M)
- File mới `Settings.swift`, mở bằng ⌘, hoặc menu **⋯**. Hai mục: General và Shortcuts.
- Mở cùng máy bằng `SMAppService.mainApp`. Đọc trạng thái từ `status`, không lưu riêng, vì người dùng có thể tắt trong System Settings.

### 1.4 Mở cả bộ app (S)
- `Clan.openAll()`: chạy các app chưa mở với `activates = false`, `hides = true`, và ghi vào `HiddenApps` để vẫn hiện lại được sau crash.
- Menu **⋯** → **Open All Apps**. Settings có mục "mở cả bộ khi mở lại nhóm", mặc định tắt.

**Test:** đọc file cũ không có trường mới; `title` có và không có tên; tới/lùi quay vòng và bỏ qua app chưa chạy.
**Xong khi:** mọi mục trên chạy được mà không sửa file cấu hình bằng tay.

---

## Giai đoạn 2 – App list ngang kiểu tab (0.3.0)

### 2.1 Hình học theo cạnh (M) – làm trước, chưa đổi giao diện
- `Layout.swift`: thêm `enum ListSide { left, top }` (tên `Edge` trùng với SwiftUI) với độ dày 52 (trái) và 36 (trên).
- Nhận thêm `edge`: `bar(beside:)`, `fit`, `reachable`, `fills`, `needsRoom`, `besideList`, `cascade`, `initialWindow`. Mặc định `.left` để test cũ giữ nguyên.
- Thêm hàm ngược "từ thanh ra cửa sổ", thay chỗ `Shell.drag` đang tự tính `list.maxX`.

### 2.2 Vỏ cửa sổ (M)
`Shell.swift`, `Dragging.swift`, `Snapshot.swift`, `Clan.updateLevel()`:
- Miếng lấp góc: trái-trên và trái-dưới đổi thành trái-trên và phải-trên.
- Nền và lớp phủ: cạnh vuông nằm ở phía giáp thanh.
- Ảnh khi kéo nhóm: thanh nằm trên. Hiện mã dựa vào việc thanh và nền chung góc dưới trái; điều này không còn đúng khi thanh ở trên.
- `Reorder.swift`: tính theo trục, `step` là chiều rộng tab thay vì hằng số.

### 2.3 Giao diện tab (M)
- Tách `BarView` thành danh sách dọc và thanh tab, dùng chung **+**, **⋯**, nút cấp quyền.
- Tab: icon 18 pt, tên, số chưa đọc, khoá, **×** khi rê chuột. **×** là "bỏ khỏi nhóm", không đóng cửa sổ.
- Mọi tab rộng bằng nhau, tối đa 200 pt. Khi chật: co lại, rồi chỉ còn icon, rồi cuộn ngang.
- **+** ngay sau tab cuối, **⋯** ở mép phải. Kéo chỗ trống để di chuyển nhóm.
- Tên tab: tên người dùng đặt, rồi tiêu đề cửa sổ, rồi tên app. Hiện tiêu đề chỉ được giữ khi app có nhiều icon, nên thêm bảng tiêu đề **chỉ trong bộ nhớ**, không ghi ra file, để giữ đúng cam kết riêng tư trong README.
- `WindowObserver` nghe thêm `kAXTitleChangedNotification`, để tab đang mở đổi tên ngay.

### 2.4 Đổi kiểu (S)
- `ClanState.side` (lưu ở `position`, optional, mặc định trái). Menu **⋯** → **List Position** → Left / Top. Settings chọn kiểu cho nhóm mới.
- Khi đổi, khung ngoài của nhóm giữ nguyên; cửa sổ app co giãn để nhường chỗ.

**Test:** chạy các test `Layout` liên quan cho cả hai cạnh; thêm test phóng to, kéo sát menu bar, đổi cạnh qua lại không lệch khung.
**Rủi ro:** kéo nhóm và phóng to trên hai màn hình khác độ nét. Cửa sổ rất hẹp (Calculator) làm thanh tab ngắn theo; bản đầu chấp nhận chỉ hiện icon.
**Xong khi:** đổi qua lại giữa hai kiểu khi đang có app mở, kéo qua màn hình khác và phóng to đều không lệch.

---

## Giai đoạn 3 – Tìm và thêm cửa sổ (0.4.0)

### 3.1 Tìm kiếm (M)
- File mới `Search.swift`: ô tìm nổi, phím mặc định ⌃⌥F. Không dùng ⌃⌥Space vì macOS dùng để đổi bộ gõ.
- Tìm trong app và cửa sổ của mọi nhóm, cửa sổ chưa có icon, app đang chạy ngoài nhóm. Enter để chuyển tới hoặc thêm vào nhóm.
- So khớp không phân biệt hoa thường và dấu; đổi "đ" thành "d" riêng vì bộ bỏ dấu của hệ thống không xử lý chữ này.

### 3.2 Tự thêm cửa sổ mới (M)
- Bấm chuột phải vào icon → **Add New Windows Automatically**, lưu theo app trong nhóm.
- Dựa trên `refreshWindows()`: cửa sổ mới xuất hiện trong `freeWindows` thì được thêm. `AX.windows` đã lọc hộp thoại và bảng công cụ.
- `add(window:)` hiện luôn chuyển sang cửa sổ vừa thêm. Cần kiểu thêm im lặng khi app đó không ở phía trước.

### 3.3 Kéo cửa sổ vào danh sách (M)
- Mở rộng `clicked()` và `WindowFollower` để theo dõi cửa sổ ngoài nhóm khi đang bị kéo. Con trỏ vào danh sách thì sáng lên, thả ra thì thêm.
- Chỉ nhận khi cửa sổ thật sự di chuyển theo chuột, để không nhầm với kéo chữ hoặc file.

### 3.4 Giữ file trên icon để chuyển app (S–M)
- Giữ 0,6 giây trên icon thì chuyển sang app đó, rồi thả tiếp vào cửa sổ. File `.app` vẫn là thêm vào nhóm.
- **Thử trước:** nếu nguồn kéo cũng nằm trong nhóm (ví dụ Finder), chuyển app sẽ ẩn nguồn và có thể huỷ thao tác kéo. Nếu đúng vậy, hoãn ẩn nguồn đến khi thả.

**Xong khi:** thêm được cửa sổ bằng cả ba cách và tìm ra app trong nhóm đang đóng.

---

## Giai đoạn 4 – Chia đôi trong nhóm (0.5.0)

Phần khó nhất: `Clan` hiện chỉ giữ **một** `activeID`, `window`, `windowFrame`, `observer`, `follower`.

1. **Thử nghiệm ngắn (S), quyết định làm tiếp hay dừng.** Hai app cùng hiện, cùng nổi lên khi bấm một trong hai, không nháy, thử trên hai màn hình.
2. **Tách `Pane` (L), không đổi hành vi.** Chuyển trạng thái của một cửa sổ từ `Clan` sang `Pane`; `Clan` giữ một hoặc hai pane và biết pane nào đang dùng. Phát hành riêng bước này nếu cần, để dễ tìm lỗi.
3. **Hai pane (L).** `hideOthers` giữ lại cả hai app; bấm vào app ở pane kia chỉ đổi pane đang dùng; kéo hoặc phóng to một cửa sổ thì áp dụng cho cả nhóm.
4. **Thanh chia (M).** Kéo thì chỉ vạch di chuyển, thả ra mới đổi cỡ hai cửa sổ, vì nhiều app đổi cỡ chậm. Double click để chia đều. Tôn trọng cỡ tối thiểu của app.
5. **Giao diện (S).** Bấm chuột phải vào icon hoặc tab → **Show Side by Side**; hai mục đang ghép được đánh dấu. Lưu cặp, hướng và tỉ lệ trong `ClanState`.

**Giới hạn bản đầu:** tối đa hai app; trong Mission Control hai cửa sổ hiện riêng.
**Xong khi:** một cặp app chuyển qua lại, kéo, phóng to và mở lại sau khi khởi động vẫn đúng chỗ.

---

## Giai đoạn 5 – Phát hành rộng

Làm độc lập với các giai đoạn trên. Nên làm sớm: đổi chữ ký khiến người dùng cũ phải cấp lại quyền một lần, nên càng ít người dùng càng tốt.

1. **Người dùng làm:** đăng ký Apple Developer Program (trả phí hằng năm), tạo chứng chỉ Developer ID, lưu thông tin notarize vào Keychain. Máy hiện chỉ có chứng chỉ tự ký.
2. **Notarize (S):** `package.sh` ký với hardened runtime, gửi `notarytool`, rồi `stapler`. Bỏ hướng dẫn "Open Anyway" trong README.
3. **Tự cập nhật (M):** Sparkle 2, file cập nhật đặt trên GitHub. `build.sh` và `package.sh` phải chép và ký thêm framework.
4. Sửa README, mục Quyền riêng tư: App Clan sẽ kết nối mạng để kiểm tra bản mới, có công tắc tắt trong Settings.

**Xong khi:** máy khác tải DMG về mở được ngay, và tự lên được bản kế tiếp.

---

## Để sau

| Chức năng | Lý do |
|---|---|
| Xem trước cửa sổ | Cần quyền Screen Recording, trái với cam kết "không chụp màn hình". App trong nhóm lại đang bị ẩn nên có thể chỉ có ảnh cũ. |
| Tự ẩn thanh | Phần khung dựa trên việc thanh luôn chiếm chỗ. Xem lại sau giai đoạn 2. |
| Thanh ở phải hoặc dưới | Dễ thêm khi đã có `ListSide`; làm nếu có người cần. |
| Lệnh Terminal | Ít người dùng. Nên làm sau khi tên nhóm đã ổn định. |
