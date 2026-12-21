# AdaptiveDPI - otomatik baslatici
#
# Bulundugunuz aga gore en uygun ayari OLCEREK secer:
#   1) hedefler.txt'deki tum adresleri, aday DNS sunucularinda cozer; eksiksiz cozen sunucuyu secer
#   2) GoodbyeDPI kapaliyken her adrese TLS ile baglanir (hangileri engelli?)
#   3) Modlari risk sirasina gore dener; engelli adresleri acan ve hicbir seyi bozmayan ilk modu secer
#   4) Sonucu bu ag icin profil olarak kaydeder; ayni aga tekrar baglanildiginda once o denenir
#
# Kapsam (menu 9 ya da parametreler): varsayilan "Otomatik" - atlatma tum sitelere uygulanir; bir mod
# normal siteleri (hedefler.txt'deki [Kontrol] ve acik olan diger adresler) bozuyorsa ayni mod yalnizca
# hedefler.txt'deki alan adlarina (--blacklist) uygulanarak denenir. Boylece toplu aglarda giris
# sayfalari, kurum servisleri ve VPN'ler bozulmadan en genis calisan kapsam secilir.
#
# Yonetici yetkisi GEREKIR. Gunluk: oto_baslat.log
#
# Parametreler:
#   -DryRun      Hicbir seyi durdurmaz/baslatmaz; DNS secimi ve mevcut durumu raporlar (yonetici gerekmez)
#   -Yeniden     Kayitli ag profilini yok sayar, tum modlari bastan dener
#   -TumTrafik   Bu calisma icin kapsam: yalnizca tum siteler (listeye dusmez)
#   -YalnizListe Bu calisma icin kapsam: yalnizca hedefler.txt'deki siteler
#   -PortalAtla  Internet (captive portal) kontrolunu atlar
#   -Hizmet      Secilen ayari Windows hizmeti olarak kurar (Windows acilisinda otomatik baslar).
#                Bosluksuz bir klasorden calismalidir; menu (AdaptiveDPI.cmd) dosyalari C:\AdaptiveDPI'a kopyalar.
#                AdaptiveDPI hizmeti zaten kuruluysa bu parametre olmadan da hizmet guncellenir.

param(
    [switch]$DryRun,
    [switch]$Yeniden,
    [switch]$TumTrafik,
    [switch]$YalnizListe,
    [switch]$PortalAtla,
    [switch]$Hizmet,
    [switch]$Bekci      # bekci.ps1 tarafindan arka planda cagrildi (basarisizlikta eski ayar geri baslatilmaz)
)

. (Join-Path $PSScriptRoot 'ortak.ps1')

$logDosya = Join-Path (Get-GdpiRoot) 'oto_baslat.log'
Limit-GdpiGunluk $logDosya
function Write-Log([string]$s, [string]$Renk = 'Gray') {
    $line = "[$(Get-Date -Format 'HH:mm:ss')] $s"
    Write-Host $line -ForegroundColor $Renk
    Add-Content -Path $logDosya -Value $line -Encoding UTF8
}
function Exit-Hata([string]$s, [int]$Kod = 1) { Write-Log "HATA: $s" 'Red'; exit $Kod }

Add-Content -Path $logDosya -Value "`r`n===== $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') =====" -Encoding UTF8

# --- 0. On kontroller -------------------------------------------------------
if (-not $DryRun -and -not (Test-GdpiAdmin)) { Exit-Hata 'Yonetici olarak calistirin (oto_baslat.cmd bunu kendisi ister).' }
if ($Bekci) { Write-Log 'Bekci tarafindan arka planda baslatildi.' }
$kilit = $null
if (-not $DryRun) {
    $kilit = Enter-GdpiKilit
    if ($null -eq $kilit) { Exit-Hata 'Baska bir AdaptiveDPI ayarlamasi su an calisiyor (menu ya da bekci). Bitmesini bekleyip tekrar deneyin.' 3 }
    # Kullanici kendisi baslattiysa "Durdur" isareti kalkar; bekci yeniden devreye girer.
    if (-not $Bekci) {
        Set-GdpiKullaniciDurdurdu $false
        # Kullanici kendisi ayarladi: bekcinin basarisizlik geri cekilmesini sifirla
        $bd = Read-GdpiBekciDurum
        if ([int]$bd.ArdisikBasarisiz -gt 0 -or $bd.PortalIcinDurduruldu) { $bd.ArdisikBasarisiz = 0; $bd.BasarisizMac = $null; $bd.PortalIcinDurduruldu = $false; Save-GdpiBekciDurum $bd }
    }
    foreach ($s in @(Get-GdpiBilinenSorunlar)) { Write-Log "UYARI: $s" 'Yellow' }
}
$exe = Get-GdpiExe
if (-not (Test-Path $exe)) { Exit-Hata "goodbyedpi.exe bulunamadi: $exe (antivirus silmis olabilir)" }
$exeDizin = Split-Path $exe

