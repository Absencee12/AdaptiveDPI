# AdaptiveDPI - dagitim paketi (ZIP) olusturur. Yalnizca gelistirici icindir; son kullanicinin ihtiyaci yok.
#
# Kullanim:
#   powershell -NoProfile -ExecutionPolicy Bypass -File paket_olustur.ps1 -Kaynak <klasor>
#
# -Kaynak: x86\, x86_64\ ve licenses\ klasorlerini iceren bir GoodbyeDPI-Turkey surum klasoru
#          (yerelde windows\ klasorune koyulabilir; bu uc klasor git disinda tutulur)
#          (GitHub surumler sayfasindaki ZIP'in cikarilmis hali). Ikili dosyalar bu repoda tutulmaz.
# Cikti : dist\AdaptiveDPI-<surum>.zip ve dist\AdaptiveDPI-<surum>.sha256.txt
#
# Paket yerelde de olusturulabilir; surumler .github/workflows/release.yml ile otomatik yayimlanir
# (ortak.ps1'de surumu artirip vX.Y.Z etiketi gondermek yeterli).

param(
    [Parameter(Mandatory = $true)][string]$Kaynak,
    [string]$Cikti
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
# Windows PowerShell 5.1'de $PSScriptRoot parametre varsayilanlarinda henuz dolu degildir
if (-not $Cikti) { $Cikti = Join-Path $PSScriptRoot 'dist' }

$win = Join-Path $PSScriptRoot 'windows'
$ortak = Get-Content (Join-Path $win 'araclar\ortak.ps1') -Raw
$m = [regex]::Match($ortak, "\`$Global:GdpiSurum\s*=\s*'([^']+)'")
if (-not $m.Success) { throw 'Surum ortak.ps1 icinde bulunamadi ($Global:GdpiSurum).' }
$surum = $m.Groups[1].Value

$Kaynak = (Resolve-Path $Kaynak).Path
$ikililer = @{
    'x86'    = @('goodbyedpi.exe', 'WinDivert.dll', 'WinDivert32.sys', 'WinDivert64.sys')
    'x86_64' = @('goodbyedpi.exe', 'WinDivert.dll', 'WinDivert64.sys')
}
foreach ($d in $ikililer.Keys) {
    foreach ($f in $ikililer[$d]) { if (-not (Test-Path (Join-Path $Kaynak "$d\$f"))) { throw "Kaynakta eksik: $d\$f" } }
}
if (-not (Test-Path (Join-Path $Kaynak 'licenses'))) { throw 'Kaynakta licenses\ klasoru yok (WinDivert ve GoodbyeDPI lisanslari pakete girmeli).' }

# Birim testleri gecmeden paket yapma
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $win 'araclar\testler.ps1') | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Birim testleri basarisiz; paket olusturulmadi.' }

$ad = "AdaptiveDPI-$surum"
$gecici = Join-Path ([IO.Path]::GetTempPath()) "$ad-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$ust = Join-Path $gecici 'AdaptiveDPI'
New-Item -ItemType Directory -Force -Path $ust | Out-Null
try {
    foreach ($f in 'AdaptiveDPI.cmd', 'oto_baslat.cmd', 'tani.cmd', 'hedefler.txt') { Copy-Item (Join-Path $win $f) $ust }
    New-Item -ItemType Directory -Path (Join-Path $ust 'araclar') | Out-Null
    foreach ($f in 'ortak.ps1', 'oto_baslat.ps1', 'tani.ps1', 'menu.ps1', 'bekci.ps1', 'site_kontrol.ps1', 'kur.ps1', 'guncelle.ps1', 'arayuz.ps1') { Copy-Item (Join-Path $win "araclar\$f") (Join-Path $ust 'araclar') }
    foreach ($d in 'moduller', 'testler') { Copy-Item (Join-Path $win "araclar\$d") (Join-Path $ust 'araclar') -Recurse }
    Copy-Item (Join-Path $win 'araclar\testler.ps1') (Join-Path $ust 'araclar')
    foreach ($d in $ikililer.Keys) {
        New-Item -ItemType Directory -Path (Join-Path $ust $d) | Out-Null
        foreach ($f in $ikililer[$d]) { Copy-Item (Join-Path $Kaynak "$d\$f") (Join-Path $ust $d) }
    }
    Copy-Item (Join-Path $Kaynak 'licenses') $ust -Recurse
    Copy-Item (Join-Path $PSScriptRoot 'LICENSE') (Join-Path $ust 'LICENSE.txt')
    Copy-Item (Join-Path $PSScriptRoot 'windows\BENIOKU.txt') $ust

    New-Item -ItemType Directory -Force -Path $Cikti | Out-Null
    $zip = Join-Path $Cikti "$ad.zip"
    if (Test-Path $zip) { Remove-Item $zip -Force }

    # Girdiler elle eklenir: .NET Framework CreateFromDirectory bazi surumlerde '\' ayirici yazar (ZIP standardi '/').
    $arsiv = [IO.Compression.ZipFile]::Open($zip, 'Create')
    try {
        foreach ($f in Get-ChildItem $gecici -Recurse -File | Sort-Object FullName) {
            $girdi = $f.FullName.Substring($gecici.Length + 1).Replace('\', '/')
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($arsiv, $f.FullName, $girdi, 'Optimal')
        }
    } finally { $arsiv.Dispose() }

    # Ozet: paketteki her dosyanin SHA256'si (ikililerin kaynagini dogrulamak icin) ve ZIP'in kendisi
    $satirlar = @(Get-ChildItem $ust -Recurse -File | Sort-Object FullName | ForEach-Object {
        "$((Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLower())  $($_.FullName.Substring($gecici.Length + 1).Replace('\', '/'))" })
    $satirlar += "$((Get-FileHash $zip -Algorithm SHA256).Hash.ToLower())  $ad.zip"
    [IO.File]::WriteAllLines((Join-Path $Cikti "$ad.sha256.txt"), $satirlar)

    Write-Host "Paket: $zip ($([math]::Round((Get-Item $zip).Length / 1KB)) KB)" -ForegroundColor Green
    Write-Host "Ozet : $(Join-Path $Cikti "$ad.sha256.txt")"
} finally {
    Remove-Item $gecici -Recurse -Force -ErrorAction SilentlyContinue
}
