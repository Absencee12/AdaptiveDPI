# AdaptiveDPI - ana menü (AdaptiveDPI.cmd tarafından yönetici olarak açılır)
#
# Not: Bu dosya Türkçe karakter içerdiği için UTF-8 (BOM'lu) kaydedilmelidir; Windows PowerShell 5.1
# BOM'suz UTF-8'i yanlış okur. Diğer .ps1 dosyaları bilerek yalnızca ASCII'dir.

. (Join-Path $PSScriptRoot 'ortak.ps1')

$kok = Get-GdpiRoot
$Host.UI.RawUI.WindowTitle = "AdaptiveDPI $($Global:GdpiSurum)"

function Write-Renkli([string]$s, [string]$Renk = 'Gray') { Write-Host $s -ForegroundColor $Renk }

function Invoke-Betik([string]$Ad, [string[]]$Argumanlar = @()) {
    $yol = Join-Path $PSScriptRoot $Ad
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $yol @Argumanlar
    return $LASTEXITCODE
}

function Read-Onay([string]$Soru) {
    $c = Read-Host "$Soru (E/H)"
    return ($c -match '^\s*[eEyY]')
}

function Wait-Tus { Write-Host ''; [void](Read-Host 'Menüye dönmek için Enter''a basın') }

# --- Durum ------------------------------------------------------------------
function Show-Durum {
    Clear-Host
    Write-Renkli "AdaptiveDPI $($Global:GdpiSurum)" 'Cyan'
    Write-Renkli "Klasör: $kok" 'DarkGray'
    Write-Host ''

    $h = Get-GdpiHizmet
    $p = @(Get-GdpiRunning)
    if ($h.Var -and $h.Bizim -and $h.Durum -eq 'Running') { Write-Renkli '  Durum   : AÇIK (kalıcı hizmet)' 'Green' }
    elseif ($p.Count) { Write-Renkli "  Durum   : AÇIK (pencere modu, $($p.Count) kopya)" 'Green' }
    else { Write-Renkli '  Durum   : KAPALI' 'Yellow' }

    if (-not $h.Var) { Write-Renkli '  Hizmet  : kurulu değil' }
    elseif ($h.Bizim) { Write-Renkli "  Hizmet  : kurulu ($($h.Durum), başlangıç: $($h.Baslangic))" }
    else { Write-Renkli "  Hizmet  : BAŞKA bir GoodbyeDPI hizmeti kurulu ($($h.Durum)) - önce 5 ile kaldırın" 'Red' }

    $ag = Get-GdpiAgKimligi
    if ($ag -and $ag.Anahtar) {
        $pr = Read-GdpiProfil $ag.Anahtar
        $ek = 'kayıtlı ayar yok, ilk açılışta ölçülecek'
        if ($pr) { $ek = "kayıtlı ayar: $($pr.Mod) ($($pr.Tarih))" }
        Write-Renkli "  Ağ      : $($ag.Etiket) - $ek"
        if ($h.Var -and $h.Bizim) {
            $k = Read-GdpiHizmetKaydi
            if ($k -and $k.AgGecidiMac -and $k.AgGecidiMac -ne $ag.Mac) {
                Write-Renkli "  UYARI   : Hizmet başka bir ağ için ayarlanmıştı ($($k.Ag)). Bu ağda sorun varsa 2'yi seçin." 'Yellow'
            }
        }
    } else { Write-Renkli '  Ağ      : bağlantı yok' 'Yellow' }

    if ($h.Var -and $h.Bizim -and $h.Yol -and $h.Yol.IndexOf($kok, [StringComparison]::OrdinalIgnoreCase) -lt 0) {
        Write-Renkli "  NOT     : Kalıcı kurulum başka bir klasörde. Ayar için oradaki AdaptiveDPI.cmd'yi kullanın:" 'Yellow'
        Write-Renkli "            $($h.Yol)" 'Yellow'
    }
    Write-Host ''
}

# --- İşlemler -----------------------------------------------------------------
function Stop-Hepsi {
    $h = Get-GdpiHizmet
    if ($h.Var -and $h.Durum -ne 'Stopped') { Stop-GdpiHizmet }
    foreach ($p in @(Get-GdpiRunning)) { try { Stop-Process -Id $p.Id -Force -ErrorAction Stop } catch { } }
    for ($i = 0; $i -lt 20 -and @(Get-GdpiRunning).Count -gt 0; $i++) { Start-Sleep -Milliseconds 250 }
    ipconfig /flushdns | Out-Null
    return (@(Get-GdpiRunning).Count -eq 0)
}

function Invoke-Durdur {
    if (Stop-Hepsi) { Write-Renkli 'GoodbyeDPI durduruldu.' 'Green' } else { Write-Renkli 'Bazı goodbyedpi.exe kopyaları durdurulamadı.' 'Red' }
    $h = Get-GdpiHizmet
    if ($h.Var) { Write-Renkli 'Not: Kalıcı hizmet bir sonraki Windows açılışında yine başlar. Tamamen kaldırmak için 5''i seçin.' }
}

