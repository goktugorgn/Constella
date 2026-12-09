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

## Kurulum

macOS 14 veya üzeri, Swift 6 ve macOS SDK’sı gerekir.

```sh
git clone https://github.com/goktugorgn/Constella.git
cd Constella
./Scripts/bundle.sh --jobs 2
open dist/Constella.app
```

İlk bağlantıda macOS yerel ağ izni isteyebilir. **Launch at login**, Constella’yı oturum açıldığında başlatır.

## Kullanım

Paylaşım eklemek için **Settings… → +** menüsünü açın. **Server** alanına sunucu adı veya IP adresini, **Export path** alanına sunucudaki mutlak paylaşım yolunu girin (ör. `/volume1/media`). Kaydettikten sonra **Connect and Open in Finder** ile paylaşımı bağlayıp açın. Finder kenar çubuğunda görünmesi için **Bağlı sunucular** seçeneği açık olmalıdır.

**Test Connection**, formdaki ayarları kaydetmeden geçici ve salt okunur bir bağlantıyla sınar. Sonuçta denenen sunucu, macOS’un bildirdiği NFS sürümü ve varsa TCP/UDP bilgisi görünür. **Connection Details**, bağlı birimin yerel yolunu ve son bağlantı denemesini gösterir.

### Bağlantı seçenekleri

- **Automatic** seçildiğinde macOS, NFS 4.1’den 3’e kadar desteklenen sürümleri dener. Sürüm elle de seçilebilir. **Read-only** paylaşımı salt okunur bağlar.
- **Local file locking**, NFS 3’te dosya kilitlerini bu Mac ile sınırlar. İstemciler arası ortak kilitler için sunucu kilitlemesi kullanılır.
- **Backup server**, birincil adres erişilemediğinde ve paylaşım bağlı olmadığında denenir.
- Elle ayırma, paylaşım yeniden elle bağlanana kadar otomatik bağlantıyı durdurur.

Kesinti sırasında mevcut bağlantı açık kalır. Birim meşgulse açık dosyaları ve Finder pencerelerini kapatıp **Disconnect** komutunu tekrar deneyin. **Force Disconnect…** bekleyen yazma işlemlerinin kaybına yol açabilir.

## Bildirimler

`Constella.app` paketini **Uygulamalar** klasöründen açın ve **Settings… → Enable Connection Notifications** ile bildirim izni verin. Bağlantılar, kesintiler, toparlanma ve bağlantı hataları macOS Bildirim Merkezi’nde görünür.

## Geliştirme

```sh
./Scripts/test.sh --jobs 2
./Scripts/bundle.sh --jobs 2
./Scripts/verify-bundle.sh
```

CI, macOS 15’te Apple Silicon ve Intel için test, derleme, açılış ve paket denetimlerini çalıştırır. Test raporları ve ad hoc imzalı deneme paketleri koşu sayfasında yer alır. [GitHub Actions](https://github.com/goktugorgn/Constella/actions/workflows/ci.yml)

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
