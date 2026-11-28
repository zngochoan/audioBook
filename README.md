# Truyện Audio (Flutter)

## Lấy file APK (không cần cài gì trên máy tính)
1. Tạo repo mới trên github.com, upload toàn bộ thư mục này (giữ nguyên `.github/workflows/build.yml`).
2. Vào tab **Actions** → workflow **Build APK** → chờ ~5–8 phút (tự chạy `flutter test` trước, test fail thì không build).
3. Mở lần chạy xong → mục **Artifacts** → tải `truyen-audio-apk` → giải nén → chép `app-release.apk` vào điện thoại và cài
   (cho phép "Cài app không rõ nguồn").

## Tự build trên máy
`flutter create --platforms=android .` rồi `flutter test` và `flutter build apk --release`.
Nhớ thêm `<queries><intent><action android:name="android.intent.action.TTS_SERVICE"/></intent></queries>` vào AndroidManifest.xml (trước `<application`).
