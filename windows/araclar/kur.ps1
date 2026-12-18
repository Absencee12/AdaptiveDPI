# AdaptiveDPI - kalici kurulum ve guncelleme (menu 3 ve guncelle.ps1 kullanir)
#
# Bu betigin bulundugu paketi (bir ust klasor) hedef klasore kopyalar, Baslat menusu kisayolunu
# ve bekci gorevini kurar, sonra kurulu kopyadan hizmeti ayarlar (oto_baslat -Hizmet).
# Yalnizca degisen dosyalar kopyalanir. hedefler.txt: kullanici degistirdiyse korunur; hic
# degistirilmediyse yeni surumun listesi yazilir. Ag profilleri ve ayarlar ProgramData'da durur.
#
#   -Hedef <klasor>  Kurulum klasoru (varsayilan C:\AdaptiveDPI)
#
# Yonetici gerekir. Cikis kodu: 0 basarili, 1 hata (dosyalar kopyalandiysa oto_baslat'in kodu).

param([string]$Hedef)

. (Join-Path $PSScriptRoot 'ortak.ps1')
function Write-Satir([string]$s, [string]$Renk = 'Gray') { Write-Host $s -ForegroundColor $Renk }

if (-not (Test-GdpiAdmin)) { Write-Satir 'Kurulum icin yonetici gerekir.' 'Red'; exit 1 }
if (-not $Hedef) { $Hedef = $Global:GdpiKurulumDizini }
$Hedef = $Hedef.TrimEnd('\')
$kaynak = (Get-GdpiRoot).TrimEnd('\')
if ($kaynak -ieq $Hedef) { Write-Satir 'Kaynak ve hedef ayni klasor.' 'Red'; exit 1 }
if ($Hedef -match '\s') { Write-Satir "Kurulum klasoru bosluk iceremez: $Hedef" 'Red'; exit 1 }
if ((Test-Path $Hedef) -and -not (Test-Path (Join-Path $Hedef $Global:GdpiKurulumIsaretDosyasi)) -and @(Get-ChildItem $Hedef -Force).Count) {
    Write-Satir "$Hedef zaten var ve AdaptiveDPI'a ait degil. Klasoru bosaltin veya baska bir adla degistirin." 'Red'; exit 1
}
$h = Get-GdpiHizmet
if ($h.Var -and -not $h.Bizim) { Write-Satir 'Baska bir GoodbyeDPI hizmeti kurulu; once kaldirilmali (menude 5).' 'Red'; exit 1 }
foreach ($z in 'araclar\ortak.ps1', 'araclar\oto_baslat.ps1', 'araclar\bekci.ps1', 'AdaptiveDPI.cmd', 'hedefler.txt') {
    if (-not (Test-Path (Join-Path $kaynak $z))) { Write-Satir "Paket eksik: $z" 'Red'; exit 1 }
}
if (-not (Test-Path (Join-Path $kaynak 'x86_64\goodbyedpi.exe')) -and -not (Test-Path (Join-Path $kaynak 'x86\goodbyedpi.exe'))) {
    Write-Satir 'Pakette goodbyedpi.exe yok (antivirus silmis olabilir).' 'Red'; exit 1
}

# Kopyalanacak dosyalar (koke gore yollar); yalnizca icerigi farkli olanlar kopyalanir
$ogeler = @('AdaptiveDPI.cmd', 'oto_baslat.cmd', 'tani.cmd', 'BENIOKU.txt', 'LICENSE.txt', 'araclar', 'x86', 'x86_64', 'licenses')
$dosyalar = @()
foreach ($o in $ogeler) {
    $k = Join-Path $kaynak $o
    if (Test-Path $k -PathType Leaf) { $dosyalar += $o }
    elseif (Test-Path $k) { $dosyalar += @(Get-ChildItem $k -Recurse -File | ForEach-Object { $_.FullName.Substring($kaynak.Length + 1) }) }
}
$degisen = @($dosyalar | Where-Object {
        $hd = Join-Path $Hedef $_
        -not (Test-Path $hd) -or (Get-FileHash (Join-Path $kaynak $_)).Hash -ne (Get-FileHash $hd).Hash
    })

# hedefler.txt: kurulumda yazilan varsayilanin ozeti saklanir; hedefteki dosya hala o ozetteyse
# kullanici degistirmemistir ve yeni varsayilan yazilabilir.
$listeHedef = Join-Path $Hedef 'hedefler.txt'
$listeKaynak = Join-Path $kaynak 'hedefler.txt'
$varsayilanOzet = Join-Path $Hedef '.hedefler-varsayilan.sha256'
$listeYaz = $true; $listeKorundu = $false
if (Test-Path $listeHedef) {
    $hHedef = (Get-FileHash $listeHedef).Hash
    $kayitli = $null; if (Test-Path $varsayilanOzet) { $kayitli = "$(Get-Content $varsayilanOzet -TotalCount 1)".Trim() }
    if ($hHedef -eq (Get-FileHash $listeKaynak).Hash) { $listeYaz = $false }
    elseif ($kayitli -ne $hHedef) { $listeYaz = $false; $listeKorundu = $true }
}

# Kopyalama sirasinda bekci ya da menu GoodbyeDPI'i baslatmasin; exe calisirken uzerine yazilamaz.
$kilit = Enter-GdpiKilit
if ($null -eq $kilit) { Write-Satir 'Su an bir ayarlama calisiyor (bekci ya da baska bir pencere). Biraz sonra tekrar deneyin.' 'Yellow'; exit 1 }
$hizmetCalisiyordu = ($h.Bizim -and $h.Durum -eq 'Running')
$tamam = $false
try {
    if ($degisen.Count -or $listeYaz) {
        if ($h.Bizim -and $h.Durum -ne 'Stopped') { Stop-GdpiHizmet }
        foreach ($p in @(Get-GdpiRunning)) { try { Stop-Process -Id $p.Id -Force -ErrorAction Stop } catch { } }
        for ($i = 0; $i -lt 20 -and @(Get-GdpiRunning).Count -gt 0; $i++) { Start-Sleep -Milliseconds 250 }
        if (@(Get-GdpiRunning).Count) { throw 'Calisan goodbyedpi.exe durdurulamadi.' }

        New-Item -ItemType Directory -Force -Path $Hedef | Out-Null
        foreach ($d in $degisen) {
            $hd = Join-Path $Hedef $d
            New-Item -ItemType Directory -Force -Path (Split-Path $hd) | Out-Null
            Copy-Item -LiteralPath (Join-Path $kaynak $d) -Destination $hd -Force -ErrorAction Stop
        }
        if ($listeYaz) { Copy-Item -LiteralPath $listeKaynak -Destination $listeHedef -Force -ErrorAction Stop }
    }
    if (-not $listeKorundu) { Set-Content -Path $varsayilanOzet -Value (Get-FileHash $listeHedef).Hash -Encoding ASCII }
    Set-Content -Path (Join-Path $Hedef $Global:GdpiKurulumIsaretDosyasi) -Value "AdaptiveDPI $($Global:GdpiSurum) $(Get-Date -Format 'yyyy-MM-dd HH:mm')" -Encoding ASCII
    $tamam = $true
} catch {
    Write-Satir "Kurulum tamamlanamadi: $($_.Exception.Message)" 'Red'
} finally {
    if (-not $tamam -and $hizmetCalisiyordu) {
        try { Start-Service $Global:GdpiHizmetAdi -ErrorAction Stop; Write-Satir 'Onceki hizmet yeniden baslatildi.' 'Yellow' } catch { }
    }
    $kilit.ReleaseMutex(); $kilit.Dispose()
}
if (-not $tamam) { exit 1 }

Write-Satir "Dosyalar hazir: $Hedef (surum $($Global:GdpiSurum), $($degisen.Count) dosya degisti)" 'Green'
if ($listeKorundu) { Write-Satir "Not: $listeHedef sizin duzenlemelerinizi iceriyor; KORUNDU (yeni surumun varsayilan listesi uygulanmadi)." 'Yellow' }

try {
    $lnk = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\AdaptiveDPI.lnk'
    $sc = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
    $sc.TargetPath = Join-Path $Hedef 'AdaptiveDPI.cmd'
    $sc.WorkingDirectory = $Hedef
    $sc.Description = 'AdaptiveDPI'
    $sc.Save()
    Write-Satir 'Baslat menusu kisayolu: AdaptiveDPI' 'Green'
} catch { Write-Satir "Baslat menusu kisayolu olusturulamadi: $($_.Exception.Message)" 'Yellow' }

# Bekci, hizmetten ONCE: hizmet boylece "elle baslat" olarak kurulur ve acilista bekciyi bekler.
try {
    Install-GdpiBekci (Join-Path $Hedef 'araclar\bekci.ps1')
    Write-Satir 'Bekci kuruldu: ag degisince otomatik ayar, giris sayfasi korumasi, saatlik saglik kontrolu.' 'Green'
} catch { Write-Satir "Bekci kurulamadi: $($_.Exception.Message). Hizmet bekcisiz (acilista kendisi baslayarak) kurulacak." 'Yellow' }

Write-Host ''
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Hedef 'araclar\oto_baslat.ps1') -Hizmet
exit $LASTEXITCODE
