# İmzalı sürüm çıkarma

İmzasız sürüm yayınlanmaz: gizli değerler eksikse iş akışı durur. Sonuç taslak release olarak oluşur, elle yayınlanır.

## Bir kez yapılacaklar

1. **Sertifika:** Xcode ▸ Settings ▸ Accounts ▸ takım ▸ Manage Certificates ▸ + ▸ *Developer ID Application* (hesap sahibi oluşturabilir).
2. **Noter anahtarı:** App Store Connect ▸ Users and Access ▸ Integrations ▸ Team Keys. `.p8` dosyası yalnızca bir kez indirilir.
3. **GitHub için:** sertifikayı Anahtar Zinciri'nden `.p12` olarak dışa aktar, sonra Settings ▸ Secrets and variables ▸ Actions altına ekle:

| Ad | Değer |
|---|---|
| `DEVELOPER_ID_P12_BASE64` | `base64 -i sertifika.p12` çıktısı |
| `DEVELOPER_ID_P12_PASSWORD` | `.p12` parolası |
| `NOTARY_KEY_P8` | `.p8` dosyasının içeriği |
| `NOTARY_KEY_ID` | Key ID |
| `NOTARY_ISSUER_ID` | Issuer ID |

## Her sürümde

`v0.1.0` gibi bir etiket gönder. Sürüm numarası etiketten gelir.

## Bu Mac'te denemek

`xcrun notarytool store-credentials deepuninstall` ile girişi bir kez kaydet, sonra:

```bash
VERSION=0.1.0 SIGN_IDENTITY="Developer ID Application: …" NOTARY_ARGS="--keychain-profile deepuninstall" ./package.sh
```
