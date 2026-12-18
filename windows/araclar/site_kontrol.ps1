# AdaptiveDPI - "bu site acilmiyor" kontrolu
#
# Bir siteyi su anki durumla (GoodbyeDPI acik ya da kapali) dener, acilmiyorsa engel turunu soyler:
#   DNS engeli  : Windows'un DNS'i adresi bulamiyor ya da yanlis adres veriyor (GoodbyeDPI'in DNS
#                 yonlendirmesi duzeltir)
#   SNI engeli  : sunucuya ulasiliyor ama site adini goren filtre baglantiyi kesiyor (GoodbyeDPI'in isi)
#   IP engeli   : sunucuya hicbir sekilde ulasilamiyor (IP engeli ya da site kapali; GoodbyeDPI acamaz)
#   Araya girme : ag sahte sertifika veriyor (kurum filtresi; GoodbyeDPI acamaz)
#
#   -Site <ad>  Kontrol edilecek site (https://... de yazilabilir)
#   -Ekle       Site atlatilabilir bir engeldeyse hedefler.txt'ye ([Eklenen] grubu) ekler, bu ag icin
#               yeniden ayarlar ve tekrar dener (yonetici gerekir)
#
# Cikis kodu: 0 aciliyor / yapilacak bir sey yok, 10 eklenip yeniden ayarlanabilir, 11 GoodbyeDPI
# acamaz, 1 hata.

param([Parameter(Mandatory = $true)][string]$Site, [switch]$Ekle)

. (Join-Path $PSScriptRoot 'ortak.ps1')

function Write-Satir([string]$s, [string]$Renk = 'Gray') { Write-Host $s -ForegroundColor $Renk }

$ad = ConvertTo-GdpiAlanAdi $Site
if (-not $ad) { Write-Satir "Gecersiz site adresi: '$Site'. Ornek: www.site.com" 'Red'; exit 1 }

$hedefYolu = Join-Path (Get-GdpiRoot) 'hedefler.txt'
$gdpiAcik = (@(Get-GdpiRunning).Count -gt 0) -or ((Get-GdpiHizmet).Durum -eq 'Running')

function Test-Site {
    # Windows'un DNS'i (GoodbyeDPI aciksa onun yonlendirdigi) ve DoH (engelsiz karsilastirma)
    $sis = (Resolve-GdpiSistemDns @($ad)).Sonuc[$ad]
    $doh = Invoke-GdpiDohProbe $ad
    $ipler = @(@($sis.Ipler) + @($doh.Ipler) | Where-Object { $_ } | Select-Object -Unique -First 4)
    $durum = $null; $tur = $null
    if ($ipler.Count) {
        $r = Invoke-GdpiAdresTesti @{ $ad = $ipler } 4
        $durum = $r[$ad]
        $tur = Get-GdpiEngelTuru $ad $ipler[0] $durum
    }
    return [pscustomobject]@{ Sis = $sis; Doh = $doh; Ipler = $ipler; Durum = $durum; Tur = $tur }
}

function Show-Sonuc($T) {
    Write-Satir "Site      : $ad"
    Write-Satir "GoodbyeDPI: $(if ($gdpiAcik) { 'acik' } else { 'KAPALI' })"
    Write-Satir "Windows DNS: $(if ($T.Sis.Ok) { $T.Sis.Ipler -join ', ' } else { $T.Sis.Aciklama })"
    Write-Satir "DoH (engelsiz): $(if ($T.Doh.Ok) { "$($T.Doh.Ipler -join ', ') ($($T.Doh.Saglayici))" } else { 'cevap yok' })"
    if ($T.Durum) { Write-Satir "Baglanti  : $($T.Durum)" }
}


Write-Satir "Kontrol ediliyor: $ad ..." 'Cyan'
$t = Test-Site
Show-Sonuc $t
$k = Get-GdpiSiteKarari $t $gdpiAcik
Write-Host ''
Write-Satir "SONUC: $($k.Ad)" $k.Renk
Write-Satir "  $($k.Aciklama)"

if (-not $Ekle -or $k.Kod -ne 10) { exit $k.Kod }

# --- Ekle: hedefler.txt'ye yaz, yeniden ayarla, tekrar dene -----------------
if (-not (Test-GdpiAdmin)) { Write-Satir 'Eklemek icin yonetici gerekir (menuden calistirin).' 'Red'; exit 1 }
$eski = [IO.File]::ReadAllText($hedefYolu)
$yeni = Add-GdpiHedefSatirlari $eski 'Eklenen' (Get-GdpiSiteSatirlari $ad)
if ($yeni -ne $eski) {
    [IO.File]::WriteAllText($hedefYolu, $yeni, (New-Object Text.UTF8Encoding($false)))
    Write-Satir "hedefler.txt'ye eklendi ([Eklenen] grubu): $((Get-GdpiSiteSatirlari $ad) -join ', ')" 'Green'
} else {
    Write-Satir 'Site zaten listede; yalnizca yeniden ayarlanacak.' 'DarkGray'
}
try { [void](Read-GdpiHedefler $hedefYolu) } catch { [IO.File]::WriteAllText($hedefYolu, $eski, (New-Object Text.UTF8Encoding($false))); Write-Satir "Liste bozuldu, geri alindi: $($_.Exception.Message)" 'Red'; exit 1 }

Write-Host ''
Write-Satir 'Bu ag icin yeniden ayarlaniyor (bu siteyi de acan mod aranacak)...' 'Cyan'
# Kayitli ayar yeni siteyi acmiyorsa arama surer; aciyorsa hemen biter.
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'oto_baslat.ps1') -Yeniden
$gdpiAcik = (@(Get-GdpiRunning).Count -gt 0) -or ((Get-GdpiHizmet).Durum -eq 'Running')

Write-Host ''
Write-Satir "Tekrar deneniyor: $ad ..." 'Cyan'
$t2 = Test-Site
$k2 = Get-GdpiSiteKarari $t2 $gdpiAcik
Write-Satir "SONUC: $($k2.Ad)" $k2.Renk
if ($k2.Kod -eq 0) { Write-Satir '  Site artik aciliyor.' 'Green' }
else { Write-Satir '  Hicbir ayar bu siteyi acamadi. Diger siteler etkilenmez; site listede kalir ve sonraki ayarlamalarda yine denenir.' 'Yellow' }
exit $k2.Kod
