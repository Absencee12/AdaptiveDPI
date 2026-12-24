# AdaptiveDPI - guncelleme (menu acilisi ve menu 11 kullanir)
#
# GitHub'daki son surumun paketini indirir, dogrular ve kurulu kopyayi gunceller:
#   1. Surum bilgisi: yalnizca bu deponun releases/download/ adresinden, tam adla
#      AdaptiveDPI-<surum>.zip ve AdaptiveDPI-<surum>.sha256.txt
#   2. Ikisi de gecici klasore indirilir; ZIP'in ozeti, ozet dosyasindaki satirla karsilastirilir
#   3. ZIP acilir; icindeki HER dosyanin ozeti ve paketteki surum numarasi kontrol edilir
#      (antivirusun sildigi ya da bozulmus dosya burada yakalanir, kuruluma dokunmadan)
#   4. Yerel kurucu dogrulanmis kaynaklardan kurar. Kurulum basarisizsa onceki durum geri alinir.
# Not: ozet dosyasi ZIP ile ayni surumden gelir; bozuk/eksik indirmeyi yakalar, imza degildir.
#
#   -Hedef <klasor>     Guncellenecek kurulum (verilmezse hizmetin kurulu oldugu klasor)
#   -ApiUrl / -Onek     Yalnizca test icin (yerel sahte surum sunucusu)
#
# Cikis kodu: 0 guncellendi, 2 zaten guncel, 20 pakette indirilebilir dosya yok (sayfa acilmali),
# 1 hazirlik hatasi, 3 mesgul, 5 geri alindi, 6 geri alma tamamlanamadi.

param([string]$Hedef, [string]$ApiUrl, [string]$Onek)

. (Join-Path $PSScriptRoot 'ortak.ps1')
function Write-Satir([string]$s, [string]$Renk = 'Gray') { Write-Host $s -ForegroundColor $Renk }

if (-not (Test-GdpiAdmin)) { Write-Satir 'Guncelleme icin yonetici gerekir.' 'Red'; exit 1 }
if (-not $Hedef) { $Hedef = Get-GdpiKuruluKok }
if (-not $Hedef) { Write-Satir 'Kalici kurulum bulunamadi; guncellenecek bir sey yok.' 'Red'; exit 1 }

Write-Satir 'Son surum bilgisi aliniyor...' 'DarkGray'
$p = @{ Zorla = $true }; if ($ApiUrl) { $p.ApiUrl = $ApiUrl }; if ($Onek) { $p.Onek = $Onek }
$g = Get-GdpiSonSurum @p
if (-not $g -or -not $g.Dogrulandi) {
    Write-Satir "Surum dogrulanamadi. Son basarili kontrol: $(Get-GdpiSonKontrolMetni $g)." 'Red'
    Write-GdpiIslemSonucu 'guncelle' 1 'Dogrulanamadi'
    exit 1
}
if (-not $g.Yeni) {
    Write-Satir "Zaten guncel ($($Global:GdpiSurum); son surum $($g.Surum))." 'Green'
    Write-GdpiIslemSonucu 'guncelle' 2 'Guncel'
    exit 2
}
if (-not $g.Zip -or -not $g.Ozet) { Write-Satir "Surum $($g.Surum) sayfasinda paket dosyalari bulunamadi." 'Yellow'; exit 20 }

