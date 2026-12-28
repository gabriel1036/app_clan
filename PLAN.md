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

Giai đoạn 1 đến 4 đã viết xong ngay trên Mac, mỗi giai đoạn một nhánh tách từ nhánh trước, chưa gộp:
`claude/phase-1-settings` (0.2.0), `claude/phase-2-tabs` (0.3.0), `claude/phase-3-search` (0.4.0), `claude/phase-4-split` (0.5.0).
Đã thử với cửa sổ thật và chuột giả. Kéo bằng chuột thật và hai màn hình chưa được thử.

Giai đoạn 5 (notarize, tự cập nhật) đã bỏ ngày 2026-12-28.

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
- `Search.swift` (so khớp, xếp hạng) và `SearchPanel.swift`: ô tìm nổi, phím mặc định ⌃⌥F. Không dùng ⌃⌥Space vì macOS dùng để đổi bộ gõ.
- Tìm trong app và cửa sổ của mọi nhóm, cửa sổ chưa có icon, app đang chạy ngoài nhóm. Enter để chuyển tới hoặc thêm vào nhóm.
- So khớp không phân biệt hoa thường và dấu; đổi "đ" thành "d" riêng vì bộ bỏ dấu của hệ thống không xử lý chữ này.

### 3.2 Tự thêm cửa sổ mới (M)
- Bấm chuột phải vào icon → **Add New Windows Automatically**, lưu theo app trong nhóm.
- Dựa trên `refreshWindows()`: cửa sổ mới xuất hiện trong `freeWindows` thì được thêm. `AX.windows` đã lọc hộp thoại và bảng công cụ.
- `add(window:)` hiện luôn chuyển sang cửa sổ vừa thêm. Cần kiểu thêm im lặng khi app đó không ở phía trước.
- Icon tự thêm thì tự mất khi cửa sổ của nó đóng (`ClanState.goesWithWindow`). App đang thoát cũng đóng cửa sổ trước, nên đợi một chút rồi
  mới bỏ icon; app thoát hẳn thì icon được giữ.
- Mọi cửa sổ của app đã đóng thì cửa sổ mở sau đó thuộc về icon gốc, để giữ cặp cạnh nhau và chỗ trong danh sách. Tiêu đề cho biết rõ là của
  icon khác thì về icon đó (`ClanState.iconForNextWindow`).
- **Đóng cửa sổ** trong menu của icon thay cho **Thoát**, vì thoát thì mọi cửa sổ khác của app cũng mất (`Clan.closeWindow`). Nó bấm nút đỏ của
  cửa sổ, nên app vẫn hỏi lưu như thường.
- App đang ẩn có khi chỉ cho thấy cửa sổ chính. Vì vậy cửa sổ có sẵn của nó chỉ được loại khỏi "cửa sổ mới" khi app hiện ra (`Clan.openBefore`).
- Mỗi icon thêm sau có số thứ tự cố định (`Member.number`), dùng làm tên khi tiêu đề không nói lên cửa sổ nào, như với Terminal.

### 3.3 Kéo cửa sổ vào danh sách (M)
- `WindowCatch.swift` theo dõi cửa sổ ngoài nhóm khi đang bị kéo. Con trỏ vào danh sách thì sáng lên, thả ra thì thêm.
- Chỉ nhận khi cửa sổ thật sự di chuyển theo chuột, để không nhầm với kéo chữ hoặc file, và khi danh sách không bị cửa sổ khác che.
- Thả sát mép màn hình thì macOS xếp cửa sổ vào nửa màn hình trước; App Clan đợi cửa sổ nằm yên rồi mới thêm. Cần thử bằng chuột thật.

### 3.4 Giữ file trên icon để chuyển app (S–M)
- Giữ 0,6 giây trên icon thì chuyển sang app đó, rồi thả tiếp vào cửa sổ. File `.app` vẫn là thêm vào nhóm.
- Nguồn kéo có thể cũng nằm trong nhóm (ví dụ Finder), nên app cũ chỉ được ẩn sau khi thả.

**Xong khi:** thêm được cửa sổ bằng cả ba cách và tìm ra app trong nhóm đang đóng.

---

## Giai đoạn 4 – Chia đôi trong nhóm (0.5.0)

Phần khó nhất: `Clan` giữ **một** `activeID`, `window`, `windowFrame`, `observer`, `follower`.

