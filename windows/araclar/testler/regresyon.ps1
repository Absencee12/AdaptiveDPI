# Yalnizca testler.ps1'in olusturdugu gecici dizinde ve sahte Windows bagimliliklariyla.
if (-not $testKok -or $testKok -ne $env:ProgramData -or (Split-Path $testKok -Leaf) -notmatch '^AdaptiveDPI-test-[a-f0-9]{32}$') {
    throw 'Once testler.ps1 calistirilmali.'
}
Write-Host 'Tur ve olcum regresyonlari'
Assert-Esit $false (Test-Esit $null '') 'null bos metinden farkli'
Assert-Esit $false (Test-Esit $false 'False') 'mantiksal deger metinden farkli'
Assert-Esit $false (Test-Esit @('a','b') 'a b') 'dizi metinden farkli'
Assert-Esit $true (Test-Esit @('a','b') @('a','b')) 'dizi oge karsilastirmasi'
Assert-Esit $false (Test-Esit @('a','b') @('b','a')) 'dizi sirasi'
& {
    $hedefler = @(1..20 | ForEach-Object { "site$_" })
    $sonuclar = @{}
    foreach ($n in $hedefler[0..9]) { $sonuclar[$n] = 'ACIK' }
    $s = Get-GdpiGrupOzeti $hedefler $sonuclar
    Assert-Esit 10 $s.Acik 'yalnizca olculen 10 acik'
    Assert-Esit 10 $s.Olculemeyen.Count 'eksik 10 olculemedi'
    Assert-Esit 0 (Get-GdpiGrupOzeti $hedefler @{}).Acik 'bos sonuc acik degil'
    Assert-Esit 20 (Get-GdpiGrupOzeti $hedefler @{}).Olculemeyen.Count 'tum adlar eksik'
    $r = Select-GdpiDns @([pscustomobject]@{Aday='A'; Sonuc=@{a=$false;b=$false}}) @('a','b')
    Assert-Esit $null $r.Secilen 'sifir hedef cozen DNS secilmez'
    Assert-Esit $false $r.Tam 'sifir basari tam degil'
    # Bir kampus aginda goruldu: ilk sunucu iki ornek siteyi, ikincisi bir zorunlu adresi cozemiyor.
    $dnsTablo = @([pscustomobject]@{Aday='A'; Sonuc=@{z1=$true;z2=$true;o1=$false;o2=$false}},
        [pscustomobject]@{Aday='B'; Sonuc=@{z1=$true;z2=$false;o1=$true;o2=$true}})
    $r = Select-GdpiDns $dnsTablo @('z1','z2','o1','o2') @('o1','o2')
    Assert-Esit 'A' $r.Secilen 'zorunlu adresleri tam cozen DNS onceliklidir'
    Assert-Esit 'o1,o2' ($r.Cozulemeyen -join ',') 'yalniz ornek adresler eksik'
    Assert-Esit $false $r.Tam 'ornek eksikse tam denmez'
    Assert-Esit 'A' (Select-GdpiDns @($dnsTablo[1],$dnsTablo[0]) @('z1','z2','o1','o2') @('o1','o2')).Secilen 'siradan bagimsiz zorunlu onceligi'
    $dnsTablo += [pscustomobject]@{Aday='C'; Sonuc=@{z1=$true;z2=$true;o1=$true;o2=$false}}
    Assert-Esit 'C' (Select-GdpiDns $dnsTablo @('z1','z2','o1','o2') @('o1','o2')).Secilen 'zorunlu esitse daha cok ornek cozen'
    $yalnizOrnek = @([pscustomobject]@{Aday='D'; Sonuc=@{z1=$false;z2=$false;o1=$true;o2=$true}}, $dnsTablo[1])
    Assert-Esit 'B' (Select-GdpiDns $yalnizOrnek @('z1','z2','o1','o2') @('o1','o2')).Secilen 'ornekler zorunlu eksigini kapatmaz'
    $a = @{Sonuc=@{a=@{Ok=$true;Ipler=@('192.0.2.1')};b=@{Ok=$false;Ipler=@()}}}
    $b = @{Sonuc=@{b=@{Ok=$true;Ipler=@('192.0.2.2')}}}
    $ips = Get-GdpiOlcumAdresleri @('a','b') $a @($b)
    Assert-Esit 0 $ips.b.Count 'diger DNS asil cozum eksigini gizlemez'
    Assert-Esit 'DNS_YOK' (Invoke-GdpiAdresTesti @{ b=@() }).b 'olculemeyen ad tabloda kalir'
    $bos = Measure-GdpiMod @{} @{}
    Assert-Esit $false $bos.Tam 'bos olcum Tam degil'
    Assert-Esit $false $bos.Yeterli 'bos olcum Yeterli degil'
    Assert-Esit $false (Test-GdpiHepsiAcik @{a='DNS_YOK'}) 'DNS yoksa basari yok'
    Assert-Esit $true (Test-GdpiHepsiAcik @{a='ACIK'}) 'tum hedefler acik'
    Assert-Esit $false (Test-GdpiHepsiAcik @{a='ACIK'} @('a','b')) 'eksik sonuc profili dogrulamaz'
    $a.Sonuc.a.Ipler = @('192.0.2.1','192.0.2.2','192.0.2.3','192.0.2.4')
    Assert-Esit 4 (Get-GdpiOlcumAdresleri @('a') $a).a.Count 'secilen sunucunun dort ayri IP adresi korunur'
    $eksik = Measure-GdpiMod @{a='ACIK';b='DNS_YOK'} @{a='ACIK'}
    Assert-Esit $false $eksik.Uygun 'zorunlu alan eksikse kullanma'
    $ornek = Measure-GdpiMod @{a='ACIK';b='DNS_YOK'} @{a='ACIK'} @() @('b')
    Assert-Esit $true $ornek.Yeterli 'ornek eksigini bildir fakat engelleme'
    Assert-Esit $false $ornek.Tam 'ornek eksiginde tam denmez'
    $o = Measure-GdpiMod @{a='TCP_YOK';k='ACIK'} @{a='ACIK';k='TCP_YOK'} @('k')
    Assert-Esit (-99) $o.Puan 'kontrol kaybi cezasi'
    Assert-Esit $null (Select-GdpiMod @([pscustomobject]@{Mod='A';Olcum=$o})) 'tek aday bile olsa kontrol kaybi kabul edilmez'
    Assert-Esit $false (Test-GdpiHizmetOlcumuKabul $o $o) 'iki kotu olcum birbirini dogrulamaz'
    $p=[pscustomobject]@{Acilan=@('x');Bozulan=@()};$h=[pscustomobject]@{Acilan=@('y');Bozulan=@()}
    Assert-Esit $false (Test-GdpiHizmetOlcumuKabul $p $h) 'ayni sayi farkli adlar'
    Assert-Esit $true (Get-GdpiIlkKapsam 'Liste' $false) 'cakisan profil listeyi asamaz'
    Assert-Esit $false (Get-GdpiIlkKapsam 'Tum' $true) 'cakisan profil tum tercihini degistiremez'
    Assert-Esit $true (Get-GdpiIlkKapsam 'Otomatik' $true) 'otomatikte kayitli kapsam'
    $aday = [pscustomobject]@{ Mod='deneme'; Blacklist=$false; Olcum=(Measure-GdpiMod @{a='ACIK'} @{a='ACIK'}) }
    Assert-Esit $null (Select-GdpiMod @($aday) 'Liste') 'tum siteler adayi liste icin secilmez'
    $aday.Blacklist=$true
    Assert-Esit 'deneme' (Select-GdpiMod @($aday) 'Liste').Mod 'liste adayi kabul'
    $reddedildi=$false
    try { Save-GdpiProfil 'test1' @{KapsamTercihi='Liste';Blacklist=$false} } catch { $reddedildi=$true }
    Assert-Esit $true $reddedildi 'tutarsiz profil yazilmaz'
}

