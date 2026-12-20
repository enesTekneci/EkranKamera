# EkranKamera

Ekranını kaydederken köşede webcam görüntünü de gösteren, kaydı doğrudan **MP4** olarak kaydeden küçük bir macOS uygulaması.

## Özellikler

- **Ekran seçimi:** Bağlı ekranlardan hangisinin kaydedileceğini seçersin. Kamera balonu seçilen ekrana taşınır.
- **Webcam balonu**
  - Konum: sol üst, sağ üst, sol alt, sağ alt ya da serbest (balonu fareyle sürükle).
  - Boyut: 100–720 pt arası kaydırıcı; trackpad'de iki parmakla büyütüp küçültme.
  - Şekil: daire, kare veya dikdörtgen. Aynalama ve beyaz çerçeve açılıp kapatılabilir.
  - Kamera seçimi (dahili kamera, harici kameralar, iPhone ile Süreklilik Kamerası).
- **Arka plan ve video efektleri:** macOS'un kendi Video Efektleri panelini açar (Arka plan, Portre, Stüdyo ışığı, Center Stage). Açık olan efektler panelde listelenir.
- **Ses**
  - Mikrofonu aç/kapat ve hangi mikrofonun kullanılacağını seç.
  - Canlı ses seviyesi göstergesi, macOS ses girişi ayarlarına kısayol.
  - İsteğe bağlı olarak bilgisayar sesini de kayda ekleme.
- **Çıktı**
  - MP4, H.264 (en uyumlu) veya HEVC (daha küçük dosya).
  - 30 veya 60 fps; doğal (Retina), 1440p, 1080p veya 720p çözünürlük.
  - Varsayılan klasör `~/Movies/EkranKamera`; değiştirilebilir.
- **Kayıt sırasında**
  - ⌘↩ ile başlat; isteğe bağlı 3 saniyelik geri sayım.
  - Durdurmak için menü çubuğundaki kırmızı sayaca tıkla ya da ⇧⌘R'ye bas.
  - Kontrol paneli videoya girmez; kamera balonu girer ve kayıt sırasında da taşınıp boyutlandırılabilir.
  - Kayıt bitince dosya Finder'da seçili olarak açılır.

## Gereksinimler

- macOS 15 (Sequoia) veya üstü, Apple Silicon
- Derlemek için Xcode (komut satırı araçları ve macOS SDK'sı)

## Derleme ve kurulum

```bash
git clone https://github.com/enesTekneci/EkranKamera.git
cd EkranKamera
./build.sh
cp -R build/EkranKamera.app /Applications/
open /Applications/EkranKamera.app
```

Proje Xcode projesi kullanmaz; `build.sh` kaynakları `swiftc` ile derleyip `.app` paketini oluşturur ve ad-hoc imzalar.

## İzinler

İlk açılışta macOS şu izinleri ister:

1. **Kamera** ve **Mikrofon:** açılan pencerelerden onayla.
2. **Ekran ve Sistem Sesi Kaydı:** Sistem Ayarları › Gizlilik ve Güvenlik › Ekran ve Sistem Sesi Kaydı bölümünde EkranKamera'yı aç, sonra uygulamayı yeniden başlat.

macOS zaman zaman "sistemin özel pencere seçicisini atlayıp doğrudan ekranınıza erişmek istiyor" diye ek bir onay isteyebilir; **İzin Ver** demen yeterli.

Uygulama ad-hoc imzalıdır ve imza gereksinimi paket kimliğine (`local.enes.EkranKamera`) bağlıdır, bu yüzden yeniden derlemede izinler korunur. İzinler yine de tanınmazsa eski kaydı sıfırlayıp yeniden izin ver:

```bash
tccutil reset ScreenCapture local.enes.EkranKamera
```

## Nasıl çalışır

- Ekran ve ses **ScreenCaptureKit** ile yakalanır; `SCRecordingOutput` kaydı doğrudan MP4 dosyasına yazar.
- Webcam, ekranın üstünde yüzen kenarlıksız bir pencerede gösterilir ve ekranla birlikte kayda girer. Uygulamanın kendi kontrol penceresi kayıttan hariç tutulur.
- macOS Video Efektleri sistem tarafından kamera görüntüsüne uygulandığı için kayıtta da görünür.

## Dosya yapısı

```
Sources/
  App.swift            Arayüz (SwiftUI)
  AppModel.swift       Ayarlar, cihazlar, kayıt akışı
  CameraOverlay.swift  Webcam balonu penceresi ve kamera oturumu
  Recorder.swift       ScreenCaptureKit kaydı ve mikrofon seviye ölçer
  Models.swift         Şekil, konum, çözünürlük, kodek seçenekleri
Info.plist             Paket bilgileri ve izin açıklamaları
entitlements.plist     Kamera ve mikrofon yetkileri
build.sh               Derleme betiği
```

## Bilinen sınırlamalar

- Mikrofon ve bilgisayar sesi birlikte açıkken bazı oynatıcılar bunları iki ayrı ses izi olarak gösterebilir.
- H.264 seçildiğinde genişlik 4096 pikselle sınırlanır (donanım kodlayıcı sınırı); daha büyük ekranlarda görüntü orantılı küçültülür.
