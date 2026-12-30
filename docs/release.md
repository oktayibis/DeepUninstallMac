# İmzalı sürüm çıkarma

İmzasız sürüm yayınlanmaz.

## Her sürümde

1. `Bundle/Info.plist` içindeki sürümü yükselt, `docs/releases/<sürüm>.md` notlarını yaz, `main`'e birleştir.
2. Bu Mac'te çalıştır (GitHub Actions gerekmez, ekran bu sırada açık kalır):

   ```bash
   ./release.sh 0.2.0
   ```

   Test eder, imzalar, Apple'a onaylatır ve GitHub'a **taslak** yükler. `--publish` eklersen hemen yayınlar ve `v0.2.0` etiketi oluşur.
3. Yayınlandıktan sonra App Management'ta sürümü duyur; kullanıcılar güncellemeyi ancak o zaman görür.

## App Management

Proje: `deepuninstall-clean`, adres ve anahtar `Bundle/Info.plist` içinde (`AppManagementURL`, `AppManagementKey`). Sunucu yalnızca telefon platformlarını tanıdığı için Mac indirmesi oradaki **App Store** hattıdır. Bağlantısı: `https://github.com/oktayibis/DeepUninstallMac/releases/latest`

Sunucuda olmayan özellikler açıktır. Birini kapatmak için aynı anahtarı Features sayfasına ekle ve kapat:

| Anahtar | Ne kapanır |
|---|---|
| `orphans`, `maintenance` | Bu ekranlar |
| `cleanup.appCaches`, `.logs`, `.xcode`, `.simulators`, `.developer`, `.installers`, `.backups`, `.largeFiles`, `.trash` | Temizlikteki tek bir grup |
| `maintenance.flushDNS`, `.rebuildOpenWith`, `.resetQuickLook`, `.reindexSpotlight`, `.deleteSnapshots` | Tek bir bakım işlemi |
| `feedback`, `rating` | Geri bildirim, puan verme |

## Bir kez yapılacaklar

1. **Sertifika:** Xcode ▸ Settings ▸ Accounts ▸ takım ▸ Manage Certificates ▸ + ▸ *Developer ID Application* (hesap sahibi oluşturabilir).
2. **Noter anahtarı (yalnızca GitHub Actions için):** App Store Connect ▸ Users and Access ▸ Integrations ▸ Team Keys. `.p8` dosyası yalnızca bir kez indirilir.
3. **Bu Mac için:** `xcrun notarytool store-credentials deepuninstall` ile noter girişini kaydet.
4. **İsteğe bağlı, GitHub Actions için:** etiket gönderince sürümü GitHub'ın çıkarması için sertifikayı Anahtar Zinciri'nden `.p12` olarak dışa aktar, sonra Settings ▸ Secrets and variables ▸ Actions altına ekle:

| Ad | Değer |
|---|---|
| `DEVELOPER_ID_P12_BASE64` | `base64 -i sertifika.p12` çıktısı |
| `DEVELOPER_ID_P12_PASSWORD` | `.p12` parolası |
| `NOTARY_KEY_P8` | `.p8` dosyasının içeriği |
| `NOTARY_KEY_ID` | Key ID |
| `NOTARY_ISSUER_ID` | Issuer ID |

Bu değerler yokken ya da sürüm `release.sh` ile zaten çıktıysa GitHub akışı hiçbir şey yapmaz.
