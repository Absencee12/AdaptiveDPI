# Gunluk dosyasi buyudukce eskisini .1'e tasir (bekci 5 dakikada bir yazar).
function Limit-GdpiGunluk([string]$Yol, [int]$MaxKB = 512) {
    if ((Test-Path $Yol) -and (Get-Item $Yol).Length -gt ($MaxKB * 1KB)) { Move-Item $Yol "$Yol.1" -Force }
}

# Her islem kendi cikis kodunu uretir. 2 yalnizca guncelleme icin "zaten guncel".
function ConvertTo-GdpiKurulumKodu([int]$Kod) {
    if ($Kod -in 0,3,4,5,6) { return $Kod }
    return 1
}

function Write-GdpiIslemSonucu([string]$Islem, [int]$Kod, [string]$Durum) {
    if ($env:GDPI_GIZLI -ne '1') { return }
    $sonuc = [ordered]@{ Islem = $Islem; Kod = $Kod; Durum = $Durum }
    Write-Host ('@@ADPI ' + ($sonuc | ConvertTo-Json -Compress))
}

function Read-GdpiIslemSonucu([string]$Satir) {
    if (-not $Satir.StartsWith('@@ADPI ')) { return $null }
    try {
        $s = $Satir.Substring(7) | ConvertFrom-Json -ErrorAction Stop
        if ($s.Islem -in 'kur','guncelle','oto_baslat' -and $s.Kod -is [int] -and $s.Durum) { return $s }
    } catch { return $null }
    return $null
}

function Get-GdpiIslemHatasi([int]$Kod) {
    switch ($Kod) {
        3 { return 'Baska bir islem suruyor. Bitmesini bekleyin.' }
        4 { return 'Kalici hizmet dogrulanamadi. Islem ayrintilarini inceleyin.' }
        5 { return 'Kurulum tamamlanamadi. Onceki durum geri yuklendi.' }
        6 { return 'Geri alma tamamlanamadi. Yedek konumu ve neden icin islem ayrintilarini inceleyin.' }
        default { return "Islem tamamlanamadi (kod $Kod). Ayrintilari inceleyin." }
    }
}

# oto_baslat ciktisindaki bir satirin hangi asamaya ait oldugu (saf). Pencere bunu kullaniciya
# anlasilir bir cumleyle gosterir. Donus: @{ Asama; Ayrinti } ya da $null (ilgisiz satir).
#   Asama: internet | ag | profil | dns | olcum | deneme | hizmet | tamam | hata | portal
function Get-GdpiIlerlemeAsamasi([string]$Satir) {
    $s = ($Satir -replace '^\s*\[\d\d:\d\d:\d\d\]\s*', '').Trim()
    if (-not $s) { return $null }
    $r = { param($A, $D) [pscustomobject]@{ Asama = $A; Ayrinti = $D } }
    if ($s -match '^HATA: (.*)$') {
        $ayrinti = $Matches[1]
        if ($ayrinti -match 'giris sayfasi|captive portal|Internet testi') { return (& $r 'portal' $ayrinti) }
        return (& $r 'hata' $ayrinti)
    }
    if ($s -match '^TAMAM\.') { return (& $r 'tamam' $s) }
    if ($s -match '^Internet baglantisi kontrol') { return (& $r 'internet' $null) }
    if ($s -match '^Ag: (.+?) \(ag gecidi') { return (& $r 'ag' $Matches[1]) }
    if ($s -match '^Bu ag icin kayitli profil var') { return (& $r 'profil' $null) }
    if ($s -match '^DNS sunuculari deneniyor') { return (& $r 'dns' $null) }
    if ($s -match 'kapaliyken adresler olculuyor') { return (& $r 'olcum' $null) }
    if ($s -match '^Baslatiliyor: goodbyedpi\.exe (.+?)( --dns-addr.*)?$') { return (& $r 'deneme' $Matches[1]) }
    if ($s -match '^Hizmet kuruldu|^Hizmet calisirken') { return (& $r 'hizmet' $null) }
    return $null
}
