# So sánh Nextcloud và ownCloud Infinite Scale (oCIS) bằng số liệu đo

Đo ngày **02/12/2026** trên **cùng máy vps-app** (2 vCPU, 4 GB RAM): Nextcloud 34.0.6 đang chạy thật, oCIS 8.2.4 dựng
**tạm** bằng Docker (chỉ nghe 127.0.0.1, giới hạn 1 GB RAM), đo xong **xóa sạch** cả oCIS lẫn tài khoản đo thử.

Cách đo (`scripts/kiem-thu/so_sanh_ocis.sh`, chạy bằng root trên vps-app):
- Gọi WebDAV trực tiếp trên máy, bỏ qua nginx/Cloudflare để chỉ đo phần mềm; cùng bộ dữ liệu ngẫu nhiên (không nén được).
- Cùng công cụ `curl`, **3 lượt xen kẽ** Nextcloud → oCIS, lấy **trung vị**; RAM lấy mẫu `docker stats` mỗi 2 giây.
- oCIS bắt buộc HTTPS nội bộ còn Nextcloud là HTTP nội bộ → oCIS chịu thêm chi phí TLS, phép đo **nghiêng về phía Nextcloud**.

| Chỉ số (trung vị 3 lượt) | Nextcloud 34.0.6 | oCIS 8.2.4 | Nhận xét |
|---|---|---|---|
| Tải lên 100 tệp 100 KB | 25,54 s (≈ 3,9 tệp/s) | 6,25 s (16 tệp/s) | oCIS nhanh ≈ 4,1 lần |
| Tải xuống 100 tệp 100 KB | 18,98 s | 5,39 s | oCIS nhanh ≈ 3,5 lần |
| Liệt kê thư mục 100 tệp (PROPFIND) | 0,18 s | 0,05 s | oCIS nhanh ≈ 3,7 lần |
| Tải lên 1 tệp 200 MiB | 1,06 s (≈ 189 MiB/s) | 0,99 s (≈ 202 MiB/s) | Tương đương |
| Tải xuống 1 tệp 200 MiB | 0,36 s (≈ 556 MiB/s) | 0,39 s (≈ 513 MiB/s) | Tương đương |
| RAM cao nhất | 380 MiB (+ Redis 16 MiB; PostgreSQL ở vps-data) | 307 MiB (gồm lưu trữ, chỉ mục) | oCIS nhẹ hơn |
| Ảnh Docker | 513 MB | 86 MB | oCIS gọn hơn |
| Thành phần cần chạy | Apache + PHP, PostgreSQL, Redis | Một chương trình Go | |

**Nhận xét.** Tệp lớn bị giới hạn bởi đĩa nên hai bên tương đương. Với nhiều tệp nhỏ, mỗi yêu cầu Nextcloud phải chạy
PHP và truy vấn PostgreSQL qua TLS sang vps-data, nên chậm hơn oCIS 3,5–4 lần.

**Vì sao vẫn giữ Nextcloud.** Đáp ứng trọn yêu cầu của đề và người dùng ngay khi cài: hạn mức theo người dùng, chia sẻ
liên kết có mật khẩu + hạn dùng, 2FA cho quản trị, chống dò mật khẩu, kho ứng dụng và tài liệu tiếng Việt phong phú.
oCIS phù hợp khi số tệp nhỏ tăng mạnh — ghi ở mục *Hướng phát triển* của báo cáo.

Tệp: `ketqua_2026-12-02.json` (tổng hợp) · `luot_2026-12-02.txt` (số đo từng lượt).