# Hizmet modu: -Hizmet verildiyse ya da AdaptiveDPI hizmeti zaten kuruluysa sonuc hizmete yazilir.
$hizmetOnce = Get-GdpiHizmet
$hizmetModu = $false
if (-not $DryRun) {
    if ($hizmetOnce.Var -and -not $hizmetOnce.Bizim) {
        Exit-Hata "Baska bir GoodbyeDPI hizmeti kurulu (durum: $($hizmetOnce.Durum)). Iki kopya cakisir. AdaptiveDPI.cmd menusunden 'Kaldir'i secin ya da service_remove.cmd'yi calistirin."
    }
    $hizmetModu = $Hizmet -or $hizmetOnce.Var
    if ($hizmetModu) {
        $kok = Get-GdpiRoot
        if ($kok -match '\s') { Exit-Hata "Hizmet kurulumu bosluk iceren bir klasorden yapilamaz: $kok. AdaptiveDPI.cmd menusunden 'Kalici kur'u kullanin." }
        if ($hizmetOnce.Var -and $hizmetOnce.Yol -and $hizmetOnce.Yol.IndexOf($kok, [StringComparison]::OrdinalIgnoreCase) -lt 0) {
            Exit-Hata "AdaptiveDPI hizmeti baska bir klasorden kurulu ($($hizmetOnce.Yol)). O klasordeki AdaptiveDPI.cmd'yi kullanin ya da once hizmeti kaldirin."
        }
        Write-Log "Hizmet modu: secilen ayar '$($Global:GdpiHizmetAdi)' hizmetine yazilacak." 'Cyan'
    }
}

try { $hedef = Read-GdpiHedefler } catch { Exit-Hata $_.Exception.Message }
$adlar = @($hedef.Testler | ForEach-Object { $_.Ad })
$kontrolAdlari = @($hedef.Testler | Where-Object { $_.Kontrol } | ForEach-Object { $_.Ad })
$ornekAdlari = @($hedef.Testler | Where-Object { $_.Ornek } | ForEach-Object { $_.Ad })
Write-Log "Hedef listesi: $($adlar.Count) adres, $(@($hedef.Testler | ForEach-Object { $_.Grup } | Sort-Object -Unique).Count) grup."

if (-not $PortalAtla) {
    Write-Log 'Internet baglantisi kontrol ediliyor...'
    if (-not (Test-GdpiInternet)) {
        # GoodbyeDPI'in DNS yonlendirmesi (--dns-addr) blacklist'ten bagimsiz olarak TUM DNS sorgularini
        # yonlendirir. Giris sayfali aglarda (yurt, kafe, otel) oturum acilmadan once bu sorgular disari
        # cikamaz ve giris sayfasinin kendisi acilmaz. Bu yuzden once GoodbyeDPI durdurulup tekrar denenir.
        $acikti = (@(Get-GdpiRunning).Count -gt 0) -or ($hizmetOnce.Var -and $hizmetOnce.Bizim -and $hizmetOnce.Durum -eq 'Running')
        if ($acikti -and -not $DryRun) {
            Write-Log 'Internet testi basarisiz ve GoodbyeDPI acik. Giris sayfasinin acilabilmesi icin GoodbyeDPI durduruluyor...' 'Yellow'
            if ($hizmetOnce.Var -and $hizmetOnce.Bizim) { Stop-GdpiHizmet }
            foreach ($p in @(Get-GdpiRunning)) { try { Stop-Process -Id $p.Id -Force -ErrorAction Stop } catch { } }
            Start-Sleep -Seconds 1
            ipconfig /flushdns | Out-Null
            if (Test-GdpiInternet) {
                Write-Log 'GoodbyeDPI durdurulunca internet geldi; ayar yeniden olculecek.' 'Yellow'
            } else {
                Exit-Hata 'GoodbyeDPI durduruldu. Agin giris sayfasi varsa (or. KYK/GSB yurtlarinda wifi.gsb.gov.tr) simdi tarayicidan oturum acin, sonra tekrar baslatin.'
            }
        } else {
            Exit-Hata 'Internet testi basarisiz. Agin giris sayfasi (captive portal) varsa once tarayicidan oturum acin (or. KYK/GSB yurtlarinda wifi.gsb.gov.tr). (Atlamak icin: -PortalAtla)'
        }
    }
}

$kapsamTercihi = Get-GdpiKapsamTercihi
if ($TumTrafik) { $kapsamTercihi = 'Tum' } elseif ($YalnizListe) { $kapsamTercihi = 'Liste' }
$kapsamMetni = @{ Otomatik = 'tum siteler (normal siteler bozulursa yalnizca liste)'; Tum = 'tum siteler'; Liste = 'yalnizca hedefler.txt' }
Write-Log "Kapsam tercihi: $($kapsamMetni[$kapsamTercihi])"

$ag = Get-GdpiAgKimligi
$profil = $null
$profilKapsami = $null
if ($ag -and $ag.Anahtar) {
    Write-Log "Ag: $($ag.Etiket) (ag gecidi $($ag.Mac), anahtar $($ag.Anahtar))"
    if (-not $Yeniden) {
        $profil = Read-GdpiProfil $ag.Anahtar
        if (-not $profil) {
            $profil = Find-GdpiProfilByMac $ag.Mac
            if ($profil) { Write-Log "  Profil ag gecidi MAC'inden bulundu (kayitli ad: $($profil.Ag))." }
        }
    }
    if ($profil) { Write-Log "Bu ag icin kayitli profil var ($($profil.Tarih)): mod '$($profil.Mod)'. Once o denenecek." 'Cyan' }
    # Profil baska bir kapsam tercihiyle olculduyse (or. surum 0.3.0'dan once hep listeydi) kapsami
    # gecerli degildir: modu yine once denenir, kapsam bastan secilir.
    $pkt = $null; if ($profil -and $profil.PSObject.Properties.Name -contains 'KapsamTercihi') { $pkt = $profil.KapsamTercihi }
    if ($profil -and "$pkt" -ne $kapsamTercihi) { $profilKapsami = $null }
    elseif ($profil) { $profilKapsami = [bool]$profil.Blacklist }
} else {
    Write-Log 'Ag kimligi (ag gecidi MAC) bulunamadi; profil kaydedilmeyecek.' 'Yellow'
}