$gecici = Join-Path $env:TEMP "AdaptiveDPI-guncelleme-$([guid]::NewGuid().ToString('N'))"
$kod = 1
try {
    New-Item -ItemType Directory -Path $gecici -ErrorAction Stop | Out-Null
    $zip = Join-Path $gecici $g.ZipAdi
    $ozetYolu = Join-Path $gecici 'ozet.txt'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $ilerleme = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'   # 5.1'de ilerleme cubugu indirmeyi cok yavaslatir
    try {
        Write-Satir "Indiriliyor: $($g.ZipAdi)" 'Cyan'
        Invoke-WebRequest -Uri $g.Ozet -OutFile $ozetYolu -UseBasicParsing -TimeoutSec 60 -Headers @{ 'User-Agent' = 'AdaptiveDPI' } -ErrorAction Stop
        Invoke-WebRequest -Uri $g.Zip -OutFile $zip -UseBasicParsing -TimeoutSec 300 -Headers @{ 'User-Agent' = 'AdaptiveDPI' } -ErrorAction Stop
    } finally { $ProgressPreference = $ilerleme }

    $ozet = ConvertFrom-GdpiOzet ([IO.File]::ReadAllText($ozetYolu))
    if (-not $ozet.ContainsKey($g.ZipAdi)) { throw "Ozet dosyasinda $($g.ZipAdi) satiri yok." }
    if ((Get-FileHash $zip -Algorithm SHA256).Hash.ToLowerInvariant() -ne $ozet[$g.ZipAdi]) { throw 'Indirilen paketin ozeti tutmuyor (indirme bozuk).' }

    $acik = Join-Path $gecici 'paket'
    Expand-Archive -LiteralPath $zip -DestinationPath $acik -ErrorAction Stop
    $paketKok = Join-Path $acik 'AdaptiveDPI'
    $paketDosyalari = @($ozet.Keys | Where-Object { $_ -ne $g.ZipAdi })
    if (-not $paketDosyalari.Count) { throw 'Ozet dosyasinda paket dosyalari yok.' }
    foreach ($d in $paketDosyalari) {
        if ($d -notlike 'AdaptiveDPI/*' -or $d -match '\.\.') { throw "Beklenmeyen dosya yolu: $d" }
        $yol = Join-Path $acik ($d -replace '/', '\')
        if (-not (Test-Path -LiteralPath $yol)) { throw "Pakette eksik dosya: $d (antivirus silmis olabilir)" }
        if ((Get-FileHash -LiteralPath $yol -Algorithm SHA256).Hash.ToLowerInvariant() -ne $ozet[$d]) { throw "Dosya ozeti tutmuyor: $d" }
    }
    foreach ($f in Get-ChildItem -LiteralPath $acik -File -Recurse -Force -ErrorAction Stop) {
        $ad = $f.FullName.Substring($acik.Length + 1).Replace('\','/')
        if ($ad -notlike 'AdaptiveDPI/*' -or -not $ozet.ContainsKey($ad)) { throw "Ozette olmayan dosya: $ad" }
    }
    $yeniOrtak = [IO.File]::ReadAllText((Join-Path $paketKok 'araclar\ortak.ps1'))
    if ($yeniOrtak -notmatch "\`$Global:GdpiSurum\s*=\s*'([^']+)'" -or (Compare-GdpiSurum $Matches[1] $g.Surum) -ne 0) {
        throw "Paketteki surum numarasi ($($Matches[1])) surum etiketiyle ($($g.Surum)) ayni degil."
    }
    Write-Satir "Paket dogrulandi: $($paketDosyalari.Count) dosya, surum $($g.Surum)." 'Green'

    Write-Host ''
    Write-Satir "Kuruluyor: $Hedef" 'Cyan'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'kur.ps1') -Hedef $Hedef -Kaynak $paketKok -Surum ($g.Surum -replace '^v','') | ForEach-Object { Write-Host $_ }
    $kod = ConvertTo-GdpiKurulumKodu $LASTEXITCODE
    if ($kod -eq 0) { Write-Host ''; Write-Satir "AdaptiveDPI $($g.Surum) kuruldu." 'Green' }
} catch {
    Write-Satir "Guncelleme yapilamadi: $($_.Exception.Message)" 'Red'
    $kod = 1
} finally {
    try { Remove-GdpiIslemDizini $gecici 'AdaptiveDPI-guncelleme-' } catch { Write-Warning $_.Exception.Message }
}
$durum = if ($kod -eq 0) { (Get-GdpiHizmet).Durum } else { 'Hata' }
Write-GdpiIslemSonucu 'guncelle' $kod $durum
exit $kod
