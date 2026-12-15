# Chữ Thái Sơn La - DNT

Ứng dụng điện thoại Android hỗ trợ **quét OCR chữ Thái cổ truyền tỉnh Sơn La** (theo Quyết định số **1428/QĐ-UBND ngày 09/7/2013** của UBND tỉnh Sơn La), **phiên âm chuẩn 2 chiều**, **dịch trực tiếp sang tiếng Việt theo tiếng Thái Đen Sơn La (Sơn La)**, đồng thời tích hợp **bộ Font chữ Thái Sơn La** và **Bàn phím hệ thống Android** để gõ chữ Thái trong mọi ứng dụng (Zalo, Facebook, Ghi chú, Word...).

## Tính năng chính
1. **Quét OCR qua Camera / Ảnh chụp**:
   - Chụp ảnh trực tiếp hoặc chọn ảnh sách, văn bản cổ, bảng hiệu chữ Thái Sơn La.
   - AI Vision OCR (hỗ trợ Gemini, OpenAI, Custom OpenAI-compatible) được nạp đầy đủ quy tắc QĐ 1428/2013 để trích xuất chữ Thái chuẩn Bộ chữ Thái Sơn La (QĐ 1428) (`U+AA80–U+AADF`), đối chiếu phiên âm tự động và dịch nghĩa tiếng Việt theo tài liệu Sơn La (QĐ 1428) Sơn La.
2. **Phiên âm 2 chiều & Dịch Thái Đen (Sơn La) Offline**:
   - Bộ máy phiên âm thuần offline theo đúng quy tắc ghép vần, 8 thanh điệu, âm tắc cuối (`k/p/t`), vần ngược có `ꪫ` và 5 ký tự đặc biệt của QĐ 1428/2013.
   - Từ điển Thái Đen Sơn La (Sơn La) – Tiếng Việt tích hợp sẵn (hơn 450 mục từ & cụm từ, bao gồm toàn bộ ví dụ trong QĐ 1428/2013).
3. **Bộ Font chữ Thái Sơn La & Xuất file `.ttf`**:
   - Tích hợp sẵn bộ font **TaiSonLaQD1428** (Regular & Bold) được vector hóa trực tiếp từ 70 ký tự gốc trong tài liệu QĐ 1428/QĐ-UBND tỉnh Sơn La (2013), kèm bộ máy OCR và đọc phát âm 100% ngoại tuyến không cần API Key.
   - Nút xuất/chia sẻ trực tiếp file `.ttf` ra điện thoại kèm hướng dẫn cài đặt font hệ thống (Xiaomi/Redmi HyperOS/MIUI, Samsung, WPS/Word).
4. **Bàn phím hệ thống Android (IME) — Gõ chữ Thái ở mọi nơi**:
   - Tích hợp sẵn dịch vụ bàn phím Android `Bàn phím Chữ Thái Sơn La - DNT` (Kotlin `InputMethodService`), tự nạp font TaiSonLaQD1428 (trích xuất từ tài liệu QĐ 1428/2013) nên hiển thị sắc nét ngay cả trên máy chưa cài font hệ thống.
   - Đủ 4 tầng phím: **Tổ thấp (24)**, **Tổ cao (24)**, **Nguyên âm May (19) + Thanh điệu + 5 Ký tự đặc biệt**, và **Số/Dấu câu**.
5. **Tra cứu toàn văn Bộ chữ QĐ 1428/2013**:
   - Đầy đủ 24 cặp phụ âm, 19 nguyên âm (May), 5 ký tự đặc biệt, 8 thanh điệu, 8 phụ âm cuối và bảng hệ thống vần.

## Cách đưa lên GitHub và tự động Build APK
1. Tạo một repository mới trên GitHub (ví dụ `Chu-Thai-Son-La-DNT`).
2. Giải nén file ZIP và đẩy toàn bộ nội dung bên trong thư mục `Chu-Thai-Sơn-La-DNT` lên nhánh `main`.
3. Vào tab **Actions** trên GitHub → workflow **Build Android APK** sẽ tự chạy, tạo tệp `.apk` đã ký cố định và phát hành trực tiếp tại mục **Releases** (không nén ZIP, tải cài thẳng trên điện thoại).
