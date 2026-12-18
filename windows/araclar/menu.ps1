# AdaptiveDPI - ana menü (AdaptiveDPI.cmd tarafından yönetici olarak açılır)
#
# Not: Bu dosya Türkçe karakter içerdiği için UTF-8 (BOM'lu) kaydedilmelidir; Windows PowerShell 5.1
# BOM'suz UTF-8'i yanlış okur. Diğer .ps1 dosyaları bilerek yalnızca ASCII'dir.

. (Join-Path $PSScriptRoot 'ortak.ps1')

$kok = Get-GdpiRoot
$Host.UI.RawUI.WindowTitle = "AdaptiveDPI $($Global:GdpiSurum)"

function Write-Renkli([string]$s, [string]$Renk = 'Gray') { Write-Host $s -ForegroundColor $Renk }

# Kalıcı kurulum başka bir klasördeyse (örn. menü indirilen klasörden açıldı) ayar işlemleri o kopyada
# yapılır: iki kopya aynı hizmeti yönetemez. 3 (Kalıcı kur) ise kurulu kopyayı bu klasörden günceller.
function Get-CalismaKoku {
    $h = Get-GdpiHizmet
    if ($h.Bizim) {
        $k = ConvertTo-GdpiKurulumKoku $h.Yol
        if ($k -and $k.TrimEnd('\') -ine $kok.TrimEnd('\') -and (Test-Path (Join-Path $k 'araclar\oto_baslat.ps1'))) { return $k }
    }
    return $kok
}

function Invoke-Betik([string]$Ad, [string[]]$Argumanlar = @()) {
    $calisma = Get-CalismaKoku
    if ($calisma -ne $kok) { Write-Renkli "Kalıcı kurulumdaki kopya kullanılıyor: $calisma" 'DarkGray' }
    $yol = Join-Path $calisma "araclar\$Ad"
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $yol @Argumanlar
    $kod = $LASTEXITCODE
    if ($kod -ne 0 -and $kod -lt 10) {   # 10+ : site_kontrol sonuc kodlari, hata degil
        Write-Host ''
        Write-Renkli "İşlem tamamlanamadı (kod $kod). Ayrıntı: $(Join-Path $calisma 'oto_baslat.log') (menüde 8)" 'Red'
    }
    return $kod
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
        if ($pr) {
            $kp = 'tüm siteler'; if ($pr.Blacklist) { $kp = 'yalnızca liste' }
            $ek = "kayıtlı ayar: $($pr.Mod), $kp ($($pr.Tarih))"
        }
        Write-Renkli "  Ağ      : $($ag.Etiket) - $ek"
        if ($h.Var -and $h.Bizim) {
            $k = Read-GdpiHizmetKaydi
            if ($k -and $k.AgGecidiMac -and $k.AgGecidiMac -ne $ag.Mac) {
                $ne = "Bu ağda sorun varsa 2'yi seçin."
                if (Test-GdpiBekciKurulu) { $ne = 'Bekçi birkaç dakika içinde bu ağ için ayarlayacak.' }
                Write-Renkli "  UYARI   : Hizmet başka bir ağ için ayarlanmıştı ($($k.Ag)). $ne" 'Yellow'
            }
        }
    } else { Write-Renkli '  Ağ      : bağlantı yok' 'Yellow' }

    if ($h.Var -and $h.Bizim) {
        if (Test-GdpiKullaniciDurdurdu) { Write-Renkli '  Bekçi   : bekliyor - siz durdurdunuz; 1, 2 veya 3 seçene kadar başlatmaz' 'Yellow' }
        elseif (Test-GdpiBekciKurulu) {
            $bd = Read-GdpiBekciDurum
            $ek = ''
            if ($bd.PortalIcinDurduruldu) { $ek = ' - internet yok, giriş sayfasında oturum açmanız bekleniyor' }
            Write-Renkli "  Bekçi   : açık (ağ değişimi, giriş sayfası, sağlık kontrolü)$ek"
        } else { Write-Renkli '  Bekçi   : kurulu değil - 3 ile kurulur (ağ değişince otomatik ayar)' 'Yellow' }
    }
    foreach ($s in @(Get-GdpiBilinenSorunlar)) { Write-Renkli "  SORUN   : $s" 'Red' }

    if (Get-GdpiGuncellemeIzni) {
        $g = Get-GdpiSonSurum
        if ($g -and $g.Yeni) { Write-Renkli "  GÜNCELLEME: AdaptiveDPI $($g.Surum) çıktı (sizdeki $($Global:GdpiSurum)). İndirme sayfası için 11." 'Cyan' }
    }

    $calisma = Get-CalismaKoku
    if ($calisma -ne $kok) {
        Write-Renkli "  NOT     : Kalıcı kurulum $calisma klasöründe; 1, 2, 6-10 orada çalışır." 'Yellow'
        Write-Renkli "            3 kurulu kopyayı bu klasördeki sürümle günceller." 'Yellow'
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
    if (Test-GdpiKilitMesgul) { Write-Renkli 'Şu an bir ayarlama çalışıyor (bekçi ya da başka bir pencere). Biraz bekleyip tekrar deneyin.' 'Yellow'; return }
    # Önce işaret: bekçi bu arada çalışırsa yeniden başlatmasın
    Set-GdpiKullaniciDurdurdu $true
    if (Stop-Hepsi) { Write-Renkli 'GoodbyeDPI durduruldu.' 'Green' } else { Write-Renkli 'Bazı goodbyedpi.exe kopyaları durdurulamadı.' 'Red' }
    $h = Get-GdpiHizmet
    if ($h.Var) {
        if (Test-GdpiBekciKurulu) { Write-Renkli 'Bekçi, siz 1, 2 veya 3 seçene kadar GoodbyeDPI''ı yeniden başlatmayacak (Windows yeniden başlasa bile).' }
        else { Write-Renkli 'Not: Kalıcı hizmet bir sonraki Windows açılışında yine başlar. Tamamen kaldırmak için 5''i seçin.' }
    }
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
        Install-Bekci $hedef
        [void](Invoke-Betik 'oto_baslat.ps1' @('-Hizmet'))
        return
    }

    Write-Renkli "AdaptiveDPI şu klasöre kopyalanıp Windows hizmeti olarak kurulacak: $hedef"
    Write-Renkli 'Bu klasörden (indirdiğiniz yerden) hizmet kurulmaz; çünkü taşınabilir, silinebilir veya OneDrive ile senkronize olabilir.' 'DarkGray'
    Write-Renkli 'Bir bekçi görevi de kurulur: ağ değişince bu ağ için yeniden ayarlar; giriş sayfalı ağlarda (KYK/GSB yurtları,' 'DarkGray'
    Write-Renkli 'kafe, otel) internet yoksa GoodbyeDPI''ı durdurur ve oturum açtıktan sonra yeniden başlatır.' 'DarkGray'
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

    Install-Bekci $hedef
    Write-Host ''
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $hedef 'araclar\oto_baslat.ps1') -Hizmet
    Write-Host ''
    Write-Renkli "Bundan sonra menüyü Başlat menüsündeki AdaptiveDPI kısayolundan ya da $hedef\AdaptiveDPI.cmd ile açın." 'Cyan'
    Write-Renkli 'İndirdiğiniz klasörü artık silebilirsiniz.' 'Cyan'
}

