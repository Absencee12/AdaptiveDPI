# Saf fonksiyonlar icin birim testleri (ag ve yonetici yetkisi gerekmez).
# Calistirma: powershell -NoProfile -ExecutionPolicy Bypass -File araclar\testler.ps1

$testUst = (Get-Item -LiteralPath $env:TEMP).FullName
$testKok = (New-Item -ItemType Directory -Path (Join-Path $testUst ('AdaptiveDPI-test-' + [guid]::NewGuid().ToString('N'))) -ErrorAction Stop).FullName
$eskiProgramData = $env:ProgramData
$eskiPublic = $env:PUBLIC
$eskiTmp = $env:TMP
$env:TEMP = $testKok; $env:TMP = $testKok; $env:ProgramData = $testKok; $env:PUBLIC = $testKok
try {
    . (Join-Path $PSScriptRoot 'ortak.ps1')
    $script:sayac = 0
    $script:hata = 0
    # Bir testteki beklenmeyen hata da basarisizlik sayilir (sessizce "gecti" denmesin)
    trap { Write-Host "  HATA beklenmeyen: $($_.Exception.Message) @ $($_.InvocationInfo.ScriptLineNumber)" -ForegroundColor Red; $script:hata++; continue }
    function Test-Esit($A, $B) {
        if ($null -eq $A -or $null -eq $B) { return (($null -eq $A) -and ($null -eq $B)) }
        if ($A.GetType() -ne $B.GetType()) { return $false }
        if ($A -is [array]) {
            if ($A.Count -ne $B.Count) { return $false }
            for ($i=0; $i -lt $A.Count; $i++) { if (-not (Test-Esit $A[$i] $B[$i])) { return $false } }
            return $true
        }
        return [object]::Equals($A,$B)
    }
    function Assert-Esit($Beklenen, $Gercek, [string]$Ad) {
        $script:sayac++
        if (Test-Esit $Beklenen $Gercek) { Write-Host "  OK   $Ad" -ForegroundColor Green }
        else { Write-Host "  HATA $Ad  beklenen=[$Beklenen] gercek=[$Gercek] @ $($MyInvocation.ScriptLineNumber)" -ForegroundColor Red; $script:hata++ }
    }

    Write-Host 'Measure-GdpiMod'
    $once = @{ a = 'ZAMAN_ASIMI'; b = 'ACIK'; c = 'TCP_YOK'; k = 'ACIK' }
    $m = Measure-GdpiMod $once @{ a = 'ACIK'; b = 'ACIK'; c = 'ACIK'; k = 'ACIK' } @('k')
    Assert-Esit 2 $m.Acilan.Count 'engelli 2 site acildi: acilan'; Assert-Esit $true $m.Tam 'hepsi acildi: tam'; Assert-Esit 2 $m.Puan 'hepsi acildi: puan'
    $m = Measure-GdpiMod $once @{ a = 'ACIK'; b = 'ZAMAN_ASIMI'; c = 'ACIK'; k = 'ACIK' } @('k')
    Assert-Esit $false $m.Tam 'normal site bozuldu: tam degil'; Assert-Esit (-8) $m.Puan 'normal site bozuldu: puan 2-10'
    $m = Measure-GdpiMod $once @{ a = 'ACIK'; b = 'ACIK'; c = 'ACIK'; k = 'SIFIRLANDI' } @('k')
    Assert-Esit (-98) $m.Puan 'kontrol bozuldu: puan 2-100'
    $m = Measure-GdpiMod $once @{ a = 'ACIK'; b = 'ACIK'; c = 'TCP_YOK'; k = 'ACIK' } @('k')
    Assert-Esit 'c' ($m.Kalan -join ',') 'kalan engelli'

    Write-Host 'Select-GdpiMod'
    $t = { param($a, $b, $k) Measure-GdpiMod @{ x = 'ZAMAN_ASIMI'; y = 'ZAMAN_ASIMI'; k = 'ACIK' } @{ x = $a; y = $b; k = $k } @('k') }
    $d = @(
        [pscustomobject]@{ Mod = '-9';   Olcum = (& $t 'ACIK' 'ZAMAN_ASIMI' 'ACIK') },
        [pscustomobject]@{ Mod = '-5';   Olcum = (& $t 'ACIK' 'ACIK' 'SIFIRLANDI') },
        [pscustomobject]@{ Mod = 'ttl5'; Olcum = (& $t 'ACIK' 'ACIK' 'ACIK') },
        [pscustomobject]@{ Mod = 'ttl3'; Olcum = (& $t 'ACIK' 'ACIK' 'ACIK') }
    )
    Assert-Esit 'ttl5' (Select-GdpiMod $d).Mod 'ilk tam mod secilir (kontrolu bozan atlanir)'
    Assert-Esit '-9' (Select-GdpiMod $d[0..1]).Mod 'tam yoksa en yuksek puan (-9:1, -5:-98)'
    $hic = @([pscustomobject]@{ Mod = '-9'; Olcum = (& $t 'ZAMAN_ASIMI' 'ZAMAN_ASIMI' 'ACIK') })
    Assert-Esit $null (Select-GdpiMod $hic) 'hicbir sey acmayan mod secilmez'
    $esit = @(
        [pscustomobject]@{ Mod = 'A'; Olcum = (& $t 'ACIK' 'ZAMAN_ASIMI' 'ACIK') },
        [pscustomobject]@{ Mod = 'B'; Olcum = (& $t 'ZAMAN_ASIMI' 'ACIK' 'ACIK') }
    )
    Assert-Esit 'A' (Select-GdpiMod $esit).Mod 'esitlikte once denenen'

    Write-Host 'Select-GdpiDns'
    $adlar = @('a', 'b', 'c')
    $tablo = @(
        [pscustomobject]@{ Aday = 'ulasilamayan'; Sonuc = @{} },
        [pscustomobject]@{ Aday = 'yandex';  Sonuc = @{ a = $false; b = $true; c = $false } },
        [pscustomobject]@{ Aday = 'opendns'; Sonuc = @{ a = $true;  b = $true; c = $false } }
    )
    $s = Select-GdpiDns $tablo $adlar
    Assert-Esit 'opendns' $s.Secilen 'en cok hedefi cozen ilk sunucu'
    Assert-Esit $false $s.Tam 'bir ad hic cozulmuyorsa tam degil'
    Assert-Esit 'c' ($s.Cozulemeyen -join ',') 'kimsenin cozemedigi ad eksik sayilir'
    Assert-Esit $true (Select-GdpiDns $tablo @('a','b')).Tam 'iki hedef de cozuldu'
    $tablo2 = @(
        [pscustomobject]@{ Aday = 'x'; Sonuc = @{ a = $true; b = $false; c = $false } },
        [pscustomobject]@{ Aday = 'y'; Sonuc = @{ a = $false; b = $true; c = $true } }
    )
    $s = Select-GdpiDns $tablo2 $adlar
    Assert-Esit 'a' ($s.Cozulemeyen -join ',') 'farkli sunucu eksik adi ortmez'
    Assert-Esit 'y' $s.Secilen 'tam yoksa en cok cozen'; Assert-Esit $false $s.Tam 'tam degil'

    Write-Host 'Read-GdpiHedefler'
    $tmp = Join-Path $env:TEMP "gdpi_hedef_test_$PID.txt"
    @('# yorum', '[Servis]', 'Site.com  # satir sonu yorum', 'cdn.site.net', '*.site.com', '*.cdnsite.net', 'site.com', '', '[Kontrol]', 'www.google.com', '*.google.com') | Set-Content $tmp
    $h = Read-GdpiHedefler $tmp
    Remove-Item $tmp
    Assert-Esit 'site.com,cdn.site.net,www.google.com' (($h.Testler | ForEach-Object { $_.Ad }) -join ',') 'test adlari (kucuk harf, tekrarsiz)'
    Assert-Esit 'cdn.site.net,cdnsite.net,site.com' ($h.Blacklist -join ',') 'blacklist (kontrol haric, wildcard ust alan)'
    Assert-Esit $true (($h.Testler | Where-Object { $_.Ad -eq 'www.google.com' }).Kontrol) 'kontrol grubu isaretli'

    Write-Host 'Test-GdpiPublicIPv4'
    Assert-Esit $false (Test-GdpiPublicIPv4 '10.1.2.3') 'ozel ag'
    Assert-Esit $false (Test-GdpiPublicIPv4 '195.175.254.2') 'engel sayfasi'
    Assert-Esit $true (Test-GdpiPublicIPv4 '65.9.9.84') 'public'

    Write-Host 'ConvertTo-GdpiCozumSonucu (sistem DNS yedegi)'
    $c = ConvertTo-GdpiCozumSonucu @('10.0.0.5', '65.9.9.84', '65.9.9.84')
    Assert-Esit $true $c.Ok 'public IP varsa basarili'; Assert-Esit '65.9.9.84' ($c.Ipler -join ',') 'ozel IP elenir, tekrarlar birlesir'
    $c = ConvertTo-GdpiCozumSonucu @('195.175.254.2')
    Assert-Esit $false $c.Ok 'yalnizca engel sayfasi IP: basarisiz'; Assert-Esit $true ($c.Aciklama -like '*BOZUK*') 'engel IP: aciklama bozuk der'
    $c = ConvertTo-GdpiCozumSonucu @() 'cozulemedi'
    Assert-Esit $false $c.Ok 'cevapsiz: basarisiz'; Assert-Esit 'cozulemedi' $c.Aciklama 'cevapsiz: hata metni'

    Write-Host 'ConvertFrom-GdpiDohCevap'
    $j = '{"Status":0,"Answer":[{"name":"a.com","type":5,"data":"b.cdn.net."},{"name":"b.cdn.net","type":1,"data":"104.16.1.1"},{"name":"b.cdn.net","type":1,"data":"104.16.1.2"}]}' | ConvertFrom-Json
    Assert-Esit '104.16.1.1,104.16.1.2' ((ConvertFrom-GdpiDohCevap $j) -join ',') 'CNAME atlanir, A kayitlari alinir'
    Assert-Esit 0 @(ConvertFrom-GdpiDohCevap ('{"Status":3}' | ConvertFrom-Json)).Count 'Answer yok (NXDOMAIN): bos'
    Assert-Esit 0 @(ConvertFrom-GdpiDohCevap $null).Count 'cevap yok: bos'

    Write-Host 'Get-GdpiBekciKarari'
    function New-Girdi([hashtable]$D) {
        $g = [ordered]@{ HizmetBizim = $true; HizmetCalisiyor = $true; KullaniciDurdurdu = $false; AgVar = $true; InternetVar = $true
            AgFarkli = $false; SonAyarlamaDk = 30; SaglikZamani = $false; PortalIcinDurduruldu = $false
            ArdisikBasarisiz = 0; BasarisizAyniAg = $false }
        foreach ($k in $D.Keys) { $g[$k] = $D[$k] }
        return [pscustomobject]$g
    }
    Assert-Esit 'Hicbir' (Get-GdpiBekciKarari (New-Girdi @{})).Eylem 'calisiyor, ayni ag, internet var: bir sey yapma'
    Assert-Esit 'Hicbir' (Get-GdpiBekciKarari (New-Girdi @{ HizmetBizim = $false; HizmetCalisiyor = $false })).Eylem 'hizmet bizim degil: dokunma'
    Assert-Esit 'Hicbir' (Get-GdpiBekciKarari (New-Girdi @{ KullaniciDurdurdu = $true; HizmetCalisiyor = $false })).Eylem 'kullanici durdurdu: baslatma'
    Assert-Esit 'Hicbir' (Get-GdpiBekciKarari (New-Girdi @{ AgVar = $false; InternetVar = $false })).Eylem 'ag yok: durdurma'
    Assert-Esit 'PortalIcinDurdur' (Get-GdpiBekciKarari (New-Girdi @{ InternetVar = $false })).Eylem 'calisiyor ve internet yok: giris sayfasi icin durdur'
    Assert-Esit 'Ayarla' (Get-GdpiBekciKarari (New-Girdi @{ AgFarkli = $true })).Eylem 'calisiyor, farkli ag: ayarla'
    Assert-Esit 'SaglikKontrol' (Get-GdpiBekciKarari (New-Girdi @{ SaglikZamani = $true })).Eylem 'saglik zamani'
    Assert-Esit 'Hicbir' (Get-GdpiBekciKarari (New-Girdi @{ HizmetCalisiyor = $false; InternetVar = $false })).Eylem 'kapali, internet yok: oturum acilmasini bekle'
    Assert-Esit 'Baslat' (Get-GdpiBekciKarari (New-Girdi @{ HizmetCalisiyor = $false })).Eylem 'kapali, ayni ag (acilis): olcmeden baslat'
    Assert-Esit 'Ayarla' (Get-GdpiBekciKarari (New-Girdi @{ HizmetCalisiyor = $false; PortalIcinDurduruldu = $true })).Eylem 'internetsizlik yuzunden durdurulmustu: baslat-durdur dongusu yerine yeniden ayarla'
    Assert-Esit 'Ayarla' (Get-GdpiBekciKarari (New-Girdi @{ HizmetCalisiyor = $false; AgFarkli = $true })).Eylem 'kapali, farkli ag: ayarla'

    Assert-Esit 15 (Get-GdpiGeriCekilmeDk 1) 'ilk basarisizliktan sonra 15 dk'
    Assert-Esit 60 (Get-GdpiGeriCekilmeDk 3) 'ucuncuden sonra 60 dk'
    Assert-Esit 240 (Get-GdpiGeriCekilmeDk 20) 'en fazla 4 saat'
    Assert-Esit 'Hicbir' (Get-GdpiBekciKarari (New-Girdi @{ HizmetCalisiyor = $false; AgFarkli = $true; ArdisikBasarisiz = 2; BasarisizAyniAg = $true; SonAyarlamaDk = 20 })).Eylem 'ayni agda basarisiz: geri cekil'
    Assert-Esit 'Ayarla' (Get-GdpiBekciKarari (New-Girdi @{ HizmetCalisiyor = $false; AgFarkli = $true; ArdisikBasarisiz = 2; BasarisizAyniAg = $true; SonAyarlamaDk = 31 })).Eylem 'bekleme bitti: yeniden dene'
    Assert-Esit 'Ayarla' (Get-GdpiBekciKarari (New-Girdi @{ HizmetCalisiyor = $false; AgFarkli = $true; ArdisikBasarisiz = 5; BasarisizAyniAg = $false; SonAyarlamaDk = 5 })).Eylem 'baska aga gecildi: hemen ayarla'
    Assert-Esit 'PortalIcinDurdur' (Get-GdpiBekciKarari (New-Girdi @{ InternetVar = $false; ArdisikBasarisiz = 5; BasarisizAyniAg = $true; SonAyarlamaDk = 1 })).Eylem 'geri cekilme giris sayfasi korumasini engellemez'

    Write-Host 'Kapsam'
    Assert-Esit $false (Get-GdpiIlkKapsam 'Otomatik') 'otomatik: once tum siteler'
    Assert-Esit $false (Get-GdpiIlkKapsam 'Tum') 'tum: tum siteler'
    Assert-Esit $true (Get-GdpiIlkKapsam 'Liste') 'liste: blacklist'
    $bozan = [pscustomobject]@{ Bozulan = @('www.google.com'); Acilan = @('discord.com'); Kalan = @() }
    $temiz = [pscustomobject]@{ Bozulan = @(); Acilan = @(); Kalan = @('discord.com') }
    Assert-Esit $true (Test-GdpiListeyleDene 'Otomatik' $bozan) 'otomatik: normal site bozulduysa listeyle dene'
    Assert-Esit $false (Test-GdpiListeyleDene 'Otomatik' $temiz) 'otomatik: bozulma yoksa liste bir sey kazandirmaz'
    Assert-Esit $true (Test-GdpiListeyleDene 'Otomatik' $null) 'otomatik: tum siteler modu calisamadiysa listeyle dene'
    Assert-Esit $false (Test-GdpiListeyleDene 'Tum' $bozan) 'tum: listeye dusme'
    Assert-Esit $false (Test-GdpiListeyleDene 'Liste' $bozan) 'liste: zaten liste'

    Write-Host 'Ornek siteler'
    $o2 = @{ z = 'ZAMAN_ASIMI'; w = 'SIFIRLANDI'; k = 'ACIK' }
    $m = Measure-GdpiMod $o2 @{ z = 'ACIK'; w = 'SIFIRLANDI'; k = 'ACIK' } @('k') @('w')
    Assert-Esit $false $m.Tam 'ornek acilmadi: tam degil'
    Assert-Esit $true $m.Yeterli 'ornek acilmadi ama zorunlular acik: yeterli'
    $m2 = Measure-GdpiMod $o2 @{ z = 'ACIK'; w = 'ACIK'; k = 'ACIK' } @('k') @('w')
    Assert-Esit $true $m2.Tam 'ornek de acildi: tam'
    $m3 = Measure-GdpiMod $o2 @{ z = 'SIFIRLANDI'; w = 'ACIK'; k = 'ACIK' } @('k') @('w')
    Assert-Esit $false $m3.Yeterli 'zorunlu acilmadi: yeterli degil'
    $dA = [pscustomobject]@{ Mod = 'A'; Olcum = $m }; $dB = [pscustomobject]@{ Mod = 'B'; Olcum = $m2 }; $dC = [pscustomobject]@{ Mod = 'C'; Olcum = $m3 }
    Assert-Esit 'B' (Select-GdpiMod @($dA, $dB)).Mod 'ornegi de acan mod secilir'
    Assert-Esit 'A' (Select-GdpiMod @($dC, $dA)).Mod 'tam yoksa yeterli olan, puani yuksek olandan once'
    $hl = Join-Path $env:TEMP 'gdpi_test_hedefler.txt'
    Set-Content $hl "[X]`na.com`n[Ornek]`nw.com`n[Kontrol]`nk.com" -Encoding ASCII
    $hh = Read-GdpiHedefler $hl
    Assert-Esit 'w.com' (@($hh.Testler | Where-Object { $_.Ornek }) | ForEach-Object { $_.Ad }) 'Ornek grubu ayristirilir'
    Assert-Esit $true ($hh.Blacklist -contains 'w.com') 'ornek siteler atlatma listesine eklenir'
    Remove-Item $hl

    Write-Host 'Test-GdpiHizmetOlcumuKabul'
    $pen = [pscustomobject]@{ Acilan = @('d', 'r', 'w', 't'); Bozulan = @() }
    Assert-Esit $true (Test-GdpiHizmetOlcumuKabul $pen ([pscustomobject]@{ Acilan = @('d', 'r', 'w'); Bozulan = @() }) @('w', 't')) 'ornek site dalgalanmasi hizmeti dusurmez'
    Assert-Esit $false (Test-GdpiHizmetOlcumuKabul $pen ([pscustomobject]@{ Acilan = @('d', 'w', 't'); Bozulan = @() }) @('w', 't')) 'zorunlu site acilmadiysa kabul edilmez'
    Assert-Esit $false (Test-GdpiHizmetOlcumuKabul $pen ([pscustomobject]@{ Acilan = @('d', 'r'); Bozulan = @('g') }) @('w', 't')) 'bozulma artarsa kabul edilmez'
    Assert-Esit $false (Test-GdpiHizmetOlcumuKabul $pen $null @()) 'olcum yoksa kabul edilmez'
    Assert-Esit $true (Test-GdpiHizmetOlcumuKabul $pen ([pscustomobject]@{ Acilan = @('d', 'r', 'w'); Bozulan = @('t') }) @('w', 't')) 'ornek sitenin bozulmasi hizmeti dusurmez'
    $m4 = Measure-GdpiMod @{ z = 'ZAMAN_ASIMI'; t = 'ACIK' } @{ z = 'ACIK'; t = 'TCP_YOK' } @() @('t')
    Assert-Esit $true $m4.Yeterli 'acik ornek site dustu: yine yeterli'
    Assert-Esit $false $m4.Tam 'acik ornek site dustu: tam degil'

    Write-Host 'ConvertTo-GdpiAlanAdi'
    Assert-Esit 'www.site.com' (ConvertTo-GdpiAlanAdi 'https://Www.Site.com:443/yol?x=1#a') 'adres sadelestirilir'
    Assert-Esit 'site.com' (ConvertTo-GdpiAlanAdi ' site.com. ') 'bosluk ve sondaki nokta'
    Assert-Esit 'xn--ekisozluk-12b.com' (ConvertTo-GdpiAlanAdi "ek$([char]0x015F)isozluk.com") 'Turkce karakter punycode olur'
    Assert-Esit $null (ConvertTo-GdpiAlanAdi 'merhaba') 'noktasiz ad gecersiz'
    Assert-Esit $null (ConvertTo-GdpiAlanAdi '1.2.3.4') 'IP adresi gecersiz'
    Assert-Esit $null (ConvertTo-GdpiAlanAdi 'a b.com') 'bosluklu ad gecersiz'
    Assert-Esit 'www.site.com *.site.com' ((Get-GdpiSiteSatirlari 'www.site.com') -join ' ') 'www: kok alan adi kurali'
    Assert-Esit 'cdn.x.org *.cdn.x.org' ((Get-GdpiSiteSatirlari 'cdn.x.org') -join ' ') 'alt alan adi'

    Write-Host 'Get-GdpiSiteKarari'
    function New-SiteT($SisOk, $DohOk, $Durum, $Tur) { [pscustomobject]@{ Sis = [pscustomobject]@{ Ok = $SisOk; Ipler = @(); Aciklama = 'x' }; Doh = [pscustomobject]@{ Ok = $DohOk; Ipler = @(); Saglayici = 'c' }; Durum = $Durum; Tur = $Tur } }
    Assert-Esit 0 (Get-GdpiSiteKarari (New-SiteT $true $true 'ACIK' 'acik') $true).Kod 'aciliyor'
    Assert-Esit 11 (Get-GdpiSiteKarari (New-SiteT $false $false $null $null) $true).Kod 'alan adi yok'
    Assert-Esit 10 (Get-GdpiSiteKarari (New-SiteT $true $true 'SIFIRLANDI' 'SNI engeli') $true).Kod 'SNI engeli: eklenebilir'
    Assert-Esit $true ((Get-GdpiSiteKarari (New-SiteT $true $true 'SIFIRLANDI' 'SNI engeli') $false).Aciklama -match 'KAPALI') 'SNI engeli, GoodbyeDPI kapali: soylenir'
    Assert-Esit 11 (Get-GdpiSiteKarari (New-SiteT $true $true 'TCP_YOK' 'IP/baglanti engeli') $true).Kod 'IP engeli: GoodbyeDPI acamaz'
    Assert-Esit 11 (Get-GdpiSiteKarari (New-SiteT $true $true 'SERTIFIKA' 'araya girme (sahte sertifika)') $true).Kod 'araya girme: acamaz'
    Assert-Esit 0 (Get-GdpiSiteKarari (New-SiteT $false $true 'ACIK' 'acik') $true).Kod 'DNS engeli ama sunucu acik'
    Assert-Esit $true ((Get-GdpiSiteKarari (New-SiteT $false $true 'ACIK' 'acik') $true).Ad -match 'DNS') 'DNS engeli adlandirilir'
    Assert-Esit 10 (Get-GdpiSiteKarari (New-SiteT $true $true 'ZAMAN_ASIMI' 'belirsiz') $true).Kod 'belirsiz: denenebilir'

    Write-Host 'Add-GdpiHedefSatirlari'
    $liste = "# yorum`r`n[A]`r`na.com`r`n`r`n[Kontrol]`r`nk.com`r`n"
    $y1 = Add-GdpiHedefSatirlari $liste 'Eklenen' @('w.com', '*.w.com')
    Assert-Esit $true ($y1.EndsWith("[Eklenen]`r`nw.com`r`n*.w.com`r`n")) 'grup yoksa sona eklenir'
    $y2 = Add-GdpiHedefSatirlari $y1 'Eklenen' @('z.com', '*.z.com')
    Assert-Esit $true ($y2 -match "\[Eklenen\]\r\nw\.com\r\n\*\.w\.com\r\nz\.com\r\n\*\.z\.com") 'var olan gruba eklenir'
    Assert-Esit $y2 (Add-GdpiHedefSatirlari $y2 'Eklenen' @('W.com')) 'zaten olan site tekrar eklenmez'
    $y3 = Add-GdpiHedefSatirlari $liste 'A' @('b.com')
    Assert-Esit $true ($y3 -match "a\.com\r\nb\.com\r\n\r\n\[Kontrol\]") 'ortadaki gruba, sonraki gruptan once eklenir'
    $hl2 = Join-Path $env:TEMP 'gdpi_test_hedefler2.txt'; Set-Content $hl2 $y2 -Encoding ASCII
    $hh2 = Read-GdpiHedefler $hl2; Remove-Item $hl2
    Assert-Esit 'w.com z.com' ((@($hh2.Testler | Where-Object { $_.Ornek }) | ForEach-Object { $_.Ad }) -join ' ') 'Eklenen grubu tercihli (ornek gibi) sayilir'

    Write-Host 'Compare-GdpiSurum'
    Assert-Esit (-1) (Compare-GdpiSurum '0.3.0' 'v0.4.0') 'eski < yeni'
    Assert-Esit 0 (Compare-GdpiSurum 'v0.3.0' '0.3') 'v oneki ve eksik parca'
    Assert-Esit 1 (Compare-GdpiSurum '0.10.0' '0.9.5') 'sayisal karsilastirma (10 > 9)'
    Assert-Esit (-1) (Compare-GdpiSurum '0.4.0-beta' '0.4.0') 'on surum, kararli surumden eski'
    Assert-Esit 1 (Compare-GdpiSurum '0.4.0' '0.4.0-rc1') 'kararli, on surumden yeni'
    Assert-Esit $null (Compare-GdpiSurum '0.3.0' 'son-surum') 'bozuk etiket: karsilastirilmaz'

    Write-Host 'Get/Set-GdpiAyar'
    $eskiVeri = $Global:GdpiVeriDizini
    $Global:GdpiVeriDizini = Join-Path $env:TEMP "gdpi_test_$(Get-Random)"
    Assert-Esit 'Otomatik' (Get-GdpiKapsamTercihi) 'ayar yokken varsayilan kapsam'
    Assert-Esit $true (Get-GdpiGuncellemeIzni) 'guncelleme kontrolu varsayilan olarak acik'
    Set-GdpiKapsamTercihi 'Liste'; Set-GdpiAyar 'GuncellemeKontrolu' $true
    Assert-Esit 'Liste' (Get-GdpiKapsamTercihi) 'kapsam baska ayar yazilinca korunur'
    Assert-Esit $true (Get-GdpiGuncellemeIzni) 'guncelleme izni okunur'
    Set-GdpiAyar 'GuncellemeKontrolu' $false
    Assert-Esit $false (Get-GdpiGuncellemeIzni) 'izin kapatilabilir'
    Assert-Esit 'Liste' (Get-GdpiKapsamTercihi) 'kapsam hala korunuyor'
    Remove-Item $Global:GdpiVeriDizini -Recurse -Force
    $Global:GdpiVeriDizini = $eskiVeri

    Write-Host 'ConvertFrom-GdpiSurumCevabi'
    $onek = 'https://github.com/o/r/releases/download/'
    function New-Varlik($Ad, $Url) { [pscustomobject]@{ name = $Ad; browser_download_url = $Url } }
    $cev = [pscustomobject]@{ tag_name = 'v0.4.0'; html_url = 'https://github.com/o/r/releases/tag/v0.4.0'; published_at = 'x'; assets = @(
            (New-Varlik 'AdaptiveDPI-0.4.0.zip' "$($onek)v0.4.0/AdaptiveDPI-0.4.0.zip"),
            (New-Varlik 'AdaptiveDPI-0.4.0.sha256.txt' "$($onek)v0.4.0/AdaptiveDPI-0.4.0.sha256.txt"),
            (New-Varlik 'baska.zip' "$($onek)v0.4.0/baska.zip")) }
    $sc = ConvertFrom-GdpiSurumCevabi $cev $onek
    Assert-Esit "$($onek)v0.4.0/AdaptiveDPI-0.4.0.zip" $sc.Zip 'paket tam adla bulunur'
    Assert-Esit "$($onek)v0.4.0/AdaptiveDPI-0.4.0.sha256.txt" $sc.Ozet 'ozet dosyasi bulunur'
    Assert-Esit 'AdaptiveDPI-0.4.0.zip' $sc.ZipAdi 'v oneki dosya adindan cikar'
    $cev2 = [pscustomobject]@{ tag_name = 'v0.4.0'; html_url = 'u'; published_at = 'x'; assets = @(
            (New-Varlik 'AdaptiveDPI-0.4.0.zip' 'https://kotu.example/AdaptiveDPI-0.4.0.zip'),
            (New-Varlik 'AdaptiveDPI-0.4.0.sha256.txt' "$($onek)../../x/AdaptiveDPI-0.4.0.sha256.txt")) }
    $sc2 = ConvertFrom-GdpiSurumCevabi $cev2 $onek
    Assert-Esit '' "$($sc2.Zip)" 'baska sunucudan paket alinmaz'
    Assert-Esit '' "$($sc2.Ozet)" '.. iceren adres reddedilir'
    $sc3 = ConvertFrom-GdpiSurumCevabi ([pscustomobject]@{ tag_name = 'v0.4.0'; html_url = 'u'; published_at = 'x' }) $onek
    Assert-Esit '' "$($sc3.Zip)" 'dosyasiz surum: paket yok (sayfa acilir)'
    Assert-Esit '' "$(ConvertFrom-GdpiSurumCevabi $null $onek)" 'bos cevap'

    Write-Host 'ConvertFrom-GdpiOzet'
    $a64 = 'A' * 64; $b64 = 'b' * 64
    $oz = ConvertFrom-GdpiOzet "$a64  AdaptiveDPI/araclar/menu.ps1`r`nbozuk satir`n$b64 *AdaptiveDPI-0.4.0.zip`n"
    Assert-Esit 2 $oz.Count 'iki gecerli satir'
    Assert-Esit ('a' * 64) $oz['AdaptiveDPI/araclar/menu.ps1'] 'ozet kucuk harfe cevrilir'
    Assert-Esit $b64 $oz['AdaptiveDPI-0.4.0.zip'] 'ikili mod isareti (*) atlanir'

    Write-Host 'Test-GdpiSurumSorgusuGerekli'
    $simdi = [datetime]'2026-12-18T12:00:00'
    function New-Kayit($Kontrol, $SonHata) { [pscustomobject]@{ Kontrol = $Kontrol; SonHata = $SonHata; Surum = 'v1'; Zip = $null } }
    Assert-Esit $true (Test-GdpiSurumSorgusuGerekli $null $simdi $false) 'onbellek yok: sorulur'
    Assert-Esit $false (Test-GdpiSurumSorgusuGerekli (New-Kayit '2026-12-18T01:00:00' $null) $simdi $false) 'basarili kontrol 24 saatten yeni: sorulmaz'
    Assert-Esit $true (Test-GdpiSurumSorgusuGerekli (New-Kayit '2026-12-17T11:00:00' $null) $simdi $false) 'basarili kontrol 24 saatten eski: sorulur'
    Assert-Esit $false (Test-GdpiSurumSorgusuGerekli (New-Kayit $null '2026-12-18T11:30:00') $simdi $false) 'son deneme 1 saat icinde basarisiz: sorulmaz'
    Assert-Esit $true (Test-GdpiSurumSorgusuGerekli (New-Kayit $null '2026-12-18T10:30:00') $simdi $false) 'basarisizliktan 1 saat sonra: sorulur'
    Assert-Esit $true (Test-GdpiSurumSorgusuGerekli (New-Kayit '2026-12-18T11:00:00' '2026-12-18T11:30:00') $simdi $true) 'Zorla: her zaman sorulur'
    Assert-Esit $true (Test-GdpiSurumSorgusuGerekli ([pscustomobject]@{ Kontrol = '2026-12-18T11:00:00'; Surum = 'v1' }) $simdi $false) 'eski bicim kayit (Zip alani yok): yenilenir'

    Write-Host 'Get-GdpiSonSurum cevrimdisi'
    & {
    function Invoke-RestMethod { throw 'cevrimdisi' }
    $eskiVeri = $Global:GdpiVeriDizini; $eskiApi = $Global:GdpiGuncellemeApi
    $Global:GdpiVeriDizini = Join-Path $env:TEMP "gdpi_test_$(Get-Random)"
    $Global:GdpiGuncellemeApi = 'http://127.0.0.1:9/yok'
    Assert-Esit '' "$(Get-GdpiSonSurum)" 'ulasilamayan sunucu: bilgi yok'
    $kj = Get-Content (Join-Path $Global:GdpiVeriDizini 'guncelleme.json') -Raw | ConvertFrom-Json
    Assert-Esit $true ([bool]$kj.SonHata) 'basarisiz deneme kaydedilir'
    $sw = [Diagnostics.Stopwatch]::StartNew(); [void](Get-GdpiSonSurum); $sw.Stop()
    Assert-Esit $true ($sw.ElapsedMilliseconds -lt 500) 'bir saat icinde aga tekrar cikilmaz'
    Assert-Esit '' "$(Get-GdpiSonSurum -YalnizOnbellek)" 'yalniz onbellek: bilgi yok'
    Remove-Item $Global:GdpiVeriDizini -Recurse -Force
    $Global:GdpiVeriDizini = $eskiVeri; $Global:GdpiGuncellemeApi = $eskiApi
    }

    Write-Host 'Test-GdpiGuncellemeSorulsun'
    $yeniS = [pscustomobject]@{ Surum = 'v0.4.0'; Yeni = $true }
    Assert-Esit $true (Test-GdpiGuncellemeSorulsun $true $yeniS '') 'yeni surum: sorulur'
    Assert-Esit $false (Test-GdpiGuncellemeSorulsun $false $yeniS '') 'kontrol kapali: sorulmaz'
    Assert-Esit $false (Test-GdpiGuncellemeSorulsun $true $yeniS 'v0.4.0') 'reddedilen surum tekrar sorulmaz'
    Assert-Esit $true (Test-GdpiGuncellemeSorulsun $true ([pscustomobject]@{ Surum = 'v0.5.0'; Yeni = $true }) 'v0.4.0') 'daha da yeni surum yine sorulur'
    Assert-Esit $false (Test-GdpiGuncellemeSorulsun $true ([pscustomobject]@{ Surum = 'v0.3.0'; Yeni = $false }) '') 'guncel: sorulmaz'
    Assert-Esit $false (Test-GdpiGuncellemeSorulsun $true $null '') 'surum bilgisi yok: sorulmaz'

    Write-Host 'Hizli ayarlama yardimcilari'
    Assert-Esit $false (Test-GdpiHepsiAcik @{ a = 'ACIK'; b = 'ACIK'; c = 'DNS_YOK' }) 'DNS eksikse tam degil'
    Assert-Esit $false (Test-GdpiHepsiAcik @{ a = 'ACIK'; b = 'ZAMAN_ASIMI' }) 'biri kapali'
    Assert-Esit $false (Test-GdpiHepsiAcik @{}) 'bos olcum: hepsi acik sayilmaz'
    $tah = ConvertTo-GdpiTahminiOnce @{ a = 'ACIK'; b = 'ACIK'; c = 'DNS_YOK' } @('b', 'z')
    Assert-Esit 'ACIK|ZAMAN_ASIMI|DNS_YOK' "$($tah['a'])|$($tah['b'])|$($tah['c'])" 'tahmini once: kayitli engelliler engelli'
    $tm = Measure-GdpiMod $tah @{ a = 'ACIK'; b = 'ACIK'; c = 'DNS_YOK' }
    Assert-Esit 'False|b|0' "$($tm.Tam)|$($tm.Acilan -join ',')|$($tm.Bozulan.Count)" 'eksik tahmin tam degil, acilan kayittan'
    $tum = @{ a = 'ACIK'; b = 'ACIK' }
    foreach ($gercek in @(@{ a = 'ACIK'; b = 'ACIK' }, @{ a = 'ZAMAN_ASIMI'; b = 'SIFIRLANDI' }, @{ a = 'ACIK'; b = 'ZAMAN_ASIMI' })) {
        Assert-Esit $true (Measure-GdpiMod $gercek $tum).Tam 'hepsi acikken sonuc kapaliyken olcumden bagimsiz Tam'
    }
    & {
    function Invoke-GdpiDnsProbe { return [pscustomobject]@{ Cevap = $false } }
    $par = Invoke-GdpiResolverlerParalel @(@{ Adres = '192.0.2.1'; Port = 53 }, @{ Adres = '192.0.2.2'; Port = 5353 }) @('example.com')
    Assert-Esit '2|53|5353' "$($par.Count)|$($par[0].Port)|$($par[1].Port)" 'paralel DNS: sira ve sayi korunur'
    Assert-Esit 'True|True' "$(($par[0].Ulasilamadi -or $par[0].Yakalaniyor))|$(($par[1].Ulasilamadi -or $par[1].Yakalaniyor))" 'paralel DNS: sahte sunucu cozum vermez'
    }

    Write-Host 'Get-GdpiIlerlemeAsamasi'
    function Get-AsamaKodu([string]$s) { $a = Get-GdpiIlerlemeAsamasi $s; if ($a) { return "$($a.Asama)|$($a.Ayrinti)" } return '' }
    Assert-Esit 'internet|' (Get-AsamaKodu '[13:45:36] Internet baglantisi kontrol ediliyor...') 'internet testi'
    Assert-Esit 'ag|Kampus WiFi' (Get-AsamaKodu '[13:45:38] Ag: Kampus WiFi (ag gecidi 00-11-22-33-44-55, anahtar 88)') 'ag adi'
    Assert-Esit 'dns|' (Get-AsamaKodu '[13:45:39] DNS sunuculari deneniyor...') 'dns'
    Assert-Esit 'olcum|' (Get-AsamaKodu '[13:46:01] AdaptiveDPI kapaliyken adresler olculuyor...') 'olcum'
    Assert-Esit 'deneme|-5 --set-ttl 3 -q' (Get-AsamaKodu '[13:46:15] Baslatiliyor: goodbyedpi.exe -5 --set-ttl 3 -q --dns-addr 208.67.222.222 --dns-port 5353') 'mod denemesi (DNS argumanlari atilir)'
    Assert-Esit 'deneme|-9' (Get-AsamaKodu 'Baslatiliyor: goodbyedpi.exe -9') 'DNS argumansiz deneme'
    Assert-Esit 'hizmet|' (Get-AsamaKodu '[13:46:37] Hizmet kuruldu ve baslatildi: "C:\x\goodbyedpi.exe" -5') 'hizmet'
    Assert-Esit 'tamam' ((Get-AsamaKodu '[13:46:39] TAMAM. AdaptiveDPI calisiyor (hizmet).') -replace '\|.*$', '') 'tamam'
    Assert-Esit 'portal' ((Get-AsamaKodu '[13:45:21] HATA: Internet testi basarisiz. Agin giris sayfasi (captive portal) varsa') -replace '\|.*$', '') 'giris sayfasi hatasi'
    Assert-Esit 'hata|Hicbir mod calismadi' (Get-AsamaKodu 'HATA: Hicbir mod calismadi') 'genel hata'
    Assert-Esit '' (Get-AsamaKodu '[13:46:15]     Discord: 6/6 acik') 'ilgisiz satir'
    Assert-Esit '' (Get-AsamaKodu '') 'bos satir'

    Write-Host 'Arayuz: durum ve site sonucu'
    . (Join-Path $PSScriptRoot 'arayuz.ps1') -YalnizFonksiyonlar
    function New-AB([hashtable]$H) {
        $v = @{ Kurulu = $true; HizmetVar = $true; HizmetBizim = $true; HizmetCalisiyor = $false; PencereSayisi = 0; KilitMesgul = $false; KullaniciDurdurdu = $false; PortalBekliyor = $false }
        foreach ($k in $H.Keys) { $v[$k] = $H[$k] }
        return [pscustomobject]$v
    }
    Assert-Esit 'Acik|durdur' ((Get-ArayuzDurumu (New-AB @{ HizmetCalisiyor = $true })) | ForEach-Object { "$($_.Kod)|$($_.Eylem)" }) 'hizmet calisiyor: Acik, Durdur'
    Assert-Esit 'Kapali|baslat' ((Get-ArayuzDurumu (New-AB @{})) | ForEach-Object { "$($_.Kod)|$($_.Eylem)" }) 'kurulu, kapali: Baslat'
    Assert-Esit 'Kurulmamis|kur' ((Get-ArayuzDurumu (New-AB @{ Kurulu = $false; HizmetVar = $false; HizmetBizim = $false })) | ForEach-Object { "$($_.Kod)|$($_.Eylem)" }) 'kurulu degil: Kur'
    Assert-Esit 'Acik|durdur' ((Get-ArayuzDurumu (New-AB @{ Kurulu = $false; HizmetVar = $false; HizmetBizim = $false; PencereSayisi = 1 })) | ForEach-Object { "$($_.Kod)|$($_.Eylem)" }) 'kurulmadan calisiyor: Acik'
    Assert-Esit 'Cakisma|degistir' ((Get-ArayuzDurumu (New-AB @{ HizmetBizim = $false })) | ForEach-Object { "$($_.Kod)|$($_.Eylem)" }) 'baska GoodbyeDPI: degistir'
    Assert-Esit 'Ayarlaniyor|' ((Get-ArayuzDurumu (New-AB @{ KilitMesgul = $true; HizmetCalisiyor = $true })) | ForEach-Object { "$($_.Kod)|$($_.Eylem)" }) 'bekci ayarliyor: dugme yok'
    Assert-Esit 'Portal|baslat' ((Get-ArayuzDurumu (New-AB @{ PortalBekliyor = $true })) | ForEach-Object { "$($_.Kod)|$($_.Eylem)" }) 'giris sayfasi bekleniyor'
    Assert-Esit 'Kapali' (Get-ArayuzDurumu (New-AB @{ PortalBekliyor = $true; KullaniciDurdurdu = $true })).Kod 'kullanici durdurduysa portal degil Kapali'
    $ss = Get-ArayuzSiteSonucu @('Kontrol ediliyor: x.com ...', '', 'SONUC: SNI ENGELI (atlatilabilir)', '  Site adini goren bir filtre.') 10
    Assert-Esit 'Engelli|True|True' "$($ss.Baslik.Substring(0, 7))|$([bool]$ss.Aciklama)|$($ss.Eklenebilir)" 'site sonucu ayristirilir ve Turkcelesir'
    $ss2 = Get-ArayuzSiteSonucu @('SONUC: SNI ENGELI', '  a', 'Tekrar deneniyor: x', 'SONUC: ACILIYOR', '  Site artik aciliyor.') 0
    Assert-Esit 'Site a|False' "$($ss2.Baslik.Substring(0, 6))|$($ss2.Eklenebilir)" 'ekleme sonrasi son sonuc kullanilir'
    Assert-Esit $false ([string]::IsNullOrEmpty((Get-ArayuzSiteSonucu @() 1).Baslik)) 'ciktisiz hata: yine bir baslik'
    Assert-Esit $true ([bool](Get-ArayuzAsamaMetni ([pscustomobject]@{ Asama = 'deneme'; Ayrinti = 'x' }) 3)) 'asama metni var'

    Write-Host 'New-GdpiKisayol'
    $lnkTest = Join-Path $env:TEMP "gdpi_test_$(Get-Random).lnk"
    New-GdpiKisayol $lnkTest 'C:\AdaptiveDPI'
    $lb = [IO.File]::ReadAllBytes($lnkTest)
    Assert-Esit 0x20 ($lb[0x15] -band 0x20) 'yonetici olarak calistir isareti'
    $ls = (New-Object -ComObject WScript.Shell).CreateShortcut($lnkTest)
    Assert-Esit $true ($ls.TargetPath -like '*\powershell.exe') 'hedef powershell'
    Assert-Esit $true ($ls.Arguments -like '*-WindowStyle Hidden*C:\AdaptiveDPI\araclar\arayuz.ps1*') 'arguman: gizli pencere + arayuz.ps1'
    Remove-Item $lnkTest

    Write-Host 'Betiklerdeki Gdpi komutlari tanimli'
    foreach ($b in @('kur.ps1', 'guncelle.ps1', 'site_kontrol.ps1', 'bekci.ps1', 'oto_baslat.ps1', 'menu.ps1', 'arayuz.ps1', 'tani.ps1', 'ortak.ps1') +
        @(Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'moduller') -Filter '*.ps1' -File | ForEach-Object { "moduller\$($_.Name)" })) {
        $ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot $b), [ref]$null, [ref]$null)
        $adlar = @($ast.FindAll({ param($n) $n -is [Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() } | Where-Object { $_ -match '-Gdpi' } | Select-Object -Unique)
        $yerel = @($ast.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object { $_.Name })
        $eksik = @($adlar | Where-Object { $yerel -notcontains $_ -and -not (Get-Command $_ -ErrorAction SilentlyContinue) })
        Assert-Esit '' ($eksik -join ', ') "$b : tanimsiz komut yok"
    }

    Write-Host 'ConvertTo-GdpiKurulumKoku'
    Assert-Esit 'C:\AdaptiveDPI' (ConvertTo-GdpiKurulumKoku '"C:\AdaptiveDPI\x86_64\goodbyedpi.exe" -5 -q --blacklist C:\AdaptiveDPI\x86_64\gdpi_blacklist.txt') 'tirnakli yol'
    Assert-Esit 'C:\X' (ConvertTo-GdpiKurulumKoku 'C:\X\x86\goodbyedpi.exe -9') 'tirnaksiz yol'
    Assert-Esit $null (ConvertTo-GdpiKurulumKoku '"C:\Windows\system32\svchost.exe" -k x') 'goodbyedpi degil'
    Assert-Esit $null (ConvertTo-GdpiKurulumKoku '') 'bos'

    Write-Host 'New-GdpiBekciGorevXml'
    $x = [xml](New-GdpiBekciGorevXml 'C:\AdaptiveDPI\araclar\bekci.ps1')
    Assert-Esit 'S-1-5-18' $x.Task.Principals.Principal.UserId 'SYSTEM olarak calisir'
    Assert-Esit 'false' $x.Task.Settings.DisallowStartIfOnBatteries 'pilde de baslar'
    Assert-Esit 'false' $x.Task.Settings.StopIfGoingOnBatteries 'pile gecince durmaz'
    Assert-Esit $true ($x.Task.Triggers.EventTrigger.Subscription -like '*EventID=10000*') 'ag baglantisi olayinda tetiklenir'
    Assert-Esit $false ([bool]($x.Task.RegistrationInfo.PSObject.Properties.Name -contains 'Author')) 'kullanici adi (Author) icermez'

    Write-Host 'ConvertTo-GdpiKomutSatiri'
    Assert-Esit '"C:\AdaptiveDPI\x86_64\goodbyedpi.exe" -5 --set-ttl 3 -q --blacklist C:\AdaptiveDPI\x86_64\gdpi_blacklist.txt' `
        (ConvertTo-GdpiKomutSatiri 'C:\AdaptiveDPI\x86_64\goodbyedpi.exe' @('-5', '--set-ttl', '3', '-q', '--blacklist', 'C:\AdaptiveDPI\x86_64\gdpi_blacklist.txt')) 'bosluksuz argumanlar'
    Assert-Esit '"C:\a b\g.exe" --blacklist "C:\a b\l.txt"' (ConvertTo-GdpiKomutSatiri 'C:\a b\g.exe' @('--blacklist', 'C:\a b\l.txt')) 'bosluklu arguman tirnaklanir'
    Assert-Esit '"C:\g.exe"' (ConvertTo-GdpiKomutSatiri 'C:\g.exe' @()) 'argumansiz'

    Write-Host 'Test-GdpiHizmetBizim'
    Assert-Esit $true (Test-GdpiHizmetBizim 'AdaptiveDPI: -5 --set-ttl 3 -q / DNS 208.67.222.222:5353') 'bizim hizmet'
    Assert-Esit $false (Test-GdpiHizmetBizim 'Turkiye icin DNS zorlamasini kaldirir.') 'upstream hizmet'
    Assert-Esit $false (Test-GdpiHizmetBizim '') 'aciklamasiz'

    Write-Host 'ConvertFrom-GdpiSurucuYolu'
    Assert-Esit 'C:\x\WinDivert64.sys' (ConvertFrom-GdpiSurucuYolu '\??\C:\x\WinDivert64.sys') 'NT on eki'
    Assert-Esit 'C:\x\WinDivert64.sys' (ConvertFrom-GdpiSurucuYolu '\\?\C:\x\WinDivert64.sys') 'Win32 uzun yol on eki'
    Assert-Esit 'C:\x\WinDivert64.sys' (ConvertFrom-GdpiSurucuYolu 'C:\x\WinDivert64.sys') 'on eksiz'

    . (Join-Path $PSScriptRoot 'testler\regresyon.ps1')
    if ($script:hata) { Write-Host "$script:hata test BASARISIZ" -ForegroundColor Red; exit 1 }
    Write-Host "Tum testler gecti ($script:sayac kontrol)." -ForegroundColor Green
} finally {
    $env:ProgramData = $eskiProgramData; $env:PUBLIC = $eskiPublic; $env:TEMP = $testUst; $env:TMP = $eskiTmp
    $gercek = (Resolve-Path -LiteralPath $testKok).Path
    if ((Split-Path $gercek -Parent) -eq $testUst -and (Split-Path $gercek -Leaf) -match '^AdaptiveDPI-test-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $gercek -Recurse -Force -ErrorAction Stop
    }
}
