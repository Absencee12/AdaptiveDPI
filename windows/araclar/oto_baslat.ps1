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
    [switch]$Bekci,     # mevcut hizmet icin otomatik bakim
    [switch]$Kurulum   # kurucu kilit altinda ilk yapilandirmayi istiyor
)

. (Join-Path $PSScriptRoot 'ortak.ps1')

$logDosya = Join-Path (Get-GdpiRoot) 'oto_baslat.log'
if (-not $DryRun) { Limit-GdpiGunluk $logDosya }
function Write-Log([string]$s, [string]$Renk = 'Gray') {
    $line = "[$(Get-Date -Format 'HH:mm:ss')] $s"
    Write-Host $line -ForegroundColor $Renk
    if (-not $DryRun) { Add-Content -LiteralPath $logDosya -Value $line -Encoding UTF8 }
}
function Exit-Hata([string]$s, [int]$Kod = 1) {
    Write-Log "HATA: $s" 'Red'
    Write-GdpiIslemSonucu 'oto_baslat' $Kod 'Hata'
    exit $Kod
}

if (-not $DryRun) { Add-Content -LiteralPath $logDosya -Value "`r`n===== $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') =====" -Encoding UTF8 }

# --- 0. On kontroller -------------------------------------------------------
if ($TumTrafik -and $YalnizListe) { Exit-Hata 'Iki farkli kapsam ayni anda kullanilamaz.' }
if (-not $DryRun -and -not (Test-GdpiAdmin)) { Exit-Hata 'Yonetici olarak calistirin (oto_baslat.cmd bunu kendisi ister).' }
if ($Bekci) { Write-Log 'Bekci tarafindan arka planda baslatildi.' }
$kilit = $null
$geriAl = $false
$denemeIslem = $null
$oncekiDosyalar = @()
try {
    if (-not $DryRun) {
        $kilit = Enter-GdpiKilit
        if ($null -eq $kilit) { Exit-Hata 'Baska bir AdaptiveDPI ayarlamasi su an calisiyor (menu ya da bekci). Bitmesini bekleyip tekrar deneyin.' 3 }
        # Kullanici kendisi baslattiysa "Durdur" isareti kalkar; bekci yeniden devreye girer.
        if (($Bekci -or $Yeniden -or $Kurulum) -and (Test-GdpiKullaniciDurdurdu)) {
            Exit-Hata 'Kullanici durdurdu. Devam etmek icin once Baslat secin.' 3
        }
        if (-not ($Bekci -or $Yeniden -or $Kurulum)) {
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
        if ($Bekci -and -not $hizmetOnce.Bizim) { Exit-Hata 'Bekci icin etkin kurulum bulunamadi.' }
        if ($hizmetOnce.Var -and -not $hizmetOnce.Bizim) {
            Exit-Hata "Baska bir GoodbyeDPI hizmeti kurulu (durum: $($hizmetOnce.Durum)). Iki kopya cakisir. AdaptiveDPI.cmd menusunden 'Kaldir'i secin ya da service_remove.cmd'yi calistirin."
        }
        $hizmetModu = $Hizmet -or $hizmetOnce.Var
        if ($hizmetModu) {
            $kok = Get-GdpiRoot
            if ($kok -match '\s') { Exit-Hata "Hizmet kurulumu bosluk iceren bir klasorden yapilamaz: $kok. AdaptiveDPI.cmd menusunden 'Kalici kur'u kullanin." }
            if ($hizmetOnce.Var -and (ConvertTo-GdpiKurulumKoku $hizmetOnce.Yol) -ine $kok) {
                Exit-Hata "AdaptiveDPI hizmeti baska bir klasorden kurulu ($($hizmetOnce.Yol)). O klasordeki AdaptiveDPI.cmd'yi kullanin ya da once hizmeti kaldirin."
            }
            Write-Log "Hizmet modu: secilen ayar '$($Global:GdpiHizmetAdi)' hizmetine yazilacak." 'Cyan'
        }
    }

    try { $hedef = Read-GdpiHedefler } catch { Exit-Hata $_.Exception.Message }
    $adlar = @($hedef.Testler | ForEach-Object { $_.Ad })
    if (-not $adlar.Count) { Exit-Hata 'Olculecek hedef yok.' }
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
                Write-Log 'Internet testi basarisiz ve AdaptiveDPI acik. Giris sayfasinin acilabilmesi icin AdaptiveDPI durduruluyor...' 'Yellow'
                if ($hizmetOnce.Var -and $hizmetOnce.Bizim) { Stop-GdpiHizmet }
                Stop-GdpiPencereIslemleri
                Start-Sleep -Seconds 1
                ipconfig /flushdns | Out-Null
                if (Test-GdpiInternet) {
                    Write-Log 'AdaptiveDPI durdurulunca internet geldi; ayar yeniden olculecek.' 'Yellow'
                } else {
                    if ($hizmetOnce.Bizim) {
                        $bd = Read-GdpiBekciDurum; $bd.PortalIcinDurduruldu = $true; Save-GdpiBekciDurum $bd
                    }
                    Exit-Hata 'AdaptiveDPI durduruldu. Agin giris sayfasi varsa (or. KYK/GSB yurtlarinda wifi.gsb.gov.tr) simdi tarayicidan oturum acin, sonra tekrar baslatin.'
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
        Write-Log "Ag: $($ag.Etiket) (ag gecidi kayitli)"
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
        if ($profil -and "$pkt" -eq $kapsamTercihi -and $profil.PSObject.Properties['Blacklist']) {
            $profilKapsami = Get-GdpiIlkKapsam $kapsamTercihi $profil.Blacklist
        }
    } else {
        Write-Log 'Ag kimligi (ag gecidi MAC) bulunamadi; profil kaydedilmeyecek.' 'Yellow'
    }

    # --- 1. Calisan kopyayi durdur ----------------------------------------------
    $eskiKomutlar = @()
    $blDosyaAdi = 'gdpi_blacklist.txt'
    if (-not $DryRun) {
        $yollar = @((Join-Path $exeDizin $blDosyaAdi), (Get-GdpiHizmetKaydiYolu))
        if ($ag -and $ag.Anahtar) { $yollar += Get-GdpiProfilYolu $ag.Anahtar }
        $oncekiDosyalar = @(Get-GdpiDosyaDurumu $yollar)
        $geriAl = $true
    }
    if (-not $DryRun -and $hizmetOnce.Var -and $hizmetOnce.Durum -eq 'Running') {
        Write-Log 'AdaptiveDPI hizmeti olcum icin durduruluyor.'
        Stop-GdpiHizmet
    }
    if (@(Get-GdpiRunning).Count -gt 0) {
        if ($DryRun) {
            Write-Log 'UYARI: AdaptiveDPI calisiyor; DRY RUN onu durdurmaz. Asagidaki "mevcut durum" AdaptiveDPI acikken olculmustur.' 'Yellow'
        } else {
            $komutlar = @(Get-GdpiCommandLines)
            Write-Log "$(@(Get-GdpiRunning).Count) calisan GoodbyeDPI kopyasi bulundu, durduruluyor."
            Stop-GdpiPencereIslemleri
            $eskiKomutlar = $komutlar
            ipconfig /flushdns | Out-Null
        }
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
            foreach ($n in $adlar) { $ok[$n] = ($r.Sonuc.ContainsKey($n) -and $r.Sonuc[$n].Ok) }
            $bozuk = @($adlar | Where-Object { -not $ok[$_] })
            if ($bozuk.Count) { Write-Log "  $etiket -> $($adlar.Count - $bozuk.Count)/$($adlar.Count) (sorunlu: $(($bozuk | ForEach-Object { if ($r.Sonuc.ContainsKey($_)) { "$_ [$($r.Sonuc[$_].Aciklama)]" } else { "$_ [yanit yok]" } }) -join ', '))" 'Yellow' }
            else { Write-Log "  $etiket -> $($adlar.Count)/$($adlar.Count)" 'Green' }
        }
        $tablo += [pscustomobject]@{ Aday = $etiket; Sonuc = $ok }
        $sonuclar[$etiket] = @{ Aday = $c; Sonuc = $r }
        # Eksiksiz bir sunucu bulunduktan sonra da digerleri sorgulanir: CDN'ler ayni ada sunucuya ve
        # zamana gore farkli (yakin/uzak) IP'ler verir; hepsini test etmek kirilgan modlari eler.
    }
    $dnsSecim = Select-GdpiDns $tablo $adlar $ornekAdlari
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
        Write-Log 'YEDEK: AdaptiveDPI DNS yonlendirmesi OLMADAN, Windows''un DNS ayariyla denenecek.' 'Yellow'
        $dnsCevap = Resolve-GdpiSistemDns $adlar
        $cozulen = @($adlar | Where-Object { $dnsCevap.Sonuc[$_].Ok })
        if ($cozulen.Count -eq 0) { Exit-Hata 'Windows DNS''i de hicbir adresi cozemedi. Internet baglantinizi kontrol edin; ayrinti icin tani.cmd.' }
        $bozuk = @($adlar | Where-Object { -not $dnsCevap.Sonuc[$_].Ok })
        if ($bozuk.Count) { Write-Log "  Windows DNS: $($cozulen.Count)/$($adlar.Count) (sorunlu: $(($bozuk | ForEach-Object { "$_ [$($dnsCevap.Sonuc[$_].Aciklama)]" }) -join ', '))" 'Yellow' }
        else { Write-Log "  Windows DNS: $($adlar.Count)/$($adlar.Count)" 'Green' }
        # Windows DNS'inin cozemedikleri gercekten yok mu, yoksa ag DNS duzeyinde mi engelliyor? HTTPS (DoH) ile sor.
        $dnsEngelli = @($bozuk | Where-Object { (Invoke-GdpiDohProbe $_).Ok })
        if ($dnsEngelli.Count) {
            Write-Log "  DNS ENGELI: $($dnsEngelli -join ', ') HTTPS uzerinden (DoH) cozuluyor ama bu agin DNS'i cozmuyor." 'Red'
            Write-Log '  Bu agda DNS sunucularina da ulasilamadigi icin AdaptiveDPI bu DNS engelini asamaz; bu adresler acilmayacak.' 'Red'
            Write-Log '  Cozum: Windows ayarlarinda bu ag icin sifreli DNS''i (DNS over HTTPS, or. 1.1.1.1) acin. Giris sayfali aglarda' 'Yellow'
            Write-Log '  bunu oturum ACTIKTAN sonra yapin; aksi halde giris sayfasi acilmayabilir.' 'Yellow'
        }
        $dnsSecim = [pscustomobject]@{ Secilen = $null; Tam = ($bozuk.Count -eq 0); Cozulemeyen = $bozuk }
        $dnsEtiket = 'Windows DNS (yonlendirme yok)'
    }
    $cozulemeyen = @($adlar | Where-Object { -not $dnsCevap.Sonuc.ContainsKey($_) -or -not $dnsCevap.Sonuc[$_].Ok })
    if ($cozulemeyen.Count) {
        Write-Log "Secilen DNS ile olculemeyen: $($cozulemeyen -join ', ')" 'Yellow'
        if ($cozulemeyen.Count -eq $adlar.Count -or @($cozulemeyen | Where-Object { $ornekAdlari -notcontains $_ }).Count) {
            Exit-Hata 'Secilen DNS zorunlu hedefleri cozemedi. Eksik olcum kaydedilmedi.'
        }
    }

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
    $digerleri = @($sonuclar.Keys | Where-Object { $_ -ne $dnsSecim.Secilen } | ForEach-Object { $sonuclar[$_].Sonuc } |
        Where-Object { -not $_.Yakalaniyor -and -not $_.Ulasilamadi })
    $adIpler = Get-GdpiOlcumAdresleri $adlar $dnsCevap $digerleri
    # Son dogrulamada ek DNS sunucularinin adreslerini kullanma.
    $dogrulamaIpleri = Get-GdpiOlcumAdresleri $adlar $dnsCevap

    function Format-Durumlar($d) {
        foreach ($g in ($hedef.Testler | Group-Object Grup)) {
            $ozet = Get-GdpiGrupOzeti @($g.Group.Ad) $d
            $satir = "    $($g.Name): $($ozet.Acik)/$($ozet.Toplam) acik"
            if ($ozet.Kapali.Count) {
                $nedenler = @($ozet.Kapali | ForEach-Object { "$_=$($d[$_])" })
                $satir += "  kapali: $($nedenler -join ', ')"
            }
            if ($ozet.Olculemeyen.Count) { $satir += "  olculemedi: $($ozet.Olculemeyen -join ', ')" }
            if ($ozet.Acik -eq $ozet.Toplam) { Write-Log $satir } else { Write-Log $satir 'Yellow' }
        }
    }

    # Blacklist dosyasi: exe klasorune duz ad ile yazilir (bosluklu / Turkce karakterli yol sorunlarini onler)
    # (Otomatik kapsamda listeye dusulebilecegi icin her zaman yazilir.)
    $blArgs = @('--blacklist', $blDosyaAdi)
    if (-not $DryRun) { Set-GdpiDosya (Join-Path $exeDizin $blDosyaAdi) ([Text.Encoding]::ASCII.GetBytes(($hedef.Blacklist -join "`n") + "`n")) }

    $modlar = @($Global:GdpiModlar)
    if ($profil -and $profil.Mod) { $modlar = @($profil.Mod) + @($modlar | Where-Object { $_ -ne $profil.Mod }) }
    $ilkBl = Get-GdpiIlkKapsam $kapsamTercihi

    function Start-Mod([string]$Mod, [bool]$Blacklist) {
        if (-not (Test-GdpiKapsamUygun $kapsamTercihi $Blacklist)) { throw 'Kapsam tercihi asildi.' }
        if (Test-GdpiKullaniciDurdurdu) { throw 'Kullanici durdurdu.' }
        $a = @($Mod.Split(' ', [StringSplitOptions]::RemoveEmptyEntries)) + $dnsArgs
        if ($Blacklist) { $a += $blArgs }
        Write-Log "Baslatiliyor: goodbyedpi.exe $($a -join ' ')" 'Cyan'
        $script:denemeIslem = Start-Process -FilePath $exe -ArgumentList $a -WorkingDirectory $exeDizin -WindowStyle (Get-GdpiPencereStili) -PassThru -ErrorAction Stop
        Start-Sleep -Seconds 2
        if ($script:denemeIslem.HasExited) { return $false }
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
    $pBl = Get-GdpiIlkKapsam $kapsamTercihi $profilKapsami
    if (-not $DryRun -and $profil -and $profil.Mod) {
        Write-Log 'Kayitli ayar dogrudan deneniyor...'
        if (Start-Mod $profil.Mod $pBl) {
            $ps = Invoke-GdpiAdresTesti $adIpler
            $profilDenemesi = [pscustomobject]@{ Basladi = $true; Sonra = $ps }
            if (Test-GdpiHepsiAcik $ps $adlar) {
                $kayitliEngelli = @()
                foreach ($a in 'Acilan', 'HalaEngelli') { if ($profil.PSObject.Properties.Name -contains $a) { $kayitliEngelli += @($profil.$a | Where-Object { $_ }) } }
                $once = ConvertTo-GdpiTahminiOnce $ps $kayitliEngelli
                Write-Log '  Kayitli ayar tum adresleri acti; AdaptiveDPI kapaliyken olcum gerekmedi (engelli adresler kayittan).' 'Green'
            } else {
                Write-Log '  Kayitli ayar bazi adresleri acmadi; AdaptiveDPI kapaliyken olcum yapilip sonuc ona gore degerlendirilecek.' 'Yellow'
                Stop-GdpiPencereIslemleri
                ipconfig /flushdns | Out-Null
            }
        } else {
            Write-Log '  goodbyedpi.exe hemen kapandi (WinDivert/antivirus veya blacklist dosyasi okunamadi?)' 'Red'
            $profilDenemesi = [pscustomobject]@{ Basladi = $false; Sonra = $null }
        }
    }

    # --- 4. GoodbyeDPI kapaliyken olcum -------------------------------------------
    if ($null -eq $once) {
        $baslik = 'AdaptiveDPI kapaliyken adresler olculuyor'
        if ($DryRun -and @(Get-GdpiRunning).Count) { $baslik = 'Mevcut durum olculuyor (AdaptiveDPI ACIK)' }
        Write-Log "$baslik..."
        $once = Invoke-GdpiAdresTesti $adIpler
        foreach ($ad in $adlar) { if (-not $once.ContainsKey($ad)) { $once[$ad] = 'DNS_YOK' } }
        Format-Durumlar $once
    }
    $engelli = @($once.Keys | Where-Object { $once[$_] -ne 'ACIK' -and $once[$_] -ne 'DNS_YOK' })

    if ($DryRun) {
        Write-Log "DRY RUN - denenecek ilk komut: goodbyedpi.exe $($modlar[0]) $($dnsArgs -join ' ') $(if ($pBl) { $blArgs -join ' ' })" 'Cyan'
        exit 0
    }

    # --- 5. Modlari dene --------------------------------------------------------
    if ($engelli.Count -eq 0 -and (Test-GdpiHepsiAcik $once $adlar)) {
        Write-Log 'Olcumde listedeki tum adresler acik.' 'Green'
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
        Stop-GdpiPencereIslemleri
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
            elseif (@(Get-GdpiRunning).Count) { Stop-GdpiPencereIslemleri }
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

    # Sabit liste tercihi basarisizlikta da degistirilmez.
    if (-not $secilen) { $secilen = Select-GdpiMod $denemeler $kapsamTercihi }
    if ($secilen -and -not (Test-GdpiKapsamUygun $kapsamTercihi $secilen.Blacklist)) {
        throw 'Secim kapsam tercihiyle uyusmuyor.'
    }
    if (-not $secilen) {
        Stop-GdpiPencereIslemleri
        Exit-Hata 'Tercih edilen kapsamda uygun ayar bulunamadi. Onceki ayar korunuyor.' 2
    }

    # Secilen mod su an calismiyorsa (daha sonraki bir mod denendiyse) yeniden baslat
    if (@(Get-GdpiRunning).Count -eq 0) {
        if (-not (Start-Mod $secilen.Mod $secilen.Blacklist)) { Exit-Hata 'Secilen mod baslatilamadi.' }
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
        Stop-GdpiPencereIslemleri
        # Baska uygulamanin surucu kaydina dokunulmaz.
        try {
            $komut = Install-GdpiHizmet $exe (Get-ModArgumanlari $secilen) "$($secilen.Mod) / DNS $dnsEtiket"
            Write-Log "Hizmet kuruldu ve baslatildi: $komut" 'Green'
            ipconfig /flushdns | Out-Null
            Start-Sleep -Seconds 1
            # Hizmetle ayni sonucun alindigini dogrula (blacklist tam yolu, surucu kaydi vb.)
            Write-Log "Hizmet calisirken adresler yeniden olculuyor (yalnizca secilen DNS: $dnsEtiket)..."
            $ho = $null
            for ($tekrar = 0; $tekrar -lt 2; $tekrar++) {
                if ($tekrar) { Write-Log '  Hizmetle olcum zayif cikti; bir kez daha olculuyor...' 'Yellow'; Start-Sleep -Seconds 2 }
                $hz = Invoke-GdpiAdresTesti $dogrulamaIpleri
                $ho = Measure-GdpiMod $once $hz $kontrolAdlari $ornekAdlari
                Format-Durumlar $hz
                if (Test-GdpiHizmetOlcumuKabul $secilen.Olcum $ho $ornekAdlari) { break }
            }
            if (-not (Test-GdpiHizmetOlcumuKabul $secilen.Olcum $ho $ornekAdlari)) {
                throw "hizmetle olcum pencere modundakinden kotu (acilan $($ho.Acilan.Count)/$($secilen.Olcum.Acilan.Count), bozulan $($ho.Bozulan.Count))"
            }
            if ((Get-GdpiHizmet).Durum -ne 'Running') { throw 'Hizmet olcumden sonra durdu.' }
            $secilen.Olcum = $ho
            $calismaSekli = 'hizmet'
            Save-GdpiHizmetKaydi ([ordered]@{
                Tarih = (Get-Date -Format 'yyyy-MM-dd HH:mm'); Ag = $(if ($ag) { $ag.Etiket }); AgGecidiMac = $(if ($ag) { $ag.Mac })
                Mod = $secilen.Mod; DnsV4 = $dnsEtiket; Komut = $komut
            })
        } catch {
            Exit-Hata "Kalici hizmet dogrulanamadi: $($_.Exception.Message)" 4
        }
    }

    # --- 6. Profili kaydet ve ozetle --------------------------------------------
    if ($ag -and $ag.Anahtar) {
        Save-GdpiProfil $ag.Anahtar ([ordered]@{
            Surum = $Global:GdpiProfilSurumu; Tarih = (Get-Date -Format 'yyyy-MM-dd HH:mm'); Ag = $ag.Etiket; AgGecidiMac = $ag.Mac
            DnsV4 = $dnsEtiket; DnsV6 = $(if ($v6) { "[$($v6.Adres)]:$($v6.Port)" } else { $null })
            Mod = $secilen.Mod; Blacklist = $secilen.Blacklist; KapsamTercihi = $kapsamTercihi
            Acilan = $secilen.Olcum.Acilan; HalaEngelli = $secilen.Olcum.Kalan; Olculemeyen = $secilen.Olcum.Olculemeyen
        })
        Write-Log "Ag profili kaydedildi: $(Get-GdpiProfilYolu $ag.Anahtar)"
    }
    $geriAl = $false
    $kapsam = 'yalnizca hedefler.txt''deki siteler'
    if (-not $secilen.Blacklist) { $kapsam = 'tum siteler' }
    Write-Log ''
    Write-Log "TAMAM. AdaptiveDPI calisiyor ($calismaSekli). Mod: $($secilen.Mod)  DNS: $dnsEtiket  Kapsam: $kapsam" 'Green'
    if ($secilen.Olcum.Olculemeyen.Count) { Write-Log "  Olculemedi: $($secilen.Olcum.Olculemeyen -join ', ')" 'Yellow' }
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
            Write-Log "  Bekci etkin degil. Gorev: $(Get-GdpiBekciGorevDurumu), hizmet baslangici: $((Get-GdpiHizmet).Baslangic)." 'Yellow'
        }
    } else {
        Write-Log '  AdaptiveDPI penceresini kapatirsaniz devre disi kalir.'
    }
    Write-GdpiIslemSonucu 'oto_baslat' 0 $calismaSekli
    exit 0
} catch {
    Exit-Hata $_.Exception.Message
} finally {
    try {
        if ($geriAl) {
            if ($denemeIslem -and -not $denemeIslem.HasExited) { $denemeIslem.Kill(); [void]$denemeIslem.WaitForExit(5000) }
            if ($hizmetModu -and (Get-GdpiHizmet).Bizim) { Stop-GdpiHizmet }
            Restore-GdpiDosyaDurumu $oncekiDosyalar
            $eskiKapsamUygun = Test-GdpiKapsamUygun $kapsamTercihi ($hizmetOnce.Yol -match '--blacklist')
            if ($hizmetModu) {
                Restore-GdpiHizmet $hizmetOnce -Baslatma:(-not $eskiKapsamUygun)
            } elseif (-not (Test-GdpiKullaniciDurdurdu)) {
                foreach ($k in $eskiKomutlar) {
                    if (Test-GdpiKapsamUygun $kapsamTercihi ($k -match '--blacklist')) { [void](Start-GdpiCommandLine $k) }
                }
            }
            Write-Log 'Onceki ayarlar geri yuklendi.' 'Yellow'
        }
    } catch {
        Write-Log "HATA: Geri alma tamamlanamadi: $($_.Exception.Message)" 'Red'
        Write-GdpiIslemSonucu 'oto_baslat' 6 'GeriAlinamadi'
        exit 6
    } finally {
        if ($kilit) { $kilit.ReleaseMutex(); $kilit.Dispose() }
    }
}
