# Bảo mật – GiờDạy Pro v3

## Những gì đã được gia cố (so với v2)

### Ứng dụng web (`index.html`)
| Vấn đề ở v2 | Cách xử lý ở v3 |
|---|---|
| Tệp HTML nhúng sẵn dữ liệu cá nhân: họ tên giáo viên, trưởng bộ môn, giáo viên chủ nhiệm kèm số điện thoại, ảnh TKB, bảng kê công tác phí | Gỡ toàn bộ; lần đầu mở là dữ liệu trống. Mẫu Word/Excel nhúng sẵn được thay tên thật bằng tên giả |
| Nhiều chỗ chèn chữ người dùng (tên học phần, mã lớp, ghi chú, tiêu đề…) vào HTML không thoát ký tự → có thể chèn mã độc qua tệp Excel/PDF/sao lưu nhận từ người khác | Content-Security-Policy chỉ cho chạy các khối `<script>` đã băm SHA-256 (chặn mã chèn vào, chặn `javascript:`), cộng lớp lọc HTML khi gán `innerHTML` (bỏ `<script>`, `<iframe>`, `<meta>`, `<base>`, thuộc tính `on*`…) |
| Không có CSP, không chống clickjacking | CSP qua thẻ meta (`default-src 'none'`, `object-src 'none'`, `base-uri 'none'`, `form-action 'none'`, ảnh chỉ `self/data/blob`); tự thoát khỏi khung khi bị nhúng; `referrer` = `no-referrer` |
| Khoá giải mã lưu thẳng trong IndexedDB; dữ liệu trong trình duyệt không mã hoá | Tuỳ chọn **Khoá dữ liệu trên máy này**: mã hoá AES-256-GCM mọi dữ liệu trong IndexedDB (dữ liệu, ảnh, điểm khôi phục, kho lưu trữ), không lưu khoá, nhập mật khẩu khi mở; sai nhiều lần bị chờ tăng dần |
| Tắt/đổi mật khẩu không cần mật khẩu cũ | Phải nhập mật khẩu hiện tại; mật khẩu mới ≥ 10 ký tự, chặn mật khẩu quá dễ |
| Bộ đếm nhập sai PIN lưu trong `sessionStorage` (mở tab mới là xoá) | Lưu bền trong `localStorage` |

### Máy chủ LAN (`GioDayPro_MayChu.py`, `.ps1`)
| Vấn đề ở v2 | Cách xử lý ở v3 |
|---|---|
| Tin mọi yêu cầu từ 127.0.0.1 có `Origin: null` → mọi trang web/tệp/iframe sandbox mở trên máy chủ đọc–ghi được toàn bộ dữ liệu | Chỉ miễn PIN cho chính `http://localhost:PORT` cùng nguồn; `Origin: null` (mở tệp) vẫn phải có khoá thiết bị |
| Không kiểm tra Host → tấn công DNS rebinding đọc được dữ liệu qua trình duyệt của máy chủ | Chỉ nhận Host là localhost / IP LAN / tên máy (+ `GDP_HOSTS`), khác → 421 |
| CORS phản chiếu mọi Origin | Chỉ cùng nguồn, `null` (tệp) và danh sách `GDP_ORIGINS`; Origin lạ → 403 |
| Khoá thiết bị lưu dạng thường trong `tokens.json` | Lưu mã băm SHA-256 (tự chuyển đổi tệp cũ); bản Python đặt quyền tệp 600 |
| So sánh PIN thường; chỉ giới hạn theo từng IP | So sánh thời gian hằng; thêm giới hạn toàn máy chủ (20 lần sai / 10 phút → khoá 10 phút) |
| Không giới hạn kích thước yêu cầu | Giới hạn theo loại (dữ liệu 150 MB, ảnh 40 MB, lưu trữ 300 MB), trả 413 |
| `/api/ping` lộ tên máy cho người chưa ghép nối | Chỉ trả cho thiết bị đã ghép nối |
| Không có header bảo mật | `X-Content-Type-Options`, `X-Frame-Options: DENY`, `CSP frame-ancestors 'none'`, `Referrer-Policy`, `Permissions-Policy` |
| PIN PowerShell dùng `Get-Random` | Dùng bộ sinh số ngẫu nhiên mật mã |
| Tường lửa mở cổng cho mọi địa chỉ | Chỉ `localsubnet`, mạng Private/Domain |

## Giới hạn còn lại (cần biết)
- **Đường truyền LAN là http** (không TLS). Người cùng wifi có thể nghe lén khoá thiết bị. Hãy bật *Mật khẩu bảo vệ dữ liệu* để nội dung đồng bộ luôn được mã hoá đầu-cuối, và chỉ chạy máy chủ trên wifi tin cậy.
- **Mã PIN mở ứng dụng** chỉ là khoá màn hình; muốn bảo vệ thật dữ liệu trên máy hãy bật *Khoá dữ liệu trên máy này*.
- **GitHub Pages dùng chung nguồn** cho mọi kho của cùng tài khoản (`<tài-khoản>.github.io`). Trang khác của bạn trên cùng tài khoản về nguyên tắc đọc được IndexedDB/localStorage của ứng dụng. Dùng tài khoản/tổ chức riêng hoặc tên miền riêng.
- GitHub Pages không cho đặt HTTP header nên CSP nằm trong thẻ meta (không hỗ trợ `frame-ancestors`; đã thay bằng mã chống nhúng khung).
- Mật khẩu dữ liệu dùng PBKDF2-SHA256 120.000 vòng với muối cố định (để mọi máy suy ra cùng khoá, giữ tương thích bản sao lưu cũ). Dùng mật khẩu dài (một câu) để chống dò.

## Báo lỗi bảo mật
Vui lòng không mở issue công khai kèm chi tiết khai thác; liên hệ trực tiếp chủ kho.
