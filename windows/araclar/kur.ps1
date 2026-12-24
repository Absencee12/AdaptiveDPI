# AdaptiveDPI - ilk kurulum veya mevcut kurulumun yerinde guncellenmesi.
# 0 basari, 1 hazirlik hatasi, 3 mesgul, 5 geri alindi, 6 geri alma tamamlanamadi.
param([string]$Hedef, [string]$Kaynak, [string]$Surum)
. (Join-Path $PSScriptRoot 'ortak.ps1')
$ErrorActionPreference = 'Stop'
$kilit = $null
$kod = 1

function Test-KurulumPaketi {
    if ($Hedef -match '\s' -or -not $Hedef -or $Hedef -eq [IO.Path]::GetPathRoot($Hedef).TrimEnd('\')) { throw 'Kurulum yolu gecersiz.' }
    if ((Test-Path -LiteralPath $Hedef) -and $Kaynak -ine $Hedef -and
        -not (Test-Path -LiteralPath (Join-Path $Hedef $Global:GdpiKurulumIsaretDosyasi)) -and
        @(Get-ChildItem -LiteralPath $Hedef -Force).Count) { throw 'Hedef klasor AdaptiveDPI kurulumu degil.' }
    $mimari = if ([Environment]::Is64BitOperatingSystem) { 'x86_64' } else { 'x86' }
    $surucu = if ($mimari -eq 'x86_64') { 'WinDivert64.sys' } else { 'WinDivert32.sys' }
    foreach ($z in 'araclar\ortak.ps1','araclar\oto_baslat.ps1','araclar\arayuz.ps1','araclar\bekci.ps1',
        'araclar\kur.ps1','araclar\guncelle.ps1','AdaptiveDPI.cmd','hedefler.txt',
        "$mimari\goodbyedpi.exe","$mimari\WinDivert.dll","$mimari\$surucu") {
        if (-not [IO.File]::Exists((Join-Path $Kaynak $z))) { throw "Paket eksik: $z" }
    }
    $ortak = [IO.File]::ReadAllText((Join-Path $Kaynak 'araclar\ortak.ps1'))
    if ($ortak.Contains('moduller\')) {
        foreach ($ad in 'Hedef','Ag','Olcum','Profil','Gunluk','Guncelleme','Hizmet','Bekci','Kurulum') {
            if (-not [IO.File]::Exists((Join-Path $Kaynak "araclar\moduller\$ad.ps1"))) { throw "Eksik modul: $ad" }
        }
    }
    foreach ($f in Get-ChildItem -LiteralPath (Join-Path $Kaynak 'araclar') -Recurse -File -Filter '*.ps1') {
        $hata = $null
        [void][Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$hata)
        if ($hata.Count) { throw "Paket betigi okunamadi: $($f.Name)" }
    }
}

try {
    if (-not (Test-GdpiAdmin)) { throw 'Kurulum icin yonetici gerekir.' }
    if (-not $Hedef) { $Hedef = $Global:GdpiKurulumDizini }
    if (-not $Kaynak) { $Kaynak = Get-GdpiRoot }
    if (-not $Surum) { $Surum = $Global:GdpiSurum }
    $Hedef = [IO.Path]::GetFullPath($Hedef).TrimEnd('\')
    $Kaynak = (Resolve-Path -LiteralPath $Kaynak).Path.TrimEnd('\')
    $kilit = Enter-GdpiKilit
    if (-not $kilit) { $kod = 3; throw 'Su an baska bir islem suruyor.' }
    Test-KurulumPaketi
    $h = Get-GdpiHizmet
    if ($h.Var -and (-not $h.Bizim -or (ConvertTo-GdpiKurulumKoku $h.Yol) -ine $Hedef)) { throw 'Kurulu hizmet baska bir kopyaya ait.' }
    if ($h.Var -and $h.Durum -notin 'Running','Stopped') { throw 'Hizmet gecis durumunda. Tekrar deneyin.' }
    $gorev = Get-GdpiBekciGorevDurumu
    if ($gorev -eq 'Bilinmiyor') { throw 'Bekci okunamadi.' }
    $bekciEkle = ($gorev -eq 'Yok' -and (-not $h.Var -or -not $PSBoundParameters.ContainsKey('Kaynak')))
    $kullaniciDurdurdu = Test-GdpiKullaniciDurdurdu
    $calismali = -not $kullaniciDurdurdu -and (-not $h.Var -or $h.Durum -eq 'Running')
    if (@(Get-GdpiRunning).Count -gt [int]($h.Durum -eq 'Running')) { throw 'Once pencere modundaki GoodbyeDPI kopyalarini kapatin.' }
    $plan = @(New-GdpiPaketPlani $Kaynak $Hedef $Surum)
    $yeniDizinler = @(Get-GdpiEksikPaketDizinleri $Hedef $plan)
    $ekler = @($Global:GdpiKisayollar) + @((Get-GdpiHizmetKaydiYolu),(Get-GdpiBekciDurumYolu),
        (Join-Path $Hedef 'x86\gdpi_blacklist.txt'),(Join-Path $Hedef 'x86_64\gdpi_blacklist.txt'))
    if (-not $h.Var) {
        # Ilk kurulum sirasinda baslatici da dosya yazabilir.
        foreach ($ad in 'oto_baslat.log','oto_baslat.log.1','bekci.log','bekci.log.1') { $ekler += Join-Path $Hedef $ad }
        $agOnce = Get-GdpiAgKimligi
        if ($agOnce -and $agOnce.Anahtar) { $ekler += Get-GdpiProfilYolu $agOnce.Anahtar }
    }
    $kod = Invoke-GdpiPaketIslemi $plan $h $ekler {
        if ($h.Durum -eq 'Running') { Stop-GdpiHizmet }
    } {
        foreach ($l in $Global:GdpiKisayollar) { New-GdpiKisayol $l $Hedef }
        if ($bekciEkle) { Install-GdpiBekci (Join-Path $Hedef 'araclar\bekci.ps1') }
        if ($h.Var) {
            # Guncelleme tercihleri ve calisan konfigurasyonu degistirmez.
            if ($calismali) { Start-GdpiHizmet }
        } else {
            if ($kullaniciDurdurdu) { throw 'Hizmet kullanici tarafindan durdurulmus. Once Baslat secin.' }
            & (Join-Path $Hedef 'araclar\oto_baslat.ps1') -Hizmet -Kurulum
            if ($LASTEXITCODE -ne 0) { throw "Hizmet ayarlanamadi (kod $LASTEXITCODE)." }
        }
        $son = Get-GdpiHizmet
        $beklenen = if ($calismali) { 'Running' } else { 'Stopped' }
        if (-not $son.Bizim -or $son.Durum -ne $beklenen -or (Get-GdpiKuruluKok) -ine $Hedef) {
            throw 'Kalici hizmet dogrulanamadi.'
        }
    } {
        if ((Get-GdpiHizmet).Bizim) { Stop-GdpiHizmet }
        if ($bekciEkle) { Remove-GdpiBekci }
        if (-not $h.Var -and (Get-GdpiHizmet).Bizim) { Remove-GdpiHizmet }
    } {
        Restore-GdpiHizmet $h
        Remove-GdpiBosPaketDizinleri $yeniDizinler
    }
    if ($kod -eq 0) { Write-Host "Kurulum tamamlandi: $Hedef ($Surum). Hizmet: $((Get-GdpiHizmet).Durum)" -ForegroundColor Green }
} catch {
    Write-Host "Kurulum tamamlanamadi: $($_.Exception.Message)" -ForegroundColor Red
    if ($kod -eq 0) { $kod = 1 }
} finally {
    if ($kilit) { $kilit.ReleaseMutex(); $kilit.Dispose() }
}
$durum = if ($kod -eq 0) { (Get-GdpiHizmet).Durum } else { 'Hata' }
Write-GdpiIslemSonucu 'kur' $kod $durum
exit $kod
