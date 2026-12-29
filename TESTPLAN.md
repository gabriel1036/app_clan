# Bộ test App Clan 0.5.0

Test hộp đen: chỉ dựa trên mô tả chức năng (README và PLAN của bản 0.5.0, sửa ngày 2026-12-28), không dựa trên code.
Kết quả mong đợi lấy từ mô tả. Chỗ mô tả chưa nói rõ đã được chốt ngày 2026-12-28, ghi ở mục 9; các ca liên quan có dấu **[Chốt n]**, n là số dòng ở mục đó.
Các con số về thời gian, bộ nhớ, số lần lặp là **đề xuất**, chưa phải cam kết của app.

## 1. Yêu cầu

### 1.1 Bốn yêu cầu ban đầu

| Mã | Yêu cầu | Đánh giá | Viết lại để đo được |
|---|---|---|---|
| R1 | Từng chức năng chạy tốt khi đứng riêng | Phù hợp, nhưng "tốt" chưa đo được | Mỗi chức năng trong README có ít nhất một ca đúng; chức năng dễ hỏng có thêm ca biên hoặc ca lỗi |
| R2 | Các chức năng liên quan chạy tốt cùng nhau | Phù hợp, nhưng không thể thử mọi tổ hợp | Thử các cặp chức năng cùng tác động lên một thứ: khung nhóm, cửa sổ đang dùng, danh sách icon, trạng thái ẩn (mục 4) |
| R3 | UI, UX không được crash | Phù hợp nhưng còn hẹp: app treo, icon bấm không ăn hay cửa sổ biến mất cũng tệ như crash | Không crash, không treo quá 2 giây, không mất cửa sổ. Nếu vẫn bị tắt đột ngột thì lần mở sau phải khôi phục được |
| R4 | App và cửa sổ trong nhóm độc lập với bên ngoài | Phù hợp và quan trọng nhất, nhưng không thể tuyệt đối vì macOS có các lệnh tác động cả app | Mọi thao tác **của App Clan** không làm đổi vị trí, cỡ, thứ tự trước sau, trạng thái ẩn hay focus của cửa sổ ngoài nhóm, và ngược lại |

Ngoại lệ của R4, không tính là lỗi:

- ⌘H, ⌘Q và "Hide Others" của macOS tác động cả app, gồm cả cửa sổ ngoài nhóm.
- ⌘Tab hoặc bấm icon trên Dock có thể đưa mọi cửa sổ của app đó lên trước.
- Người dùng chủ động đưa cửa sổ vào nhóm: kéo vào danh sách, chọn trong ô tìm, bật **Tự thêm cửa sổ mới**.
- Cửa sổ trong nhóm được dời ra góc màn hình, còn lộ một điểm ảnh, khi app đó có cửa sổ ngoài nhóm.

### 1.2 Yêu cầu bổ sung

| Mã | Yêu cầu | Vì sao cần |
|---|---|---|
| R5 | Không làm mất gì của người dùng: file chưa lưu, cửa sổ, cấu hình nhóm | App Clan ẩn, dời và đóng cửa sổ của app khác, nên lỗi ở đây gây hại nhiều nhất |
| R6 | Khôi phục được sau thoát, crash, khởi động lại, ngủ, khoá màn hình | R3 chỉ nói về lúc đang chạy |
| R7 | Nhanh và nhẹ: chuyển app dưới 300 ms ở 95% số lần, CPU khi rảnh dưới 1%, bộ nhớ không tăng dần | App chạy cả ngày, chậm một chút cũng thấy |
| R8 | Thiếu quyền hoặc bị thu hồi quyền thì báo rõ, không hỏng | Quyền cấp theo từng app và có thể mất sau mỗi lần build lại |
| R9 | Đúng cam kết riêng tư: không mạng, không chụp màn hình, không ghi thừa tiêu đề cửa sổ | README đã hứa, nên phải kiểm được |
| R10 | Đúng trên nhiều môi trường: hai màn hình, nhiều Desktop, full screen, Stage Manager, macOS 14 tới 27, Intel | Phần xếp cửa sổ phụ thuộc nhiều vào môi trường |
| R11 | File cấu hình cũ mở được, file hỏng không làm app chết | Định dạng đã đổi qua các bản 0.1 đến 0.5 |
| R12 | Dùng được bằng bàn phím và VoiceOver; tiếng Việt và tiếng Anh đủ chữ; sáng và tối đều đọc được | README chưa nói tới VoiceOver |
| R13 | Thao tác khó hoàn tác thì phải hỏi trước, và lỗi phải có lời báo | Xoá nhóm và đóng cửa sổ là hai chỗ chính |

## 2. Chuẩn bị

**Nên chạy trong một tài khoản macOS riêng để test**, tránh đụng nhóm và cửa sổ thật. Nếu chạy trên tài khoản đang dùng: thoát App Clan,
sao lưu `~/Library/Application Support/AppClan/` rồi mới bắt đầu, và chỉ dùng tài liệu nháp.

