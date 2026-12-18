# AdaptiveDPI - guncelleme (menu acilisi ve menu 11 kullanir)
#
# GitHub'daki son surumun paketini indirir, dogrular ve kurulu kopyayi gunceller:
#   1. Surum bilgisi: yalnizca bu deponun releases/download/ adresinden, tam adla
#      AdaptiveDPI-<surum>.zip ve AdaptiveDPI-<surum>.sha256.txt
#   2. Ikisi de gecici klasore indirilir; ZIP'in ozeti, ozet dosyasindaki satirla karsilastirilir
#   3. ZIP acilir; icindeki HER dosyanin ozeti ve paketteki surum numarasi kontrol edilir
#      (antivirusun sildigi ya da bozulmus dosya burada yakalanir, kuruluma dokunmadan)
#   4. Ancak bundan sonra yeni paketin kur.ps1'i calistirilir (yalnizca degisen dosyalar; site
#      listesi ve ag profilleri korunur; hata olursa eski hizmet yeniden baslatilir)
# Not: ozet dosyasi ZIP ile ayni surumden gelir; bozuk/eksik indirmeyi yakalar, imza degildir.
#
#   -Hedef <klasor>     Guncellenecek kurulum (verilmezse hizmetin kurulu oldugu klasor)
#   -ApiUrl / -Onek     Yalnizca test icin (yerel sahte surum sunucusu)
#
# Cikis kodu: 0 guncellendi, 2 zaten guncel, 20 pakette indirilebilir dosya yok (sayfa acilmali),
# 1 hata (kuruluma dokunulmadi ya da kur.ps1 hata verdi).

param([string]$Hedef, [string]$ApiUrl, [string]$Onek)

. (Join-Path $PSScriptRoot 'ortak.ps1')
function Write-Satir([string]$s, [string]$Renk = 'Gray') { Write-Host $s -ForegroundColor $Renk }

if (-not (Test-GdpiAdmin)) { Write-Satir 'Guncelleme icin yonetici gerekir.' 'Red'; exit 1 }
if (-not $Hedef) { $Hedef = Get-GdpiKuruluKok }
if (-not $Hedef) { Write-Satir 'Kalici kurulum bulunamadi; guncellenecek bir sey yok.' 'Red'; exit 1 }

Write-Satir 'Son surum bilgisi aliniyor...' 'DarkGray'
$p = @{ Zorla = $true }; if ($ApiUrl) { $p.ApiUrl = $ApiUrl }; if ($Onek) { $p.Onek = $Onek }
$g = Get-GdpiSonSurum @p
if (-not $g) { Write-Satir 'Surum bilgisi alinamadi (GitHub''a ulasilamadi ya da yayimlanmis surum yok).' 'Red'; exit 1 }
if (-not $g.Yeni) { Write-Satir "Zaten guncel ($($Global:GdpiSurum); son surum $($g.Surum))." 'Green'; exit 2 }
if (-not $g.Zip -or -not $g.Ozet) { Write-Satir "Surum $($g.Surum) sayfasinda paket dosyalari bulunamadi." 'Yellow'; exit 20 }

$gecici = Join-Path $env:TEMP "AdaptiveDPI-guncelleme-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$kod = 1
try {
    New-Item -ItemType Directory -Path $gecici | Out-Null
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
    $yeniOrtak = [IO.File]::ReadAllText((Join-Path $paketKok 'araclar\ortak.ps1'))
    if ($yeniOrtak -notmatch "\`$Global:GdpiSurum\s*=\s*'([^']+)'" -or (Compare-GdpiSurum $Matches[1] $g.Surum) -ne 0) {
        throw "Paketteki surum numarasi ($($Matches[1])) surum etiketiyle ($($g.Surum)) ayni degil."
    }
    Write-Satir "Paket dogrulandi: $($paketDosyalari.Count) dosya, surum $($g.Surum)." 'Green'

    Write-Host ''
    Write-Satir "Kuruluyor: $Hedef" 'Cyan'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $paketKok 'araclar\kur.ps1') -Hedef $Hedef
    $kod = $LASTEXITCODE
    if ($kod -eq 0) { Write-Host ''; Write-Satir "AdaptiveDPI $($g.Surum) kuruldu." 'Green' }
} catch {
    Write-Satir "Guncelleme yapilamadi: $($_.Exception.Message)" 'Red'
    Write-Satir 'Kurulu surume dokunulmadi.' 'Yellow'
    $kod = 1
} finally {
    Remove-Item -LiteralPath $gecici -Recurse -Force -ErrorAction SilentlyContinue
}
exit $kod