# --- 1. Calisan kopyayi durdur ----------------------------------------------
function Stop-Gdpi {
    foreach ($p in @(Get-GdpiRunning)) { try { Stop-Process -Id $p.Id -Force -ErrorAction Stop } catch { } }
    for ($i = 0; $i -lt 20 -and @(Get-GdpiRunning).Count -gt 0; $i++) { Start-Sleep -Milliseconds 250 }
    if (@(Get-GdpiRunning).Count -gt 0) { Exit-Hata 'Calisan goodbyedpi.exe durdurulamadi.' }
}
$eskiKomutlar = @()
$eskiHizmetCalisiyordu = $false
if (-not $DryRun -and $hizmetOnce.Var -and $hizmetOnce.Durum -eq 'Running') {
    Write-Log 'AdaptiveDPI hizmeti olcum icin durduruluyor.'
    $eskiHizmetCalisiyordu = $true
    Stop-GdpiHizmet
}
if (@(Get-GdpiRunning).Count -gt 0) {
    if ($DryRun) {
        Write-Log 'UYARI: GoodbyeDPI calisiyor; DRY RUN onu durdurmaz. Asagidaki "mevcut durum" GoodbyeDPI acikken olculmustur.' 'Yellow'
    } else {
        $eskiKomutlar = @(Get-GdpiCommandLines)
        Write-Log "$(@(Get-GdpiRunning).Count) calisan GoodbyeDPI kopyasi bulundu, durduruluyor."
        foreach ($k in $eskiKomutlar) { Write-Log "  eski komut: $k" }
        Stop-Gdpi
        ipconfig /flushdns | Out-Null
    }
}
function Restore-Eski {
    # Bekci yeni bir aga gecildigi icin ayarliyorsa eski ayar baska bir agindir; geri baslatmak yerine
    # kapali birakilir (bekci internet gelince / bir sonraki turda tekrar dener).
    if ($Bekci) { Write-Log 'Bekci modu: eski ayar geri baslatilmadi; GoodbyeDPI kapali.' 'Yellow'; return }
    if ($eskiHizmetCalisiyordu) {
        try { Start-Service $Global:GdpiHizmetAdi -ErrorAction Stop; Write-Log 'Hizmet eski ayariyla geri baslatildi.' 'Yellow' }
        catch { Write-Log "Hizmet geri baslatilamadi: $($_.Exception.Message)" 'Red' }
        return
    }
    foreach ($k in $eskiKomutlar) { if (Start-GdpiCommandLine $k) { Write-Log "Eski ayar geri baslatildi: $k" 'Yellow' } }
}

