# AdaptiveDPI

[![License](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-Windows%2010%2F11-lightgrey.svg)](#gereksinimler)
[![Durum](https://img.shields.io/badge/Durum-deneysel-orange.svg)](#durum-ve-yol-haritası)

**Türkçe** | [English](README.en.md)

**Bulunduğunuz ağı ölçerek kendini ona göre ayarlayan, resmi olmayan bir [GoodbyeDPI](https://github.com/ValdikSS/GoodbyeDPI) fork'u.**

AdaptiveDPI, [GoodbyeDPI-Turkey](https://github.com/cagritaskn/GoodbyeDPI-Turkey)'in üzerine kurulu bir katmandır. Hangi betiğin, hangi modun, hangi DNS'in işe yarayacağını tahmin etmenizi istemez: bunları bulunduğunuz ağda **ölçer**, engelleri açan ve hiçbir şeyi bozmayan ayarı seçer, bir sonraki sefere hatırlar.

Android telefonlar için: **[AdaptiveDPI Android](https://github.com/Absencee12/AdaptiveDPI-Android)**

Özellikle yurt, kampüs, kafe ve iş yeri gibi **toplu ağlar** düşünülerek tasarlanmıştır.

---

## Neden?

GoodbyeDPI güçlü bir araçtır ama doğru ayar ağdan ağa değişir. Yanlış ayar yalnızca "çalışmamak"la kalmaz, başka şeyleri de bozabilir. Gerçek bir ağda yaptığımız ölçümlerde:

- **DNS sunucusu sessizce bozabiliyor.** Yaygın kullanılan bir DNS, bir oyunun görsel sunucusunu yarım çözüyordu: site açılıyor, görseller gelmiyordu.
- **Bir mod bir şeyi açarken başka bir şeyi bozabiliyor.** Sık önerilen `-9` modu bir servisi kısmen açtı, engelli bile olmayan Discord'u ise tamamen bozdu.
- **Doğru ayar sunucunun uzaklığına bağlı.** `--set-ttl 5` uzaktaki sunucularda çalıştı, ağın içindeki 5 adım (hop) uzaklıktaki bir CDN sunucusunda ise bağlantıyı bozdu. O ağda yalnızca `--set-ttl 3` her yerde çalıştı.
- **Aynı adres farklı zamanlarda farklı sunuculara gidiyor.** CDN'ler aynı ada, sorulan DNS sunucusuna ve zamana göre farklı IP'ler veriyor.

Bunları deneme yanılmayla bulmak mümkün değil. AdaptiveDPI bunu sizin yerinize ölçerek yapar.

## Nasıl çalışır?

`oto_baslat.cmd` çalıştırıldığında:

1. **Ön kontrol:** İnternet var mı, yoksa ağın giriş sayfası (captive portal) mı açık? Çakışan bir GoodbyeDPI hizmeti kurulu mu?
2. **Ağı tanıma:** Ağ adı ve ağ geçidinin MAC adresinden bir parmak izi çıkarılır. Bu ağ daha önce görüldüyse kayıtlı ayar önce denenir (birkaç saniye).
3. **DNS seçimi:** Aday sunuculara (OpenDNS, Yandex; standart dışı portlarda) [`hedefler.txt`](windows/hedefler.txt)'deki tüm adresler sorulur. Yolda yakalanan portlar elenir; sahte, eksik veya özel IP dönen cevaplar reddedilir. Ağ bu sunucuların hepsini engelliyorsa GoodbyeDPI, DNS yönlendirmesi olmadan Windows'un kendi DNS'iyle denenir (günlükte "YEDEK" olarak belirtilir).
4. **Ölçüm:** GoodbyeDPI kapalıyken her adrese, farklı DNS sunucularından gelen en fazla 4 IP üzerinden aynı anda TLS bağlantısı kurulur. Hangi adreslerin gerçekten engelli olduğu böyle bulunur.
5. **Modları puanlama:** Modlar riske göre sırayla denenir (önce TTL'siz, sonra otomatik TTL, en son küçükten büyüğe sabit TTL). Engelli bir adresi açmak puan kazandırır; önceden açık bir adresi bozmak ağır ceza getirir. Hiçbir şeyi bozmadan her şeyi açan ilk mod seçilir.
6. **Kayıt:** Seçilen ayar bu ağ için saklanır; açılan ve hâlâ engelli kalan adresler gösterilir.

### Güvenli varsayılanlar

- **Önce tüm siteler, sorun olursa yalnızca liste:** Varsayılan olarak engelli tüm siteler açılır. Bir ağda bu ayar normal siteleri bozuyorsa (ölçümde `[Kontrol]` siteleri ya da zaten açık olan adresler bozulursa) o ağda atlatma yalnızca `hedefler.txt`'deki alan adlarına uygulanır (`--blacklist`); okulun giriş sayfası, kurum servisleri ve VPN'ler böylece etkilenmez.
  > Menüdeki **9** ile kapsam "her zaman tüm siteler" ya da "yalnızca liste" olarak sabitlenebilir. Ölçüm yalnızca `hedefler.txt`'deki adreslerle yapılır; listede olmayan bir site bozulursa menüden **9** ile "yalnızca liste"yi seçin.
- **QUIC engelleme (`-q`):** Uygulamalar GoodbyeDPI'ın işleyebildiği TCP'ye düşer.
- **Geri dönüş:** Hiçbir ayar çalışmazsa önceki GoodbyeDPI aynen geri başlatılır.
- **Okunabilir kod:** Her şey PowerShell ve batch ile yazılmıştır; derlenmiş ek bir dosya yoktur.

## Gereksinimler

- Windows 10 veya 11 (Windows PowerShell 5.1 hazır gelir)
- Yönetici yetkisi (`oto_baslat.cmd` bunu kendisi ister)

GoodbyeDPI ve WinDivert dosyaları pakete dahildir; resmi [GoodbyeDPI 0.2.3rc3](https://github.com/ValdikSS/GoodbyeDPI/releases/tag/0.2.3rc3) sürümündekilerle birebir aynıdır (özetler `.sha256.txt` dosyasında).

## Kurulum

1. [Son sürümün sayfasından](https://github.com/Absencee12/AdaptiveDPI/releases/latest) `AdaptiveDPI-<sürüm>.zip` dosyasını indirip bir klasöre çıkarın.
2. `AdaptiveDPI.cmd` dosyasına çift tıklayın (yönetici izni ister). AdaptiveDPI penceresi açılır.
3. **Kur ve başlat** düğmesine basın. AdaptiveDPI `C:\AdaptiveDPI` klasörüne kurulur, bulunduğunuz ağı ölçüp en iyi ayarı seçer (1-2 dakika) ve masaüstüne ile Başlat menüsüne bir kısayol ekler. Sonra indirdiğiniz klasörü silebilirsiniz.

## Uygulama penceresi

Siyah komut ekranı yoktur; kısayol doğrudan pencereyi açar:

- **Büyük durum yazısı:** Açık (yeşil), Kapalı, Ayarlanıyor ya da İnternet bekleniyor; altında bağlı olduğunuz ağ ve bu ağ için kayıtlı ayar olup olmadığı.
- **Tek düğme:** Başlat / Durdur. Açık bıraktığınızda bilgisayar her açılışta kendiliğinden başlar ve ağ değişince kendini yeniden ayarlar; Durdur derseniz siz başlatana kadar kapalı kalır.
- **Bir site açılmıyor:** adresi yazın, engel türünü söyler; atlatılabiliyorsa tek tıkla listeye ekleyip yeniden ayarlar.
- **Yeni sürüm** çıkınca pencerenin üstünde "Güncelle" bandı görünür (indirilir, doğrulanır, kurulur; ayarlarınız korunur).
- **Gelişmiş:** baştan ayarlama, kapsam (hangi siteler), site listesi, ağ raporu, günlük, güncelleme ayarı, eski menü ve kaldırma.
- Uzun işlemler sırasında ne yapıldığı sade cümlelerle gösterilir; teknik çıktı "İşlem ayrıntıları"ndadır.

## Eski menü (yazı tabanlı)

Pencerede **Gelişmiş > Eski menüyü aç** ya da komut satırından `AdaptiveDPI.cmd /konsol` aynı işleri numaralı bir menüden yapar. Yeni sürümler bu menüden de kurulur: menü açılınca yeni sürüm varsa sorar (ya da **11**).

| Seçenek | Ne yapar |
|---|---|
| **1. Başlat** | Bu ağ için kayıtlı ayar varsa onu dener (birkaç saniye), yoksa ölçerek bulur. Pencere modunda çalışır; GoodbyeDPI penceresi kapanınca durur. Kalıcı kurulum varsa hizmeti günceller. |
| **2. Baştan ayarla** | Kayıtlı ayarı yok sayar, tüm modları yeniden dener. Başka bir ağa geçtiğinizde ya da bir şey açılmadığında kullanın. |
| **3. Kalıcı kur** | Dosyaları `C:\AdaptiveDPI` klasörüne kopyalar, bu ağ için ölçülen ayarla Windows hizmeti kurar, bir **bekçi** görevi ve Başlat menüsü kısayolu ekler. Açılışta hizmeti bekçi başlatır (aşağıya bakın). |
| **4. Durdur** | GoodbyeDPI'ı durdurur. Bekçi, siz **1**, **2** veya **3** seçene kadar (yeniden başlatmadan sonra da) onu tekrar başlatmaz. |
| **5. Kaldır** | Hizmeti, bekçiyi, WinDivert sürücü kaydını ve kısayolu kaldırır; isterseniz kurulum klasörünü de siler. Upstream'in kurduğu `GoodbyeDPI` hizmetini de kaldırır. |
| **6. Tanı raporu** | Hiçbir şeyi değiştirmeden ağ raporu üretir: hangi DNS bozuk, hangi port yakalanıyor, hangi adres hangi IP'de neden engelli (SNI / IP / sahte sertifika). Sonuç `tani_rapor.txt`'ye yazılır. |
| **7. Site listesini düzenle** | `hedefler.txt`'yi Not Defteri'nde açar ve kaydettikten sonra biçimini kontrol eder. |
| **8. Günlüğü aç** | `oto_baslat.log`'u Not Defteri'nde açar: hangi modların denendiği, hangi sitelerin açıldığı ya da bozulduğu. |
| **9. Kapsam** | Atlatmanın uygulanacağı siteler: **tüm siteler, sorun olursa yalnızca liste** (varsayılan), her zaman tüm siteler ya da yalnızca `hedefler.txt`. |
| **10. Bir site açılmıyor** | Yazdığınız siteyi dener ve neden açılmadığını söyler: DNS engeli, SNI engeli (GoodbyeDPI aşabilir), IP engeli ya da araya girme (aşamaz). Aşılabilirse siteyi `hedefler.txt`'nin `[Eklenen]` grubuna ekleyip bu siteyi de açan modu arar. |
| **11. Güncelleme** | Yeni sürüm var mı bakar ve isterseniz kurar. Menü açılınca da (günde en fazla bir kez) kontrol edilir; yeni sürüm varsa "Güncellemek ister misiniz?" diye sorulur. Evet derseniz paket GitHub'dan indirilir, SHA256 özetleri kontrol edilir (bozuk ya da eksik indirme kuruluma dokunmadan reddedilir), yalnızca değişen dosyalar kurulur; site listeniz ve ağ ayarlarınız korunur. Hayır denen sürüm bir daha sorulmaz. Açılış kontrolü 11 ile kapatılabilir. |

> **Bekçi (kendi kendine bakım):** Kalıcı kurulumla birlikte SYSTEM hesabıyla çalışan bir zamanlanmış görev kurulur. Windows açılışında, her ağ bağlantısında ve 5 dakikada bir şunları yapar:
> - **Ağ değişince:** Hizmet başka bir ağ için ayarlıysa bu ağ için yeniden ayarlar (kayıtlı ayar varsa birkaç saniyede, yoksa ölçerek).
> - **Giriş sayfası:** GoodbyeDPI açıkken internet yoksa (oturum açılmamış olabilir) onu durdurur; oturum açıp internet gelince yeniden ayarlayıp başlatır. Açılışta hizmet de ancak internet testi geçtikten sonra başlatılır.
> - **Sağlık kontrolü:** Saatte bir, açılmış olması gereken birkaç adresi dener; iki kez üst üste sorun görürse (en fazla 6 saatte bir) yeniden ayarlar.
>
> Ne yaptığı `bekci.log` dosyasına yazılır. Menünün durum ekranı bekçinin durumunu ve bilinen sorunları (Kaspersky, başka bir DPI aracı, antivirüsün sildiği dosyalar) gösterir.
>
> Hizmetin adı bilerek upstream ile aynıdır (`GoodbyeDPI`): ikisi aynı anda kurulamaz ve GoodbyeDPI-Turkey'in [kaldırma rehberi](REVERT.md) AdaptiveDPI için de geçerlidir (bekçi görevini ise menüdeki **5** kaldırır).

`oto_baslat.cmd` ve `tani.cmd` menüsüz kullanım için durur. `oto_baslat.cmd` parametreleri (komut satırından):

| Parametre | Anlamı |
|---|---|
| `-Yeniden` | Kayıtlı ağ profilini yok sayar, tüm modları baştan dener |
| `-TumTrafik` | Bu çalışmada yalnızca tüm siteler kapsamını dener (listeye düşmez) |
| `-YalnizListe` | Bu çalışmada atlatmayı yalnızca `hedefler.txt`'deki sitelere uygular |
| `-PortalAtla` | Giriş sayfası (captive portal) kontrolünü atlar |
| `-DryRun` | Hiçbir şeyi başlatmadan DNS seçimini ve mevcut durumu gösterir |
| `-Hizmet` | Seçilen ayarı Windows hizmeti olarak kurar (boşluksuz bir klasörden; menüdeki **3** bunu `C:\AdaptiveDPI` için yapar) |

Ayrıntılı günlük `oto_baslat.log` dosyasına, ağ profilleri `C:\ProgramData\AdaptiveDPI\profiller\` altına yazılır.

GoodbyeDPI-Turkey'in eski `turkey_dnsredir*.cmd` ve `service_install_*.cmd` betikleri repoda duruyor ama pakete konmuyor ([eski rehber](docs/GoodbyeDPI-Turkey-README.md)).

## Kendi servisinizi eklemek

[`windows/hedefler.txt`](windows/hedefler.txt) düz bir metin dosyasıdır:

```ini
[Servis Adı]
ornek.com            # test edilir ve atlatma listesine eklenir
cdn.ornek-cdn.net    # site açılıp görseller/medya gelmiyorsa CDN adreslerini de ekleyin
*.ornek.com          # test edilmez; ornek.com ve tüm alt alan adları listeye eklenir
```

`[Kontrol]` grubu özeldir: buradaki siteler engelli olmamalıdır. Bir mod bunları bozarsa o mod elenir.

`[Ornek]` grubu da özeldir: farklı sunucularda (CDN) ve farklı engel türlerinde birkaç örnek engelli site (Wattpad, Tor Project, Proton VPN). Bunları da açan mod tercih edilir; açılamazlarsa ayar yine geçerli sayılır. Türkiye'de engelli tüm siteler bilerek eklenmez: sayıları yüz binlercedir, çoğu DNS ya da IP engelidir (GoodbyeDPI'ın değil DNS yönlendirmesinin işi ya da hiç aşılamaz) ve bir mod bir engel türünü aşınca o türdeki tüm siteleri açar. Açılmayan bir siteyi menüden **10** ile kontrol edip ekleyebilirsiniz (`[Eklenen]` grubu da `[Ornek]` gibi tercihlidir: açılamazsa ayarı engellemez).

Bir sitenin hangi alan adlarını kullandığını tarayıcıda **F12 → Network** sekmesinden görebilirsiniz.

## Giriş sayfalı ağlar (KYK/GSB yurtları, kafe, otel)

> Bu bölüm herkese açık bilgilere ve topluluk deneyimlerine dayanır; AdaptiveDPI henüz bir KYK ağında denenmedi. Deneyen olursa `tani.cmd` raporunu paylaşması çok yardımcı olur.

- **Giriş sayfası:** GoodbyeDPI'ın DNS yönlendirmesi, site listesinden bağımsız olarak **tüm** DNS sorgularını yönlendirir. Oturum açılmadan önce bu sorgular dışarı çıkamayabilir ve giriş sayfası (KYK/GSB'de `wifi.gsb.gov.tr`) açılmaz. Kalıcı kurulumda bekçi bunu kendisi halleder: internet yoksa GoodbyeDPI'ı durdurur, oturum açınca yeniden başlatır (en geç 5 dakika). **1. Başlat** da internet testini geçemezse GoodbyeDPI'ı durdurup oturum açmanızı söyler.
- **DNS engeli:** Bazı ağlar tüm DNS trafiğini yakalar. AdaptiveDPI önce standart dışı portlardaki DNS sunucularını dener. Hiçbirine ulaşılamazsa Windows'un DNS'iyle devam eder ve hangi adreslerin DNS düzeyinde engellendiğini HTTPS üzerinden (DoH) kontrol edip günlüğe yazar. Bu durumda GoodbyeDPI DNS engelini aşamaz; Windows'ta şifreli DNS'i (DoH) oturum açtıktan **sonra** açmak gerekir.
- **TTL mesafesi:** Topluluk raporlarına göre KYK'da DPI cihazı kampüs ağlarına göre daha uzakta olabilir (TTL 3 yetmeyip 5 gerekebilir). AdaptiveDPI sabit TTL'leri 3'ten 6'ya kadar sırayla dener; ayrıca sahte paket kullanmayan bir SNI bölme modu da var.
- **Discord sesi:** Bazı yurtlarda ses kanallarının kullandığı UDP portları tamamen engelli olabilir. GoodbyeDPI UDP trafiğini değiştirmez; bu durumda mesajlaşma çalışır ama ses bağlanmaz.

## Sınırlamalar

- **Testler TLS bağlantısı seviyesindedir.** Sonucu asıl uygulamada (Discord, oyun istemcisi vb.) da kontrol edin.
- Şimdiye kadar sınırlı sayıda ağda denendi; her ağda çalışacağının garantisi yoktur.
- Bazı adreslerin ilk DNS sorgusunda seyrek görülen bir gecikme var; kaynağı araştırılıyor.
- macOS desteği upstream'den gelir; AdaptiveDPI'ın bu depodaki otomatik ayar katmanı yalnızca Windows içindir.

## Durum ve yol haritası

- [x] **Otomatik ayar:** engel teşhisi, mod puanlama, ağ profili, blacklist
- [x] **Kullanıcı dostu arayüz:** konsolsuz uygulama penceresi (ve eski yazı tabanlı menü), hizmet olarak kurulum, GitHub'da hazır paket
- [x] **Kendi kendine bakım:** bekçi (ağ değişince yeniden ayar, giriş sayfası koruması, saatlik sağlık kontrolü), bilinen sorunların (Kaspersky, başka DPI araçları, silinmiş dosyalar) tespiti
- [x] **Site kontrolü:** açılmayan bir sitenin engel türünü söyleme ve listeye ekleyip yeniden ayarlama (menü **10**)
- [x] **Güncelleme:** menüden doğrulanmış güncelleme, GitHub Actions ile otomatik sürüm yayımlama
- [ ] KYK/GSB yurtları ve diğer giriş sayfalı ağlarda gerçek ölçümler

Bir site açılmıyorsa ya da AdaptiveDPI'ı yeni bir ağ türünde (özellikle KYK/GSB yurtlarında) denediyseniz, [ağ raporu formuyla](https://github.com/Absencee12/AdaptiveDPI/issues/new?template=ag_raporu.yml) `tani.cmd` çıktısını paylaşın; ayarlar bu ölçümlerle geliştirilir. Paylaşmadan önce raporda ağ adı ve ağ geçidi MAC adresi gibi bilgileri gizleyebilirsiniz.

## Teşekkür ve lisans

AdaptiveDPI şu projelerin üzerine kuruludur:

- **[GoodbyeDPI](https://github.com/ValdikSS/GoodbyeDPI)**, ValdikSS: asıl DPI atlatma aracı
- **[GoodbyeDPI-Turkey](https://github.com/cagritaskn/GoodbyeDPI-Turkey)**, Çağrı Taşkın: Türkiye uyarlaması ve betikleri (rehberi: [docs/GoodbyeDPI-Turkey-README.md](docs/GoodbyeDPI-Turkey-README.md))
- **[WinDivert](https://reqrypt.org/windivert.html)**, basil00: paket yakalama sürücüsü

Bu proje bağımsızdır; yukarıdaki projelerin geliştiricileriyle bir bağlantısı yoktur. Kod [Apache 2.0](LICENSE) lisansıyla dağıtılır; önceki katkıların tam geçmişi yukarıdaki asıl depolardadır.

## Yasal uyarı

Bu yazılım eğitim ve araştırma amaçlıdır. Kullanımından doğan her türlü sorumluluk kullanıcıya aittir. Okul, yurt veya iş yeri gibi kurum ağlarında kullanmadan önce o kurumun kullanım kurallarını kontrol edin.

## Yeni sürüm yayımlama (geliştirici)

1. `windows/araclar/ortak.ps1` içindeki `$Global:GdpiSurum` değerini artırın (örneğin `0.4.0`), commit ve push.
2. Etiketi gönderin: `git tag v0.4.0` ve `git push origin v0.4.0`.

GitHub Actions (`.github/workflows/release.yml`) sürüm numarasının etiketle aynı olduğunu kontrol eder, ikili dosyaları resmi GoodbyeDPI 0.2.3rc3 sürümünden indirip sabit SHA256 ile doğrular, birim testlerini çalıştırır ve `AdaptiveDPI-<sürüm>.zip` ile `.sha256.txt` dosyalarını yayımlar. Kurulu kopyalardaki menü bu sürümü bulup güncellemeyi önerir. Her push'ta da testler (`testler.yml`) çalışır.
