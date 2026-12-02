# GiờDạy Pro

Ứng dụng quản lý giờ dạy, công tác phí, thời khoá biểu, công việc quy đổi tiết, báo cáo công việc tháng và minh chứng cho giáo viên. Toàn bộ ứng dụng là **một tệp `index.html`**: chạy online trên GitHub Pages, chạy offline (bấm đúp tệp), hoặc qua máy chủ mạng LAN để đồng bộ máy tính – điện thoại – máy tính bảng.

> Phiên bản 3.0: chạy online + gia cố bảo mật. Xem [SECURITY.md](SECURITY.md) và [HUONG_DAN.txt](HUONG_DAN.txt).

## Ba cách dùng

| Cách | Dữ liệu nằm ở đâu | Đồng bộ |
|---|---|---|
| **Online** – `https://<tài-khoản>.github.io/<kho>/` | Trình duyệt của từng máy (IndexedDB), tuỳ chọn ghi thêm ra thư mục ổ cứng | Sao lưu / khôi phục, thư mục OneDrive/Google Drive, hoặc máy chủ LAN trên chính máy đó |
| **Offline** – bấm đúp `index.html` | Trình duyệt + thư mục ổ cứng | Như trên |
| **Mạng LAN** – chạy `ChayMayChu_Windows.bat` | Thư mục `DuLieu/` cạnh máy chủ | Tự động giữa mọi máy cùng wifi (ghép nối bằng mã PIN) |

## Đưa lên GitHub và chạy online

1. Tạo kho mới trên github.com (ví dụ `giodaypro`). **Nên dùng một tài khoản hoặc tổ chức GitHub chỉ dành cho ứng dụng này** (lý do ở mục bảo mật).
2. Tải toàn bộ thư mục này lên kho (nút *Add file › Upload files*, hoặc `git push`). Tệp `.gitignore` đã chặn thư mục `DuLieu/` và các tệp sao lưu: **đừng bao giờ tải dữ liệu thật lên**.
3. Vào *Settings › Pages › Build and deployment › Source* chọn **GitHub Actions**. Quy trình `.github/workflows/pages.yml` sẽ tự xuất bản *chỉ các tệp web* (`index.html`, `manifest.webmanifest`, `sw.js`, `icons/`) mỗi khi bạn đẩy lên nhánh `main`. Quy trình cũng dừng lại nếu phát hiện tệp dữ liệu cá nhân trong kho.
4. Sau 1–2 phút mở `https://<tài-khoản>.github.io/<kho>/`. Trên điện thoại: *Chia sẻ › Thêm vào Màn hình chính* để dùng như ứng dụng, chạy được cả khi mất mạng.
5. Chuyển dữ liệu cũ: ở bản cũ bấm **Sao lưu ngay**, mở bản online › *Dữ liệu, sao lưu & đồng bộ* › **Khôi phục**.
6. Vào *Cài đặt › Bảo mật* đặt **mật khẩu bảo vệ dữ liệu** và tích **Khoá dữ liệu trên máy này**.

## Máy chủ mạng LAN (tuỳ chọn)

- Windows: lần đầu chạy `MoTuongLua_ChayQuyenAdmin.bat` bằng quyền Administrator, sau đó mỗi lần dùng bấm đúp `ChayMayChu_Windows.bat` (có Python thì dùng Python, không có thì dùng PowerShell sẵn có).
- macOS / Linux: `./ChayMayChu_MacLinux.sh` (cần Python 3.8+).
- Máy khác mở `http://<IP-máy-tính>:8686`, nhập mã PIN hiện trong cửa sổ máy chủ một lần.

Biến môi trường:

| Biến | Ý nghĩa |
|---|---|
| `GDP_PIN` | Mã PIN cố định (mặc định ngẫu nhiên 6 số, đổi mỗi lần chạy) |
| `GDP_ORIGINS` | Cho trang online (vd `https://ten.github.io`) trên **chính máy chủ** đồng bộ qua `http://localhost:8686` |
| `GDP_HOSTS` | Thêm tên máy/tên miền được phép truy cập máy chủ |
| `GDP_BIND` | Địa chỉ lắng nghe; `127.0.0.1` = chỉ máy này |
| `GDP_LOCAL_NOPIN=0` | Bắt buộc PIN cả khi mở `http://localhost` trên máy chủ |

Quản lý thiết bị: `python GioDayPro_MayChu.py --devices` · `python GioDayPro_MayChu.py --revoke-all`.

## Bảo mật – tóm tắt

- **Content-Security-Policy** chặt: chỉ các khối mã của ứng dụng (băm SHA-256) được chạy, không tải mã từ bên ngoài, chỉ kết nối tới chính trang và máy chủ LAN; ảnh/phông chữ không tải từ trang lạ; thêm lớp lọc HTML khi hiển thị dữ liệu nhập từ Excel/PDF/sao lưu; chống nhúng vào khung (clickjacking).
- **Mật khẩu bảo vệ dữ liệu** (AES-256-GCM, khoá PBKDF2-SHA256): mã hoá bản sao lưu, gói lưu trữ, tệp lưu ổ cứng, dữ liệu gửi qua LAN và dữ liệu trên máy chủ. Tuỳ chọn **Khoá dữ liệu trên máy này** mã hoá cả dữ liệu trong trình duyệt và không lưu khoá.
- **Máy chủ LAN**: ghép nối bằng PIN (giới hạn số lần sai theo từng máy và toàn máy chủ), chỉ lưu mã băm của khoá thiết bị, kiểm tra Host/Origin (chống DNS rebinding và trang web lạ), giới hạn kích thước yêu cầu, thêm các header bảo mật.
- Mọi trang GitHub Pages của **cùng một tài khoản** (`<tài-khoản>.github.io/*`) dùng chung vùng lưu trữ trình duyệt. Vì vậy hãy dùng tài khoản/tổ chức riêng hoặc tên miền riêng, và bật *Khoá dữ liệu trên máy này*.

## Cấu trúc kho

```
index.html                 ứng dụng (một tệp, đã gồm thư viện SheetJS, ExcelJS, pdf.js, jsPDF, html2canvas, noble-ciphers)
manifest.webmanifest, sw.js, icons/   cài đặt PWA, chạy khi mất mạng
GioDayPro_MayChu.py / .ps1  máy chủ LAN (Python / PowerShell)
ChayMayChu_*.bat|.sh, MoTuongLua_ChayQuyenAdmin.bat
Mau_Nhap_LichDay_GioDayPro.xlsx, ViDu_TepBaoLoi.xlsx   mẫu nhập lịch dạy
HUONG_DAN.txt, SECURITY.md
```