| Tên trong bộ test | App | Dùng để thử |
|---|---|---|
| A | TextEdit, 3 cửa sổ `a1`, `a2`, `a3` | Nhiều cửa sổ, hỏi lưu file |
| B | Dictionary | App bình thường, một cửa sổ |
| C | Calculator | Không đổi cỡ được |
| D | Terminal | Cao theo từng dòng chữ, tiêu đề đổi liên tục |
| E | VS Code hoặc Chrome | Nhiều cửa sổ, đổi cỡ chậm |
| N | Chess | **Luôn ở ngoài nhóm**, dùng để thử R4 |
| F | Finder | Nguồn kéo file |

**Ký hiệu.** Ưu tiên: **P0** hỏng thì không phát hành, **P1** nên sửa trước khi phát hành, **P2** sửa sau được.
Cách chạy: **M** chạy tự động được bằng cửa sổ thật và chuột giả, **T** phải thử tay (chuột thật, hai màn hình, hộp thoại hệ thống).

**Kiểm sau MỌI ca (bất biến).** Vi phạm một dòng là ca đó hỏng, kể cả khi kết quả riêng của nó đúng:

1. App Clan còn chạy, bấm vào danh sách vẫn phản hồi trong 2 giây.
2. Không có cửa sổ nào biến mất: số cửa sổ của mỗi app chỉ giảm khi ca đó chủ động đóng.
3. N giữ nguyên vị trí, cỡ, trạng thái ẩn; cửa sổ ngoài nhóm của app trong nhóm cũng vậy.
4. Danh sách liền mép cửa sổ đang hiện, không hở, không đè, không ở lại một mình.
5. Đúng một icon (hoặc một cặp) được đánh dấu đang mở, khớp với cửa sổ đang thấy.

## 3. Từng chức năng riêng lẻ (R1)

### 3.1 Thêm app và cửa sổ

| Mã | Ưu tiên | Cách | Bước | Mong đợi |
|---|---|---|---|---|
| F-ADD-01 | P0 | M | Nhóm trống, bấm **+**, chọn B | B hiện đúng chỗ ô **+**; ô **+** lùi một chỗ; cửa sổ B liền danh sách |
| F-ADD-02 | P1 | T | Kéo B từ Finder (thư mục Applications) vào danh sách | B được thêm như F-ADD-01 |
| F-ADD-03 | P0 | T | Kéo cửa sổ B bằng thanh tiêu đề vào danh sách | Danh sách sáng lên khi con trỏ vào; thả ra thì B có icon |
| F-ADD-04 | P1 | T | Như trên nhưng kéo ra ngoài rồi mới thả | Danh sách hết sáng; B không được thêm, nằm ở chỗ thả |
| F-ADD-05 | P1 | T | Kéo cửa sổ vào danh sách nằm sát mép màn hình | macOS có thể xếp nửa màn hình trước, sau đó cửa sổ vẫn được thêm và về đúng khung |
| F-ADD-06 | P1 | T | Bôi đen rồi kéo chữ, hoặc kéo file, ngang qua danh sách | Không bị nhận nhầm là thêm cửa sổ |
| F-ADD-07 | P1 | M | Thêm lại app đã có trong nhóm | Không sinh icon trùng cho cùng một cửa sổ |
| F-ADD-08 | P2 | M | Thêm 20 app hoặc cửa sổ | Danh sách vẫn tới được mọi icon, **+** và **⋯** vẫn bấm được |
| F-ADD-09 | P1 | T | Danh sách bị N che, kéo cửa sổ B thả vào đúng chỗ bị che | B không được thêm |

### 3.2 Chuyển app

| Mã | Ưu tiên | Cách | Bước | Mong đợi |
|---|---|---|---|---|
| F-SW-01 | P0 | M | Nhóm có A, B, D; bấm lần lượt từng icon | App được bấm hiện ra và nhận bàn phím; các app khác trong nhóm ẩn |
| F-SW-02 | P0 | M | ⌃⌥1 đến ⌃⌥3 | Chuyển đúng theo thứ tự danh sách |
| F-SW-03 | P1 | M | ⌃⌥Tab ở app cuối, ⌃⌥⇧Tab ở app đầu | Quay vòng về đầu, về cuối |
| F-SW-04 | P1 | M | Có một app chưa chạy và một app chưa được cấp quyền, bấm ⌃⌥Tab nhiều lần | Bỏ qua cả hai |
| F-SW-05 | P2 | M | Nhóm có 3 icon, bấm ⌃⌥9 | Không có gì xảy ra |
| F-SW-06 | P1 | M | Bấm icon của app chưa chạy | App được mở và vào đúng khung |
| F-SW-07 | P1 | M | Bấm lại icon đang mở | Không nháy, không đổi khung |
| F-SW-08 | P1 | T | Kéo file từ F, giữ trên icon A hơn nửa giây, thả vào cửa sổ A | A hiện ra, nhận file |
| F-SW-09 | P2 | T | Như trên nhưng lướt qua icon thật nhanh | Không chuyển app |

### 3.3 Tìm app và cửa sổ

