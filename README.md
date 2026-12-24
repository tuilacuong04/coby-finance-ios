# CobyFinance iOS App (Unsigned `.ipa` cho ESign / KSign / Feather / AltStore)

Thư mục này chứa mã nguồn Swift/UIKit thuần bọc ứng dụng web `https://coby-finance.vercel.app` thành ứng dụng iOS độc lập (`.ipa` chưa ký — unsigned) để bạn tự ký bằng chứng chỉ cá nhân / enterprise qua **ESign**, **KSign**, **Feather**, **Scarlet**, hoặc **AltStore / SideStore** mà không cần đưa lên App Store.

## Tính năng tích hợp sẵn
- Toàn màn hình chuẩn iOS (`env(safe-area-inset-top)` / `safe-area-inset-bottom`), tự đồng bộ Dark/Light mode với thanh trạng thái iOS.
- Lưu phiên đăng nhập Supabase & cài đặt cục bộ bền vững qua `WKWebsiteDataStore.default()`.
- Hỗ trợ quyền Camera & Thư viện ảnh để chụp/quét hóa đơn OCR.
- Tự động cập nhật giao diện & tính năng mới mỗi khi bản web Vercel deploy (không cần build/ký lại `.ipa` thường xuyên).
- Màn hình báo mất mạng tiếng Việt kèm nút **Thử lại**.
- Hỗ trợ deep link `cobyfinance://`.

## Cách tạo file `CobyFinance.ipa` trên GitHub Actions
1. Vào tab **Actions** trên GitHub repo `tuilacuong04/coby-finance-ios`.
2. Chọn workflow **Build iOS IPA (Unsigned)** → bấm **Run workflow**.
3. Đợi khoảng 1–2 phút, tải file artifact **`CobyFinance-iOS-IPA`** (giải nén sẽ được `CobyFinance.ipa`).
4. Nếu bạn đánh dấu tuỳ chọn **Publish GitHub Release** (hoặc push tag `ios-v1.0.0`), file `CobyFinance.ipa` sẽ được đính kèm trực tiếp ở mục **Releases** để tải thẳng trên iPhone bằng Safari.

## Cách tự ký & cài bằng ESign / KSign trên iPhone
1. Tải file `CobyFinance.ipa` về ứng dụng **Tệp (Files)** trên iPhone.
2. Mở **ESign** hoặc **KSign** → vào tab **Tệp (Files)** → **Nhập (Import)** file `CobyFinance.ipa`.
3. Chuyển sang tab **Ứng dụng (Apps)** → chọn **Coby Finance** → bấm **Ký (Sign)**.
4. Chọn chứng chỉ (`.p12` + `.mobileprovision`) của bạn. (Bạn có thể giữ nguyên Bundle ID `com.cobyfinance.app` hoặc đổi tuỳ ý nếu chứng chỉ yêu cầu).
5. Bấm **Ký ngay (Sign)** → sau khi xong bấm **Cài đặt (Install)** để cài lên màn hình chính.
