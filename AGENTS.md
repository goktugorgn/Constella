# Constella geliştirme talimatları

Constella, genel NFS ve SMB paylaşımlarını macOS menü çubuğundan bağlar, Finder’da açar ve ayırır. SwiftUI ayar penceresini, AppKit menü ve Finder etkileşimini, NetFS bağlamayı yönetir. Proje SwiftPM kullanır ve derleme hedefi macOS 14 ve üstüdür.

## Oturuma başlarken

1. Depo kökünde `git status --short --branch` çalıştır. Güncel dalı ve kullanıcıya ait değişiklikleri tespit et. Görevle ilişkili dosyalardaki diff’i oku ve mevcut değişiklikleri koru.
2. Her checkout’ta [README.md](README.md) ve bu dosyadan çalışma komutlarını ve ürün beklentisini al. `proje/` yerelde varsa `proje/Dashboard.md`, `proje/Devralma.md`, sonra göreve göre ilgili notları oku. Başka bir klonda bu klasör yoksa README, kaynak kod, testler ve Git geçmişi üzerinden ilerle.
3. Başlamadan önce hangi davranışın değişeceğini ve başarılı sayılmak için neyin gözlemlenmesi gerektiğini belirle. Bir araştırma önerisini, uygulanan bir kararı ve gerçek ortamda doğrulanan sonucu ayrı değerlendir.
4. Belgeyi kodla, testle ve güncel kullanıcı talimatlarıyla karşılaştır. Eski komutları veya ortam bilgilerini yeniden denemeden geçerli varsayma.

Bu dosyayı otomatik okumayan bir ajan için başlangıç talimatı: «Depo kökündeki `AGENTS.md` dosyasını oku. Varsa `proje/Devralma.md` üzerinden kaldığımız yeri bul, çalışma dizinini doğrula ve son kullanıcı isteği kapsamında devam et.»

## Kod haritası

| Alan | Kaynak |
| --- | --- |
| Menü çubuğu, Finder olayları, ağ ve uyanma tetikleyicileri | `Sources/ConstellaApp/AppDelegate.swift` |
| Paylaşım ayarları, kaydetme geri bildirimi ve oturum açılışı seçeneği | `Sources/ConstellaApp/SettingsView.swift` |
| Paylaşım doğrulama, protokol, NFS sürümü, kilitleme tercihleri ve URL | `Sources/ConstellaCore/Share.swift` |
| Bağlama, ayırma, otomatik yeniden deneme, yedek adres ve kalıcı elle ayırma | `Sources/ConstellaCore/ShareController.swift`, `ShareStore.swift` |
| Darwin bağlama tablosu, NetFS erişimi, TCP yoklaması ve protokol bilgisi | `Sources/ConstellaCore/MountSystem.swift`, `NFSMountHealth.swift`, `SMBMountInfo.swift`, `Sources/ConstellaSystem/NetFSMount.c` |
| Sürüm ve uygulama paketi | `Scripts/Info.plist`, `Scripts/bundle.sh`, `constella.svg` |
| Testler ve CI | `Tests/ConstellaTests/`, `Scripts/test.sh`, `.github/workflows/ci.yml` |

## Geliştirme sırasında