# --- 2. DNS secimi ----------------------------------------------------------
Write-Log 'DNS sunuculari deneniyor...'
$tablo = @(); $sonuclar = @{}
# Sunucular ayni anda sorgulanir (sonuclar sirali sorguyla ayni, sure en yavas sunucu kadar)
$dnsSonuclari = Invoke-GdpiResolverlerParalel $Global:GdpiDnsV4 $adlar
for ($di = 0; $di -lt @($Global:GdpiDnsV4).Count; $di++) {
    $c = @($Global:GdpiDnsV4)[$di]
    $r = $dnsSonuclari[$di]
    $etiket = "$($c.Ad) $($c.Adres):$($c.Port)"
    $ok = @{}
    if ($r.Yakalaniyor) { Write-Log "  $etiket -> bu port yolda yakalaniyor, elendi" 'Yellow' }
    elseif ($r.Ulasilamadi) { Write-Log "  $etiket -> ulasilamiyor" 'Yellow' }
    else {
        foreach ($n in $adlar) { $ok[$n] = $r.Sonuc[$n].Ok }
        $bozuk = @($adlar | Where-Object { -not $ok[$_] })
        if ($bozuk.Count) { Write-Log "  $etiket -> $($adlar.Count - $bozuk.Count)/$($adlar.Count) (sorunlu: $(($bozuk | ForEach-Object { "$_ [$($r.Sonuc[$_].Aciklama)]" }) -join ', '))" 'Yellow' }
        else { Write-Log "  $etiket -> $($adlar.Count)/$($adlar.Count)" 'Green' }
    }
    $tablo += [pscustomobject]@{ Aday = $etiket; Sonuc = $ok }
    $sonuclar[$etiket] = @{ Aday = $c; Sonuc = $r }
    # Eksiksiz bir sunucu bulunduktan sonra da digerleri sorgulanir: CDN'ler ayni ada sunucuya ve
    # zamana gore farkli (yakin/uzak) IP'ler verir; hepsini test etmek kirilgan modlari eler.
}
$dnsSecim = Select-GdpiDns $tablo $adlar
$v4 = $null
if ($dnsSecim.Secilen) {
    $v4 = $sonuclar[$dnsSecim.Secilen].Aday
    $dnsCevap = $sonuclar[$dnsSecim.Secilen].Sonuc
    $dnsEtiket = "$($v4.Adres):$($v4.Port)"
    Write-Log "Secilen DNS: $($dnsSecim.Secilen)$(if (-not $dnsSecim.Tam) { ' (eksikleri var)' })" 'Green'
} else {
    # Yedek: ag standart disi DNS portlarini kapatmis. GoodbyeDPI DNS yonlendirmesi olmadan, Windows'un
    # DNS'iyle calisir (upstream'in alternative/alternative2/alternative6 betikleri gibi).
    Write-Log 'Hicbir aday DNS sunucusuna ulasilamadi; ag standart disi DNS portlarini engelliyor olabilir.' 'Yellow'
    Write-Log 'YEDEK: GoodbyeDPI DNS yonlendirmesi OLMADAN, Windows''un DNS ayariyla denenecek.' 'Yellow'
    $dnsCevap = Resolve-GdpiSistemDns $adlar
    $cozulen = @($adlar | Where-Object { $dnsCevap.Sonuc[$_].Ok })
    if ($cozulen.Count -eq 0) { Restore-Eski; Exit-Hata 'Windows DNS''i de hicbir adresi cozemedi. Internet baglantinizi kontrol edin; ayrinti icin tani.cmd.' }
    $bozuk = @($adlar | Where-Object { -not $dnsCevap.Sonuc[$_].Ok })
    if ($bozuk.Count) { Write-Log "  Windows DNS: $($cozulen.Count)/$($adlar.Count) (sorunlu: $(($bozuk | ForEach-Object { "$_ [$($dnsCevap.Sonuc[$_].Aciklama)]" }) -join ', '))" 'Yellow' }
    else { Write-Log "  Windows DNS: $($adlar.Count)/$($adlar.Count)" 'Green' }
    # Windows DNS'inin cozemedikleri gercekten yok mu, yoksa ag DNS duzeyinde mi engelliyor? HTTPS (DoH) ile sor.
    $dnsEngelli = @($bozuk | Where-Object { (Invoke-GdpiDohProbe $_).Ok })
    if ($dnsEngelli.Count) {
        Write-Log "  DNS ENGELI: $($dnsEngelli -join ', ') HTTPS uzerinden (DoH) cozuluyor ama bu agin DNS'i cozmuyor." 'Red'
        Write-Log '  Bu agda DNS sunucularina da ulasilamadigi icin GoodbyeDPI bu DNS engelini asamaz; bu adresler acilmayacak.' 'Red'
        Write-Log '  Cozum: Windows ayarlarinda bu ag icin sifreli DNS''i (DNS over HTTPS, or. 1.1.1.1) acin. Giris sayfali aglarda' 'Yellow'
        Write-Log '  bunu oturum ACTIKTAN sonra yapin; aksi halde giris sayfasi acilmayabilir.' 'Yellow'
    }
    $dnsSecim = [pscustomobject]@{ Secilen = $null; Tam = ($bozuk.Count -eq 0); Cozulemeyen = $bozuk }
    $dnsEtiket = 'Windows DNS (yonlendirme yok)'
}
if ($dnsSecim.Cozulemeyen.Count) { Write-Log "  Hicbir sunucunun cozemedigi adresler testten cikarildi: $($dnsSecim.Cozulemeyen -join ', ')" 'Yellow' }

$v6 = $null
if ($v4 -and (Test-GdpiHasGlobalIPv6)) {
    foreach ($c in $Global:GdpiDnsV6) {
        $r = Test-GdpiResolver $c.Adres $c.Port $adlar
        if (-not $r.Yakalaniyor -and -not $r.Ulasilamadi -and @($adlar | Where-Object { $dnsSecim.Cozulemeyen -notcontains $_ -and -not ($r.Sonuc.ContainsKey($_) -and $r.Sonuc[$_].Ok) }).Count -eq 0) {
            $v6 = $c; Write-Log "  IPv6 DNS: $($c.Ad) [$($c.Adres)]:$($c.Port)" 'Green'; break
        }
    }
    if (-not $v6) { Write-Log 'UYARI: IPv6 var ama saglam IPv6 DNS bulunamadi; IPv6 DNS yonlendirmesi kapali.' 'Yellow' }
}

$dnsArgs = @()
if ($v4) { $dnsArgs = @('--dns-addr', $v4.Adres, '--dns-port', "$($v4.Port)") }
if ($v6) { $dnsArgs += @('--dnsv6-addr', $v6.Adres, '--dnsv6-port', "$($v6.Port)") }

# Test edilecek IP'ler: once secilen DNS'in verdikleri, sonra diger sunucularin verdigi FARKLI IP'ler
# (adres basina en fazla 4). CDN eslesmesi sunucuya ve zamana gore degistigi icin (ornek: ayni CDN adi
# bir DNS sunucusunda uzak bir IP'ye, digerinde ag icindeki 5 hop uzaktaki bir onbellek sunucusuna cozuldu) tek
# sunucunun cevabi yaniltici olabilir. Her olcumde ayni IP'ler kullanilir.
$adIpler = @{}
$digerleri = @($sonuclar.Keys | Where-Object { $_ -ne $dnsSecim.Secilen } | ForEach-Object { $sonuclar[$_].Sonuc } |
    Where-Object { -not $_.Yakalaniyor -and -not $_.Ulasilamadi })
