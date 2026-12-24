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
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $yol @Argumanlar | ForEach-Object { Write-Host $_ }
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
        $gorevDurumu = Get-GdpiBekciGorevDurumu
        if (Test-GdpiKullaniciDurdurdu) { Write-Renkli '  Bekçi   : bekliyor - siz durdurdunuz; 1 ile başlatana kadar kapalı kalır' 'Yellow' }
        elseif ($gorevDurumu -eq 'Bilinmiyor') { Write-Renkli '  Bekçi   : görev durumu doğrulanamadı.' 'Yellow' }
        elseif ($gorevDurumu -eq 'DevreDisi') { Write-Renkli '  Bekçi   : devre dışı. Otomatik başlatma kapalı.' 'Yellow' }
        elseif ($gorevDurumu -eq 'Etkin') {
            $bd = Read-GdpiBekciDurum
            $ek = ''
            if ($bd.PortalIcinDurduruldu) { $ek = ' - internet yok, giriş sayfasında oturum açmanız bekleniyor' }
            Write-Renkli "  Bekçi   : açık (ağ değişimi, giriş sayfası, sağlık kontrolü)$ek"
        } else { Write-Renkli '  Bekçi   : kurulu değil - 3 ile kurulur (ağ değişince otomatik ayar)' 'Yellow' }
    }
    foreach ($s in @(Get-GdpiBilinenSorunlar)) { Write-Renkli "  SORUN   : $s" 'Red' }

    if (Get-GdpiGuncellemeIzni) {
        $g = Get-GdpiSonSurum -YalnizOnbellek
        if ($g -and $g.Dogrulandi -and $g.Yeni) { Write-Renkli "  GÜNCELLEME: AdaptiveDPI $($g.Surum) çıktı (sizdeki $($Global:GdpiSurum)). Güncellemek için 11." 'Cyan' }
    }

    $calisma = Get-CalismaKoku
    if ($calisma -ne $kok) {
        Write-Renkli "  NOT     : Kalıcı kurulum $calisma klasöründe; 1, 2, 6-10 orada çalışır." 'Yellow'
        Write-Renkli "            3 kurulu kopyayı bu klasördeki sürümle günceller." 'Yellow'
    }
    Write-Host ''
}

# --- İşlemler -----------------------------------------------------------------
function Invoke-Durdur {
    try {
        [void](Stop-GdpiKullanici)
        Write-Renkli 'AdaptiveDPI durduruldu. Başlat seçeneğini kullanana kadar kapalı kalır.' 'Green'
    } catch { Write-Renkli "Durdurulamadı: $($_.Exception.Message)" 'Red' }
}

function Invoke-KaliciKur {
    $h = Get-GdpiHizmet
    if ($h.Var -and -not $h.Bizim) {
        Write-Renkli 'Başka bir GoodbyeDPI hizmeti kurulu (örneğin upstream service_install betiği). İkisi birlikte çalışamaz.' 'Yellow'
        if (-not (Read-Onay 'Eski hizmet kaldırılsın mı?')) { return }
        if (-not (Invoke-Kaldir -Sessiz -DigerHizmet)) { return }
    }

    $hedef = $Global:GdpiKurulumDizini

    Write-Renkli "AdaptiveDPI şu klasöre kopyalanıp Windows hizmeti olarak kurulacak: $hedef"
    if ($h.Bizim) { Write-Renkli 'Mevcut ağ ayarları, durdurma tercihi ve devre dışı bırakılmış bekçi görevi korunur.' 'DarkGray' }
    else { Write-Renkli 'Bekçi görevi etkin olduğunda uygulama ağ değişikliklerini izler ve oturum açılmasını bekler.' 'DarkGray' }
    if ($kok -ine $hedef -and (Test-Path $hedef) -and -not (Test-Path (Join-Path $hedef $Global:GdpiKurulumIsaretDosyasi)) -and @(Get-ChildItem $hedef -Force).Count) {
        Write-Renkli "HATA: $hedef zaten var ve AdaptiveDPI'a ait değil. Klasörü boşaltın veya başka bir adla değiştirin." 'Red'
        return
    }
    if (-not (Read-Onay 'Devam edilsin mi?')) { return }

    Write-Host ''
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $kok 'araclar\kur.ps1') -Hedef $hedef
    if ($LASTEXITCODE -ne 0) { Write-Renkli (Get-GdpiIslemHatasi $LASTEXITCODE) 'Red'; return }
    Write-Host ''
    Write-Renkli "Bundan sonra menüyü Başlat menüsündeki AdaptiveDPI kısayolundan ya da $hedef\AdaptiveDPI.cmd ile açın." 'Cyan'
    if ($kok -ine $hedef) { Write-Renkli 'İndirdiğiniz klasörü artık silebilirsiniz.' 'Cyan' }
}