- Davranışı normal kullanıcı giriş noktasında doğrula. Bağlantı kararlarını `ShareController` içinde, sistem çağrılarını `MountSystem` uygulamasında tut. Yeni katman eklemeden önce mevcut kodu ve test doubles’ı kullan.
- Ayar değişikliklerinde önceki `Shares.json` dosyalarının açılmaya devam ettiğini kontrol et. Başarısız kayıt, kullanıcının son kaydedilmiş ayarını değiştirmemeli. Ekrandaki başarılı kayıt bildirimi yazma sonucu alındıktan sonra görünmeli.
- Bağlama tablosu ile ağ sağlığını ayrı değerlendir. NFS için TCP 2049 ve SMB için TCP 445 erişimi, dosya veya Finder metadatası erişimini kanıtlamaz. Arayüz iş parçacığında uzak dosya sistemini tarama. NetFS geri çağrılarının çalıştığı kuyruğu ve Swift actor sınırını koru.
- Her paylaşım için aynı anda tek bağlantı işlemi yürüt. Geç gelen sonuçların bir sonraki işlemin durumunu bozmamasına dikkat et. Yedek adres, doğrulanmış erişim hatasında ve paylaşım bağlı değilken denenir. Yetki ve export yolu hatalarını yedeğe geçerek örtme.
- Normal ayırma standart işlem olarak kalır. Kullanıcı bilerek ayırdığında otomatik bağlama, elle yapılan başarılı bağlamaya kadar durur. Beklenmedik kesintide mevcut birim korunur. Zorla ayırma, uyarı ve açık kullanıcı onayıyla belirli birim üzerinde uygulanır. Çağrıdan önce kaynak ve yerel bağlama yolunu yeniden denetle.
- Otomatik protokol seçimi macOS’un 4.1–3 aralığını denemesini ister. Yerel dosya kilitlemesi yalnızca açıkça seçilen NFS 3 paylaşımına uygulanır. Sunucu kilitlemesi varsayılandır. Yerel kilitlerin bu Mac’le sınırlı olduğunu ayarlarda ve kullanım belgelerinde belirt.
- Canlı testte kullanıcıya ait bağlı birimi ve başka uygulamaların açık dosyalarını koru. İzinli bir deneme export’u kullan, geçici bağlantıyı salt okunur kur ve oluşturduğun bağlamayı doğrulayarak temizle. Ağ rotasını veya NAS izinlerini değiştiren bir adımı ancak görev yetkisi kapsıyorsa uygula.

## Doğrulama ve değişiklik kaydı

- Önce etkilenmiş testleri, ardından uygun olduğunda depo kökünden `./Scripts/test.sh --jobs 2` komutunu çalıştır. Derleme için `./Scripts/bundle.sh --jobs 2`, imza doğrulaması için `codesign --verify --strict dist/Constella.app` kullan.
- UI değişikliklerinde ilgili kontrolü çalıştırarak geri bildirimi, hata yolunu ve Finder etkileşimini gözle. Bu gözlem yapılamazsa kayıtta bunu belirt. Canlı NFS ve SMB testleri isteğe bağlıdır ve [README.md](README.md) içindeki ortam değişkenlerini kullanır.
- Bağlantı değişikliklerinde koşula göre Finder’dan elle çıkarma, ağ kesintisi ve geri dönüş, yedek adres, çakışan işlemler ve otomatik bağlama testlerini değerlendir. Sahte sistem adaptörünün sonucunu canlı ağ, NAS veya Finder sonucu olarak yazma.
- Karşılaştırma yaparken macOS sürümünü ve build numarasını, ağ türünü, sunucu türünü, NFS sürümünü, etkin mount seçeneklerini ve gözlenen sonucu kaydet. Başarısız veya atlanan test için neden ve yeniden deneme koşulu bırak.
- Kullanıcının kullandığı komutlar, ayarlar veya gereksinimler değiştiğinde README’yi aynı değişiklikte güncelle. Paket sürümünün kaynağı `Scripts/Info.plist` dosyasındaki `CFBundleShortVersionString` alanıdır.

## Obsidian ve proje hafızası

`proje/` yerel Obsidian çalışma alanıdır. Varsa her anlamlı çalışma oturumunun sonunda değişen bilgiyi ilgili notlara işle. Git klonunda bu klasör yoksa kaynak kod ve Git içindeki dokümantasyonla devam et.

| Durum | Güncellenecek not |
| --- | --- |
| Güncel aşama, sürüm ve öncelik | `proje/Dashboard.md` |
| Tamamlanan iş, bekleyen adım, son commit ve gerekli komutlar | `proje/Devralma.md` |
| Kullanıcı kararı, uygulanmış yaklaşım ve kararın gerekçesi | `proje/Kapsam.md` veya `proje/Kararlar.md` |
| Yeni senaryo, kabul ölçütü veya canlı test planı | `proje/Test Planı.md` |
| Komut, sonuç, engel ve yeniden deneme koşulu | `proje/Audit.md` |
| Sürümün kapsamı ve kalan yayın işleri | `proje/Sürüm 1.0.md` veya ilgili sonraki sürüm notu |

Güncel durumu Devralma’ya, doğrulama geçmişini Audit’e yaz. Bir bilgi başka bir notta ayrıntılıysa bağlantı ver. Yerel NAS IP’si, export adı, kimlik bilgileri ve ham teşhis çıktıları için yer tutucular kullan. Git için `git diff --cached --name-only` ile kapsamı gözden geçir. `proje/`, `.obsidian/`, `.build/` ve `dist/` yerel çalışma alanında kalır.
