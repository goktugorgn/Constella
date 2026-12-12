<p align="center">
  <img src="./constella.svg" alt="Constella uygulama ikonu" width="152" height="152">
</p>

<h1 align="center">Constella</h1>

<p align="center">
  NFS ve SMB paylaşımlarını macOS menü çubuğundan bağlama, ayırma ve Finder’da açma.
</p>

<p align="center">
  <img src="./docs/badges/platform.svg" alt="Platform: macOS 14+">
  <img src="./docs/badges/dil.svg" alt="Dil: Swift 6">
  <img src="./docs/badges/protokol.svg" alt="Protokol: NFS ve SMB">
  <img src="./docs/badges/gelistirici.svg" alt="Geliştirici: Göktuğ Örgün">
  <a href="./LICENSE"><img src="./docs/badges/lisans.svg" alt="Lisans: MIT"></a>
  <a href="https://github.com/goktugorgn/Constella/actions/workflows/ci.yml"><img src="https://github.com/goktugorgn/Constella/actions/workflows/ci.yml/badge.svg?branch=main&amp;event=push" alt="macOS CI durumu"></a>
</p>

## İndir

[Constella 1.1’i indir · Apple Silicon ve Intel](https://github.com/goktugorgn/Constella/releases/download/v1.1/Constella.app.zip) · [Sürüm notları](https://github.com/goktugorgn/Constella/releases/tag/v1.1)

Constella 1.1, macOS 14 ve üzerinde NFS ve SMB paylaşımlarını destekler. ZIP’i açıp `Constella.app` paketini **Uygulamalar** klasörüne taşıyabilirsiniz. Paket ad hoc imzalıdır ve macOS ilk açılışı engelleyebilir.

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

1. Constella menüsünden **Settings…** penceresini açıp **+** düğmesine basın. **Protocol** alanında **NFS** veya **SMB** seçin. **Server** alanına sunucu adını veya IP adresini yazın. NFS için **Export path** alanına mutlak yolu (`/volume1/media`) girin. SMB için paylaşım adını yazın veya **Browse & Mount…** ile seçin.
2. **Test Connection** ile formdaki ayarları kaydetmeden sınayın. Geçici bağlantı salt okunurdur. Sonuç penceresi denenen sunucuyu, başarılı bağlantıda macOS’un raporladığı protokol sürümünü ve varsa taşıma bilgisini, hata durumunda ise hata mesajını gösterir.
3. **Save Share** ile kaydedin. Menü çubuğundaki paylaşım menüsünde **Connect and Open in Finder** ile bağlantıyı açın.

Bağlı bir paylaşıma **Open in Finder** ile dönebilir, **Disconnect** ile bağlantıyı kesebilirsiniz. **Connection Details**, kullanılan sunucuyu, yerel bağlama yolunu, macOS’un raporladığı sürümü ve son bağlantı denemesini gösterir.

Ayarlar ve menü çubuğu paylaşımları **NFS** ve **SMB** başlıkları altında toplar. Bağlı birimlerde macOS raporluyorsa etkin sürüm de paylaşımın yanında görünür.

### SMB oturumu

Paylaşım adını bilmiyorsanız **Server** alanını doldurup **Browse & Mount…** düğmesine basın. macOS gerekirse oturum açmanızı ister, ardından yerel birim seçiciyi gösterir. Seçilen birimler hemen bağlanır. Constella seçtiğiniz paylaşımı forma aktarır. Ayarı saklamak için **Save Share** kullanın.

**Preferred account** boş bırakıldığında hesabı macOS seçer. Birden fazla hesabınız varsa kullanmak istediğiniz kullanıcı adını buraya yazabilirsiniz. macOS, uygun bir kayıtlı oturumu veya Anahtar Zinciri’ndeki bilgileri yeniden kullanabilir. Giriş gerektiğinde sunucu hesabını ve parolayı macOS’un penceresine girin. Sistem penceresinde sunulursa parolayı Anahtar Zinciri’ne kaydetme seçeneğini kullanabilirsiniz.

macOS giriş penceresini açmak için yeni paylaşımda **Sign In…**, kayıtlı paylaşımda **Sign In Again…** düğmesini kullanın. Bu işlem ana sunucuda geçici ve salt okunur bir bağlantı dener. Mevcut Finder birimleri korunur. Otomatik bağlantı pencere açmadan çalışır.

### Bağlantı seçenekleri

- **NFS version** alanında **Automatic** seçildiğinde macOS, NFS 4.1’den 3’e kadar desteklenen sürümleri dener. Sürüm elle de seçilebilir. **Read-only** paylaşımı salt okunur bağlar.
- **Local file locking**, NFS 3’te dosya kilitlerini bu Mac ile sınırlar. İstemciler arası ortak kilitler için sunucu kilitlemesi kullanılır.
- **Normalize file names (NFC)**, macOS’un NFS sunucusuna gönderdiği dosya ve klasör adlarını NFC biçimine dönüştürür. Varsayılan olarak kapalıdır. Bağlı bir paylaşımda ayarı değiştirmek için önce **Disconnect** ile ayırın, **Save Share** ile kaydedin ve yeniden bağlanın.
- **Backup server**, birincil adres erişilemediğinde ve paylaşım bağlı olmadığında denenir.
- **Connect automatically**, uygulama açıldığında, ağ değiştiğinde ve Mac uykudan uyandığında bağlantıyı kontrol eder. Constella’dan veya Finder’dan elle ayırma, paylaşım yeniden elle bağlanana kadar otomatik bağlantıyı durdurur.

### Bağlantı sorunları

- **Erişim reddedildiğinde** NFS paylaşım yolunu ve sunucunun Mac’in kullandığı istemci IP’sine izin verdiğini kontrol edin. SMB’de paylaşım adını, kullanıcıyı ve izinlerini kontrol edip elle bağlanmayı deneyin. İlk bağlantıda macOS yerel ağ izni isteyebilir.
- **Finder kenar çubuğunda paylaşım görünmüyorsa** Finder ayarlarından **Bağlı sunucular** seçeneğini açın.
- **Birim meşgulse** açık dosyaları ve Finder pencerelerini kapatıp **Disconnect** komutunu tekrar deneyin. **Force Disconnect…** bekleyen yazma işlemlerinin kaybına yol açabilir.

Geçici ağ kesintisinde mevcut bağlantı açık kalır. Finder’daki dosya işlemleri sunucu yeniden yanıt verene kadar bekleyebilir.

## Bildirimler

`Constella.app` paketini **Uygulamalar** klasöründen açın ve **Settings… → Enable Connection Notifications** ile izin verin. Bağlantı, kesinti, toparlanma ve hata bildirimleri macOS Bildirim Merkezi’nde görünür. Bildirim tercihleri **Sistem Ayarları → Bildirimler → Constella** altında yer alır.

## Testler

```sh
./Scripts/test.sh --jobs 2
./Scripts/test.sh --jobs 2 --sanitize=thread
```

Otomatik testler eski NFS kayıtlarının açılmasını, SMB paylaşım seçimini, sessiz otomatik bağlanmayı ve yedek sunucu kurallarını denetler. İzinli bir test paylaşımınız varsa aşağıdaki canlı testleri de çalıştırabilirsiniz.

GitHub Actions, macOS 15’te Apple Silicon ve Intel için test, derleme, paket ve açılış kontrolleri yapar. `main` ve manuel koşularda Thread Sanitizer çalışır. macOS 26 Apple Silicon denetimi **Run workflow** üzerinden seçilebilir. Raporlar ve deneme paketleri **Artifacts** bölümündedir. [macOS CI](https://github.com/goktugorgn/Constella/actions/workflows/ci.yml)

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

<details>
<summary>Canlı SMB testi</summary>

Henüz bağlı olmayan, test için ayrılmış bir SMB paylaşımı kullanın. Test geçici bir salt okunur bağlantı açar, sürümü okur ve birimi ayırır. Kimlik doğrulama gerekiyorsa macOS giriş penceresi açabilir.

```sh
CONSTELLA_TEST_SMB_HOST=nas.example.net \
CONSTELLA_TEST_SMB_SHARE=TestShare \
./Scripts/test.sh --jobs 2 --filter testsReadOnlySMBShareAndCleansUp
```

Hesap tercihi için `CONSTELLA_TEST_SMB_USER` tanımlanabilir. Kayıtlı hesap kullanılsa bile macOS giriş penceresini istemek için `CONSTELLA_TEST_SMB_FORCE_SIGN_IN=1` ekleyin.

</details>

## Lisans

Constella, [MIT Lisansı](./LICENSE) ile yayımlanır.
