# App Clan

Gom các app đang dùng trên Mac thành một nhóm. Danh sách app nằm liền mép trái cửa sổ app đang mở,
hoặc phía trên như tab của trình duyệt, trông như một cửa sổ; bấm icon nào thì app đó hiện ra, các app còn lại trong nhóm được ẩn đi.

Đây là bản thử nghiệm. App Clan không liên kết với bất kỳ app nào được thêm vào nhóm.

## Tải về

Tải file `.dmg` ở trang [Releases](https://github.com/gabriel1036/app_clan/releases/latest), mở ra rồi kéo App Clan vào Applications.
Cần macOS 14 trở lên; chạy trên cả Mac chip Apple và Intel (bản Intel chưa được thử trên máy Intel thật).

App chưa được Apple xác thực (notarize), nên lần đầu mở macOS sẽ chặn. Đóng thông báo đó, vào
System Settings → Privacy & Security, kéo xuống phần Security rồi bấm **Open Anyway** cho App Clan.
Sau đó cấp quyền điều khiển app như mô tả ở mục dưới.

## Tự build

Cần macOS 14 trở lên và Xcode.

    ./scripts/build.sh
    open "build/App Clan.app"

Nếu App Clan đang chạy, `build.sh` tự tắt app và mở lại bản mới sau khi build xong.

App Clan cần được phép điều khiển app trong nhóm để xếp cửa sổ. Quyền nằm ở System Settings → Privacy & Security:

- **macOS 27.3 trở lên:** mục **System & App Protection Override** (không phải mục Accessibility, vốn chỉ dành cho
  app trợ năng). Bấm **Choose Apps** và chỉ chọn các app trong nhóm. Muốn có số chưa đọc thì chọn thêm Dock.
- **macOS cũ hơn:** mục **Accessibility**; quyền này áp dụng cho mọi app.

Bản build chỉ ký ad-hoc, nên sau mỗi lần build lại có thể phải cấp lại quyền.

## Ngôn ngữ

App Clan theo ngôn ngữ của máy: tiếng Việt nếu máy dùng tiếng Việt, còn lại là tiếng Anh. Muốn chọn riêng cho App Clan:
System Settings → General → Language & Region → Applications. Tên menu trong tài liệu này là của bản tiếng Việt.

## Dùng

Chức năng chia làm hai chỗ: **bấm chuột phải vào icon hoặc tab** cho những gì thuộc về riêng app đó (tên, màu, ghép cạnh nhau, cửa sổ, bỏ khỏi
nhóm); **⋯** cho nhóm và App Clan (tên nhóm, vị trí danh sách, mở, đóng, xoá nhóm, tìm, cài đặt).

- **Thêm app:** kéo app từ Finder vào thanh, hoặc bấm ô **+** ngay sau app cuối. App mới hiện đúng chỗ ô đó, ô **+** lùi thêm một chỗ.
  App đang mở thì kéo luôn cửa sổ của nó, bằng thanh tiêu đề, vào danh sách; danh sách sáng lên là thả được.
- **Chuyển app:** bấm icon, hoặc ⌃⌥1…⌃⌥9. ⌃⌥Tab sang app kế tiếp, ⌃⌥⇧Tab về app trước, bỏ qua app chưa chạy hoặc chưa được cấp quyền.
- **Tìm app hoặc cửa sổ:** ⌃⌥F, hoặc **⋯** → **Tìm app hoặc cửa sổ…** Gõ một phần tên, không cần dấu; ↑ ↓ để chọn, Enter để
  chuyển tới, Esc để thôi. Tìm trong mọi nhóm, kể cả nhóm đang đóng. Mục có dấu **+** là app hoặc cửa sổ chưa có icon: chọn thì được
  thêm vào nhóm ghi bên dưới tên.
- **Đưa file sang app khác trong nhóm:** kéo file rồi giữ trên icon hơn nửa giây, app đó hiện ra để bạn thả tiếp vào cửa sổ của nó.
- **Mở cả bộ:** bấm **⋯** → **Mở tất cả app**. Các app chưa chạy được mở ngầm và ẩn cho tới khi bạn chọn.
- **Di chuyển cả nhóm:** kéo chỗ trống trong danh sách, hoặc kéo chính cửa sổ app. Khi chưa hiện app nào, kéo
  phần trống còn lại cũng được. Nhóm nằm yên ở chỗ bạn thả, kể cả khi khuất một phần ngoài màn hình. Thả giữa hai màn
  hình, nơi macOS chỉ hiện cửa sổ trên một màn, nhóm có thể trượt thêm một đoạn về phía màn đó.
- **Phóng to:** double click vào header của app đang hiện. App phóng tới sát danh sách; danh sách vẫn hiện.
- **Đặt tên:** bấm chuột phải vào icon → **Đổi tên…** Tên hiện dưới icon hoặc trên tab; để trống thì dùng lại tên tự động.
- **Màu icon:** bấm chuột phải vào icon hoặc tab → **Màu icon**. Mỗi icon có màu riêng: nền của icon hoặc tab mang màu đó, vạch chỉ app
  đang mở cũng vậy. Nhóm đã đặt màu ở bản cũ thì các icon trong nhóm nhận màu đó.
- **Sắp xếp:** nhấn giữ icon hoặc tab rồi kéo dọc theo danh sách.
- **Bỏ khỏi nhóm, đóng cửa sổ:** bấm chuột phải vào icon hoặc tab. **Đóng cửa sổ** chỉ đóng cửa sổ của icon đó, các cửa sổ khác của
  app vẫn mở. App cần hỏi gì trước, như lưu file, thì cửa sổ được hiện ra để bạn trả lời. Muốn thoát hẳn app thì bấm ⌘Q khi đang ở app đó.

### Danh sách ngang kiểu tab

Bấm **⋯** → **Vị trí danh sách** → **Bên trên**. Mỗi nhóm chọn riêng; vị trí cho nhóm mới nằm trong **Cài đặt**. Khi đổi, khung ngoài của
nhóm giữ nguyên, cửa sổ app co lại để nhường chỗ.

- Tab hiện icon, tiêu đề cửa sổ (hoặc tên bạn đặt) và số chưa đọc. Tiêu đề của Terminal đổi liên tục nên tab của nó hiện tên app.
  Nhiều tab thì các tab hẹp dần, rồi chỉ còn icon, rồi cuộn ngang.
- **×** hiện khi rê chuột lên tab: bỏ app khỏi nhóm. App và cửa sổ vẫn mở.
- **+** nằm ngay sau tab cuối, **⋯** ở mép phải. Kéo chỗ trống giữa hai nút đó để di chuyển nhóm.

### Hai app cạnh nhau

Bấm chuột phải vào icon hoặc tab → **Hiện cạnh nhau với** → chọn app muốn xem cùng. Hai app chia nhau chỗ của nhóm. Từ đó chọn
một trong hai thì cả hai cùng hiện, chọn app khác thì cả hai cùng ẩn. Muốn ghép nhanh với app đang mở thì chọn **Hiện cạnh …**.

- **Nhiều cặp trong một nhóm:** ghép bao nhiêu cặp cũng được, ví dụ Terminal với Termius và hai cửa sổ VS Code. Mỗi cặp nhớ
  tỉ lệ và cách xếp riêng. Mỗi app ở trong một cặp; ghép nó với app khác thì cặp cũ được bỏ.
- **Trong danh sách:** hai app của một cặp nằm liền nhau trong một khung chung, và khi kéo sắp xếp thì đi cùng nhau.
- **Chia lại chỗ:** kéo thanh ở giữa. Chỉ một vạch đi theo chuột, thả ra thì hai cửa sổ mới đổi cỡ. Bấm đúp vào thanh để chia đều.
- **Đổi cách xếp:** bấm chuột phải vào một trong hai icon → **Đổi chỗ cho nhau** hoặc **Xếp trên dưới**.
- **Bỏ ghép:** bấm chuột phải vào icon muốn giữ lại → **Hiện một mình**.
- Kéo, đổi cỡ hay phóng to một cửa sổ thì cả nhóm làm theo.
- Đóng, thu nhỏ, ẩn hoặc thoát một trong hai thì cái còn lại dùng cả chỗ. Chọn lại icon đó để hai cái lại cạnh nhau.
- Hai cửa sổ của cùng một app cũng ghép được, nếu mỗi cửa sổ có icon riêng.

### Nhiều cửa sổ của một app

Mỗi icon ứng với một cửa sổ. App mở nhiều cửa sổ (như VS Code, Chrome) có thể có nhiều icon trong cùng nhóm.

- **Thêm cửa sổ:** mở sẵn cửa sổ đó trong app, rồi bấm **+** → **Cửa sổ khác của app trong nhóm**, hoặc bấm chuột phải
  vào icon của app → **Thêm cửa sổ khác**. Kéo cửa sổ đó vào danh sách cũng được.
- **Tự thêm:** bấm chuột phải vào icon → **Tự thêm cửa sổ mới**. Từ đó cửa sổ nào app mở thêm cũng tự có icon, và đóng cửa sổ nào thì
  icon của nó cũng mất theo. App luôn còn ít nhất một icon, và cửa sổ app mở lần sau về lại icon đó. Icon bạn tự thêm và đã đặt tên cũng
  được giữ. Cửa sổ đang mở sẵn và cửa sổ bạn đã bỏ khỏi nhóm thì giữ nguyên.
- Icon đầu tiên của app không đổi khi có thêm icon khác. Dưới các icon sau có tên ngắn lấy từ tiêu đề cửa sổ, hoặc số thứ tự như
  **Terminal 2** khi tiêu đề không cho biết đó là cửa sổ nào. Tên bạn đặt luôn được dùng trước; để chuột lên icon để xem đủ.
- Các cửa sổ của cùng một app xếp chồng đúng một khung, cái được chọn nằm trên.
- Icon mờ là cửa sổ đã đóng, với icon bạn tự thêm. Mở lại cửa sổ đó thì icon tự nhận lại theo tiêu đề.

### Mission Control (thử nghiệm)

Khi mở Mission Control, cạnh ảnh thu nhỏ của nhóm có dải icon các app trong nhóm. Bấm icon thì Mission Control đóng lại
và app đó hiện ra. Chỉ đọc vị trí cửa sổ, không cần thêm quyền; mã nằm trong `Sources/AppClan/MissionStrip.swift`.

### Khi chưa có app nào hiện

Khung trống là một cửa sổ bình thường của App Clan: có trong Mission Control và Stage Manager, chuyển tới được bằng
⌘\`, và bấm vào chỗ trống thì App Clan thành app đang dùng. Khi có app hiện ra, cửa sổ app đó lại đại diện cho nhóm.
Lướt sang Desktop mà nhóm trống đang ở trên cùng thì App Clan thành app đang dùng, nhóm không bị app khác che.
Nhóm trống vừa được kéo sang Desktop khác cũng được đưa lên trên ở lần đầu bạn lướt tới đó.

### Nhiều nhóm cùng lúc

Mỗi nhóm có cửa sổ riêng, mở được nhiều nhóm một lúc.

- **Mở nhóm mới:** bấm **⋯** → **Cửa sổ nhóm mới**, hoặc bấm chuột phải vào icon App Clan trên Dock.
- **Đóng cửa sổ:** bấm **⋯** → **Đóng cửa sổ nhóm này**. App trong nhóm được hiện lại, danh sách vẫn được giữ; mở lại từ
  menu **⋯** hoặc Dock. Nhóm trống thì bị xoá luôn khi đóng.
- **Đặt tên nhóm:** bấm **⋯** → **Đổi tên nhóm…** Tên hiện ở đầu danh sách, trước icon hoặc tab đầu tiên, và trong menu,
  ô tìm, Mission Control. Bấm vào tên để đổi, kéo tên để di chuyển nhóm. Để trống thì nhãn này không hiện. Khi danh sách ở trên mà không
  đủ chỗ, nhãn nhường chỗ cho tiêu đề các tab.
- **Xoá hẳn nhóm:** bấm **⋯** → **Xoá nhóm này…**
- Phím tắt áp dụng cho nhóm dùng gần nhất, ưu tiên nhóm trên Desktop đang xem.
- Mỗi app, cùng mọi cửa sổ của nó, chỉ thuộc một nhóm. Thêm app đang ở nhóm khác thì app chuyển sang nhóm này; riêng kéo cửa sổ thì không, để tránh kéo nhầm.

### Cài đặt

Bấm **⋯** → **Cài đặt…**, hoặc ⌘, khi App Clan là app đang dùng.

- **Chung:** mở App Clan khi đăng nhập; mở tất cả app cùng với nhóm (mặc định tắt); vị trí danh sách của nhóm mới. Nên đặt App Clan trong Applications
  trước khi bật mở khi đăng nhập.
- **Phím tắt:** bấm vào phím rồi gõ phím mới, Esc để thôi. App Clan báo ngay nếu phím đã dùng cho việc khác hoặc macOS không nhận.

### Khi thoát

Khi thoát App Clan, mọi app trong nhóm được hiện lại. Nếu App Clan bị crash hoặc bị tắt đột ngột, các app nó đã ẩn được
hiện lại ở lần mở kế tiếp, cửa sổ nó đã dời ra góc màn hình được đưa về chỗ của nhóm; app do bạn tự ẩn thì giữ nguyên.

## Quyền riêng tư

Từ macOS 27.3, App Clan chỉ xin quyền với từng app trong nhóm. Nó dùng Accessibility API cho hai việc: đọc và đặt vị trí, kích thước, trạng thái
cửa sổ của app trong nhóm; đọc tiêu đề cửa sổ và số badge trên Dock. Tiêu đề hiện trên tab chỉ được giữ trong bộ nhớ. Khi một app có nhiều icon, tiêu đề các cửa sổ đó được lưu
trong file cấu hình để nhận lại đúng cửa sổ lần sau. Khi bạn kéo cửa sổ của app khác, App Clan xem vị trí cửa sổ đó để biết nó có được thả vào danh sách không. App không đọc nội dung cửa sổ, không chụp màn hình và không
kết nối mạng. Mọi lời gọi Accessibility nằm trong `Sources/AppClan/AX.swift` và `Clan.swift`.

Cấu hình lưu ở `~/Library/Application Support/AppClan/`, mỗi nhóm một file: `clan.json`, `clan-2.json`…
File không đọc được thì App Clan báo khi mở, giữ file đó lại với tên như `clan-damaged.json` và mở một nhóm trống thay thế. Muốn dùng lại sau khi đã sửa file: thoát App Clan rồi đổi về tên cũ.
Khi có app đang bị ẩn, `hidden.json` ghi lại các app đó để hiện lại sau crash. Tương tự, `parked.json` ghi lại các cửa sổ đang nằm ở góc màn hình (không ghi tiêu đề).

## Giới hạn

- macOS không cho nhúng cửa sổ của app khác, nên cửa sổ app chỉ được xếp liền với danh sách.
- macOS ẩn và hiện cả app chứ không từng cửa sổ, nên một app không thể nằm trong hai nhóm.
- Cửa sổ chưa có icon (ngoài nhóm) được để yên: chuyển qua lại trong nhóm không ẩn, không đưa nó lên trước. Khi app có cửa sổ như vậy, App Clan không ẩn cả app mà dời cửa sổ trong nhóm ra góc màn hình (còn lộ một điểm ảnh), và đưa về khi bạn chọn lại hoặc thoát. Cửa sổ ở Desktop khác có thể chưa hiện trong danh sách để thêm.
- Sau khi app khởi động lại, cửa sổ được nhận lại theo tiêu đề; tiêu đề đã đổi hẳn thì có thể nhận nhầm. App đang full screen thì chỉ được chuyển tới, không xếp lại.
- App đang mở ở Desktop khác được đưa về Desktop đang xem nếu máy có từ hai màn hình (và bật “Displays have separate
  Spaces”). Máy chỉ có một màn hình thì macOS chuyển sang Desktop của app, danh sách đi theo.
- App không giãn được theo khung (như Calculator) giữ cỡ riêng và danh sách co theo; cỡ của nhóm chỉ đổi khi bạn tự
  kéo cạnh cửa sổ hoặc phóng to nó.
- App có kích thước tối thiểu lớn có thể không vừa đúng khung của nhóm.
- Mỗi cặp cạnh nhau có hai app. Khung của nhóm rộng ra khi hai app không thu nhỏ được tới mức cần, và luôn nằm trọn trong màn hình.
  Trong Mission Control hai cửa sổ hiện riêng.
- Terminal chỉ cao theo từng dòng chữ nên thường thấp hơn khung vài điểm; app bên cạnh được xếp thấp theo cho bằng nhau. App không đổi cỡ
  được (như Calculator) thì phần trống dưới nó được lấp bằng màu của danh sách.
- Khi danh sách ở trên, thanh tab rộng bằng cửa sổ app, nên với cửa sổ rất hẹp tab chỉ còn icon.

## Phát triển

Chữ trong code là tiếng Anh; bản dịch tiếng Việt nằm ở `Resources/vi.lproj/Localizable.strings`. Thêm chữ mới thì thêm
cả bản dịch vào đó.

    swift test
    ./scripts/package.sh   # đóng gói bản tải về vào build/release/
    swift scripts/make-icon.swift   # vẽ lại icon app vào Resources/AppIcon.icns
    "build/App Clan.app/Contents/MacOS/AppClan" --snapshot /tmp/bar   # vẽ mô phỏng danh sách, tab, ô tìm và Settings ra PNG
    log show --last 5m --predicate 'subsystem == "dev.appclan.mac"'   # thời gian chuyển app