| Mã | Ưu tiên | Cách | Bước | Mong đợi |
|---|---|---|---|---|
| F-FND-01 | P0 | M | ⌃⌥F, gõ một phần tên, Enter | Chuyển tới đúng mục đang chọn |
| F-FND-02 | P1 | M | Đặt tên icon "Đồ án", gõ `do an` | Tìm ra, không cần dấu, kể cả chữ đ |
| F-FND-03 | P1 | M | ↑ ↓ rồi Esc | Lựa chọn di chuyển đúng; Esc đóng ô tìm, nhóm không đổi |
| F-FND-04 | P1 | M | Tìm app nằm trong nhóm đang đóng, Enter | Tới được app đó |
| F-FND-05 | P1 | M | Chọn mục có dấu **+** | Được thêm vào đúng nhóm ghi dưới tên |
| F-FND-06 | P2 | M | Gõ chuỗi không có, chuỗi 1000 ký tự, emoji, rồi Enter | Không có kết quả, không làm gì, không treo |

### 3.4 Khung nhóm: di chuyển, đổi cỡ, phóng to

| Mã | Ưu tiên | Cách | Bước | Mong đợi |
|---|---|---|---|---|
| F-GEO-01 | P0 | M | Kéo chỗ trống trong danh sách | Danh sách và cửa sổ đi cùng nhau, nằm đúng chỗ thả |
| F-GEO-02 | P0 | M | Kéo thanh tiêu đề của app đang hiện | Danh sách đi theo |
| F-GEO-03 | P1 | M | Kéo khuất một phần ra ngoài màn hình | Nằm yên ở chỗ thả |
| F-GEO-04 | P0 | M | Kéo cạnh cửa sổ để đổi cỡ, chuyển sang app khác rồi quay lại | Mọi app dùng cỡ mới |
| F-GEO-05 | P0 | M | Double click header | App phóng tới sát danh sách; danh sách vẫn thấy |
| F-GEO-06 | P1 | M | Phóng to rồi double click lần nữa; làm lại nhưng chuyển sang app khác giữa hai lần **[Chốt 4]** | Về đúng vị trí và cỡ trước khi phóng to; app tự khôi phục cỡ của nó thì nhóm không bị thu lại |
| F-GEO-07 | P1 | M | Chuyển sang C rồi về B | C giữ cỡ riêng, danh sách co theo; B về lại cỡ nhóm, không nhỏ dần sau 10 lần |

### 3.5 Tên, sắp xếp, bỏ, đóng

| Mã | Ưu tiên | Cách | Bước | Mong đợi |
|---|---|---|---|---|
| F-ICO-01 | P1 | M | **Đổi tên…** thành "Ghi chú", rồi để trống | Hiện tên mới; để trống thì về tên tự động |
| F-ICO-02 | P1 | M | Nhấn giữ icon, kéo lên đầu | Thứ tự đổi, ⌃⌥1 theo thứ tự mới, vẫn đúng sau khi mở lại App Clan |
| F-ICO-03 | P0 | M | Bỏ B khỏi nhóm khi B đang ẩn | Icon mất, B vẫn chạy và **hiện lại được**; trong vòng 1 giây cửa sổ B không còn chen giữa danh sách và cửa sổ của nhóm |
| F-ICO-04 | P0 | M | `a1`, `a2` có icon riêng; **Đóng cửa sổ** ở `a1` | Chỉ `a1` đóng, `a2` còn nguyên |
| F-ICO-05 | P0 | M | **Đóng cửa sổ** khi `a1` có nội dung chưa lưu | Cửa sổ hiện ra để trả lời; bấm Cancel thì cửa sổ và nội dung còn nguyên |
| F-ICO-06 | P1 | M | ⌘Q khi đang ở B | Chỉ B thoát, icon B còn, nhóm chạy tiếp |
| F-ICO-07 | P1 | M | **Màu icon** trên một icon, xem ở danh sách trái và tab trên, mở lại App Clan, rồi chọn **Không có** | Chỉ icon đó đổi nền; vạch chỉ app đang mở cùng màu; màu còn sau khi mở lại; bỏ được màu |
| F-ICO-08 | P1 | M | Mở cấu hình 0.5.1 có màu nhóm, trong đó một icon đã có màu riêng | Icon chưa có màu nhận màu của nhóm; icon có màu riêng giữ nguyên |

### 3.6 Danh sách ngang kiểu tab

| Mã | Ưu tiên | Cách | Bước | Mong đợi |
|---|---|---|---|---|
| F-TAB-01 | P0 | M | **Vị trí danh sách** → **Bên trên**, rồi đổi lại; lặp 10 lần | Khung ngoài của nhóm không lệch; cửa sổ co giãn nhường chỗ |
| F-TAB-02 | P1 | M | Xem tab của B, D và một icon đã đặt tên | B hiện tiêu đề cửa sổ, D hiện tên app, icon kia hiện tên đã đặt |
| F-TAB-03 | P1 | M | Bấm **×** trên tab | Bỏ khỏi nhóm, app và cửa sổ vẫn mở |
| F-TAB-04 | P1 | M | Thêm dần tới 20 tab | Tab hẹp dần, rồi chỉ còn icon, rồi cuộn ngang; **+** và **⋯** đúng chỗ |
| F-TAB-05 | P2 | M | Chuyển sang C khi danh sách ở trên | Thanh rộng bằng C, tab chỉ còn icon, vẫn bấm được |
| F-TAB-06 | P2 | M | Đổi tài liệu trong cửa sổ đang mở | Tên tab đổi theo |

