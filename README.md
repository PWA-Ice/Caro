# Caro Online PWA

Ứng dụng Caro 15×15 viết bằng HTML/CSS/JavaScript ES Modules, Supabase Auth + PostgreSQL + Realtime + Storage, triển khai tĩnh trên GitHub Pages.

## 1. Cấu hình Supabase

1. Tạo project tại https://supabase.com.
2. Vào **SQL Editor → New query**, dán toàn bộ `supabase.sql` và chạy.
3. Vào **Project Settings → API** lấy Project URL và `anon`/publishable key.
4. Mở `js/config.js`, thay `SUPABASE_URL` và `SUPABASE_ANON_KEY`. Không đưa `service_role` key vào frontend.
5. Trong **Authentication → URL Configuration**, thêm URL GitHub Pages của bạn vào Site URL và Redirect URLs, ví dụ `https://USERNAME.github.io/caro-pwa/`.
6. Xác nhận email theo cấu hình Auth. Để thử nhanh có thể tắt Confirm email trong Authentication → Providers → Email; khi triển khai thật nên bật xác nhận email.
7. Đăng ký tài khoản admin trước, sau đó chạy câu lệnh cuối `supabase.sql` (bỏ comment và thay email) trong SQL Editor để nâng role admin.

SQL tạo bucket `avatars`, bảng `profiles`, `rooms`, `moves`, RLS, RPC giao dịch, trigger tạo hồ sơ và thêm các bảng vào publication `supabase_realtime`. Nếu publication đã có bảng thì script không thêm trùng.

## 2. Deploy GitHub Pages

1. Tạo repository GitHub, tải toàn bộ thư mục này lên root repository.
2. Commit `js/config.js` sau khi đã thay URL + anon key.
3. Vào **Settings → Pages → Build and deployment**, chọn **Deploy from a branch**, branch `main`, folder `/ (root)`, Save.
4. Đợi workflow Pages hoàn tất rồi mở URL GitHub Pages. Dùng HTTPS để Service Worker/PWA hoạt động.
5. Khi cập nhật phiên bản cache, tăng hằng `CACHE` trong `sw.js` (ví dụ `caro-pwa-v2`).

## 3. Realtime / PWA

`supabase.sql` bật `REPLICA IDENTITY FULL` cho `rooms`, `moves` và thêm `rooms`, `moves`, `profiles` vào `supabase_realtime`. Supabase Realtime phải được bật trong Dashboard → Database → Publications/Realtime (tên mục có thể thay đổi theo giao diện Dashboard). Frontend subscribe Postgres Changes theo từng room; RLS chỉ cho thành viên phòng đọc room/moves.

Trên Chrome/Android dùng nút **Cài đặt PWA** khi trình duyệt phát sự kiện cài đặt. Trên iOS Safari chọn **Chia sẻ → Thêm vào màn hình chính**.

## 4. Lưu ý vận hành và giới hạn hiện tại

- `anon` key là khóa public dành cho client; bảo vệ dữ liệu bằng RLS. Tuyệt đối không dùng `service_role` trong trình duyệt.
- Ghép trận và nước đi được tuần tự hóa bằng PostgreSQL row lock trong RPC. Mốc giờ do database lưu; trình duyệt gọi RPC chuyển lượt khi đồng hồ hết giờ. Nếu một người đóng tab đúng lúc hết giờ, lượt sẽ được chuyển khi một thành viên còn kết nối thực hiện tick hoặc thao tác tiếp theo.
- Điểm số chỉ thay đổi với trận ghép ngẫu nhiên có đủ hai tài khoản. Trận riêng không tính điểm. Mỗi thắng +20 điểm, thua -10 (không thấp hơn 0), hòa +5 mỗi người.
- AI chạy trên trình duyệt, không gửi dữ liệu giả lên backend. Chế độ Dễ/Trung bình/Khó sử dụng heuristic chấm điểm các đường 2–5 quân và ưu tiên chặn đối thủ.
- Mã nguồn là nền tảng triển khai thực tế; trước khi mở rộng quy mô nên bổ sung kiểm thử tải, giám sát lỗi, chính sách chống spam ghép trận, rate limit RPC và cơ chế dọn phòng bỏ hoang.