Write-Host 'Kurulum ve geri alma'
& {
    $d = Join-Path $testKok 'paket'
    [void][IO.Directory]::CreateDirectory($d)
    $plan = @(foreach ($ad in 'ilk','yeni','son') {
        [pscustomobject]@{ Yol=(Join-Path $d "$ad.txt"); Veri=[Text.Encoding]::ASCII.GetBytes('yeni') }
    })
    $ilk=$plan[0].Yol; $ek=$plan[1].Yol; $son=$plan[2].Yol
    [IO.File]::WriteAllText($ilk,'eski')
    [IO.File]::WriteAllText($son,'eski')
    $h = [pscustomobject]@{ Durum='Running' }
    $sayac = @{ N=0; Calisiyor=$true }
    function Set-GdpiPaketDosyasi($Girdi) {
        $sayac.N++
        if ($sayac.N -eq $hatali) { throw "yapay hata $hatali" }
        Set-GdpiDosya $Girdi.Yol $Girdi.Veri
    }
    foreach ($hatali in 1,2,3,4) {
        $sayac.N=0
        $kod = Invoke-GdpiPaketIslemi $plan $h @() { $sayac.Calisiyor=$false } {
            if ($hatali -eq 4) { throw 'hizmet dogrulama hatasi' }
        } {} { $sayac.Calisiyor=$true } 6>$null
        Assert-Esit 5 $kod "geri alma kodu $hatali"
        Assert-Esit 'eski' ([IO.File]::ReadAllText($ilk)) "ilk dosya $hatali"
        Assert-Esit 'eski' ([IO.File]::ReadAllText($son)) "son dosya $hatali"
        Assert-Esit $false ([IO.File]::Exists($ek)) "fazladan dosya yok $hatali"
        Assert-Esit $true $sayac.Calisiyor "eski durum $hatali"
    }
    $hatali=0
    Assert-Esit 0 (Invoke-GdpiPaketIslemi $plan $h @() {} {} {} {}) 'tum dosyalar basarili'
    Assert-Esit 'yeni' ([IO.File]::ReadAllText($ilk)) 'yeni surum kaydedildi'
    Assert-Esit 0 @(Get-ChildItem -LiteralPath $testKok -Filter 'AdaptiveDPI-yedek-*').Count 'gereksiz yedek temizlendi'
    Assert-Esit 6 (Invoke-GdpiPaketIslemi $plan $h @() {} {throw 'yapay'} {} {throw 'geri alma testi'} 6>$null) 'geri alma hatasi ayri bildirilir'
    Assert-Esit 1 @(Get-ChildItem -LiteralPath $testKok -Filter 'AdaptiveDPI-yedek-*').Count 'geri alma hatasinda yedek tutulur'
    $src = Join-Path $d 'source'
    [void][IO.Directory]::CreateDirectory($src)
    [IO.File]::WriteAllText((Join-Path $src 'hedefler.txt'),'new')
    [IO.File]::WriteAllText((Join-Path $src 'AdaptiveDPI.cmd'),'test')
    [IO.File]::WriteAllText((Join-Path $d 'hedefler.txt'),'custom')
    $p = @(New-GdpiPaketPlani $src $d 'test')
    Assert-Esit 0 @($p | Where-Object { $_.Yol -like '*\hedefler.txt' }).Count 'ozellestirilen liste korunur'
    Assert-Esit 1 @($p | Where-Object { $_.Yol -like '*\AdaptiveDPI.cmd' }).Count 'kok dosyalari plana dahil'
    [IO.File]::WriteAllText((Join-Path $d '.hedefler-varsayilan.sha256'),'onceki')
    $p = @(New-GdpiPaketPlani $d $d 'test')
    Assert-Esit 0 @($p | Where-Object { $_.Yol -like '*.sha256' }).Count 'ayni klasorde ozel liste varsayilan olmaz'
}