### 3.7 Hai app cạnh nhau

| Mã | Ưu tiên | Cách | Bước | Mong đợi |
|---|---|---|---|---|
| F-PAIR-01 | P0 | M | **Hiện cạnh nhau với** A và B | Hai cửa sổ chia khung nhóm, có thanh giữa, hai icon liền nhau trong khung chung |
| F-PAIR-02 | P0 | M | Chọn D, rồi chọn lại A | Cả cặp ẩn, rồi cả cặp hiện đúng tỉ lệ cũ |
| F-PAIR-03 | P0 | M | Kéo thanh giữa; bấm đúp vào thanh | Khi kéo chỉ vạch đi; thả mới đổi cỡ; bấm đúp thì chia đều |
| F-PAIR-04 | P1 | M | **Đổi chỗ cho nhau**, **Xếp trên dưới** | Đúng cách xếp, khung nhóm giữ nguyên |
| F-PAIR-05 | P1 | M | **Hiện một mình** trên A | A dùng cả khung, hết khung chung |
| F-PAIR-06 | P0 | M | Tạo hai cặp A+B và D+E với tỉ lệ khác nhau, chuyển qua lại 10 lần | Mỗi cặp giữ tỉ lệ và cách xếp riêng |
| F-PAIR-07 | P1 | M | Đang có A+B, ghép B với D | Cặp cũ bị bỏ, chỉ còn B+D |
| F-PAIR-08 | P0 | M | Lần lượt đóng, thu nhỏ, ẩn, thoát B | A dùng cả khung và nhận bàn phím; chọn lại icon B thì cả hai về cạnh nhau |
| F-PAIR-09 | P1 | M | Ghép `a1` với `a2` (cùng một app) | Bấm cửa sổ nào thì cửa sổ đó nhận bàn phím |
| F-PAIR-10 | P1 | M | Ghép C với B; ghép D với B | Dưới C được lấp màu danh sách; B thấp theo D để mép dưới bằng nhau |
| F-PAIR-11 | P0 | M | N đè lên cặp; chọn cặp lần lượt bằng bấm cửa sổ, Dock, ⌘Tab | Cả hai cửa sổ cùng lên trước N, N không chen vào giữa |
| F-PAIR-12 | P0 | M | Ghép D với một app có cỡ tối thiểu lớn, trên dưới rồi trái phải; phóng to, thu về, kéo thanh chia tới sát hai đầu | Không cửa sổ nào tràn màn hình; nhóm không phình ra; vạch dừng ở cỡ nhỏ nhất đã biết của mỗi app |

### 3.8 Nhiều cửa sổ của một app

| Mã | Ưu tiên | Cách | Bước | Mong đợi |
|---|---|---|---|---|
| F-WIN-01 | P0 | M | Thêm `a1`, `a2`, `a3` bằng ba cách: **+**, chuột phải, kéo vào | Ba icon, mỗi icon mở đúng cửa sổ của nó, cùng một khung |
| F-WIN-02 | P1 | M | Xem tên icon thứ hai của A và của D | Tên ngắn từ tiêu đề; D dùng số thứ tự như **Terminal 2** |
| F-WIN-03 | P0 | M | Đóng `a2` (icon tự tay thêm), rồi mở lại file đó | Icon mờ đi, rồi tự nhận lại đúng cửa sổ |
| F-WIN-04 | P0 | M | Bật **Tự thêm cửa sổ mới**, mở cửa sổ mới, rồi đóng nó | Icon tự có, rồi tự mất |
| F-WIN-05 | P1 | M | Bật tự thêm khi đang có sẵn cửa sổ ngoài nhóm | Cửa sổ có sẵn không bị kéo vào |
| F-WIN-06 | P1 | M | Bật tự thêm, đóng mọi cửa sổ của A, mở một cửa sổ mới | Còn ít nhất một icon; cửa sổ mới về icon đó |
| F-WIN-07 | P1 | M | Tự thêm đang bật, đặt tên cho icon tự tay thêm rồi đóng cửa sổ | Icon được giữ |
| F-WIN-08 | P1 | M | Mở hộp thoại Open và bảng Fonts của A | Không sinh icon cho hộp thoại hay bảng công cụ |

### 3.9 Nhiều nhóm, nhóm trống, Mission Control