function Install-Bekci([string]$Hedef) {
    # Hizmetten ÖNCE kurulur: hizmet böylece "elle başlat" olarak oluşturulur ve açılışta bekçiyi bekler.
    try {
        Install-GdpiBekci (Join-Path $Hedef 'araclar\bekci.ps1')
        Write-Renkli 'Bekçi kuruldu: ağ değişince otomatik ayar, giriş sayfası koruması, saatlik sağlık kontrolü.' 'Green'
    } catch { Write-Renkli "Bekçi kurulamadı: $($_.Exception.Message). Hizmet bekçisiz (açılışta kendisi başlayarak) kurulacak." 'Yellow' }
}

function Invoke-Kaldir([switch]$Sessiz) {
    if (-not $Sessiz) {
        Write-Renkli 'GoodbyeDPI hizmeti, bekçi, WinDivert sürücü kaydı ve Başlat menüsü kısayolu kaldırılacak.'
        if (-not (Read-Onay 'Devam edilsin mi?')) { return }
    }
    # Bekçi önce: kaldırma sırasında hizmeti yeniden başlatmasın
    Remove-GdpiBekci
    foreach ($y in (Get-GdpiBekciDurumYolu), (Get-GdpiDurdurmaIsaretiYolu)) { if (Test-Path $y) { Remove-Item $y -Force } }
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
    $y = Join-Path (Get-CalismaKoku) 'hedefler.txt'
    Write-Renkli 'Not Defteri açılıyor. Kaydedip kapattıktan sonra değişikliklerin geçerli olması için 2''yi seçin.'
    Start-Process notepad.exe -ArgumentList "`"$y`"" -Wait
    try { $h = Read-GdpiHedefler $y; Write-Renkli "Liste geçerli: $(@($h.Testler).Count) test adresi, $(@($h.Blacklist).Count) atlatma kuralı." 'Green' }
    catch { Write-Renkli "Listede hata var: $($_.Exception.Message)" 'Red' }
}

$kapsamAdlari = @{ Otomatik = 'Tüm siteler (sorun olursa yalnızca liste)'; Tum = 'Tüm siteler (her zaman)'; Liste = 'Yalnızca listedeki siteler' }

function Invoke-SiteKontrol {
    Write-Renkli 'Açılmayan sitenin adresini yazın (örnek: www.site.com ya da https://site.com/sayfa).'
    $site = (Read-Host 'Site').Trim()
    if (-not $site) { return }
    Write-Host ''
    $kod = Invoke-Betik 'site_kontrol.ps1' @('-Site', $site)
    if ($kod -eq 10) {
        Write-Host ''
        Write-Renkli 'Site listeye eklenip bu ağ için yeniden ayarlanabilir: bu siteyi de açan bir mod aranır (1-2 dakika,' 'Cyan'
        Write-Renkli 'bu sırada bağlantılar kısa süre kesilebilir). Açan mod bulunamazsa mevcut ayar korunur.' 'Cyan'
        if (Read-Onay 'Eklensin ve yeniden ayarlansın mı?') { [void](Invoke-Betik 'site_kontrol.ps1' @('-Site', $site, '-Ekle')) }
    }
}

function Invoke-Guncelleme {
    Write-Renkli "Kurulu sürüm: $($Global:GdpiSurum)"
    Write-Renkli 'GitHub kontrol ediliyor...' 'DarkGray'
    $g = Get-GdpiSonSurum -Zorla
    if (-not $g) {
        Write-Renkli 'Yayımlanmış bir sürüm bulunamadı ya da GitHub''a ulaşılamadı.' 'Yellow'
    } elseif ($g.Yeni) {
        Write-Renkli "Yeni sürüm var: $($g.Surum)" 'Green'
        Write-Renkli 'Güncellemek için: indirme sayfasından ZIP''i indirip açın, içindeki AdaptiveDPI.cmd''de 3''ü seçin' 'DarkGray'
        Write-Renkli '(kurulu kopya güncellenir; site listeniz ve ağ ayarlarınız korunur).' 'DarkGray'
        if (Read-Onay 'İndirme sayfası tarayıcıda açılsın mı?') { Start-Process $g.Url }
    } else {
        Write-Renkli "Güncel (GitHub'daki son sürüm: $($g.Surum))." 'Green'
    }
    Write-Host ''
    $acik = [bool](Get-GdpiGuncellemeIzni)
    $durum = 'KAPALI'; if ($acik) { $durum = 'açık' }
    if (Read-Onay "Menü açılışındaki otomatik kontrol şu an $durum. Değiştirilsin mi?") {
        Set-GdpiAyar 'GuncellemeKontrolu' (-not $acik)
        Write-Renkli "Otomatik kontrol: $(if (-not $acik) { 'açık' } else { 'kapalı' })" 'Green'
    }
}

function Invoke-KapsamDegistir {
    Write-Renkli "Şu anki kapsam: $($kapsamAdlari[(Get-GdpiKapsamTercihi)])"
    Write-Host ''
    Write-Host '  1. Tüm siteler, sorun olursa yalnızca liste (önerilen)'
    Write-Renkli '     Engelli tüm siteler açılır. Bir ağda normal siteler bozulursa (bazı okul/yurt ağları)' 'DarkGray'
    Write-Renkli '     o ağda kendiliğinden yalnızca hedefler.txt''deki sitelere geçer.' 'DarkGray'
    Write-Host '  2. Tüm siteler (her zaman)'
    Write-Host '  3. Yalnızca listedeki siteler (hedefler.txt; en güvenli, toplu ağlar için)'
    Write-Host ''
    $s = (Read-Host 'Seçiminiz (boş: değiştirme)').Trim()
    $yeni = @{ '1' = 'Otomatik'; '2' = 'Tum'; '3' = 'Liste' }[$s]
    if (-not $yeni) { return }
    Set-GdpiKapsamTercihi $yeni
    Write-Renkli "Kapsam: $($kapsamAdlari[$yeni])" 'Green'
    if (Read-Onay 'Bu ağ için şimdi yeniden ayarlansın mı? (değişiklik ancak böyle geçerli olur)') {
        [void](Invoke-Betik 'oto_baslat.ps1' @('-Yeniden'))
    }
}

# --- Döngü --------------------------------------------------------------------
if (-not (Test-GdpiAdmin)) { Write-Renkli 'Menü yönetici olarak çalışmalı. AdaptiveDPI.cmd ile açın.' 'Red'; Wait-Tus; exit 1 }

# Güncelleme kontrolü: yalnızca bir kez sorulur; cevap 11 ile değiştirilebilir.
if ($null -eq (Get-GdpiGuncellemeIzni)) {
    Clear-Host
    Write-Renkli 'Yeni AdaptiveDPI sürümleri çıktığında menüde haber verilsin mi?' 'Cyan'
    Write-Renkli 'Menü açılınca günde en fazla bir kez GitHub''dan yalnızca son sürüm numarası okunur.' 'DarkGray'
    Write-Renkli 'Hiçbir şey otomatik indirilmez veya kurulmaz. Sonradan menüdeki 11 ile değiştirebilirsiniz.' 'DarkGray'
    Write-Host ''
    Set-GdpiAyar 'GuncellemeKontrolu' (Read-Onay 'Güncelleme kontrolü açılsın mı?')
}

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
    Write-Host "  9. Kapsam: $($kapsamAdlari[(Get-GdpiKapsamTercihi)]) (değiştir)"
    Write-Host ' 10. Bir site açılmıyor (kontrol et, gerekirse listeye ekle)'
    Write-Host ' 11. Güncelleme kontrolü'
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
            $l = Join-Path (Get-CalismaKoku) 'oto_baslat.log'
            if (Test-Path $l) { Start-Process notepad.exe -ArgumentList "`"$l`"" } else { Write-Renkli 'Henüz günlük yok.'; Wait-Tus }
        }
        '9' { Invoke-KapsamDegistir; Wait-Tus }
        '10' { Invoke-SiteKontrol; Wait-Tus }
        '11' { Invoke-Guncelleme; Wait-Tus }
        '0' { exit 0 }
        default { }
    }
}