Write-Host 'Bekci, guncelleme, sonuc ve surucu'
& {
    $g = New-Girdi @{HizmetCalisiyor=$false; ArdisikBasarisiz=3; BasarisizAyniAg=$true; SonAyarlamaDk=5}
    Assert-Esit 'Hicbir' (Get-GdpiBekciKarari $g).Eylem 'Baslat yeniden ayarlama bekleme suresini atlayamaz'
    $g.SonAyarlamaDk=60
    Assert-Esit 'Baslat' (Get-GdpiBekciKarari $g).Eylem 'bekleme bitti'
    $durum=Read-GdpiBekciDurum
    $durum.PortalIcinDurduruldu=$true
    Save-GdpiBekciDurum $durum
    Assert-Esit $true (Test-GdpiPortalBekliyor (Read-GdpiBekciDurum)) 'sirali sozlukten portal bilgisi'
    Set-GdpiKullaniciDurdurdu $true
    Assert-Esit $true (Test-GdpiKullaniciDurdurdu) 'durdurma kaydedildi'
    function Start-Service { throw 'gercek hizmete erisim yasak' }
    $neden=''
    try { Start-GdpiHizmet } catch { $neden=$_.Exception.Message }
    Assert-Esit $true ($neden -like 'Kullanici*') 'son anda durdurma etkin'
    Set-GdpiKullaniciDurdurdu $false
    function Get-ScheduledTask { [pscustomobject]@{State='Disabled'} }
    function Register-ScheduledTask { throw 'devre disi gorev tekrar kaydedilmemeli' }
    Assert-Esit 'DevreDisi' (Get-GdpiBekciGorevDurumu) 'devre disi gorev'
    Assert-Esit $false (Test-GdpiBekciKurulu) 'devre disi bekci etkin sayilmaz'
    Assert-Esit 'Manual' (Get-GdpiHizmetBaslangicTuru) 'kapali gorev tercihi korunur'
    Install-GdpiBekci 'test.ps1' -WarningAction SilentlyContinue
    Assert-Esit $true (Test-GdpiSurucuBizim '\??\C:\AdaptiveDPI\x86_64\WinDivert64.sys' 'C:\AdaptiveDPI') 'yerel surucu'
    Assert-Esit $false (Test-GdpiSurucuBizim 'C:\AdaptiveDPI-eski\x86_64\WinDivert64.sys' 'C:\AdaptiveDPI') 'benzer adli klasoru koru'
    Assert-Esit $false (Test-GdpiSurucuBizim 'C:\Diger\WinDivert64.sys' 'C:\AdaptiveDPI') 'yabanci surucuyu koru'
    function Get-CimInstance { [pscustomobject]@{PathName='C:\Diger\WinDivert64.sys'; State='Running'} }
    function sc.exe { throw 'yabanci surucuye erisim' }
    Assert-Esit 2 @(Remove-GdpiWinDivert 'C:\AdaptiveDPI').Count 'yabanci surucu adlarini islemeden atla'
    function Invoke-RestMethod { throw 'yapay kesinti' }
    $kayit = [ordered]@{ Kontrol=(Get-Date).AddDays(-5).ToString('o'); SonHata=$null; Surum='v99.0.0'; Url='https://example.org/'; Tarih='x'; Zip=$null; Ozet=$null; ZipAdi=$null }
    Write-GdpiJson (Join-Path $Global:GdpiVeriDizini 'guncelleme.json') $kayit
    $r=Get-GdpiSonSurum -Zorla
    Assert-Esit $false $r.Dogrulandi 'eski kayit dogrulandi sayilmaz'
    Assert-Esit $false $r.Yeni 'eski kayit indirilmez'
    Assert-Esit $false (Test-GdpiGuncellemeSorulsun $true $r '') 'eski kayit icin bant gosterilmez'
    Assert-Esit $true ([bool]$r.SonHata) 'ag hatasi kaydedildi'
    Assert-Esit $kayit.Kontrol $r.Kontrol 'son basarili kontrol korunur'
    Assert-Esit 1 (ConvertTo-GdpiKurulumKodu 2) 'kurulum 2 guncel degil'
    Assert-Esit 6 (ConvertTo-GdpiKurulumKodu 6) 'geri alma hatasi iletilir'
    Assert-Esit $false ((Get-ArayuzSiteSonucu @('SONUC: ACILIYOR') 1).Baslik -like 'Site *') 'hatali cikista eski sonuc kullanilmaz'
    Assert-Esit $null (Read-GdpiIslemSonucu 'normal satir') 'gunluk satiri sonuc degil'
    $r=Read-GdpiIslemSonucu '@@ADPI {"Islem":"kur","Kod":5,"Durum":"Hata"}'
    Assert-Esit 5 $r.Kod 'ortak cikis kodu'
    Assert-Esit 'kur' $r.Islem 'islem adi korunur'
}

