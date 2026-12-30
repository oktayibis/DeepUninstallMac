# Araştırma: Mac temizleyiciler ve sık yaşanan sorunlar

Tarih: 30 Aralık 2026. Kaynaklar: proje sayfaları, GitHub issue kayıtları, forumlar. Issue'lar kullanıcı bildirimidir, ayrıca doğrulanmadı.

## Benzer uygulamalar

| Uygulama | Tür | Not |
|---|---|---|
| [Mole](https://github.com/tw93/Mole) | Açık kaynak (GPL-3.0), terminal; ayrı Mac uygulaması var | Çok aktif, yaklaşık 79 bin yıldız |
| [Pearcleaner](https://github.com/alienator88/Pearcleaner) | Kaynağı açık, ticari kullanım kısıtlı; arayüzlü | Yaklaşık 15 bin yıldız, son kod değişikliği Haziran 2026 |
| AppCleaner | Kapalı kaynak, ücretsiz | Yalnızca uygulama kaldırır, basit |
| CleanMyMac | Ücretli | Şikâyetler daha çok [abonelik ve otomatik yenileme](https://uk.trustpilot.com/review/www.macpaw.com?page=5) üzerine |
| MacKeeper | Ücretli | [Korkutarak satış](https://www.wikipedia.org/wiki/MacKeeper) ile anılıyor |

Mole ve Pearcleaner kodundan hiçbir şey kopyalanmadı.

## Şikâyetler ve bizdeki karşılığı

| Yaşanan sorun | Bizde |
|---|---|
| Pixelmator (`com.apple.pixelmator`) kaldırılınca yüzlerce Apple ayarı da silinmiş ([Pearcleaner 618](https://github.com/alienator88/Pearcleaner/issues/618)) | Yalnızca uygulamanın tam kimliği eşleşir. Testi var. |
| Chrome kaldırılınca "chrome (film simulation)" klasörü silinmiş ([Pearcleaner 571](https://github.com/alienator88/Pearcleaner/issues/571)) | Kişisel klasörlerde isimle arama yok. Zayıf eşleşme seçili gelmez. Testi var. |
| Temizlik, Claude Code'un hafıza dosyalarını kalıcı silmiş ([Mole 823](https://github.com/tw93/Mole/issues/823)) | Temizlik sabit bir listeyle çalışır, bu klasör listede yok. Kaldırırken `~/.claude` gibi klasörler "Senin dosyan mı?" etiketiyle, seçilmeden gösterilir. Testi var. |
| Ortak Sparkle dosyası tek uygulamaya ait sanılmış ([Mole 1133](https://github.com/tw93/Mole/issues/1133)) | Yaygın kütüphanelerin dosyaları hiç önerilmez. Testi var. |
| Çalışan arka plan görevleri "sahipsiz" diye silinmiş ([Mole 204](https://github.com/tw93/Mole/issues/204)) | `Program` ve `ProgramArguments` okunur, programı duran görev listelenmez. Testi var. |
| Kayıtlı yazıcılar silinmiş ([Mole 731](https://github.com/tw93/Mole/issues/731)) | `org.cups.*` hiç listelenmez. Testi var. |
| Çöp Sepeti istenmeden boşaltılmış ([Mole 163](https://github.com/tw93/Mole/issues/163)) | Listelenir ama seçili gelmez. |
| Açılan yer raporu tutmuyor ([Mole 1023](https://github.com/tw93/Mole/issues/1023)) | Çöp Sepeti'ne taşınan dosya "boşaltıldı" sayılmaz. |
| pkg ile kurulan uygulamalar tam kalkmıyor ([Pearcleaner 134](https://github.com/alienator88/Pearcleaner/issues/134)) | Kurulum kaydı okunur ve silinir. |
| "Hızlandırma" vaatlerinin [plasebo olduğu eleştirisi](https://discussions.apple.com/thread/250607795) | Bakım ekranı yalnızca belirli sorunları çözer ve bunu açıkça yazar. |

Kendi taramamızda çıkan bir tuzak: JetBrains IDE'leri ve Android Studio, kodun düzenleme geçmişini (`LocalHistory`) `~/Library/Caches` içinde tutuyor. Bu klasörler seçili gelmez.

## Sınırlar

- Sistem uzantıları desteklenen bir yoldan elle silinemiyor. macOS bunları uygulamayla birlikte kaldırır; [kalabildiklerine dair bildirimler](https://developer.apple.com/forums/thread/129250) var.
- Uygulama gittikten sonra Açılış Öğeleri'nde [boş kayıt kalabilir](https://eclecticlight.co/2025/12/03/manage-login-and-background-items/). Bunun tek toplu çözümü `sfltool resetbtm`; tüm açılış öğelerini sıfırladığı için eklenmedi.
