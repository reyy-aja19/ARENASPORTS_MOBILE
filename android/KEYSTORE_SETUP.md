# Setup Release Keystore (Android)

Dokumen ini menjelaskan cara menandatangani APK/AAB release dengan keystore tetap
supaya **Google Sign-In tidak gagal** dengan error `DEVELOPER_ERROR` (kode 10).

## Kenapa ini perlu?

Google Sign-In memverifikasi aplikasi pemanggil lewat kombinasi:

- `applicationId` / package name, dan
- **SHA-1 sertifikat yang menandatangani APK**.

Kalau APK ditandatangani dengan key yang SHA-1-nya belum terdaftar di Firebase/Google
Cloud, login Google akan ditolak. Build di GitHub Actions sebelumnya memakai debug key
yang **dibuat ulang secara acak di setiap runner**, sehingga SHA-1-nya selalu berubah
dan tidak pernah cocok.

## 1. Buat keystore release (sekali saja)

Jalankan di root project:

```powershell
keytool -genkey -v `
  -keystore android/app/upload-keystore.jks `
  -keyalg RSA -keysize 2048 -validity 10000 `
  -alias upload
```

Simpan password dan alias di tempat aman. **Jangan commit file `.jks` ini.**

## 2. Buat `android/key.properties` (lokal)

```properties
storePassword=PASSWORD_KEYSTORE
keyPassword=PASSWORD_KEY
keyAlias=upload
storeFile=upload-keystore.jks
```

`storeFile` relatif terhadap folder `android/app/`.
File ini sudah masuk `.gitignore`.

Build lokal otomatis memakai keystore ini. Kalau file tidak ada, build akan
fallback ke debug key (supaya `flutter run --release` tetap jalan).

## 3. Daftarkan SHA-1 & SHA-256

Lihat fingerprint keystore:

```powershell
keytool -list -v -keystore android/app/upload-keystore.jks -alias upload
```

Salin baris `SHA1:` dan `SHA256:`, lalu tambahkan di:

1. **Firebase Console** → Project Settings → Your apps → app Android →
   *Add fingerprint* (tambahkan SHA-1 **dan** SHA-256).
2. **Google Cloud Console** → APIs & Services → Credentials → OAuth 2.0 Client
   Android dengan package `com.example.penyewaan_lapangan`.

Setelah itu **download ulang `google-services.json`** dan commit.

> Jika memakai Google Play Console, tambahkan juga SHA-1/SHA-256 dari
> **Play App Signing** (App integrity → App signing key certificate), karena
> Google menandatangani ulang APK/AAB yang diupload.

## 4. Setup GitHub Actions

Encode keystore ke base64:

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("android/app/upload-keystore.jks")) | Set-Clipboard
```

Lalu buat secrets di repo → **Settings → Secrets and variables → Actions**:

| Secret | Isi |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | hasil base64 keystore |
| `ANDROID_KEYSTORE_PASSWORD` | `storePassword` |
| `ANDROID_KEY_PASSWORD` | `keyPassword` |
| `ANDROID_KEY_ALIAS` | `upload` |

Workflow `flutter.yml` akan otomatis menulis `android/key.properties` dan
menaruh keystore di `android/app/upload-keystore.jks` sebelum build.

Kalau secret belum diset, workflow tetap jalan tetapi memakai debug key dan
menampilkan warning.

## 5. Verifikasi

```powershell
& "$env:LOCALAPPDATA\Android\sdk\build-tools\36.1.0\apksigner.bat" verify --print-certs app-release.apk
```

Pastikan `SHA-1` sama dengan yang terdaftar di Firebase. Workflow CI juga
mencetak SHA1/SHA256 APK di step **🔎 Cek Sertifikat APK**.

> Catatan: `keytool -printcert -jarfile app-release.apk` bisa gagal dengan
> "Not a signed jar file" karena APK modern hanya memakai signature scheme v2/v3,
> bukan v1 (JAR). Pakai `apksigner` seperti di atas.

## Troubleshooting

- **Masih `DEVELOPER_ERROR`**: SHA-1 belum terdaftar, atau APK yang diuji bukan
  hasil build terbaru. Cek fingerprint APK, bukan fingerprint keystore.
- **`Keystore file not found`**: `storeFile` di `key.properties` salah path.
  Ingat, path relatif terhadap `android/app/`.
- **Login jalan di debug tapi tidak di release lokal**: berarti `key.properties`
  terbaca dan memakai keystore release yang SHA-1-nya belum didaftarkan.
- **Error class/field null setelah pakai `--obfuscate`**: itu masalah R8/obfuscation,
  bukan signing. Tambahkan keep rules atau hindari obfuscation untuk model Firebase.