$ekIp = 0
foreach ($n in $adlar) {
    if ($dnsSecim.Cozulemeyen -contains $n) { continue }
    $ipler = New-Object System.Collections.Generic.List[string]
    if ($dnsCevap.Sonuc.ContainsKey($n)) { foreach ($ip in @($dnsCevap.Sonuc[$n].Ipler | Select-Object -First 2)) { $ipler.Add($ip) } }
    foreach ($r in $digerleri) {
        if (-not $r.Sonuc.ContainsKey($n)) { continue }
        foreach ($ip in @($r.Sonuc[$n].Ipler)) { if ($ipler.Count -lt 4 -and -not $ipler.Contains($ip)) { $ipler.Add($ip); $ekIp++ } }
    }
    if ($dnsCevap.Sonuc.ContainsKey($n)) { foreach ($ip in @($dnsCevap.Sonuc[$n].Ipler)) { if ($ipler.Count -lt 4 -and -not $ipler.Contains($ip)) { $ipler.Add($ip) } } }
    $adIpler[$n] = $ipler.ToArray()
}
if ($ekIp) { Write-Log "Diger DNS sunucularindan $ekIp farkli CDN IP'si de teste eklendi." }

function Format-Durumlar($d) {
    $gruplar = $hedef.Testler | Group-Object Grup
    foreach ($g in $gruplar) {
        $kapali = @($g.Group | Where-Object { $d.ContainsKey($_.Ad) -and $d[$_.Ad] -ne 'ACIK' } | ForEach-Object {
            $detay = ''
            if ($Global:GdpiSonIpDetay.ContainsKey($_.Ad) -and @($Global:GdpiSonIpDetay[$_.Ad]).Count -gt 1) { $detay = " ($(@($Global:GdpiSonIpDetay[$_.Ad]) -join ' '))" }
            "$($_.Ad)=$($d[$_.Ad])$detay" })
        if ($kapali.Count) { Write-Log "    $($g.Name): $($g.Count - $kapali.Count)/$($g.Count) acik  [$($kapali -join ', ')]" 'Yellow' }
        else { Write-Log "    $($g.Name): $($g.Count)/$($g.Count) acik" }
    }
}

# Blacklist dosyasi: exe klasorune duz ad ile yazilir (bosluklu / Turkce karakterli yol sorunlarini onler)
$blDosyaAdi = 'gdpi_blacklist.txt'
# (Otomatik kapsamda listeye dusulebilecegi icin her zaman yazilir.)
$blArgs = @('--blacklist', $blDosyaAdi)
if (-not $DryRun) { [IO.File]::WriteAllText((Join-Path $exeDizin $blDosyaAdi), (($hedef.Blacklist -join "`n") + "`n"), (New-Object Text.ASCIIEncoding)) }

$modlar = @($Global:GdpiModlar)
if ($profil -and $profil.Mod) { $modlar = @($profil.Mod) + @($modlar | Where-Object { $_ -ne $profil.Mod }) }
$ilkBl = Get-GdpiIlkKapsam $kapsamTercihi

function Start-Mod([string]$Mod, [bool]$Blacklist) {
    $a = @($Mod.Split(' ', [StringSplitOptions]::RemoveEmptyEntries)) + $dnsArgs
    if ($Blacklist) { $a += $blArgs }
    Write-Log "Baslatiliyor: goodbyedpi.exe $($a -join ' ')" 'Cyan'
    Start-Process -FilePath $exe -ArgumentList $a -WorkingDirectory $exeDizin -WindowStyle (Get-GdpiPencereStili) | Out-Null
    Start-Sleep -Seconds 2
    if (@(Get-GdpiRunning).Count -eq 0) { return $false }
    ipconfig /flushdns | Out-Null
    return $true
}
function Test-Mod([string]$Mod, [bool]$Blacklist) {
    if (-not (Start-Mod $Mod $Blacklist)) {
        Write-Log '  goodbyedpi.exe hemen kapandi (WinDivert/antivirus veya blacklist dosyasi okunamadi?)' 'Red'
        return $null
    }
    return (Measure-Deneme $Mod $Blacklist (Invoke-GdpiAdresTesti $adIpler))
}
function Measure-Deneme([string]$Mod, [bool]$Blacklist, $Sonra) {
    $o = Measure-GdpiMod $once $Sonra $kontrolAdlari $ornekAdlari
    Format-Durumlar $Sonra
    Write-Log "  acilan: $($o.Acilan.Count)  bozulan: $($o.Bozulan.Count)  hala engelli: $($o.Kalan.Count)  puan: $($o.Puan)"
    if ($o.Bozulan.Count) { Write-Log "  BOZULAN: $($o.Bozulan -join ', ')" 'Red' }
    return [pscustomobject]@{ Mod = $Mod; Blacklist = $Blacklist; Olcum = $o; Sonra = $Sonra }
}