function Invoke-KaliciKur {
    $h = Get-GdpiHizmet
    if ($h.Var -and -not $h.Bizim) {
        Write-Renkli 'Başka bir GoodbyeDPI hizmeti kurulu (örneğin upstream service_install betiği). İkisi birlikte çalışamaz.' 'Yellow'
        if (-not (Read-Onay 'Eski hizmet kaldırılsın mı?')) { return }
        Invoke-Kaldir -Sessiz
    }

    $hedef = $Global:GdpiKurulumDizini
    if ($kok.TrimEnd('\') -ieq $hedef.TrimEnd('\')) {
        [void](Invoke-Betik 'oto_baslat.ps1' @('-Hizmet'))
        return
    }

    Write-Renkli "AdaptiveDPI şu klasöre kopyalanıp Windows hizmeti olarak kurulacak: $hedef"
    Write-Renkli 'Bu klasörden (indirdiğiniz yerden) hizmet kurulmaz; çünkü taşınabilir, silinebilir veya OneDrive ile senkronize olabilir.' 'DarkGray'
    Write-Renkli 'Giriş sayfalı ağlarda (KYK/GSB yurtları, kafe, otel): hizmet açıkken giriş sayfası açılmayabilir.' 'Yellow'
    Write-Renkli 'Öyle olursa menüden 4 (Durdur) ile durdurun, oturum açın, sonra 1 ile yeniden başlatın.' 'Yellow'
    if ((Test-Path $hedef) -and -not (Test-Path (Join-Path $hedef $Global:GdpiKurulumIsaretDosyasi)) -and @(Get-ChildItem $hedef -Force).Count) {
        Write-Renkli "HATA: $hedef zaten var ve AdaptiveDPI'a ait değil. Klasörü boşaltın veya başka bir adla değiştirin." 'Red'
        return
    }
    if (-not (Read-Onay 'Devam edilsin mi?')) { return }

    # Kopyalanacak dosyalar exe çalışırken üzerine yazılamaz
    if (-not (Stop-Hepsi)) { Write-Renkli 'Çalışan goodbyedpi.exe durdurulamadı.' 'Red'; return }

    New-Item -ItemType Directory -Force -Path $hedef | Out-Null
    $hedefListe = Join-Path $hedef 'hedefler.txt'
    $listeKorundu = $false
    foreach ($o in @('AdaptiveDPI.cmd', 'oto_baslat.cmd', 'tani.cmd', 'hedefler.txt', 'araclar', 'x86', 'x86_64', 'licenses')) {
        $kaynak = Join-Path $kok $o
        if (-not (Test-Path $kaynak)) { continue }
        if ($o -eq 'hedefler.txt' -and (Test-Path $hedefListe)) {
            if ((Get-FileHash $kaynak).Hash -ne (Get-FileHash $hedefListe).Hash) { $listeKorundu = $true }
            continue
        }
        Copy-Item -Path $kaynak -Destination $hedef -Recurse -Force
    }
    if (-not (Test-Path (Join-Path $hedef 'x86_64\goodbyedpi.exe')) -and -not (Test-Path (Join-Path $hedef 'x86\goodbyedpi.exe'))) {
        Write-Renkli 'HATA: goodbyedpi.exe kopyalanamadı (antivirüs silmiş olabilir).' 'Red'; return
    }
    Set-Content -Path (Join-Path $hedef $Global:GdpiKurulumIsaretDosyasi) -Value "AdaptiveDPI $($Global:GdpiSurum) $(Get-Date -Format 'yyyy-MM-dd HH:mm')" -Encoding ASCII
    if ($listeKorundu) { Write-Renkli "Not: $hedefListe zaten vardı ve farklıydı; sizin düzenlemeleriniz kaybolmasın diye KORUNDU." 'Yellow' }

    # Başlat menüsü kısayolu
    try {
        $lnk = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\AdaptiveDPI.lnk'
        $sc = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
        $sc.TargetPath = Join-Path $hedef 'AdaptiveDPI.cmd'
        $sc.WorkingDirectory = $hedef
        $sc.Description = 'AdaptiveDPI menüsü'
        $sc.Save()
        Write-Renkli 'Başlat menüsüne "AdaptiveDPI" kısayolu eklendi.' 'Green'
    } catch { Write-Renkli "Başlat menüsü kısayolu oluşturulamadı: $($_.Exception.Message)" 'Yellow' }

    Write-Host ''
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $hedef 'araclar\oto_baslat.ps1') -Hizmet
    Write-Host ''
    Write-Renkli "Bundan sonra menüyü Başlat menüsündeki AdaptiveDPI kısayolundan ya da $hedef\AdaptiveDPI.cmd ile açın." 'Cyan'
    Write-Renkli 'İndirdiğiniz klasörü artık silebilirsiniz.' 'Cyan'
}

