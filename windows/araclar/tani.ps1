# AdaptiveDPI - ag tani araci
# Yonetici yetkisi GEREKMEZ. Hicbir ayari degistirmez; yalnizca okur ve test eder.
# Rapor ekrana yazilir ve tani_rapor.txt dosyasina kaydedilir.

. (Join-Path $PSScriptRoot 'ortak.ps1')

$rapor = New-Object System.Collections.Generic.List[string]
function Out-Rapor([string]$s = '', [string]$Renk = 'Gray') { $rapor.Add($s); Write-Host $s -ForegroundColor $Renk }
function Out-Baslik([string]$s) { Out-Rapor ''; Out-Rapor "=== $s ===" 'White' }

Out-Rapor "AdaptiveDPI tani raporu - $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
try { $hedef = Read-GdpiHedefler } catch { Out-Rapor "HATA: $($_.Exception.Message)" 'Red'; exit 1 }
$adlar = @($hedef.Testler | ForEach-Object { $_.Ad })
$oneriler = New-Object System.Collections.Generic.List[string]

# --- 1. Ag ------------------------------------------------------------------
Out-Baslik '1. Ag'
$ag = Get-GdpiAgKimligi
if ($ag) {
    Out-Rapor "Baglanti: $($ag.Etiket)   ag gecidi MAC: $(if ($ag.Mac) { $ag.Mac } else { 'bulunamadi' })"
    if ($ag.Anahtar) {
        $p = Read-GdpiProfil $ag.Anahtar
        if ($p) { Out-Rapor "Kayitli profil: mod '$($p.Mod)', DNS $($p.DnsV4), $($p.Tarih)" } else { Out-Rapor 'Kayitli profil: yok' }
    }
} else { Out-Rapor 'Varsayilan ag gecidi yok - internete bagli degilsiniz.' 'Red' }
$dns = Get-DnsClientServerAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.ServerAddresses } |
    ForEach-Object { "$($_.InterfaceAlias): $($_.ServerAddresses -join ', ')" }
Out-Rapor "Windows DNS: $($dns -join ' | ')"
$v6 = Test-GdpiHasGlobalIPv6
Out-Rapor "Genel IPv6 adresi: $(if ($v6) { 'VAR' } else { 'yok' })"
$net = Test-GdpiInternet
if ($net) { Out-Rapor 'Internet testi: OK' }
else { Out-Rapor 'Internet testi: BASARISIZ - giris sayfasi (captive portal) olabilir' 'Red'; $oneriler.Add('Agin giris sayfasindan oturum acin, sonra tekrar deneyin.') }

# --- 2. GoodbyeDPI ------------------------------------------------------------
Out-Baslik '2. GoodbyeDPI'
$proc = @(Get-GdpiRunning)
Out-Rapor "Calisan goodbyedpi.exe: $(if ($proc.Count) { ($proc | ForEach-Object { "PID $($_.Id)" }) -join ', ' } else { 'yok' })"
Out-Rapor "GoodbyeDPI hizmeti: $(Get-GdpiServiceState)"
$gorevDurumu = Get-GdpiBekciGorevDurumu
Out-Rapor "Bekci (zamanlanmis gorev): $gorevDurumu$(if (Test-GdpiKullaniciDurdurdu) { ' - kullanici durdurdu' })"
foreach ($s in @(Get-GdpiBilinenSorunlar)) { Out-Rapor "SORUN: $s" 'Red'; $oneriler.Add($s) }
if (-not (Test-Path (Get-GdpiExe))) { Out-Rapor "goodbyedpi.exe BULUNAMADI: $(Get-GdpiExe)" 'Red'; $oneriler.Add('goodbyedpi.exe silinmis; antivirus dislamalarina klasoru ekleyip ZIP''i yeniden cikarin.') }
if ($proc.Count) { Out-Rapor 'NOT: GoodbyeDPI acik. Asagidaki sonuclar GoodbyeDPI ACIKKEN olculmustur.' 'Yellow' }

# --- 3. DNS trafigi yakalaniyor mu ------------------------------------------
Out-Baslik '3. DNS trafigi yolda yakalaniyor mu? (var olmayan sunucuya sorgu testi)'
foreach ($port in @(53) + @($Global:GdpiDnsV4 | ForEach-Object { $_.Port } | Sort-Object -Unique)) {
    $y = Test-GdpiPortYakalaniyor $port
    $kim = ''
    if ($y) { $kim = $(if ($proc.Count) { ' (GoodbyeDPI yonlendirmesi veya ag)' } else { ' (ag / ISS)' }) }
    Out-Rapor ('port {0,-5}: {1}{2}' -f $port, $(if ($y) { 'YAKALANIYOR' } else { 'hayir' }), $kim)
}