# --- 3. Kayitli ayar: once dogrudan dene --------------------------------------
# Kayitli mod hedeflerin HEPSINI aciyorsa sonuc, kapaliyken olcum ne cikarsa ciksin "Tam"dir (hicbir sey
# bozulmamis, hicbiri engelli kalmamis): kapaliyken olcum (engelli siteler zaman asimi beklettigi icin
# en yavas adim) atlanir, engelli adresler profilden alinir. Degilse GoodbyeDPI durdurulur, kapaliyken
# olcum yapilir ve bu deneme o olcumle eskisi gibi degerlendirilir (yalnizca olcum sirasi degisir).
$once = $null
$profilDenemesi = $null
$pBl = $ilkBl; if ($null -ne $profilKapsami) { $pBl = $profilKapsami }
if (-not $DryRun -and $profil -and $profil.Mod) {
    Write-Log 'Kayitli ayar dogrudan deneniyor...'
    if (Start-Mod $profil.Mod $pBl) {
        $ps = Invoke-GdpiAdresTesti $adIpler
        $profilDenemesi = [pscustomobject]@{ Basladi = $true; Sonra = $ps }
        if (Test-GdpiHepsiAcik $ps) {
            $kayitliEngelli = @()
            foreach ($a in 'Acilan', 'HalaEngelli') { if ($profil.PSObject.Properties.Name -contains $a) { $kayitliEngelli += @($profil.$a | Where-Object { $_ }) } }
            $once = ConvertTo-GdpiTahminiOnce $ps $kayitliEngelli
            Write-Log '  Kayitli ayar tum adresleri acti; GoodbyeDPI kapaliyken olcum gerekmedi (engelli adresler kayittan).' 'Green'
        } else {
            Write-Log '  Kayitli ayar bazi adresleri acmadi; GoodbyeDPI kapaliyken olcum yapilip sonuc ona gore degerlendirilecek.' 'Yellow'
            Stop-Gdpi
            ipconfig /flushdns | Out-Null
        }
    } else {
        Write-Log '  goodbyedpi.exe hemen kapandi (WinDivert/antivirus veya blacklist dosyasi okunamadi?)' 'Red'
        $profilDenemesi = [pscustomobject]@{ Basladi = $false; Sonra = $null }
    }
}

# --- 4. GoodbyeDPI kapaliyken olcum -------------------------------------------
if ($null -eq $once) {
    $baslik = 'GoodbyeDPI kapaliyken adresler olculuyor'
    if ($DryRun -and @(Get-GdpiRunning).Count) { $baslik = 'Mevcut durum olculuyor (GoodbyeDPI ACIK)' }
    Write-Log "$baslik..."
    $once = Invoke-GdpiAdresTesti $adIpler
    Format-Durumlar $once
}
$engelli = @($once.Keys | Where-Object { $once[$_] -ne 'ACIK' -and $once[$_] -ne 'DNS_YOK' })

if ($DryRun) {
    Write-Log "DRY RUN - denenecek ilk komut: goodbyedpi.exe $($modlar[0]) $($dnsArgs -join ' ') $(if ($pBl) { $blArgs -join ' ' })" 'Cyan'
    exit 0
}

# --- 5. Modlari dene --------------------------------------------------------
if ($engelli.Count -eq 0) {
    Write-Log 'Bu agda listedeki adreslerin hicbiri engelli degil. GoodbyeDPI yine de DNS korumasi icin ilk modla baslatiliyor.' 'Green'
}

$denemeler = @()
$secilen = $null
$denenen = @{}          # "mod|bl" -> olcum (ya da $null: exe hemen kapandi)
function Invoke-Deneme([string]$Mod, [bool]$Bl, [bool]$KabulYeterli = $false) {
    $anahtar = "$Mod|$Bl"
    if ($denenen.ContainsKey($anahtar)) { return $null }
    $d = Test-Mod $Mod $Bl
    $denenen[$anahtar] = $(if ($d) { $d.Olcum } else { $null })
    if ($d) { $script:denemeler += $d; if ($d.Olcum.Tam -or ($KabulYeterli -and $d.Olcum.Yeterli)) { return $d } }
    Stop-Gdpi
    return $null
}
# 0) Kayitli profilin modu ve (gecerliyse) kapsami: yukarida denendi, burada degerlendirilir.
# Kayitli ayar zorunlu siteleri aciyorsa yeterli (hizli baslangic); ornek siteler icin aramaya girilmez.
# (Kabul edilip o sirada durdurulmussa asagida "secilen mod calismiyorsa" adiminda yeniden baslatilir.)
if ($profilDenemesi) {
    if ($profilDenemesi.Basladi) {
        $d = Measure-Deneme $profil.Mod $pBl $profilDenemesi.Sonra
        $denenen["$($profil.Mod)|$pBl"] = $d.Olcum
        $denemeler += $d
        if ($d.Olcum.Tam -or $d.Olcum.Yeterli) { $secilen = $d }
        elseif (@(Get-GdpiRunning).Count) { Stop-Gdpi }
    } else {
        $denenen["$($profil.Mod)|$pBl"] = $null
    }
}
# 1) Tum modlar tercih edilen ilk kapsamla (Otomatik/Tum: tum siteler)
if (-not $secilen) {
    foreach ($mod in $modlar) { $secilen = Invoke-Deneme $mod $ilkBl; if ($secilen) { break } }
}
# 2) Otomatik: hicbir mod tum sitelerde temiz degilse, normal siteleri bozan modlar yalnizca listeyle
# (Tum sitelerde temiz calisan bir mod varsa -ornek siteleri acmasa bile- listeye dusulmez.)
if (-not $secilen -and $kapsamTercihi -eq 'Otomatik' -and @($denemeler | Where-Object { -not $_.Blacklist -and $_.Olcum.Yeterli }).Count -eq 0) {
    $listeyle = @($modlar | Where-Object { Test-GdpiListeyleDene $kapsamTercihi $denenen["$_|False"] })
    if ($listeyle.Count) {
        Write-Log 'Hicbir mod tum sitelerde normal siteleri bozmadan calismadi; yalnizca hedefler.txt ile deneniyor.' 'Yellow'
        foreach ($mod in $listeyle) { $secilen = Invoke-Deneme $mod $true; if ($secilen) { break } }
    }
}

