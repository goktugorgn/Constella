<p align="center">
  <img src="./constella.svg" alt="Constella uygulama ikonu" width="152" height="152">
</p>

<h1 align="center">Constella</h1>

<p align="center">
  NFS paylaşımlarını macOS menü çubuğundan bağla ve Finder’da aç.
</p>

<p align="center">
  <img src="./docs/badges/platform.svg" alt="Platform: macOS 14+">
  <img src="./docs/badges/dil.svg" alt="Dil: Swift 6">
  <img src="./docs/badges/protokol.svg" alt="Protokol: NFS 3, 4.0 ve 4.1">
  <img src="./docs/badges/gelistirici.svg" alt="Geliştirici: Göktuğ Örgün">
  <a href="./LICENSE"><img src="./docs/badges/lisans.svg" alt="Lisans: MIT"></a>
  <a href="https://github.com/goktugorgn/Constella/actions/workflows/ci.yml"><img src="https://github.com/goktugorgn/Constella/actions/workflows/ci.yml/badge.svg?branch=main&amp;event=push" alt="macOS CI durumu"></a>
</p>

<p align="center">
  <a href="#derle-ve-çalıştır">Derle ve çalıştır</a> &nbsp;·&nbsp;
  <a href="#paylaşım-ekle">Paylaşım ekle</a> &nbsp;·&nbsp;
  <a href="#bağlantı-davranışı">Bağlantı davranışı</a> &nbsp;·&nbsp;
  <a href="#bildirimler">Bildirimler</a> &nbsp;·&nbsp;
  <a href="#geliştirme">Geliştirme</a>
</p>

---

## Menü çubuğundan Finder’a

| İşlem | Constella’da |
| --- | --- |
| Dosyalara eriş | **Connect and Open in Finder** paylaşımı tek adımda bağlayıp Finder’da açar. Bağlı paylaşımları **Open in Finder** ile açabilirsin. |
| Bağlantı bilgilerini gör | **Connection Details** sunucuyu, belirlenebiliyorsa birincil veya yedek adresin kullanıldığını, yerel bağlama yolunu ve macOS’un bildirdiği NFS sürümünü gösterir. Oturumdaki son bağlantı denemesi de burada görünür. |
| Sık kullandığın paylaşımları hazır tut | Her paylaşımda otomatik bağlanmayı açabilir ve aynı paylaşım için bir yedek adres verebilirsin. **Launch at login**, macOS oturumu açıldığında Constella’yı başlatır. |
| Bağlama seçeneklerini belirle | Otomatik protokol seçimini kullanabilir veya **NFS 4.1**, **NFS 4.0** ve **NFS 3** arasından seçim yapabilirsin. **Read-only**, paylaşımı salt okunur bağlar. |

## Derle ve çalıştır

macOS 14 veya üzeri ve macOS SDK’sını içeren Swift 6 araç seti gerekir. Constella, SwiftPM ile derlenir ve üçüncü taraf bağımlılığı içermez.

Kaynak kodu GitHub’dan klonla ve uygulamayı derle.

```sh
git clone https://github.com/goktugorgn/Constella.git
cd Constella
./Scripts/bundle.sh --jobs 2
open dist/Constella.app
```

Betik, depodaki ikondan uygulama simgesini oluşturur ve `dist/Constella.app` paketini derleyip ad hoc imzalar. **Launch at login** seçeneğini kullanmak için bu paketi aç. Constella bir sunucuya ilk kez erişirken macOS yerel ağ izni isteyebilir.

## Paylaşım ekle

1. Constella menüsünden **Settings…** seçeneğini aç ve **+** düğmesine bas.
2. Paylaşıma bir ad ver. **Server** alanına sunucu adını veya IP adresini, **Export path** alanına mutlak NFS paylaşım yolunu yaz. Örneğin `nas.example.net` sunucusunda yol Synology için `/volume1/media`, Linux için `/exports/media` olabilir. Gerçek yolu sunucu yapılandırması ve NFS sürümü belirler.
3. **Save Share** düğmesine bas. Ardından paylaşım menüsünden **Connect and Open in Finder** komutunu seç.
4. Paylaşımları Finder’da **Konumlar** altında görmek için Finder’ın kenar çubuğu ayarlarından **Bağlı sunucular** seçeneğini aç.

Ayar alanlarında macOS’un standart kesme, kopyalama, yapıştırma ve tümünü seçme kısayollarını kullanabilirsin.

### Bağlantıyı test et

Paylaşım ayarlarının altındaki **Test Connection** düğmesi, formdaki sunucu, export yolu ve protokol seçimini kaydetmeden dener. Sonuç penceresi başarılı bağlantıyı veya hatayı, denenen adresi, macOS’un bildirdiği NFS sürümünü ve varsa taşıma protokolünü gösterir. Test, geçici ve salt okunur bir birim kullanır. Finder’daki mevcut bağlantı açık kalır.

## Bağlantı davranışı

