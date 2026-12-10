<p align="center">
  <img src="./constella.svg" alt="Constella uygulama ikonu" width="152" height="152">
</p>

<h1 align="center">Constella</h1>

<p align="center">
  NFS paylaşımlarını macOS menü çubuğundan bağlama, ayırma ve Finder’da açma.
</p>

<p align="center">
  <img src="./docs/badges/platform.svg" alt="Platform: macOS 14+">
  <img src="./docs/badges/dil.svg" alt="Dil: Swift 6">
  <img src="./docs/badges/protokol.svg" alt="Protokol: NFS 3, 4.0 ve 4.1">
  <img src="./docs/badges/gelistirici.svg" alt="Geliştirici: Göktuğ Örgün">
  <a href="./LICENSE"><img src="./docs/badges/lisans.svg" alt="Lisans: MIT"></a>
  <a href="https://github.com/goktugorgn/Constella/actions/workflows/ci.yml"><img src="https://github.com/goktugorgn/Constella/actions/workflows/ci.yml/badge.svg?branch=main&amp;event=push" alt="macOS CI durumu"></a>
</p>

## Kaynak koddan derleme

Constella’nın minimum çalışma sürümü macOS 14’tür. Derleme için Swift 6 ve macOS SDK’sı gerekir. Xcode veya Command Line Tools kullanılabilir. Etkin araç zincirini `swift --version` ve `xcode-select -p` ile kontrol edebilirsiniz.

```sh
git clone https://github.com/goktugorgn/Constella.git
cd Constella
./Scripts/bundle.sh --jobs 2
./Scripts/verify-bundle.sh
open dist/Constella.app
```

`bundle.sh`, SwiftPM ile Release derlemesi alır, simgeyi üretir ve `dist/Constella.app` paketini ad hoc imzalar. `verify-bundle.sh` paket imzasını, ikili dosyanın mimarisini, minimum macOS hedefini ve uygulama simgesini denetler.

Günlük kullanım için `Constella.app` paketini **Uygulamalar** klasörüne taşıyabilirsiniz. **Launch at login** seçeneği Constella’yı oturum açıldığında başlatır.

## Kullanım

1. Constella menüsünden **Settings…** penceresini açıp **+** düğmesine basın. **Server** alanına sunucu adını veya IP adresini, **Export path** alanına sunucudaki mutlak NFS yolunu girin (ör. `/volume1/media`).
2. **Test Connection** ile formdaki ayarları kaydetmeden sınayın. Geçici bağlantı salt okunurdur. Sonuç penceresi denenen sunucuyu, başarılı bağlantıda NFS sürümünü ve varsa TCP/UDP bilgisini, hata durumunda ise hata mesajını gösterir.
3. **Save Share** ile kaydedin. Menü çubuğundaki paylaşım menüsünde **Connect and Open in Finder** ile bağlantıyı açın.

Bağlı bir paylaşıma **Open in Finder** ile dönebilir, **Disconnect** ile bağlantıyı kesebilirsiniz. **Connection Details**, kullanılan sunucuyu, yerel bağlama yolunu, NFS sürümünü ve son bağlantı denemesini gösterir.

### Bağlantı seçenekleri

- **Automatic** seçildiğinde macOS, NFS 4.1’den 3’e kadar desteklenen sürümleri dener. Sürüm elle de seçilebilir. **Read-only** paylaşımı salt okunur bağlar.
- **Local file locking**, NFS 3’te dosya kilitlerini bu Mac ile sınırlar. İstemciler arası ortak kilitler için sunucu kilitlemesi kullanılır.
- **Normalize file names (NFC)**, macOS’un NFS sunucusuna gönderdiği dosya ve klasör adlarını NFC biçimine dönüştürür. Varsayılan olarak kapalıdır. Bağlı bir paylaşımda ayarı değiştirmek için önce **Disconnect** ile ayırın, **Save Share** ile kaydedin ve yeniden bağlanın.
- **Backup server**, birincil adres erişilemediğinde ve paylaşım bağlı olmadığında denenir.
- **Connect automatically**, uygulama açıldığında, ağ değiştiğinde ve Mac uykudan uyandığında bağlantıyı kontrol eder. Constella’dan veya Finder’dan elle ayırma, paylaşım yeniden elle bağlanana kadar otomatik bağlantıyı durdurur.

### Bağlantı sorunları

- **Erişim reddedildiğinde** NFS paylaşım yolunu ve sunucunun Mac’in kullandığı istemci IP’sine izin verdiğini kontrol edin. İlk bağlantıda macOS yerel ağ izni isteyebilir.
- **Finder kenar çubuğunda paylaşım görünmüyorsa** Finder ayarlarından **Bağlı sunucular** seçeneğini açın.
- **Birim meşgulse** açık dosyaları ve Finder pencerelerini kapatıp **Disconnect** komutunu tekrar deneyin. **Force Disconnect…** bekleyen yazma işlemlerinin kaybına yol açabilir.

Geçici ağ kesintisinde mevcut bağlantı açık kalır. Finder’daki dosya işlemleri sunucu yeniden yanıt verene kadar bekleyebilir.

## Bildirimler

`Constella.app` paketini **Uygulamalar** klasöründen açın ve **Settings… → Enable Connection Notifications** ile izin verin. Bağlantı, kesinti, toparlanma ve hata bildirimleri macOS Bildirim Merkezi’nde görünür. Bildirim tercihleri **Sistem Ayarları → Bildirimler → Constella** altında yer alır.

## Geliştirme

```sh
./Scripts/test.sh --jobs 2
```

Yerel geliştirme ve doğrulama ortamı macOS 27.2.1’dir. GitHub Actions varsayılan olarak macOS 15’te Apple Silicon ve Intel için test, derleme, açılış ve paket denetimlerini çalıştırır. macOS 26 Apple Silicon kontrolü **Run workflow** üzerinden seçilebilir. `main` ve manuel koşularda Thread Sanitizer da çalışır. Test raporları ve ad hoc imzalı deneme paketleri **Artifacts** bölümünde bulunur. [macOS CI](https://github.com/goktugorgn/Constella/actions/workflows/ci.yml)

<details>
<summary>Canlı NFS testi</summary>

Kullanımda olmayan bir test paylaşımı gerekir. Test paylaşımı salt okunur bağlar ve işlem sonunda ayırır.

```sh
CONSTELLA_TEST_NFS_HOST=nas.example.net \
CONSTELLA_TEST_NFS_EXPORT=/exports/test \
CONSTELLA_TEST_NFS_VERSION=v41 \
./Scripts/test.sh --jobs 2 --filter mountAndUnmountReadOnlyExport
```

Sürüm belirtilmezse otomatik seçim kullanılır. Geçerli değerler `v41`, `v40` ve `v3`. NFS 3’te yerel kilitleme için `CONSTELLA_TEST_NFS_LOCAL_LOCKS=1` eklenir.

</details>

## Lisans

Constella, [MIT Lisansı](./LICENSE) ile yayımlanır.