function Invoke-Kaldir([switch]$Sessiz, [switch]$DigerHizmet) {
    if (-not $Sessiz) {
        $DigerHizmet = (Get-GdpiHizmet).Var -and -not (Get-GdpiHizmet).Bizim
        if ($DigerHizmet) { Write-Renkli 'Başka bir uygulamanın GoodbyeDPI hizmeti kaldırılacak.' 'Yellow' }
        else { Write-Renkli 'AdaptiveDPI hizmeti, bekçi, bu kuruluma ait sürücü kaydı ve kısayollar kaldırılacak.' }
        if (-not (Read-Onay 'Devam edilsin mi?')) { return }
    }
    try {
        foreach ($s in (Uninstall-GdpiKurulum -DigerHizmet:$DigerHizmet)) { Write-Renkli $s 'Green' }
    } catch {
        Write-Renkli "Kaldırma tamamlanamadı: $($_.Exception.Message)" 'Red'
        if ($Sessiz) { return $false }
        return
    }
    if ($Sessiz) { return $true }
    if ($DigerHizmet) { return }

    $hedef = $Global:GdpiKurulumDizini
    if (Test-Path (Join-Path $hedef $Global:GdpiKurulumIsaretDosyasi)) {
        if ($kok.TrimEnd('\') -ieq $hedef.TrimEnd('\')) {
            Write-Renkli "Kurulum klasörü ($hedef) şu an kullanımda; menüyü kapattıktan sonra elle silebilirsiniz." 'Yellow'
        } elseif (Read-Onay "Kurulum klasörü ($hedef) de silinsin mi?") {
            try { Remove-GdpiKurulumKlasoru $hedef; Write-Renkli 'Kurulum klasörü silindi.' 'Green' }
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
    $site = ConvertTo-GdpiAlanAdi (Read-Host 'Site')
    if (-not $site) { Write-Renkli 'Geçerli bir site adresi yazın.' 'Yellow'; return }
    Write-Host ''
    $kod = Invoke-Betik 'site_kontrol.ps1' @('-Site', $site)
    if ($kod -eq 10) {
        Write-Host ''
        Write-Renkli 'Site listeye eklenip bu ağ için yeniden ayarlanabilir: bu siteyi de açan bir mod aranır (1-2 dakika,' 'Cyan'
        Write-Renkli 'bu sırada bağlantılar kısa süre kesilebilir). Açan mod bulunamazsa mevcut ayar korunur.' 'Cyan'
        if (Read-Onay 'Eklensin ve yeniden ayarlansın mı?') { [void](Invoke-Betik 'site_kontrol.ps1' @('-Site', $site, '-Ekle')) }
    }
}

# Güncellemeyi indirir, doğrular, kurar. Başarılıysa menü yeni sürümle yeniden açılır (bu pencere
# eski kodla çalışıyor). Kalıcı kurulum yoksa (menü indirilen klasörden) indirme sayfası açılır.
function Install-Guncelleme($G) {
    $kurulu = Get-GdpiKuruluKok
    if (-not $kurulu) {
        Write-Renkli 'Kalıcı kurulum yok (menü indirilen klasörden çalışıyor). Yeni sürümü indirme sayfasından alın.' 'Yellow'
        if ($G.Url -and (Read-Onay 'İndirme sayfası tarayıcıda açılsın mı?')) { Start-Process $G.Url }
        return
    }
    Write-Host ''
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $kurulu 'araclar\guncelle.ps1') -Hedef $kurulu
    $kod = $LASTEXITCODE
    if ($kod -eq 0) {
        Write-Host ''
        Write-Renkli 'Menü yeni sürümle yeniden açılıyor...' 'Cyan'
        Start-Sleep -Seconds 2
        Start-Process -FilePath (Join-Path $kurulu 'AdaptiveDPI.cmd') -ArgumentList '/konsol' -WorkingDirectory $kurulu
        exit 0
    }
    if ($kod -eq 2) { Write-Renkli 'Yeni sürüm yok.'; return }
    if ($kod -notin 0,20) { Write-Renkli (Get-GdpiIslemHatasi $kod) 'Red'; return }
    if ($kod -eq 20 -and $G.Url -and (Read-Onay 'Sürüm sayfası tarayıcıda açılsın mı?')) { Start-Process $G.Url }
}

function Invoke-Guncelleme {
    Write-Renkli "Kurulu sürüm: $($Global:GdpiSurum)"
    Write-Renkli 'GitHub kontrol ediliyor...' 'DarkGray'
    $g = Get-GdpiSonSurum -Zorla
    if (-not $g) {
        Write-Renkli 'Yayımlanmış bir sürüm bulunamadı ya da GitHub''a ulaşılamadı.' 'Yellow'
    } elseif (-not $g.Dogrulandi) {
        Write-Renkli "Sürüm doğrulanamadı. Son başarılı kontrol: $(Get-GdpiSonKontrolMetni $g)." 'Yellow'
    } elseif ($g.Yeni) {
        Write-Renkli "Yeni sürüm var: $($g.Surum)" 'Green'
        if (Read-Onay 'Şimdi güncellensin mi?') { Install-Guncelleme $g }
    } else {
        Write-Renkli "Güncel (GitHub'daki son sürüm: $($g.Surum))." 'Green'
    }
    Write-Host ''
    $acik = Get-GdpiGuncellemeIzni
    $durum = 'KAPALI'; if ($acik) { $durum = 'açık' }
    if (Read-Onay "Menü açılınca yeni sürüm kontrolü şu an $durum. Değiştirilsin mi?") {
        Set-GdpiAyar 'GuncellemeKontrolu' (-not $acik)
        Write-Renkli "Açılışta kontrol: $(if (-not $acik) { 'açık' } else { 'kapalı' })" 'Green'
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
    if (Test-GdpiKullaniciDurdurdu) { Write-Renkli 'Başlat seçeneğini kullandığınızda uygulanacak.'; return }
    if (Read-Onay 'Bu ağ için şimdi yeniden ayarlansın mı? (değişiklik ancak böyle geçerli olur)') {
        [void](Invoke-Betik 'oto_baslat.ps1' @('-Yeniden'))
    }
}

# --- Döngü --------------------------------------------------------------------
if (-not (Test-GdpiAdmin)) { Write-Renkli 'Menü yönetici olarak çalışmalı. AdaptiveDPI.cmd ile açın.' 'Red'; Wait-Tus; exit 1 }

# Yeni sürüm varsa açılışta sorulur (günde en fazla bir GitHub isteği; 11 ile kapatılabilir).
# "Hayır" denen sürüm bir daha sorulmaz; durum ekranında görünmeye devam eder.
if (Get-GdpiGuncellemeIzni) {
    $g = Get-GdpiSonSurum
    if (Test-GdpiGuncellemeSorulsun $true $g (Get-GdpiAyar 'AtlananSurum' '')) {
        Clear-Host
        Write-Renkli "Yeni sürüm çıktı: AdaptiveDPI $($g.Surum) (sizdeki $($Global:GdpiSurum))." 'Cyan'
        Write-Renkli 'Güncelleme indirilir, doğrulanır ve kurulur; site listeniz ve ağ ayarlarınız korunur.' 'DarkGray'
        Write-Renkli 'Bu sırada bağlantılar kısa süre kesilebilir.' 'DarkGray'
        Write-Host ''
        if (Read-Onay 'Güncellemek ister misiniz?') { Install-Guncelleme $g; Wait-Tus }
        else {
            Set-GdpiAyar 'AtlananSurum' $g.Surum
            Write-Renkli 'Bu sürüm bir daha sorulmayacak; istediğinizde menüden 11 ile güncelleyebilirsiniz.' 'DarkGray'
            Start-Sleep -Seconds 2
        }
    }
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