# Blacklist saglama kontrolu: hicbir mod hicbir seyi acamadiysa, blacklist dosyasi okunmuyor olabilir.
if (-not $secilen -and $kapsamTercihi -eq 'Liste' -and $engelli.Count -gt 0 -and @($denemeler | Where-Object { $_.Olcum.Acilan.Count -gt 0 }).Count -eq 0) {
    Write-Log 'Hicbir mod engelleri acamadi. Blacklist dosyasinin okunmadigi ihtimaline karsi tum trafik modu deneniyor...' 'Yellow'
    $d = Test-Mod $modlar[0] $false
    if ($d) {
        $denemeler += $d
        if ($d.Olcum.Acilan.Count -gt 0) { Write-Log 'UYARI: Tum trafik modunda acildi; blacklist bu sistemde calismiyor olabilir.' 'Yellow' }
    }
    if (-not ($d -and $d.Olcum.Tam)) { Stop-Gdpi } else { $secilen = $d }
}

if (-not $secilen) { $secilen = Select-GdpiMod $denemeler }
if (-not $secilen) {
    Stop-Gdpi
    Restore-Eski
    Exit-Hata 'Hicbir mod engelli adresleri acamadi. tani.cmd raporunu inceleyin veya hedefleri kontrol edin.' 2
}

# Secilen mod su an calismiyorsa (daha sonraki bir mod denendiyse) yeniden baslat
if (@(Get-GdpiRunning).Count -eq 0) {
    if (-not (Start-Mod $secilen.Mod $secilen.Blacklist)) { Restore-Eski; Exit-Hata 'Secilen mod baslatilamadi.' }
}

# --- 5. Hizmete yaz (hizmet modunda) ---------------------------------------
# Hizmetin calisma klasoru System32 oldugu icin blacklist tam yol ile verilir.
function Get-ModArgumanlari($Secim) {
    $a = @($Secim.Mod.Split(' ', [StringSplitOptions]::RemoveEmptyEntries)) + $dnsArgs
    if ($Secim.Blacklist) { $a += @('--blacklist', (Join-Path $exeDizin $blDosyaAdi)) }
    return $a
}
$calismaSekli = 'pencere'
if ($hizmetModu) {
    Stop-Gdpi
    # WinDivert surucusu baska bir GoodbyeDPI klasorunden kayitliysa (or. eski Masaustu kopyasi) kaydi sil;
    # hizmet ilk acilista surucuyu bu klasorden yeniden kaydeder. Baska programlarin WinDivert'ine dokunulmaz.
    $surucu = Get-GdpiWinDivertYollari
    $yabanci = @($surucu.Keys | Where-Object {
        $y = ConvertFrom-GdpiSurucuYolu $surucu[$_]
        $y -and $y.IndexOf($exeDizin, [StringComparison]::OrdinalIgnoreCase) -lt 0 -and (Test-Path (Join-Path (Split-Path $y) 'goodbyedpi.exe'))
    })
    if ($yabanci.Count) {
        foreach ($k in $yabanci) { Write-Log "  WinDivert surucusu baska klasorden kayitli: $($surucu[$k]) - kayit yenilenecek" }
        Remove-GdpiWinDivert
    }
    try {
        $komut = Install-GdpiHizmet $exe (Get-ModArgumanlari $secilen) "$($secilen.Mod) / DNS $dnsEtiket"
        Write-Log "Hizmet kuruldu ve baslatildi: $komut" 'Green'
        ipconfig /flushdns | Out-Null
        Start-Sleep -Seconds 1
        # Hizmetle ayni sonucun alindigini dogrula (blacklist tam yolu, surucu kaydi vb.)
        Write-Log 'Hizmet calisirken adresler yeniden olculuyor...'
        $ho = $null
        for ($tekrar = 0; $tekrar -lt 2; $tekrar++) {
            if ($tekrar) { Write-Log '  Hizmetle olcum zayif cikti; bir kez daha olculuyor...' 'Yellow'; Start-Sleep -Seconds 2 }
            $hz = Invoke-GdpiAdresTesti $adIpler
            $ho = Measure-GdpiMod $once $hz $kontrolAdlari $ornekAdlari
            Format-Durumlar $hz
            if (Test-GdpiHizmetOlcumuKabul $secilen.Olcum $ho $ornekAdlari) { break }
        }
        if (-not (Test-GdpiHizmetOlcumuKabul $secilen.Olcum $ho $ornekAdlari)) {
            throw "hizmetle olcum pencere modundakinden kotu (acilan $($ho.Acilan.Count)/$($secilen.Olcum.Acilan.Count), bozulan $($ho.Bozulan.Count))"
        }
        $calismaSekli = 'hizmet'
        Save-GdpiHizmetKaydi ([ordered]@{
            Tarih = (Get-Date -Format 'yyyy-MM-dd HH:mm'); Ag = $(if ($ag) { $ag.Etiket }); AgGecidiMac = $(if ($ag) { $ag.Mac })
            Mod = $secilen.Mod; DnsV4 = $dnsEtiket; Komut = $komut
        })
    } catch {
        Write-Log "Hizmet kurulamadi: $($_.Exception.Message)" 'Red'
        if ($Bekci -and (Get-GdpiHizmet).Bizim) {
            # Arka planda pencere moduna dusulemez (bekci yalnizca hizmeti yonetir); hizmet bu ayarla
            # acik kalir, kayit yazilir ki bekci her turda yeniden denemesin. Saglik kontrolu izler.
            Write-Log 'Bekci modu: hizmet bu ayarla acik birakildi (olcum pencere modundan zayif).' 'Yellow'
            if ((Get-GdpiHizmet).Durum -ne 'Running') { try { Start-Service $Global:GdpiHizmetAdi -ErrorAction Stop } catch { } }
            $calismaSekli = 'hizmet'
            Save-GdpiHizmetKaydi ([ordered]@{
                Tarih = (Get-Date -Format 'yyyy-MM-dd HH:mm'); Ag = $(if ($ag) { $ag.Etiket }); AgGecidiMac = $(if ($ag) { $ag.Mac })
                Mod = $secilen.Mod; DnsV4 = $dnsEtiket; Komut = (Get-GdpiHizmet).Yol
            })
        } elseif ($Bekci) {
            Exit-Hata 'Bekci modu: hizmet kurulamadi; pencere moduna gecilmedi.'
        } else {
            try { Remove-GdpiHizmet } catch { Write-Log "  $($_.Exception.Message)" 'Red' }
            Write-Log 'Bu oturum icin pencere modunda baslatiliyor; kalici kurulum YAPILMADI.' 'Yellow'
            if (-not (Start-Mod $secilen.Mod $secilen.Blacklist)) { Exit-Hata 'Secilen mod baslatilamadi.' }
        }
    }
}