# --- 4. DNS sunuculari --------------------------------------------------------
Out-Baslik "4. DNS sunuculari ($($adlar.Count) hedef adres)"
$tablo = @(); $cevaplar = @{}
foreach ($c in $Global:GdpiDnsV4) {
    $r = Test-GdpiResolver $c.Adres $c.Port $adlar
    $etiket = "$($c.Ad) $($c.Adres):$($c.Port)"
    $ok = @{}
    if ($r.Yakalaniyor) { Out-Rapor ('{0,-34} port yakalaniyor - sonuc guvenilmez' -f $etiket) 'Yellow' }
    elseif ($r.Ulasilamadi) { Out-Rapor ('{0,-34} ULASILAMIYOR' -f $etiket) 'Yellow' }
    else {
        foreach ($n in $adlar) { $ok[$n] = $r.Sonuc[$n].Ok }
        $bozuk = @($adlar | Where-Object { -not $ok[$_] })
        Out-Rapor ('{0,-34} {1}/{2}' -f $etiket, ($adlar.Count - $bozuk.Count), $adlar.Count) $(if ($bozuk.Count) { 'Yellow' } else { 'Green' })
        foreach ($b in $bozuk) { Out-Rapor "      - $b : $($r.Sonuc[$b].Aciklama)" 'Yellow' }
    }
    $tablo += [pscustomobject]@{ Aday = $etiket; Sonuc = $ok }
    $cevaplar[$etiket] = $r
}
$secim = Select-GdpiDns $tablo $adlar @($hedef.Testler | Where-Object { $_.Ornek } | ForEach-Object { $_.Ad })
if ($secim.Cozulemeyen.Count) { Out-Rapor "Aday DNS seciminde eksik kalan adresler: $($secim.Cozulemeyen -join ', ')" 'Yellow' }
if ($secim.Secilen) { Out-Rapor "Onerilen DNS: $($secim.Secilen)" 'Green' }
else { Out-Rapor 'Hicbir DNS sunucusuna ulasilamadi.' 'Red'; $oneriler.Add('Ag standart disi DNS portlarini engelliyor olabilir.') }

# --- 5. Sistem DNS'i (port 53) --------------------------------------------------
Out-Baslik '5. Windows uzerinden cozumleme (port 53)'
function Resolve-GdpiSistem([string]$n) {
    try {
        $ips = @(Resolve-DnsName $n -Type A -DnsOnly -NoHostsFile -ErrorAction Stop | Where-Object { $_.Type -eq 'A' } | ForEach-Object { $_.IPAddress })
        if ($ips.Count -eq 0) { return 'IP yok - BOZUK CEVAP' }
        $bad = @($ips | Where-Object { -not (Test-GdpiPublicIPv4 $_) })
        if ($bad.Count) { return "sahte/ozel IP $($bad -join ',')" }
        return ''
    } catch { return 'COZULEMEDI' }
}
$sistemSorun = 0; $gecici = @(); $dnsEngelSayisi = 0
foreach ($n in $adlar) {
    $h = Resolve-GdpiSistem $n
    if ($h) {
        Start-Sleep -Milliseconds 300
        $h2 = Resolve-GdpiSistem $n
        if (-not $h2) { $gecici += $n; continue }
        # Ag DNS duzeyinde mi engelliyor? HTTPS uzerinden (DoH, agin DNS yakalamasindan etkilenmez) karsilastir.
        $doh = Invoke-GdpiDohProbe $n
        if ($doh.Ok) { Out-Rapor "$n : $h2  -> DNS ENGELI ($($doh.Saglayici) DoH cozuyor: $($doh.Ipler[0]))" 'Red'; $dnsEngelSayisi++ }
        elseif ($doh.Saglayici) { Out-Rapor "$n : $h2  (DoH da cozemedi - ad gercekten yok olabilir)" 'Yellow' }
        else { Out-Rapor "$n : $h2  (DoH'a ulasilamadi)" 'Yellow' }
        $sistemSorun++
    }
}
if ($dnsEngelSayisi) { $oneriler.Add("Bu agin DNS'i $dnsEngelSayisi adresi engelliyor (DoH ile cozuluyor). Bolum 4'te calisan bir DNS sunucusu varsa GoodbyeDPI bunu asar; yoksa Windows'ta sifreli DNS (DoH) acmak gerekir.") }
if ($gecici.Count) { Out-Rapor "Gecici hata (tekrar denemede cozuldu): $($gecici -join ', ')" }
if ($sistemSorun -eq 0) { Out-Rapor "Tum $($adlar.Count) adres duzgun cozuldu." 'Green' }
elseif (-not $proc.Count) { $oneriler.Add('Windows DNS''i bazi adresleri bozuk cozuyor; GoodbyeDPI''in DNS yonlendirmesi bunu duzeltir.') }
try {
    $eg = (Resolve-DnsName o-o.myaddr.l.google.com -Type TXT -DnsOnly -ErrorAction Stop | Where-Object { $_.Strings } | ForEach-Object { $_.Strings }) -join ' '
    Out-Rapor "Sorgulari disariya ileten sunucu: $eg"
} catch { }

