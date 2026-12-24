# AdaptiveDPI - ortak motor (tani.ps1 ve oto_baslat.ps1 tarafindan kullanilir)
# Not: Bu dosya bilerek yalnizca ASCII karakter icerir (Windows PowerShell 5.1 uyumlulugu).

Set-StrictMode -Version 2
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# ---------------------------------------------------------------------------
# DUZENLENEBILIR AYARLAR
# ---------------------------------------------------------------------------

# GoodbyeDPI'in DNS yonlendirmesi icin denenecek sunucular (oncelik sirasi).
# Port 53 KULLANILMAZ: bircok ag 53'u ele gecirir, GoodbyeDPI de 53'u yonlendirir.
$Global:GdpiDnsV4 = @(
    @{ Ad = 'OpenDNS';         Adres = '208.67.222.222'; Port = 5353 },
    @{ Ad = 'OpenDNS (2)';     Adres = '208.67.220.220'; Port = 5353 },
    @{ Ad = 'OpenDNS 443';     Adres = '208.67.222.222'; Port = 443  },
    @{ Ad = 'OpenDNS 443 (2)'; Adres = '208.67.220.220'; Port = 443  },
    @{ Ad = 'Yandex';          Adres = '77.88.8.8';      Port = 1253 }
)
$Global:GdpiDnsV6 = @(
    @{ Ad = 'OpenDNS';         Adres = '2620:119:35::35';     Port = 5353 },
    @{ Ad = 'OpenDNS (2)';     Adres = '2620:119:53::53';     Port = 5353 },
    @{ Ad = 'OpenDNS 443';     Adres = '2620:119:35::35';     Port = 443  },
    @{ Ad = 'Yandex';          Adres = '2a02:6b8::feed:0ff';  Port = 1253 }
)

# Denenecek GoodbyeDPI modlari. Sira, goodbyedpi.exe yardim metnindeki risk sirasini izler:
# once TTL kullanmayan (-9: yanlis SEQ + yanlis checksum), sonra otomatik TTL (-5),
# en son sabit TTL ("DANGEROUS" olarak isaretli). Hepsine -q (QUIC engeli) eklenir; boylece
# uygulamalar GoodbyeDPI'in isleyebildigi TCP'ye duser ve testler gercek kullanimi temsil eder.
#
# Sahte paket TTL'i notu: Sahte paket DPI cihazina ulasmali ama sunucuya ULASMAMALIDIR.
#   --set-ttl N      her hedefe ayni TTL. Uzak sunucularda iyi; ag icindeki yakin bir CDN sunucusu
#                    N adim (hop) uzaktaysa sahte paket sunucuya ulasip baglantiyi bozar.
#   --auto-ttl a1-a2-m  hedefin uzakligini olcup TTL'i ona gore dusurur, en fazla m. m'yi
#                    DPI'in calistigi TTL'e esitlemek: uzak hedeflerde "--set-ttl m" gibi davranir,
#                    yakin hedeflerde ise sahte paket sunucudan once olur.
#
# Ornek olcum (bir kampus agi; DPI ilk 3 hop icinde, ag icindeki bir CDN onbellek sunucusu 5 hop uzakta):
#   -9              Discord'u (Cloudflare) BOZDU, Roblox'u kismen acti
#   -5 / auto-ttl   tutarsiz: ayni modda bazi CDN IP'leri acildi, digerleri acilmadi
#   --set-ttl 5     uzak CDN'lerde calisti, 5 hop uzaktaki ag ici CDN sunucusunu bozdu
#   --set-ttl 3     YAKIN VE UZAK tum hedeflerde calisti
# Bu yuzden sabit TTL'ler KUCUKTEN BUYUGE denenir: DPI'a ulasan en kucuk TTL, yakin
# sunuculara ulasma ihtimali en dusuk olandir. Calismazsa (DPI daha uzaktaysa) bir sonraki denenir.
$Global:GdpiModlar = @(
    '-9',
    '-5 -q',
    '-q --native-frag -f 2 -e 2 --frag-by-sni',   # sahte paketsiz: yalnizca SNI'dan bolme (TTL mesafesinden bagimsiz)
    '-5 --auto-ttl 1-4-5 -q',
    '-5 --set-ttl 3 -q',
    '-5 --set-ttl 4 -q',
    '-5 --set-ttl 5 -q',
    '-5 --set-ttl 6 -q'
)

# Engel sayfasi olarak bilinen IP'ler (bunlara cozulen cevap "bozuk" sayilir).
$Global:GdpiEngelIPleri = @('195.175.254.2')

# Veri klasoru: ag profilleri burada tutulur (yonetici yazar, herkes okur).
$Global:GdpiVeriDizini = Join-Path $env:ProgramData 'AdaptiveDPI'
$Global:GdpiProfilSurumu = 1

$Global:GdpiSurum = '0.4.2'

# Kalici kurulum. Hizmet adi bilerek upstream ile ayni ("GoodbyeDPI"): iki hizmet ayni anda
# kurulamaz, upstream'in service_remove.cmd'si ve REVERT.md rehberi AdaptiveDPI'i da kaldirir.
# Bizim kurdugumuz hizmet aciklamasindaki isaretle ayirt edilir.
$Global:GdpiHizmetAdi = 'GoodbyeDPI'
$Global:GdpiHizmetIsareti = 'AdaptiveDPI'
$Global:GdpiKurulumDizini = Join-Path $env:SystemDrive 'AdaptiveDPI'
$Global:GdpiKurulumIsaretDosyasi = '.adaptivedpi-kurulum'

# ---------------------------------------------------------------------------
# ORTAK GIRIS VE YARDIMCI DOSYALAR
# ---------------------------------------------------------------------------

function Get-GdpiRoot { return (Split-Path -Parent $PSScriptRoot) }
# Ortak giris noktasi. PS 5.1'de eski betiklerin nokta ile yukleme sozlesmesini korur.
# Koku burada tut: alt dosyalarin PSScriptRoot degeri moduller klasorudur.
foreach ($gdpiDosya in 'Hedef','Ag','Olcum','Profil','Gunluk','Guncelleme','Hizmet','Bekci','Kurulum') {
    $gdpiYol = Join-Path $PSScriptRoot "moduller\$gdpiDosya.ps1"
    if (-not [IO.File]::Exists($gdpiYol)) { throw "Eksik uygulama dosyasi: $gdpiYol" }
    . $gdpiYol
}
Remove-Variable gdpiDosya, gdpiYol