| Mã | Ưu tiên | Cách | Bước | Mong đợi |
|---|---|---|---|---|
| F-GRP-01 | P0 | M | **Cửa sổ nhóm mới** từ **⋯** và từ Dock | Nhóm mới độc lập, nhóm cũ không đổi |
| F-GRP-02 | P0 | M | **Đóng cửa sổ nhóm này**, rồi mở lại | App hiện lại hết khi đóng; mở lại đủ icon, tên, màu, cặp |
| F-GRP-03 | P1 | M | Đóng nhóm trống | Nhóm bị xoá, không còn trong menu |
| F-GRP-04 | P1 | M | Đổi tên nhóm, rồi để trống | Tên ở đầu danh sách, menu, ô tìm và Mission Control; để trống thì nhãn ở đầu danh sách không hiện |
| F-GRP-05 | P0 | M | **Xoá nhóm này…**, bấm huỷ, rồi làm lại và đồng ý | Có hỏi trước; huỷ thì còn nguyên; xoá thì app hiện lại, không app nào bị đóng |
| F-GRP-06 | P1 | M | Thêm B vào nhóm 2 khi B ở nhóm 1 | B chuyển sang nhóm 2 cùng mọi cửa sổ |
| F-GRP-07 | P1 | T | Kéo cửa sổ của B (nhóm 1) vào danh sách nhóm 2 | B không đổi nhóm |
| F-GRP-08 | P1 | M | Mở hai nhóm, dùng nhóm 2 rồi bấm ⌃⌥1 | Áp dụng cho nhóm 2 |
| F-GRP-09 | P2 | T | Nhóm trống: mở Mission Control, ⌘\`, bấm chỗ trống | Có mặt như cửa sổ thường, App Clan thành app đang dùng |
| F-GRP-10 | P2 | T | Mở Mission Control, bấm icon trong dải cạnh nhóm | Mission Control đóng, app đó hiện |
| F-GRP-11 | P1 | M | Bấm vào tên nhóm ở đầu danh sách; kéo tên đó | Bấm thì hỏi tên mới; kéo thì cả nhóm di chuyển, không hỏi tên |
| F-GRP-12 | P1 | M | Bấm tên nhóm 5 lần liên tiếp khi hộp thoại đang mở | Chỉ có một hộp thoại, được đưa lên trước |
| F-GRP-13 | P2 | M | Danh sách ở trên, nhóm có tên, thêm dần tab | Tên nhóm ẩn đi khi tab cần chỗ cho tiêu đề |

### 3.10 Cài đặt, mở cả bộ, thoát

| Mã | Ưu tiên | Cách | Bước | Mong đợi |
|---|---|---|---|---|
| F-SET-01 | P1 | M | Đổi phím tìm sang phím khác; mở lại App Clan | Phím mới chạy, phím cũ hết tác dụng, còn nguyên sau khi mở lại |
| F-SET-02 | P1 | M | Gán một phím đã dùng; gõ Esc khi đang gán | Báo ngay; Esc giữ phím cũ |
| F-SET-03 | P1 | T | Bật mở khi đăng nhập, đăng xuất rồi vào lại; sau đó tắt trong System Settings | App tự mở; mục trong Cài đặt phản ánh đúng khi bị tắt từ ngoài |
| F-SET-04 | P2 | M | Đặt vị trí nhóm mới là **Bên trên** | Chỉ nhóm mới theo, nhóm cũ không đổi |
| F-ALL-01 | P1 | M | Tắt hết app trong nhóm, bấm **Mở tất cả app** | Các app mở ngầm, không cướp focus, ẩn tới khi chọn |
| F-QUIT-01 | P0 | M | Thoát App Clan khi có app do App Clan ẩn và cửa sổ bị dời ra góc | Các app đó hiện lại, mọi cửa sổ về chỗ dùng được |

## 4. Các chức năng chạy cùng nhau (R2)

Bảng dưới cho biết cặp chức năng nào được thử ở đâu. Ô "–" là không ảnh hưởng nhau theo mô tả.

| | Nhiều cửa sổ | Tab trên | Nhiều nhóm | Tự thêm | Tìm | Khung nhóm |
|---|---|---|---|---|---|---|
| **Cặp cạnh nhau** | I-01 | I-02 | I-03 | I-04 | I-05 | I-06 |
| **Khung nhóm** | I-07 | I-08 | I-09 | – | – | |
| **Tìm** | I-10 | – | I-11 | I-12 | | |
| **Tự thêm** | I-13 | I-14 | I-15 | | | |

| Mã | Ưu tiên | Cách | Bước | Mong đợi |
|---|---|---|---|---|
| I-01 | P0 | M | Hai cặp trong một nhóm: `a1`+B và `a2`+D; đóng `a1` từ menu icon, một lần khi đang dùng B và một lần khi đang dùng `a1`; làm lại khi A có thêm cửa sổ ngoài nhóm | B dùng cả khung và nhận bàn phím, nhóm không nhảy sang `a2`; `a2` không còn nằm sau B; cặp `a2`+D không đổi; cửa sổ ngoài nhóm đứng yên |
| I-02 | P0 | M | Có cặp đang hiện, đổi danh sách trái ↔ trên 5 lần | Cặp giữ tỉ lệ, khung ngoài không lệch |
| I-03 | P1 | M | Cặp A+B ở nhóm 1, thêm B vào nhóm 2 | Nhóm 1 còn A dùng cả khung, không còn thanh chia; B ở nhóm 2 |
| I-04 | P0 | M | Cặp A+B, A bật tự thêm; mở cửa sổ mới của A khi đang ở cặp | Có icon mới; cặp cũ không bị tách, không đổi tên icon |
| I-05 | P1 | M | Tìm và chọn một nửa của cặp đang ẩn | Cả cặp hiện |
| I-06 | P0 | M | Với cặp đang hiện: kéo, đổi cỡ, phóng to rồi trở lại từ một cửa sổ | Cả nhóm làm theo, tỉ lệ giữ nguyên, thanh chia đúng chỗ |
| I-07 | P1 | M | Đổi cỡ khi ở `a1`, chuyển sang `a2`, `a3` | Cả ba cùng một khung |
| I-08 | P1 | M | Danh sách ở trên, kéo nhóm sát menu bar rồi phóng to | Danh sách không chui dưới menu bar |
| I-09 | P1 | M | Hai nhóm chồng lên nhau, kéo nhóm trên | Nhóm dưới không dịch, không đổi thứ tự app |
| I-10 | P1 | M | Tìm theo tiêu đề của `a2` | Tới đúng `a2`, không phải `a1` |
| I-11 | P1 | M | Tìm app của nhóm đang đóng khi nhóm khác đang mở | Nhóm đó mở ra, nhóm đang mở không đổi |
| I-12 | P1 | M | Thêm bằng dấu **+** một cửa sổ của app đang bật tự thêm | Chỉ một icon, không trùng |
| I-13 | P0 | M | Tự thêm bật; mở nhanh 5 cửa sổ rồi đóng nhanh cả 5 | Đủ icon rồi mất đúng 5 icon; icon tự tay thêm còn |
| I-14 | P2 | M | Danh sách ở trên, tự thêm tới khi tab phải cuộn | Tab mới tới được, tab đang mở vẫn thấy |
| I-15 | P1 | M | App ở nhóm 1 bật tự thêm; đang dùng nhóm 2 thì app đó mở cửa sổ mới | Icon vào nhóm 1, không vào nhóm 2 |
| I-16 | P1 | M | Kéo sắp xếp một cặp qua một cặp khác | Mỗi cặp đi như một khối, ⌃⌥1–9 theo thứ tự mới |
| I-17 | P1 | T | Giữ file trên icon của một nửa cặp đang ẩn | Cả cặp hiện, thả được vào đúng cửa sổ |
| I-18 | P1 | M | **Mở tất cả app** với nhóm có cặp và app nhiều cửa sổ | Chọn icon nào cũng ra đúng cửa sổ, cặp vẫn đúng |
| I-19 | P1 | M | Đổi phím chuyển app rồi dùng với cặp và ô tìm đang mở | Phím mới dùng được, không đóng băng ô tìm |
| I-20 | P0 | M | Kịch bản một ngày: 2 nhóm, 2 cặp, `a1`–`a3`, tự thêm bật; làm 50 thao tác trộn lẫn, rồi thoát và mở lại | Bất biến ở mục 2 đúng sau mỗi thao tác; mở lại còn nguyên bố cục |

## 5. Không crash, không treo (R3)

| Mã | Ưu tiên | Cách | Bước | Mong đợi |
|---|---|---|---|---|
| S-01 | P0 | M | Bấm ngẫu nhiên các icon 10 lần mỗi giây trong 60 giây | Không treo; dừng lại thì icon cuối cùng được bấm là app đang hiện |
| S-02 | P0 | M | Buộc thoát (`kill -9`) app đang hiện, rồi app đang ẩn | Danh sách còn dùng được, icon còn, bấm lại thì app mở lại |
| S-03 | P0 | M | Cho một app trong nhóm đứng hình (`kill -STOP`), chuyển qua nó 5 lần, rồi `kill -CONT` | Danh sách và các app khác vẫn dùng được trong lúc đó; từ app đứng hình chuyển sang app khác mất không quá 2 giây; sau `kill -CONT` chọn lại thì app đó hiện đúng khung |
| S-04 | P0 | M | Đóng cửa sổ, thoát app, bỏ icon **đúng lúc** đang kéo nhóm, kéo thanh chia hoặc kéo icon | Thao tác kéo dừng gọn, không còn vạch hay ảnh kéo mắc lại |
| S-05 | P0 | M | Mở hộp thoại đổi tên hoặc xoá nhóm rồi chuyển app bằng phím tắt | Hộp thoại luôn thấy được, danh sách vẫn bấm được, App Clan vẫn thoát được |
| S-06 | P1 | M | Tên icon và tên nhóm: 1000 ký tự, emoji, xuống dòng, chữ Ả Rập | Hiện cắt gọn, không vỡ khung |
| S-07 | P1 | M | Mở rồi đóng nhóm, ô tìm, Cài đặt 100 lần | Không crash, không còn cửa sổ thừa |
| S-08 | P1 | M | Gỡ một app trong nhóm khỏi máy rồi bấm icon của nó **[Chốt 3]** | Icon mờ; bấm vào thì báo không tìm thấy app và cho bỏ icon |

## 6. Độc lập với bên ngoài (R4)

Trước mỗi ca, ghi vị trí, cỡ, thứ tự trước sau và trạng thái ẩn của mọi cửa sổ ngoài nhóm. Sau ca, so lại: chỉ được khác ở chỗ ca đó nêu.

| Mã | Ưu tiên | Cách | Bước | Mong đợi |
|---|---|---|---|---|
| X-01 | P0 | M | N nằm cạnh nhóm; chuyển app trong nhóm 20 lần | N không đổi gì |
| X-02 | P0 | M | `a1` trong nhóm, `a2` ngoài nhóm; chuyển `a1` → B → `a1` | `a2` vẫn thấy, đứng yên, không bị đưa lên trước, không bị ẩn |
| X-03 | P0 | M | Như X-02, khi đang ở B thì gõ chữ vào `a2` | `a2` nhận chữ, nhóm không tự chuyển sang `a1` |
| X-04 | P0 | M | Đang dùng N, trong nhóm có app tự thêm cửa sổ hoặc đổi tiêu đề | N giữ bàn phím |
| X-05 | P0 | M | N đè lên nhóm; dùng N, kéo N, đóng N | Nhóm không dịch, không đổi app, không nhảy lên trên N |
| X-06 | P0 | M | Kéo, đổi cỡ, phóng to nhóm và cặp khi `a2` ở ngoài | `a2` không đi theo |
| X-07 | P0 | M | `a1` ghép với B, `a2` ngoài nhóm; chọn cặp rồi chọn D | `a2` không bị kéo vào cặp, không bị ẩn |
| X-08 | P0 | M | Tắt tự thêm, mở cửa sổ mới của A | Cửa sổ mới ở ngoài nhóm, dùng bình thường |
| X-09 | P0 | M | **Đóng cửa sổ** của `a1` khi `a2` ở ngoài | `a2` còn nguyên |
| X-10 | P1 | M | Đóng, xoá nhóm, thoát App Clan khi `a2` ở ngoài | `a2` không đổi; `a1` về lại khung nhóm |
| X-11 | P1 | T | Bấm icon A trên Dock, rồi ⌘Tab tới A | Nhóm và `a2` đều dùng được; danh sách vẫn liền `a1` |
| X-12 | P1 | M | Người dùng tự ẩn N và B (B trong nhóm) bằng ⌘H, sau đó thoát App Clan **[Chốt 5]** | N và B vẫn ẩn; app do App Clan ẩn thì hiện lại |
| X-13 | P1 | T | Dùng app xếp cửa sổ khác (ví dụ Rectangle) với cửa sổ trong nhóm và ngoài nhóm | Cửa sổ ngoài không bị App Clan sửa lại; hai app không giành nhau kéo cửa sổ liên tục |
| X-14 | P1 | M | Cửa sổ `a1` đang dời ra góc; mở Mission Control và ⌘\` | Không có thao tác nào làm mất `a1`; chọn icon thì `a1` về khung |
| X-15 | P1 | M | Nhóm 1 và nhóm 2 cùng mở, thao tác trong nhóm 1 | Nhóm 2 không đổi app, không đổi khung |

## 7. Yêu cầu bổ sung (R5 đến R13)

| Mã | Yêu cầu | Ưu tiên | Cách | Bước | Mong đợi |
|---|---|---|---|---|---|
| N-01 | R5 | P0 | M | Có file chưa lưu ở `a1`; đóng nhóm, xoá nhóm, bỏ icon, thoát App Clan | Nội dung còn nguyên ở cả bốn trường hợp |
| N-02 | R5, R6 | P0 | M | `kill -9` App Clan khi có app **ẩn**, rồi mở lại | Các app App Clan đã ẩn hiện lại; app bạn tự ẩn vẫn ẩn |
| N-03 | R5, R6 | P0 | M | `kill -9` App Clan khi có cửa sổ **dời ra góc**, rồi mở lại **[Chốt 1]** | App Clan tự đưa các cửa sổ đó về khung nhóm ngay khi mở, không cần bấm icon |
| N-04 | R6 | P0 | T | Khoá màn hình 5 phút rồi mở khoá, khi có cặp và tự thêm bật | Cặp không tách, không icon nào mất hay mờ |
| N-05 | R6 | P1 | T | Ngủ máy qua đêm; đổi người dùng rồi quay lại | Như N-04 |
| N-06 | R6 | P1 | T | Khởi động lại máy, mở App Clan | Icon nhận lại đúng cửa sổ theo tiêu đề, cặp đúng chỗ |
| N-07 | R7 | P1 | M | Đo 200 lần chuyển giữa các app đã chạy | 95% dưới 300 ms, không nháy khung trống |
| N-08 | R7 | P1 | M | Để yên 10 phút với 2 nhóm, 10 icon | CPU trung bình dưới 1% |
| N-09 | R7 | P1 | M | Chạy I-20 lặp lại 4 giờ | Bộ nhớ sau giờ đầu tăng không quá 10% |
| N-10 | R8 | P0 | T | Lần chạy đầu, chưa cấp quyền gì | Nói rõ cần cấp ở đâu, đúng mục theo bản macOS; app không treo |
| N-11 | R8 | P0 | T | Thu hồi quyền của một app khi nhóm đang mở | App đó hiện cần quyền; app khác vẫn chạy; cấp lại thì dùng được |
| N-12 | R8 | P2 | T | Không cấp quyền cho Dock | Chỉ mất số chưa đọc |
| N-13 | R9 | P0 | M | Theo dõi kết nối mạng của App Clan suốt I-20 (`nettop`, `lsof -i`) | Không có kết nối nào |
| N-14 | R9 | P0 | M | App một icon có tiêu đề bí mật; tìm chuỗi đó trong thư mục cấu hình và log | Không có. App nhiều icon thì chỉ có trong file cấu hình |
| N-15 | R9 | P1 | T | Xem quyền App Clan xin | Không xin Screen Recording |
| N-16 | R10 | P0 | T | Hai màn hình khác độ nét: kéo nhóm và cặp qua lại, phóng to ở mỗi màn, thả ở giữa | Đúng cỡ, liền danh sách; thả ở giữa có thể trượt về một màn |
| N-17 | R10 | P0 | T | Rút màn hình phụ khi nhóm đang ở đó, rồi cắm lại | Mọi cửa sổ, gồm cả cửa sổ dời ra góc, vẫn tới được |
| N-18 | R10 | P1 | T | App đang ở Desktop khác, máy một màn hình và máy hai màn hình | Một màn: sang Desktop của app. Hai màn: app về Desktop đang xem |
| N-19 | R10 | P1 | T | App đang full screen; bật Stage Manager; Dock tự ẩn, Dock bên trái | Full screen chỉ được chuyển tới; danh sách không bị Dock che |
| N-20 | R10 | P1 | T | Chạy các ca P0 trên macOS 14, bản mới nhất và máy Intel | Kết quả như nhau |
| N-21 | R11 | P0 | M | Mở bằng cấu hình thật của từng bản 0.1.2, 0.2.0, 0.3.0, 0.4.0 | Đủ icon, tên, thứ tự; cặp đơn của bản cũ còn |
| N-22 | R11 | P0 | M | `clan.json` rỗng, bị cắt nửa chừng, thiếu trường, không đọc được **[Chốt 2]** | App mở nhóm trống và báo cho người dùng; file hỏng được giữ lại dưới tên khác, nội dung y nguyên; nhóm khác không ảnh hưởng |
| N-23 | R12 | P2 | T | Dùng VoiceOver đi hết danh sách, tab, **⋯**, ô tìm **[Chốt 6]** | Mỗi nút đọc được tên và trạng thái (đang mở, mờ, số chưa đọc) |
| N-24 | R12 | P1 | M | Mở mọi menu, hộp thoại ở tiếng Việt và tiếng Anh, sáng và tối | Không sót chữ chưa dịch, không cắt chữ, đọc rõ |
| N-25 | R13 | P1 | M | Rà mọi thao tác xoá, đóng và mọi lỗi | Xoá nhóm có hỏi; lỗi có lời báo, không im lặng |

## 8. Chạy và chấm

1. **Mỗi lần sửa:** các ca P0 loại M của phần vừa sửa, cộng toàn bộ mục 6 loại M.
2. **Trước khi gộp nhánh:** mọi ca P0 và P1 loại M.
3. **Trước khi phát hành:** thêm mọi ca P0 và P1 loại T.

Chỉ phát hành khi 100% ca P0 đạt, không ca nào làm mất cửa sổ hay dữ liệu, và mỗi ca P1 hỏng đều có ghi lại lý do chấp nhận.
Ca bị ngắt giữa chừng (ví dụ có người chạm chuột) ghi là **chưa chạy**, không ghi là đạt.
Ca chạy bằng chuột giả không thay được ca T về kéo thả.

Mẫu ghi: `mã ca | bản App Clan | macOS | màn hình | Đạt / Hỏng / Chưa chạy | ghi chú`

## 9. Hành vi đã chốt

Người dùng chốt ngày 2026-12-28. README chưa ghi các điểm này và chưa kiểm app 0.5.0 có làm đúng chưa, nên ca liên quan có thể hỏng ở lần chạy đầu.

| # | Tình huống | Ca liên quan | Hành vi đúng |
|---|---|---|---|
| 1 | App Clan crash khi có cửa sổ dời ra góc thì sao? README chỉ nói đưa về khi chọn lại hoặc thoát, còn phần crash chỉ nói về app bị ẩn | N-03 | Ghi lại các cửa sổ đó và đưa về ở lần mở kế tiếp |
| 2 | File cấu hình hỏng thì làm gì? | N-22 | Đổi tên file hỏng để giữ lại, báo người dùng, mở nhóm trống |
| 3 | App đã bị gỡ khỏi máy thì icon ra sao? | S-08 | Icon mờ, bấm vào thì báo và cho bỏ |
| 4 | Double click lần hai có trả về khung cũ không? | F-GEO-06 | Có |
| 5 | Bạn tự ⌘H một app **trong nhóm** rồi thoát App Clan: hiện lại hay giữ ẩn? README trước đây nói cả hai, nay chỉ còn ý bên phải | X-12 | Giữ ẩn ở cả hai trường hợp |
| 6 | Có hỗ trợ VoiceOver không? | N-23 | Có, ít nhất là tên và trạng thái của mỗi nút |