& {
    function Test-GdpiAdmin { return $false }
    function Get-ScheduledTask { return $null }
    Assert-Esit 'Bilinmiyor' (Get-GdpiBekciGorevDurumu) 'yetkisiz gorev sorgusu yok sayilmaz'
    $kontrol = @{ N = 0 }
    function Get-GdpiRunning {
        [pscustomobject]@{Path=(Get-GdpiExe);Id=1}
        [pscustomobject]@{Path='C:\Diger\goodbyedpi.exe';Id=2}
    }
    function Stop-Process { $kontrol.N++ }
    $engellendi = $false
    try { Stop-GdpiPencereIslemleri } catch { $engellendi = $_.Exception.Message -like 'Baska klasordeki*' }
    Assert-Esit $true $engellendi 'diger klasordeki kopyaya dokunulmaz'
    Assert-Esit 0 $kontrol.N 'yol denetimi tum islemlerden once'
}

& {
    $d = Join-Path $testKok 'bos-paket'
    $onceden = Join-Path $d 'onceden'
    $dolu = Join-Path $d 'dolu'
    $yeni = Join-Path $d 'araclar\moduller'
    [void][IO.Directory]::CreateDirectory($onceden)
    $plan = @(foreach ($p in $onceden,$dolu,$yeni) { [pscustomobject]@{ Yol = (Join-Path $p 'test.ps1') } })
    $eksik = @(Get-GdpiEksikPaketDizinleri $d $plan)
    [void][IO.Directory]::CreateDirectory($yeni)
    [void][IO.Directory]::CreateDirectory($dolu)
    $dosya = Join-Path $dolu 'koru.txt'
    [IO.File]::WriteAllText($dosya, 'koru')
    Remove-GdpiBosPaketDizinleri $eksik
    Assert-Esit $false ([IO.Directory]::Exists((Join-Path $d 'araclar'))) 'yeni bos klasorler kaldirildi'
    Assert-Esit $true ([IO.Directory]::Exists($onceden)) 'onceki bos klasor korunur'
    Assert-Esit 'koru' ([IO.File]::ReadAllText($dosya)) 'sonradan eklenen dosyaya dokunulmaz'
}