# --- 6. Hedeflere erisim (TLS) --------------------------------------------------
Out-Baslik '6. Hedeflere erisim (TLS el sikismasi)'
$adIpler = @{}
foreach ($n in $adlar) { $adIpler[$n] = @() }
if ($secim.Secilen) {
    $adIpler = Get-GdpiOlcumAdresleri $adlar $cevaplar[$secim.Secilen]
} else {
    $adIpler = Get-GdpiOlcumAdresleri $adlar (Resolve-GdpiSistemDns $adlar)
    Out-Rapor 'Olcum Windows DNS ile yapiliyor.' 'Yellow'
}
$tls = Invoke-GdpiAdresTesti $adIpler
# Engel turu icin: adresin sorunlu ilk IP'si
$ipler = @{}
foreach ($n in $adlar) {
    $ipler[$n] = $null
    if ($Global:GdpiSonIpDetay.ContainsKey($n)) {
        $k = @($Global:GdpiSonIpDetay[$n] | Where-Object { $_ -notlike '*=ACIK' } | Select-Object -First 1)
        if ($k.Count) { $ipler[$n] = $k[0].Split('=')[0] }
    }
}
$engelliSay = 0; $kontrolBozuk = 0; $olculemedi = 0
foreach ($g in ($hedef.Testler | Group-Object Grup)) {
    Out-Rapor "[$($g.Name)]" 'White'
    foreach ($t in $g.Group) {
        $d = $tls[$t.Ad]
        if (-not $d -or $d -eq 'DNS_YOK') { $olculemedi++; Out-Rapor "  $($t.Ad) olculemedi" 'Yellow'; continue }
        if ($d -eq 'ACIK') { Out-Rapor ('  {0,-28} acik' -f $t.Ad) 'Green'; continue }
        $tur = Get-GdpiEngelTuru $t.Ad $ipler[$t.Ad] $d
        Out-Rapor ('  {0,-28} {1,-12} -> {2}' -f $t.Ad, $d, $tur) 'Yellow'
        if (@($Global:GdpiSonIpDetay[$t.Ad]).Count -gt 1) { Out-Rapor "      IP'ler: $(@($Global:GdpiSonIpDetay[$t.Ad]) -join '  ')" }
        if ($t.Kontrol) { $kontrolBozuk++ } else { $engelliSay++ }
    }
}

# --- 7. Ozet ------------------------------------------------------------------
Out-Baslik '7. Ozet'
if ($kontrolBozuk) { $oneriler.Add("Engelli olmamasi gereken $kontrolBozuk kontrol sitesine erisilemiyor: genel bir baglanti sorunu (veya GoodbyeDPI modu siteleri bozuyor) olabilir.") }
if ($engelliSay -and $proc.Count) { $oneriler.Add("GoodbyeDPI acik oldugu halde $engelliSay adres engelli: oto_baslat.cmd ile bu aga uygun modu yeniden secin (gerekirse -Yeniden).") }
if ($engelliSay -and -not $proc.Count) { $oneriler.Add("$engelliSay adres engelli: oto_baslat.cmd bu ag icin uygun modu bulur.") }
if ($olculemedi) { $oneriler.Add("$olculemedi hedef olculemedi. Sonuc eksik.") }
if ($adlar.Count -and -not $olculemedi -and -not $engelliSay -and -not $kontrolBozuk) { Out-Rapor 'Listedeki tum adreslere erisilebiliyor.' 'Green' }
foreach ($o in $oneriler) { Out-Rapor "- $o" }

$dosya = Join-Path (Get-GdpiRoot) 'tani_rapor.txt'
$rapor | Set-Content -Path $dosya -Encoding UTF8
Write-Host ''
Write-Host "Rapor kaydedildi: $dosya"