- **Otomatik bağlantı.** Constella açılışta, ağ değiştiğinde ve Mac uykudan uyandığında bağlantıları kontrol eder. Paylaşımı Finder’dan çıkarırsan veya Constella’dan ayırırsan otomatik bağlantı, paylaşımı elle yeniden bağlayana kadar durur.
- **Yedek adres.** Aynı paylaşımı sunan ikinci bir adres girebilirsin. Constella, birincil adrese erişemediğinde ve paylaşım bağlı olmadığında yedek adresi dener.
- **Protokol ve kilitleme.** **Automatic**, macOS’tan NFS 4.1’den NFS 3’e kadar olan sürümleri denemesini ister. Örneğin VPN üzerinden sunucu kilit istekleri zaman aşımına uğrarsa **NFS 3** seçip **Local file locking** seçeneğini kullanabilirsin. Yerel kilitler yalnızca bu Mac’te geçerlidir. Birden fazla istemci aynı dosyalarda ortak kilitlere ihtiyaç duyuyorsa sunucu kilitlemesini kullan.
- **Kesinti ve meşgul birimler.** Constella kesinti sırasında mevcut bağlantıları açık tutar. Sunucuya erişimi ve macOS’un bildirdiği NFS durumunu kontrol eder. Finder’daki veya başka uygulamalardaki dosya işlemleri bağlantının toparlanmasını bekleyebilir. Birim meşgulse Finder pencerelerini ve açık dosyaları kapatıp **Disconnect** komutunu yeniden dene. Meşgul veya yanıtsız birimde **Force Disconnect…** kullanılabilir. Zorla ayırmada bekleyen yazma işlemleri kaybolabilir.

<details>
<summary>Paylaşım yolu ve erişim hatalarını kontrol et</summary>

Paylaşımı daha önce `mount_nfs` ile bağladıysan `host:/path` ifadesindeki sunucuyu ve yolu kullan. Constella’da aynı NFS sürümünü seç. `/Volumes/Media` gibi bir yol, Mac’teki yerel bağlama konumudur.

Sunucu erişimi reddederse, Mac’inin NAS’a ulaşmak için kullandığı istemci IP’sine paylaşım kuralında izin verildiğini kontrol et.

</details>

## Bildirimler

Derlediğin `Constella.app` paketini **Uygulamalar** klasörüne taşı ve oradan aç. Constella’nın **Settings…** penceresinde **Enable Connection Notifications** düğmesine bas ve macOS bildirim iznini ver. Constella başarılı bağlamaları, beklenmeyen bağlantı kayıplarını, toparlanmayı ve bağlama hatalarını Bildirim Merkezi’ne gönderir.

Elle ayırma sessizdir. Tekrarlayan otomatik denemelerde ilk hata bildirilir. Bildirimlerin görünümünü **Sistem Ayarları → Bildirimler → Constella** bölümünden yönetebilirsin.

## Geliştirme

```sh
./Scripts/test.sh --jobs 2
./Scripts/bundle.sh --jobs 2
./Scripts/verify-bundle.sh
```

### GitHub Actions

`main` dalına gönderim, pull request ve **Run workflow** ile başlatılan koşular macOS 15’te Apple Silicon ve Intel üzerinde testleri ve üretim derlemesini çalıştırır. **Run workflow** ekranında macOS 26 Apple Silicon kontrolünü ayrıca seçebilirsin. Her ortamda paket imzası, Info.plist, ikili dosyanın mimarisi ve minimum macOS hedefi, on ikon varyantı ve uygulamanın başlatılması kontrol edilir. `main` ve elle başlatılan koşular ayrıca Thread Sanitizer ile veri yarışlarını arar.

Koşunun **Summary** sayfasında işlerin sonucu ve Apple Silicon kaynak kapsamı görünür. **Artifacts** bölümünden test raporlarını, derleme günlüklerini ve `main` veya elle başlatılan koşulardan ad hoc imzalı deneme paketini indirebilirsin. Dosyalar yedi gün saklanır. [macOS CI koşuları](https://github.com/goktugorgn/Constella/actions/workflows/ci.yml)

Otomatik NFS bütünleşme testi yalnızca yerel Mac üzerindeki başarısız bağlantının temizlenmesini denetler. Gerçek bir NAS’a bağlanma testi aşağıdaki ortam değişkenleriyle etkinleşir. En eski derleme hedefi macOS 14. Otomatik açılış kontrolü macOS 15 üzerinde çalışır.

<details>
<summary>Canlı NFS testi çalıştır</summary>

Hâlihazırda bağlı olmayan, test için ayrılmış bir NFS paylaşımı kullan. Test, paylaşımı salt okunur bağlar ve oluşturduğu birimi ayırır.

```sh
CONSTELLA_TEST_NFS_HOST=nas.example.net \
CONSTELLA_TEST_NFS_EXPORT=/exports/test \
CONSTELLA_TEST_NFS_VERSION=v41 \
./Scripts/test.sh --jobs 2 --filter mountAndUnmountReadOnlyExport
```

Otomatik seçimi denemek için sürüm değişkenini kaldır. Belirli bir sürüm için `v41`, `v40` veya `v3` kullan. Yerel kilitlemeyi sınamak için `v3` ile birlikte `CONSTELLA_TEST_NFS_LOCAL_LOCKS=1` ayarla.

</details>

## Lisans

Constella, [MIT Lisansı](./LICENSE) ile yayımlanır.