# --- 6. Profili kaydet ve ozetle --------------------------------------------
if ($ag -and $ag.Anahtar) {
    Save-GdpiProfil $ag.Anahtar ([ordered]@{
        Surum = $Global:GdpiProfilSurumu; Tarih = (Get-Date -Format 'yyyy-MM-dd HH:mm'); Ag = $ag.Etiket; AgGecidiMac = $ag.Mac
        DnsV4 = $dnsEtiket; DnsV6 = $(if ($v6) { "[$($v6.Adres)]:$($v6.Port)" } else { $null })
        Mod = $secilen.Mod; Blacklist = $secilen.Blacklist; KapsamTercihi = $kapsamTercihi
        Acilan = $secilen.Olcum.Acilan; HalaEngelli = $secilen.Olcum.Kalan
    })
    Write-Log "Ag profili kaydedildi: $(Get-GdpiProfilYolu $ag.Anahtar)"
}

$kapsam = 'yalnizca hedefler.txt''deki siteler'
if (-not $secilen.Blacklist) { $kapsam = 'tum siteler' }
Write-Log ''
Write-Log "TAMAM. GoodbyeDPI calisiyor ($calismaSekli). Mod: $($secilen.Mod)  DNS: $dnsEtiket  Kapsam: $kapsam" 'Green'
if ($secilen.Olcum.Acilan.Count) { Write-Log "  Acilan: $($secilen.Olcum.Acilan -join ', ')" 'Green' }
if ($secilen.Olcum.Kalan.Count) { Write-Log "  Hala engelli: $($secilen.Olcum.Kalan -join ', ')" 'Yellow' }
if ($secilen.Blacklist -and $kapsamTercihi -eq 'Otomatik') {
    Write-Log '  Not: Bu agda tum siteler kapsami normal siteleri bozdugu icin yalnizca hedefler.txt''deki siteler acilir.' 'Yellow'
    Write-Log '       Baska bir engelli siteyi eklemek icin menuden 7''yi secin.' 'Yellow'
} elseif ($secilen.Blacklist) {
    Write-Log '  Not: Kapsam "yalnizca liste": listede olmayan engelli siteler acilmaz. Menuden 9 ile degistirilebilir.'
}
Write-Log '  Testler TLS baglantisi seviyesindedir; lutfen asil uygulamada (Discord, Roblox...) da kontrol edin.'
if ($calismaSekli -eq 'hizmet') {
    if (Test-GdpiBekciKurulu) {
        Write-Log '  Bekci acik: Windows acilisinda internet testinden sonra baslatir, ag degisince yeniden ayarlar,'
        Write-Log '  giris sayfali aglarda oturum acilana kadar durdurur. Ayrinti: bekci.log'
    } else {
        Write-Log '  Hizmet Windows acilisinda otomatik baslar. Bu ayar BU AG icin olculdu; baska bir aga gectiginizde'
        Write-Log '  AdaptiveDPI menusunden 2 (Bu ag icin bastan ayarla) secenegini kullanin.'
    }
} else {
    Write-Log '  GoodbyeDPI penceresini kapatirsaniz devre disi kalir.'
}
exit 0