function Invoke-Kaldir([switch]$Sessiz) {
    if (-not $Sessiz) {
        Write-Renkli 'GoodbyeDPI hizmeti, WinDivert sürücü kaydı ve Başlat menüsü kısayolu kaldırılacak.'
        if (-not (Read-Onay 'Devam edilsin mi?')) { return }
    }
    [void](Stop-Hepsi)
    try { Remove-GdpiHizmet; Write-Renkli 'Hizmet kaldırıldı (ya da zaten yoktu).' 'Green' } catch { Write-Renkli $_.Exception.Message 'Red' }
    Remove-GdpiWinDivert
    Write-Renkli 'WinDivert sürücü kaydı kaldırıldı.' 'Green'
    $k = Get-GdpiHizmetKaydiYolu; if (Test-Path $k) { Remove-Item $k -Force }
    $lnk = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\AdaptiveDPI.lnk'
    if (Test-Path $lnk) { Remove-Item $lnk -Force }
    if ($Sessiz) { return }

    $hedef = $Global:GdpiKurulumDizini
    if (Test-Path (Join-Path $hedef $Global:GdpiKurulumIsaretDosyasi)) {
        if ($kok.TrimEnd('\') -ieq $hedef.TrimEnd('\')) {
            Write-Renkli "Kurulum klasörü ($hedef) şu an kullanımda; menüyü kapattıktan sonra elle silebilirsiniz." 'Yellow'
        } elseif (Read-Onay "Kurulum klasörü ($hedef) de silinsin mi?") {
            try { Remove-Item $hedef -Recurse -Force -ErrorAction Stop; Write-Renkli 'Kurulum klasörü silindi.' 'Green' }
            catch { Write-Renkli "Silinemedi: $($_.Exception.Message)" 'Red' }
        }
    }
    Write-Renkli "Ağ profilleri $($Global:GdpiVeriDizini) altında duruyor (küçük dosyalar; isterseniz silebilirsiniz)." 'DarkGray'
}

function Invoke-HedefDuzenle {
    $y = Join-Path $kok 'hedefler.txt'
    Write-Renkli 'Not Defteri açılıyor. Kaydedip kapattıktan sonra değişikliklerin geçerli olması için 2''yi seçin.'
    Start-Process notepad.exe -ArgumentList "`"$y`"" -Wait
    try { $h = Read-GdpiHedefler $y; Write-Renkli "Liste geçerli: $(@($h.Testler).Count) test adresi, $(@($h.Blacklist).Count) atlatma kuralı." 'Green' }
    catch { Write-Renkli "Listede hata var: $($_.Exception.Message)" 'Red' }
}

# --- Döngü --------------------------------------------------------------------
if (-not (Test-GdpiAdmin)) { Write-Renkli 'Menü yönetici olarak çalışmalı. AdaptiveDPI.cmd ile açın.' 'Red'; Wait-Tus; exit 1 }

while ($true) {
    Show-Durum
    Write-Host '  1. Başlat (bu ağ için kayıtlı ayarla ya da ölçerek)'
    Write-Host '  2. Bu ağ için baştan ayarla (tüm modları yeniden dene)'
    Write-Host '  3. Kalıcı kur (Windows açılışında otomatik başlasın)'
    Write-Host '  4. Durdur'
    Write-Host '  5. Kaldır (hizmet ve sürücü kaydı)'
    Write-Host '  6. Tanı raporu (hiçbir ayarı değiştirmez)'
    Write-Host '  7. Site listesini düzenle (hedefler.txt)'
    Write-Host '  8. Günlüğü aç'
    Write-Host '  0. Çıkış'
    Write-Host ''
    $s = Read-Host 'Seçiminiz'
    Write-Host ''
    switch ($s.Trim()) {
        '1' { [void](Invoke-Betik 'oto_baslat.ps1'); Wait-Tus }
        '2' { [void](Invoke-Betik 'oto_baslat.ps1' @('-Yeniden')); Wait-Tus }
        '3' { Invoke-KaliciKur; Wait-Tus }
        '4' { Invoke-Durdur; Wait-Tus }
        '5' { Invoke-Kaldir; Wait-Tus }
        '6' { [void](Invoke-Betik 'tani.ps1'); Wait-Tus }
        '7' { Invoke-HedefDuzenle; Wait-Tus }
        '8' {
            $l = Join-Path $kok 'oto_baslat.log'
            if (Test-Path $l) { Start-Process notepad.exe -ArgumentList "`"$l`"" } else { Write-Renkli 'Henüz günlük yok.'; Wait-Tus }
        }
        '0' { exit 0 }
        default { }
    }
}