1. **Thử nghiệm ngắn (S): làm tiếp được.** Đưa cửa sổ của app không ở phía trước lên bằng `AXRaise` thì nó nằm ngay sau cửa sổ đang dùng,
   trên app thứ ba, sau 8–31 ms và không lấy mất focus; đúng 12/12 lần trên cả hai màn hình. Hai cửa sổ của cùng một app thì focus đi theo
   cửa sổ được đưa lên, nên phải đưa cửa sổ đang dùng lên lại lần nữa.
2. **Không tách `Pane`.** Luồng một cửa sổ giữ nguyên, tránh làm hỏng cách dùng hằng ngày. Cửa sổ thứ hai nằm ở `Clan.mate`, và mọi việc của hai
   cửa sổ ở phần "Two members at once" của `Clan.swift`. Phần tính toán ở `Split.swift`, có test.
3. **Hai cửa sổ (L).** `hideOthers` giữ lại cả hai app; bấm vào cửa sổ kia chỉ đổi cửa sổ đang dùng (`turnToMate`), rồi cửa sổ còn lại được đưa
   lên theo (`liftMate`). Kéo, đổi cỡ, phóng to hay xếp nửa màn hình một cửa sổ thì áp dụng cho cả nhóm (`Split.follow`).
   Cửa sổ còn lại đôi khi vẫn nằm sau app khác, vì macOS chưa đưa xong app kia lên trước, nên `liftMate` xem lại thêm hai lần.
   macOS phóng cửa sổ từng bước một, nên cửa sổ phải đứng ở một chỗ đủ 0,12 giây mới tính là đã yên (`Clan.rest`).
   Nền phải nằm ngay sau hai cửa sổ; có cửa sổ của app khác chen vào giữa thì xếp lại (`Shell.isStacked`).
   Đóng một trong hai cửa sổ thì nhận ra ngay, kể cả khi cả hai là của cùng một app (`WindowObserver.watchClosing`).
4. **Thanh chia (M).** `Divider.swift`: kéo thì chỉ vạch di chuyển, thả ra mới đổi cỡ hai cửa sổ, vì nhiều app đổi cỡ chậm. Double click để chia đều.
   Cỡ tối thiểu và tối đa của app được tìm ra khi xếp (`Fitting`), vì macOS không cho biết trước.
5. **Giao diện (S).** Bấm chuột phải vào icon hoặc tab → **Show Side by Side With**; hai mục đang ghép nằm trong một khung chung.
6. **Nhiều cặp trong một nhóm (M).** `ClanState.pairs` giữ hướng và tỉ lệ của từng cặp; file cũ có một `pair` vẫn mở được. Mỗi mục ở trong nhiều nhất
   một cặp. Hai mục của một cặp luôn liền nhau trong danh sách và được kéo như một khối (`ClanState.blocks`, `Rearrangement`).
7. **Mép dưới bằng nhau (S).** Terminal chỉ cao theo từng dòng chữ. Cửa sổ bên cạnh được xếp thấp theo khi chênh dưới 50 điểm (`Fitting`), khung của
   nhóm thì giữ nguyên để không nhỏ dần. Chênh nhiều hơn, như Calculator, thì phần trống được lấp bằng màu của danh sách (`Split.rest`).
8. **Hộp thoại luôn thấy được (S).** App trong nhóm tự lên phía trước nên từng che mất hộp thoại, và cả danh sách bị treo theo. Mọi hộp thoại đi qua
   `Dialog.run`: ở trên cùng đến khi được trả lời, danh sách vẫn bấm được (`worksWhenModal`) và App Clan vẫn thoát được.
9. **Khoá màn hình (S).** Khi đó macOS không cho đọc cửa sổ nào, trông như app đã đóng hết. `Clan.isAway` chặn mọi kết luận trong lúc này, để cặp
   không bị tách và icon không mất.

**Giới hạn bản đầu:** mỗi cặp hai app; trong Mission Control hai cửa sổ hiện riêng.
**Xong khi:** nhiều cặp app trong một nhóm chuyển qua lại, kéo, phóng to và mở lại sau khi khởi động vẫn đúng chỗ.

---

## Để sau

| Chức năng | Lý do |
|---|---|
| Xem trước cửa sổ | Cần quyền Screen Recording, trái với cam kết "không chụp màn hình". App trong nhóm lại đang bị ẩn nên có thể chỉ có ảnh cũ. |
| Tự ẩn thanh | Phần khung dựa trên việc thanh luôn chiếm chỗ. Xem lại sau giai đoạn 2. |
| Thanh ở phải hoặc dưới | Dễ thêm khi đã có `ListSide`; làm nếu có người cần. |
| Lệnh Terminal | Ít người dùng. Nên làm sau khi tên nhóm đã ổn định. |
