# AdaptiveDPI - ortak motor (tani.ps1 ve oto_baslat.ps1 tarafindan kullanilir)
# Not: Bu dosya bilerek yalnizca ASCII karakter icerir (Windows PowerShell 5.1 uyumlulugu).

Set-StrictMode -Version 2
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# ---------------------------------------------------------------------------
# DUZENLENEBILIR AYARLAR
# ---------------------------------------------------------------------------

# GoodbyeDPI'in DNS yonlendirmesi icin denenecek sunucular (oncelik sirasi).
# Port 53 KULLANILMAZ: bircok ag 53'u ele gecirir, GoodbyeDPI de 53'u yonlendirir.
$Global:GdpiDnsV4 = @(
    @{ Ad = 'OpenDNS';         Adres = '208.67.222.222'; Port = 5353 },
    @{ Ad = 'OpenDNS (2)';     Adres = '208.67.220.220'; Port = 5353 },
    @{ Ad = 'OpenDNS 443';     Adres = '208.67.222.222'; Port = 443  },
    @{ Ad = 'OpenDNS 443 (2)'; Adres = '208.67.220.220'; Port = 443  },
    @{ Ad = 'Yandex';          Adres = '77.88.8.8';      Port = 1253 }
)
$Global:GdpiDnsV6 = @(
    @{ Ad = 'OpenDNS';         Adres = '2620:119:35::35';     Port = 5353 },
    @{ Ad = 'OpenDNS (2)';     Adres = '2620:119:53::53';     Port = 5353 },
    @{ Ad = 'OpenDNS 443';     Adres = '2620:119:35::35';     Port = 443  },
    @{ Ad = 'Yandex';          Adres = '2a02:6b8::feed:0ff';  Port = 1253 }
)

# Denenecek GoodbyeDPI modlari. Sira, goodbyedpi.exe yardim metnindeki risk sirasini izler:
# once TTL kullanmayan (-9: yanlis SEQ + yanlis checksum), sonra otomatik TTL (-5),
# en son sabit TTL ("DANGEROUS" olarak isaretli). Hepsine -q (QUIC engeli) eklenir; boylece
# uygulamalar GoodbyeDPI'in isleyebildigi TCP'ye duser ve testler gercek kullanimi temsil eder.
#
# Sahte paket TTL'i notu: Sahte paket DPI cihazina ulasmali ama sunucuya ULASMAMALIDIR.
#   --set-ttl N      her hedefe ayni TTL. Uzak sunucularda iyi; ag icindeki yakin bir CDN sunucusu
#                    N adim (hop) uzaktaysa sahte paket sunucuya ulasip baglantiyi bozar.
#   --auto-ttl a1-a2-m  hedefin uzakligini olcup TTL'i ona gore dusurur, en fazla m. m'yi
#                    DPI'in calistigi TTL'e esitlemek: uzak hedeflerde "--set-ttl m" gibi davranir,
#                    yakin hedeflerde ise sahte paket sunucudan once olur.
#
# Ornek olcum (bir kampus agi; DPI ilk 3 hop icinde, ag icindeki bir CDN onbellek sunucusu 5 hop uzakta):
#   -9              Discord'u (Cloudflare) BOZDU, Roblox'u kismen acti
#   -5 / auto-ttl   tutarsiz: ayni modda bazi CDN IP'leri acildi, digerleri acilmadi
#   --set-ttl 5     uzak CDN'lerde calisti, 5 hop uzaktaki ag ici CDN sunucusunu bozdu
#   --set-ttl 3     YAKIN VE UZAK tum hedeflerde calisti
# Bu yuzden sabit TTL'ler KUCUKTEN BUYUGE denenir: DPI'a ulasan en kucuk TTL, yakin
# sunuculara ulasma ihtimali en dusuk olandir. Calismazsa (DPI daha uzaktaysa) bir sonraki denenir.
$Global:GdpiModlar = @(
    '-9',
    '-5 -q',
    '-q --native-frag -f 2 -e 2 --frag-by-sni',   # sahte paketsiz: yalnizca SNI'dan bolme (TTL mesafesinden bagimsiz)
    '-5 --auto-ttl 1-4-5 -q',
    '-5 --set-ttl 3 -q',
    '-5 --set-ttl 4 -q',
    '-5 --set-ttl 5 -q',
    '-5 --set-ttl 6 -q'
)

# Engel sayfasi olarak bilinen IP'ler (bunlara cozulen cevap "bozuk" sayilir).
$Global:GdpiEngelIPleri = @('195.175.254.2')

# Veri klasoru: ag profilleri burada tutulur (yonetici yazar, herkes okur).
$Global:GdpiVeriDizini = Join-Path $env:ProgramData 'AdaptiveDPI'
$Global:GdpiProfilSurumu = 1

$Global:GdpiSurum = '0.4.1'

# Kalici kurulum. Hizmet adi bilerek upstream ile ayni ("GoodbyeDPI"): iki hizmet ayni anda
# kurulamaz, upstream'in service_remove.cmd'si ve REVERT.md rehberi AdaptiveDPI'i da kaldirir.
# Bizim kurdugumuz hizmet aciklamasindaki isaretle ayirt edilir.
$Global:GdpiHizmetAdi = 'GoodbyeDPI'
$Global:GdpiHizmetIsareti = 'AdaptiveDPI'
$Global:GdpiKurulumDizini = Join-Path $env:SystemDrive 'AdaptiveDPI'
$Global:GdpiKurulumIsaretDosyasi = '.adaptivedpi-kurulum'

# ---------------------------------------------------------------------------
# HEDEF LISTESI
# ---------------------------------------------------------------------------

function Get-GdpiRoot { return (Split-Path -Parent $PSScriptRoot) }

# hedefler.txt'yi okur.
# Donus: Testler = @( [pscustomobject]@{ Ad; Grup; Kontrol } ), Blacklist = @('alan.com', ...)
# Kullanicinin yazdigi adresten alan adi: "https://Www.Site.com:443/yol?x" -> www.site.com
# Turkce karakterli adlar punycode'a cevrilir. Gecersizse $null.
function ConvertTo-GdpiAlanAdi([string]$Girdi) {
    if (-not $Girdi) { return $null }
    $s = $Girdi.Trim().ToLowerInvariant()
    $s = $s -replace '^[a-z][a-z0-9+.-]*://', ''
    $s = ($s -split '[/?#]')[0]
    $s = $s -replace '^[^@]*@', '' -replace ':\d+$', '' -replace '\.$', ''
    if (-not $s) { return $null }
    try { $s = (New-Object Globalization.IdnMapping).GetAscii($s) } catch { return $null }
    if ($s -notmatch '^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$') { return $null }
    if ($s -match '^\d+(\.\d+){3}$') { return $null }   # IP adresi alan adi degildir
    return $s
}

# Bir site icin hedefler.txt satirlari: test edilecek ad + tum alt alan adlari icin atlatma kurali.
function Get-GdpiSiteSatirlari([string]$Ad) {
    $kok = $Ad; if ($Ad.StartsWith('www.')) { $kok = $Ad.Substring(4) }
    return @($Ad, "*.$kok")
}

# hedefler.txt metnine bir gruba satir ekler (grup yoksa sona acar). Listede zaten olan satirlar
# tekrar eklenmez. Donus: yeni metin.
function Add-GdpiHedefSatirlari([string]$Metin, [string]$Grup, [string[]]$Satirlar) {
    $metinSatir = @($Metin -split "`r?`n")
    $mevcut = @($metinSatir | ForEach-Object { ($_ -replace '#.*$', '').Trim().ToLowerInvariant() } | Where-Object { $_ })
    $yeni = @($Satirlar | Where-Object { $mevcut -notcontains $_.ToLowerInvariant() })
    if ($yeni.Count -eq 0) { return $Metin }
    $bas = -1
    for ($i = 0; $i -lt $metinSatir.Count; $i++) { if ($metinSatir[$i].Trim() -ieq "[$Grup]") { $bas = $i; break } }
    if ($bas -lt 0) {
        $govde = ($Metin -replace "(`r?`n)+$", '')
        return "$govde`r`n`r`n[$Grup]`r`n$($yeni -join "`r`n")`r`n"
    }
    # Grubun son dolu satirindan sonra ekle (bir sonraki [grup] basligindan once)
    $son = $bas
    for ($i = $bas + 1; $i -lt $metinSatir.Count; $i++) {
        if ($metinSatir[$i].Trim() -match '^\[.+\]$') { break }
        if ($metinSatir[$i].Trim()) { $son = $i }
    }
    $sonuc = @($metinSatir[0..$son]) + $yeni
    if ($son + 1 -lt $metinSatir.Count) { $sonuc += $metinSatir[($son + 1)..($metinSatir.Count - 1)] }
    return ($sonuc -join "`r`n")
}

# "Bu site acilmiyor" karari (saf). $T: Sis (cozum sonucu), Doh (Ok, Ipler), Durum (TLS sonucu), Tur
# (Get-GdpiEngelTuru). Donus: Kod (0 aciliyor, 10 atlatilabilir, 11 GoodbyeDPI acamaz), Renk, Ad, Aciklama.
function Get-GdpiSiteKarari($T, [bool]$GdpiAcik) {
    if (-not $T.Sis.Ok -and -not $T.Doh.Ok) {
        return @{ Kod = 11; Renk = 'Yellow'; Ad = 'Alan adi bulunamadi'; Aciklama = 'Ne Windows DNS''i ne de DoH bu adi buldu. Yazim hatasi olabilir ya da site artik yok.' }
    }
    if ($T.Durum -eq 'ACIK') {
        if (-not $T.Sis.Ok) {
            return @{ Kod = 0; Renk = 'Yellow'; Ad = 'Sunucu acik, ama Windows DNS''i adresi bulamiyor (DNS engeli)'; Aciklama = 'Tarayici siteyi bulamayabilir. GoodbyeDPI aciksa menuden 2 ile yeniden ayarlayin; kapaliysa 1 ile baslatin.' }
        }
        return @{ Kod = 0; Renk = 'Green'; Ad = 'ACILIYOR'; Aciklama = 'Site su an erisilebilir. Tarayicida acilmiyorsa onbellegi temizleyip (Ctrl+F5) tekrar deneyin.' }
    }
    switch ($T.Tur) {
        'SNI engeli' {
            $ek = 'Site adini goren bir filtre baglantiyi kesiyor. GoodbyeDPI bu tur engeli asabilir.'
            if (-not $GdpiAcik) { $ek += ' GoodbyeDPI su an KAPALI.' } else { $ek += ' Su anki ayar bu siteyi acamiyor.' }
            return @{ Kod = 10; Renk = 'Yellow'; Ad = 'SNI ENGELI (atlatilabilir)'; Aciklama = $ek }
        }
        'araya girme (sahte sertifika)' {
            return @{ Kod = 11; Renk = 'Red'; Ad = 'ARAYA GIRME'; Aciklama = 'Ag bu siteye sahte sertifika veriyor (kurum/okul filtresi ya da antivirus). GoodbyeDPI bunu acamaz.' }
        }
        'IP/baglanti engeli' {
            return @{ Kod = 11; Renk = 'Red'; Ad = 'IP ENGELI YA DA SITE KAPALI'; Aciklama = 'Sunucuya hicbir sekilde ulasilamiyor. Site kapali olabilir ya da IP adresi engelli; GoodbyeDPI bunu acamaz (VPN gerekir).' }
        }
        default {
            return @{ Kod = 10; Renk = 'Yellow'; Ad = "Belirsiz ($($T.Durum))"; Aciklama = 'Engel turu kesinlesmedi. Listeye ekleyip yeniden ayarlamak denenebilir.' }
        }
    }
}
function Read-GdpiHedefler([string]$Yol = (Join-Path (Get-GdpiRoot) 'hedefler.txt')) {
    if (-not (Test-Path $Yol)) { throw "Hedef listesi bulunamadi: $Yol" }
    $grup = 'Genel'
    $testler = New-Object System.Collections.Generic.List[object]
    $bl = New-Object System.Collections.Generic.List[string]
    foreach ($satir in Get-Content $Yol) {
        $s = ($satir -replace '#.*$', '').Trim()
        if (-not $s) { continue }
        if ($s -match '^\[(.+)\]$') { $grup = $Matches[1].Trim(); continue }
        $kontrol = ($grup -eq 'Kontrol')
        if ($s.StartsWith('*.')) {
            if (-not $kontrol) { $bl.Add($s.Substring(2).ToLowerInvariant()) }
            continue
        }
        $ad = $s.ToLowerInvariant()
        if (@($testler | Where-Object { $_.Ad -eq $ad }).Count -eq 0) {
            $testler.Add([pscustomobject]@{ Ad = $ad; Grup = $grup; Kontrol = $kontrol; Ornek = (@('Ornek', 'Eklenen') -contains $grup) })
        }
        if (-not $kontrol) { $bl.Add($ad) }
    }
    return [pscustomobject]@{
        Testler   = $testler.ToArray()
        Blacklist = @($bl | Sort-Object -Unique)
    }
}

# ---------------------------------------------------------------------------
# DNS
# ---------------------------------------------------------------------------

function New-GdpiDnsQuery([string]$Name, [int]$Type, [int]$Id) {
    $b = New-Object System.Collections.Generic.List[byte]
    $b.Add([byte](($Id -shr 8) -band 0xFF)); $b.Add([byte]($Id -band 0xFF))
    $b.AddRange([byte[]](1, 0, 0, 1, 0, 0, 0, 0, 0, 0))
    foreach ($l in $Name.TrimEnd('.').Split('.')) {
        $b.Add([byte]$l.Length); $b.AddRange([Text.Encoding]::ASCII.GetBytes($l))
    }
    $b.Add(0); $b.Add(0); $b.Add([byte]$Type); $b.Add(0); $b.Add(1)
    return , $b.ToArray()
}

function Skip-GdpiDnsName([byte[]]$r, [int]$i) {
    while ($i -lt $r.Length) {
        $len = $r[$i]
        if ($len -eq 0) { return $i + 1 }
        if (($len -band 0xC0) -eq 0xC0) { return $i + 2 }
        $i += $len + 1
    }
    return $i
}

function Test-GdpiPublicIPv4([string]$Ip) {
    $o = @($Ip.Split('.') | ForEach-Object { [int]$_ })
    if ($o.Count -ne 4) { return $false }
    if ($o[0] -eq 0 -or $o[0] -eq 10 -or $o[0] -eq 127 -or $o[0] -ge 224) { return $false }
    if ($o[0] -eq 169 -and $o[1] -eq 254) { return $false }
    if ($o[0] -eq 172 -and $o[1] -ge 16 -and $o[1] -le 31) { return $false }
    if ($o[0] -eq 192 -and $o[1] -eq 168) { return $false }
    if ($o[0] -eq 100 -and $o[1] -ge 64 -and $o[1] -le 127) { return $false }
    if ($Global:GdpiEngelIPleri -contains $Ip) { return $false }
    return $true
}

# Bir DNS sunucusuna (IPv4 veya IPv6, herhangi bir port) UDP ile A sorgusu gonderir.
function Invoke-GdpiDnsProbe([string]$Server, [int]$Port, [string]$Name, [int]$TimeoutMs = 2500) {
    $res = [ordered]@{ Sunucu = $Server; Port = $Port; Ad = $Name; Cevap = $false; Rcode = -1; A = @(); CnameSayisi = 0; Hata = '' }
    $addr = $null
    if (-not [Net.IPAddress]::TryParse($Server, [ref]$addr)) { $res.Hata = 'gecersiz adres'; return [pscustomobject]$res }
    $u = New-Object System.Net.Sockets.UdpClient($addr.AddressFamily)
    try {
        $u.Client.ReceiveTimeout = $TimeoutMs
        $id = Get-Random -Minimum 1 -Maximum 65535
        $q = New-GdpiDnsQuery $Name 1 $id
        $ep = New-Object Net.IPEndPoint($addr, $Port)
        [void]$u.Send($q, $q.Length, $ep)
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $r = $null
        while ($sw.ElapsedMilliseconds -lt $TimeoutMs) {
            $from = New-Object Net.IPEndPoint($addr, 0)
            $cand = $u.Receive([ref]$from)
            if ($cand.Length -ge 12 -and (($cand[0] * 256 + $cand[1]) -eq $id)) { $r = $cand; break }
        }
        if ($null -eq $r) { $res.Hata = 'kimlik eslesmedi'; return [pscustomobject]$res }
        $res.Cevap = $true
        $res.Rcode = $r[3] -band 0x0F
        $qd = $r[4] * 256 + $r[5]; $an = $r[6] * 256 + $r[7]
        $i = 12
        for ($k = 0; $k -lt $qd; $k++) { $i = (Skip-GdpiDnsName $r $i) + 4 }
        $ips = @()
        for ($k = 0; $k -lt $an -and $i -lt $r.Length; $k++) {
            $i = Skip-GdpiDnsName $r $i
            $t = $r[$i] * 256 + $r[$i + 1]; $rdl = $r[$i + 8] * 256 + $r[$i + 9]; $i += 10
            if ($t -eq 1 -and $rdl -eq 4) { $ips += ('{0}.{1}.{2}.{3}' -f $r[$i], $r[$i + 1], $r[$i + 2], $r[$i + 3]) }
            elseif ($t -eq 5) { $res.CnameSayisi++ }
            $i += $rdl
        }
        $res.A = $ips
    } catch {
        $res.Hata = 'zaman asimi / engelli'
    } finally { $u.Close() }
    return [pscustomobject]$res
}

# Cevabin "saglam" olup olmadigi: en az bir A kaydi var ve hepsi public.
function Test-GdpiProbeOk($p) {
    if (-not $p.Cevap -or $p.Rcode -ne 0 -or @($p.A).Count -eq 0) { return $false }
    foreach ($ip in $p.A) { if (-not (Test-GdpiPublicIPv4 $ip)) { return $false } }
    return $true
}

function Format-GdpiProbe($p) {
    if (-not $p.Cevap) { return $p.Hata }
    if ($p.Rcode -ne 0) { return "rcode=$($p.Rcode)" }
    if (@($p.A).Count -eq 0) { return "IP yok (CNAME=$($p.CnameSayisi)) - BOZUK CEVAP" }
    $bad = @($p.A | Where-Object { -not (Test-GdpiPublicIPv4 $_) })
    if ($bad.Count -gt 0) { return "sahte/ozel IP: $($bad -join ',')" }
    return "OK $(@($p.A)[0])"
}

# Bir porttaki DNS trafigi yolda yakalaniyor mu? (ag, ISS veya calisan GoodbyeDPI'in kendi yonlendirmesi)
# Var olmayan bir adrese (TEST-NET / dokumantasyon blogu) sorgu gonderir; cevap gelirse yakalaniyordur.
$Global:GdpiYakalamaOnbellek = @{}
function Test-GdpiPortYakalaniyor([int]$Port, [bool]$V6 = $false) {
    $hedef = '192.0.2.1'
    if ($V6) { $hedef = '2001:db8::1' }
    $key = "$hedef|$Port"
    if (-not $Global:GdpiYakalamaOnbellek.ContainsKey($key)) {
        $p = Invoke-GdpiDnsProbe $hedef $Port 'www.google.com' 1500
        $Global:GdpiYakalamaOnbellek[$key] = [bool]$p.Cevap
    }
    return $Global:GdpiYakalamaOnbellek[$key]
}

# Bir sunucuyu verilen adlarla dener. Her ad icin Ok / Sonuc / IP doner.
# Sunucuya hic ulasilamazsa erken durur (Ulasilamadi=$true).
function Test-GdpiResolver([string]$Server, [int]$Port, [string[]]$Names) {
    $v6 = $Server.Contains(':')
    $sonuc = @{}
    if (Test-GdpiPortYakalaniyor $Port $v6) {
        return [pscustomobject]@{ Sunucu = $Server; Port = $Port; Yakalaniyor = $true; Ulasilamadi = $false; Sonuc = $sonuc }
    }
    $ilk = $true
    foreach ($n in $Names) {
        $p = Invoke-GdpiDnsProbe $Server $Port $n
        if (-not $p.Cevap) { $p = Invoke-GdpiDnsProbe $Server $Port $n }   # tek seferlik tekrar
        if ($ilk -and -not $p.Cevap) {
            return [pscustomobject]@{ Sunucu = $Server; Port = $Port; Yakalaniyor = $false; Ulasilamadi = $true; Sonuc = $sonuc }
        }
        $ilk = $false
        $ip = $null; $ipler = @()
        if (Test-GdpiProbeOk $p) { $ipler = @($p.A | Select-Object -Unique); $ip = $ipler[0] }
        $sonuc[$n] = [pscustomobject]@{ Ok = [bool]$ip; Ip = $ip; Ipler = $ipler; Aciklama = (Format-GdpiProbe $p) }
    }
    return [pscustomobject]@{ Sunucu = $Server; Port = $Port; Yakalaniyor = $false; Ulasilamadi = $false; Sonuc = $sonuc }
}

# Birden fazla DNS sunucusunu AYNI ANDA dener (her sunucu ayri runspace'te). Sonuclar Test-GdpiResolver
# ile birebir aynidir ve $Adaylar sirasiyla doner; yalnizca toplam sure en yavas sunucu kadar olur.
# $Adaylar: @( @{ Adres; Port; ... } )
function Invoke-GdpiResolverlerParalel($Adaylar, [string[]]$Names) {
    $Adaylar = @($Adaylar)
    if ($Adaylar.Count -eq 0) { return , @() }
    $iss = [Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
    foreach ($f in 'Test-GdpiResolver', 'Test-GdpiPortYakalaniyor', 'Invoke-GdpiDnsProbe', 'New-GdpiDnsQuery', 'Skip-GdpiDnsName',
        'Test-GdpiPublicIPv4', 'Test-GdpiProbeOk', 'Format-GdpiProbe') {
        $iss.Commands.Add((New-Object Management.Automation.Runspaces.SessionStateFunctionEntry($f, (Get-Command $f -CommandType Function).Definition)))
    }
    $iss.Variables.Add((New-Object Management.Automation.Runspaces.SessionStateVariableEntry('GdpiEngelIPleri', @($Global:GdpiEngelIPleri), '')))
    $iss.Variables.Add((New-Object Management.Automation.Runspaces.SessionStateVariableEntry('GdpiYakalamaOnbellek', @{}, '')))
    $havuz = [runspacefactory]::CreateRunspacePool(1, $Adaylar.Count, $iss, $Host)
    $havuz.Open()
    try {
        $isler = foreach ($c in $Adaylar) {
            $ps = [powershell]::Create(); $ps.RunspacePool = $havuz
            [void]$ps.AddScript('param($S, $P, $N) Test-GdpiResolver $S $P $N').AddArgument($c.Adres).AddArgument([int]$c.Port).AddArgument([string[]]$Names)
            [pscustomobject]@{ Ps = $ps; Is = $ps.BeginInvoke() }
        }
        $sonuc = foreach ($i in @($isler)) {
            $r = $null
            try { $r = @($i.Ps.EndInvoke($i.Is)) | Select-Object -Last 1 } catch { }
            $i.Ps.Dispose()
            # Runspace hata verdiyse (beklenmez) sunucu "ulasilamadi" sayilir
            if ($null -eq $r) { $r = [pscustomobject]@{ Sunucu = ''; Port = 0; Yakalaniyor = $false; Ulasilamadi = $true; Sonuc = @{} } }
            $r
        }
        return , @($sonuc)
    } finally { $havuz.Close(); $havuz.Dispose() }
}

# Goreli DNS secimi (saf fonksiyon; test edilebilir).
# $Tablo: sira korunmus liste, her eleman @{ Aday; Sonuc = @{ ad = $true/$false } } (ulasilamayanlarda Sonuc bos)
# Kural: Hicbir sunucunun cozemedigi ad hesaba katilmaz (listeden kaynakli sorun).
#        Bir sunucu, baska bir sunucunun cozebildigi bir adi cozemiyorsa "eksik" sayilir.
#        Eksigi olmayan ILK sunucu secilir; yoksa en cok adi cozen secilir.
# Bir adin cozum sonucunu Test-GdpiResolver ile ayni bicime getirir; ozel ve engel sayfasi IP'leri elenir.
# (saf fonksiyon, test edilir)
function ConvertTo-GdpiCozumSonucu([string[]]$Ipler, [string]$Hata = '') {
    $gecerli = @($Ipler | Where-Object { $_ -and (Test-GdpiPublicIPv4 $_) } | Select-Object -Unique)
    $acik = "$($gecerli.Count) IP"
    if ($gecerli.Count -eq 0) {
        if (@($Ipler | Where-Object { $_ }).Count) { $acik = "yalnizca ozel/engel IP'si ($(@($Ipler) -join ', ')) - BOZUK CEVAP" }
        elseif ($Hata) { $acik = $Hata } else { $acik = 'IP yok' }
    }
    $ilk = $null; if ($gecerli.Count) { $ilk = $gecerli[0] }
    return [pscustomobject]@{ Ok = [bool]$ilk; Ip = $ilk; Ipler = $gecerli; Aciklama = $acik }
}

# DNS-over-HTTPS (JSON) cevabindan A kayitlarini cikarir (saf fonksiyon, test edilir)
function ConvertFrom-GdpiDohCevap($Cevap) {
    if ($null -eq $Cevap -or -not ($Cevap.PSObject.Properties.Name -contains 'Answer')) { return @() }
    return @($Cevap.Answer | Where-Object { $_.type -eq 1 -and $_.data } | ForEach-Object { "$($_.data)" })
}

# Bir adi HTTPS uzerinden (DoH) cozer: Cloudflare, olmazsa Google. Agin DNS'ini (port 53 dahil
# tum UDP DNS'i) yakalayan / zehirleyen aglarda "dogru cevap ne olmali" sorusu icin kullanilir.
# Donus: Ok, Ipler, Saglayici; ulasilamazsa Ok=$false ve Saglayici=$null.
function Invoke-GdpiDohProbe([string]$Name, [int]$TimeoutSec = 5) {
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
    $saglayicilar = @(
        @{ Ad = 'Cloudflare'; Url = "https://1.1.1.1/dns-query?name=$Name&type=A" },
        @{ Ad = 'Google'; Url = "https://8.8.8.8/resolve?name=$Name&type=A" }
    )
    foreach ($s in $saglayicilar) {
        try {
            $c = Invoke-RestMethod -Uri $s.Url -Headers @{ accept = 'application/dns-json' } -TimeoutSec $TimeoutSec -ErrorAction Stop
            $ipler = @(ConvertFrom-GdpiDohCevap $c | Where-Object { Test-GdpiPublicIPv4 $_ } | Select-Object -Unique)
            return [pscustomobject]@{ Ok = ($ipler.Count -gt 0); Ipler = $ipler; Saglayici = $s.Ad }
        } catch { }
    }
    return [pscustomobject]@{ Ok = $false; Ipler = @(); Saglayici = $null }
}

# Yedek: hicbir aday DNS sunucusuna ulasilamazsa (ag standart disi DNS portlarini kapatmissa) adlar
# Windows'un kendi DNS'iyle cozulur. Sonuc Test-GdpiResolver ile ayni bicimdedir.
function Resolve-GdpiSistemDns([string[]]$Names) {
    $sonuc = @{}
    foreach ($n in $Names) {
        $ipler = @(); $hata = ''
        try {
            $ipler = @(Resolve-DnsName -Name $n -Type A -DnsOnly -QuickTimeout -ErrorAction Stop |
                Where-Object { $_.Type -eq 'A' } | ForEach-Object { $_.IPAddress })
        } catch { $hata = 'cozulemedi' }
        $sonuc[$n] = ConvertTo-GdpiCozumSonucu $ipler $hata
    }
    return [pscustomobject]@{ Sunucu = 'sistem'; Port = 53; Yakalaniyor = $false; Ulasilamadi = $false; Sonuc = $sonuc }
}

function Select-GdpiDns($Tablo, [string[]]$Adlar) {
    $cozulebilen = @($Adlar | Where-Object { $ad = $_; @($Tablo | Where-Object { $_.Sonuc.ContainsKey($ad) -and $_.Sonuc[$ad] }).Count -gt 0 })
    $cozulemeyen = @($Adlar | Where-Object { $cozulebilen -notcontains $_ })
    $enIyi = $null; $enIyiPuan = -1
    foreach ($s in $Tablo) {
        if ($s.Sonuc.Count -eq 0) { continue }
        $puan = @($cozulebilen | Where-Object { $s.Sonuc.ContainsKey($_) -and $s.Sonuc[$_] }).Count
        if ($puan -eq $cozulebilen.Count) { return [pscustomobject]@{ Secilen = $s.Aday; Tam = $true; Cozulemeyen = $cozulemeyen } }
        if ($puan -gt $enIyiPuan) { $enIyi = $s.Aday; $enIyiPuan = $puan }
    }
    return [pscustomobject]@{ Secilen = $enIyi; Tam = $false; Cozulemeyen = $cozulemeyen }
}

# ---------------------------------------------------------------------------
# TLS / SNI TESTI (paralel)
# ---------------------------------------------------------------------------
# Durumlar:
#   ACIK        TLS el sikismasi tamamlandi ve sertifika dogrulandi
#   SERTIFIKA   el sikisma tamamlandi ama sertifika gecersiz (araya girme / sahte sunucu)
#   SIFIRLANDI  baglanti kesildi (RST / hata)
#   ZAMAN_ASIMI el sikisma suresi doldu (tipik SNI engeli)
#   TCP_YOK     TCP baglantisi kurulamadi (IP engeli veya ag sorunu)
#   DNS_YOK     IP adresi yok

# $Hedefler: @( @{ Ad = 'discord.com'; Ip = '1.2.3.4'; Sni = 'discord.com' } )  (Sni bossa Ad kullanilir)
# Donus: hashtable  Ad -> Durum
function Invoke-GdpiTlsProbe($Hedefler, [int]$TimeoutMs = 6000) {
    $sonuc = @{}
    $isler = @()
    foreach ($h in $Hedefler) {
        if (-not $h.Ip) { $sonuc[$h.Ad] = 'DNS_YOK'; continue }
        $sni = $h.Ad
        if ($h.ContainsKey('Sni') -and $h.Sni) { $sni = $h.Sni }
        $c = New-Object System.Net.Sockets.TcpClient([Net.Sockets.AddressFamily]::InterNetwork)
        $isler += [pscustomobject]@{ Ad = $h.Ad; Sni = $sni; Tcp = $c; TcpIs = $c.ConnectAsync($h.Ip, 443); Ssl = $null; TlsIs = $null }
    }
    if ($isler.Count -eq 0) { return $sonuc }

    $bitis = [DateTime]::UtcNow.AddMilliseconds([Math]::Min(4000, $TimeoutMs))
    while ([DateTime]::UtcNow -lt $bitis -and @($isler | Where-Object { -not $_.TcpIs.IsCompleted }).Count -gt 0) { Start-Sleep -Milliseconds 50 }

    foreach ($i in $isler) {
        if ($i.TcpIs.Status -ne 'RanToCompletion') { $sonuc[$i.Ad] = 'TCP_YOK'; continue }
        try {
            $i.Ssl = New-Object System.Net.Security.SslStream($i.Tcp.GetStream(), $false)
            $i.TlsIs = $i.Ssl.AuthenticateAsClientAsync($i.Sni, $null, [System.Security.Authentication.SslProtocols]::Tls12, $false)
        } catch { $sonuc[$i.Ad] = 'SIFIRLANDI' }
    }

    $bitis = [DateTime]::UtcNow.AddMilliseconds($TimeoutMs)
    while ([DateTime]::UtcNow -lt $bitis -and @($isler | Where-Object { $_.TlsIs -and -not $_.TlsIs.IsCompleted }).Count -gt 0) { Start-Sleep -Milliseconds 50 }

    foreach ($i in $isler) {
        if ($sonuc.ContainsKey($i.Ad)) { continue }
        if (-not $i.TlsIs) { $sonuc[$i.Ad] = 'SIFIRLANDI'; continue }
        if ($i.TlsIs.Status -eq 'RanToCompletion') { $sonuc[$i.Ad] = 'ACIK' }
        elseif (-not $i.TlsIs.IsCompleted) { $sonuc[$i.Ad] = 'ZAMAN_ASIMI' }
        else {
            $ex = $i.TlsIs.Exception
            if ($ex -and $ex.InnerException -is [System.Security.Authentication.AuthenticationException]) { $sonuc[$i.Ad] = 'SERTIFIKA' }
            else { $sonuc[$i.Ad] = 'SIFIRLANDI' }
        }
    }
    foreach ($i in $isler) {
        try { if ($i.Ssl) { $i.Ssl.Dispose() } } catch { }
        try { $i.Tcp.Close() } catch { }
    }
    return $sonuc
}

# Gecici hatalara karsi: ACIK olmayanlari bir kez daha dener, iyi olani alir.
function Invoke-GdpiTlsProbeTekrarli($Hedefler, [int]$TimeoutMs = 6000) {
    $s = Invoke-GdpiTlsProbe $Hedefler $TimeoutMs
    $tekrar = @($Hedefler | Where-Object { $s[$_.Ad] -ne 'ACIK' -and $s[$_.Ad] -ne 'DNS_YOK' })
    if ($tekrar.Count -gt 0) {
        $s2 = Invoke-GdpiTlsProbe $tekrar $TimeoutMs
        foreach ($k in $s2.Keys) { if ($s2[$k] -eq 'ACIK') { $s[$k] = 'ACIK' } }
    }
    return $s
}

# Bir adresin DNS'te donen BIRDEN FAZLA IP'sini test eder (CDN'ler ayni ada farkli, kimi yakin
# kimi uzak sunucular verir; sabit TTL gibi yontemler bunlarin birinde calisip digerinde bozulabilir).
# $AdIpler: hashtable  ad -> @(ip, ip, ...)   (en fazla $IpSiniri IP test edilir, varsayilan 4)
# Donus: hashtable  ad -> Durum   (ad ancak test edilen TUM IP'lerde ACIK ise ACIK; degilse ilk sorunlu durum)
#        ve $Global:GdpiSonIpDetay: ad -> @( "ip=DURUM", ... )  (rapor icin)
$Global:GdpiSonIpDetay = @{}
function Invoke-GdpiAdresTesti($AdIpler, [int]$IpSiniri = 4, [int]$TimeoutMs = 6000) {
    $hedefler = @()
    foreach ($ad in $AdIpler.Keys) {
        $ipler = @($AdIpler[$ad] | Where-Object { $_ } | Select-Object -First $IpSiniri)
        if ($ipler.Count -eq 0) { $hedefler += @{ Ad = "$ad|"; Ip = $null; Sni = $ad } }
        foreach ($ip in $ipler) { $hedefler += @{ Ad = "$ad|$ip"; Ip = $ip; Sni = $ad } }
    }
    $ham = Invoke-GdpiTlsProbeTekrarli $hedefler $TimeoutMs
    $sonuc = @{}; $Global:GdpiSonIpDetay = @{}
    foreach ($h in $hedefler) {
        $ad = $h.Sni; $d = $ham[$h.Ad]
        if (-not $Global:GdpiSonIpDetay.ContainsKey($ad)) { $Global:GdpiSonIpDetay[$ad] = @() }
        $Global:GdpiSonIpDetay[$ad] += "$($h.Ip)=$d"
        if (-not $sonuc.ContainsKey($ad) -or $sonuc[$ad] -eq 'ACIK') { $sonuc[$ad] = $d }
    }
    return $sonuc
}

# Engel turu (yalnizca rapor icin): ayni IP'ye ilgisiz bir SNI ile baglanir.
# Sunucu cevap veriyorsa engel alan adina (SNI) ozeldir.
function Get-GdpiEngelTuru([string]$Ad, [string]$Ip, [string]$Durum) {
    if ($Durum -eq 'ACIK') { return 'acik' }
    if ($Durum -eq 'DNS_YOK') { return 'DNS sorunu' }
    if ($Durum -eq 'TCP_YOK') { return 'IP/baglanti engeli' }
    if ($Durum -eq 'SERTIFIKA') { return 'araya girme (sahte sertifika)' }
    $k = Invoke-GdpiTlsProbe @(@{ Ad = 'kontrol'; Ip = $Ip; Sni = 'example.com' }) 5000
    switch ($k['kontrol']) {
        'ACIK'        { return 'SNI engeli' }
        'SERTIFIKA'   { return 'SNI engeli' }
        'ZAMAN_ASIMI' { return 'IP/baglanti engeli' }
        'TCP_YOK'     { return 'IP/baglanti engeli' }
        default       { return 'belirsiz' }
    }
}

# ---------------------------------------------------------------------------
# MOD PUANLAMA (saf fonksiyonlar; test edilebilir)
# ---------------------------------------------------------------------------

# $Once / $Sonra: hashtable Ad -> Durum.  $KontrolAdlari: bozulmamasi gereken adlar.
# $OrnekAdlari: [Ornek] grubundaki siteler. Acilmalari tercih edilir (Tam) ama sart degildir (Yeterli).
# Olcumdeki tum adresler acik mi (DNS_YOK sayilmaz)? (saf fonksiyon, test edilir)
function Test-GdpiHepsiAcik($Durumlar) {
    if ($null -eq $Durumlar -or $Durumlar.Count -eq 0) { return $false }
    foreach ($k in $Durumlar.Keys) { if ($Durumlar[$k] -ne 'ACIK' -and $Durumlar[$k] -ne 'DNS_YOK') { return $false } }
    return $true
}

# Kayitli ayar tum adresleri actiginda "GoodbyeDPI kapaliyken" olcumu yerine kullanilan tahmin: profilde
# engelli kaydedilen adresler engelli, digerleri acik sayilir. Secimi degistirmez (tum adresler acikken sonuc
# her durumda Tam'dir); yalnizca raporlanan "acilan" listesi ve hizmet dogrulamasi icin kullanilir.
# (saf fonksiyon, test edilir)
function ConvertTo-GdpiTahminiOnce($Sonra, [string[]]$Engelliler = @()) {
    $o = @{}
    foreach ($k in $Sonra.Keys) {
        if ($Sonra[$k] -eq 'DNS_YOK') { $o[$k] = 'DNS_YOK' }
        elseif ($Engelliler -contains $k) { $o[$k] = 'ZAMAN_ASIMI' }
        else { $o[$k] = 'ACIK' }
    }
    return $o
}

function Measure-GdpiMod($Once, $Sonra, [string[]]$KontrolAdlari = @(), [string[]]$OrnekAdlari = @()) {
    $acilan = @(); $bozulan = @(); $kalan = @()
    foreach ($ad in $Once.Keys) {
        if ($Once[$ad] -eq 'DNS_YOK') { continue }
        $o = ($Once[$ad] -eq 'ACIK')
        $s = ($Sonra.ContainsKey($ad) -and $Sonra[$ad] -eq 'ACIK')
        if (-not $o -and $s) { $acilan += $ad }
        elseif ($o -and -not $s) { $bozulan += $ad }
        elseif (-not $o -and -not $s) { $kalan += $ad }
    }
    # Kontrol sitelerinin bozulmasi cok daha agir cezalandirilir.
    $ceza = 0
    foreach ($b in $bozulan) { if ($KontrolAdlari -contains $b) { $ceza += 100 } else { $ceza += 10 } }
    $zorunluKalan = @($kalan | Where-Object { $OrnekAdlari -notcontains $_ })
    $zorunluBozulan = @($bozulan | Where-Object { $OrnekAdlari -notcontains $_ })
    return [pscustomobject]@{
        Acilan  = $acilan
        Bozulan = $bozulan
        Kalan   = $kalan
        Puan    = $acilan.Count - $ceza
        Tam     = ($kalan.Count -eq 0 -and $bozulan.Count -eq 0)
        Yeterli = ($zorunluKalan.Count -eq 0 -and $zorunluBozulan.Count -eq 0)
    }
}

# $Denemeler: sira korunmus liste, her eleman @{ Mod; Olcum (Measure-GdpiMod sonucu) }
# Ilk "Tam" olan secilir; yoksa en yuksek puanli (esitlikte once denenen).
# Hicbir mod bir sey acmiyorsa ve bozuyorsa Secilen = $null.
# Kapsam: atlatmanin hangi sitelere uygulanacagi.
#   Otomatik (varsayilan): once tum siteler; bir mod normal siteleri bozuyorsa ayni mod yalnizca
#                          hedefler.txt'deki sitelerle denenir.
#   Tum:   yalnizca tum siteler.   Liste: yalnizca hedefler.txt'deki siteler.
$Global:GdpiKapsamlar = @('Otomatik', 'Tum', 'Liste')
function Get-GdpiAyarYolu { return (Join-Path $Global:GdpiVeriDizini 'ayarlar.json') }
# ayarlar.json'daki bir deger (yoksa $Varsayilan). Diger ayarlar korunarak yazilir.
function Get-GdpiAyar([string]$Ad, $Varsayilan = $null) {
    $y = Get-GdpiAyarYolu
    if (Test-Path $y) {
        try { $j = Get-Content $y -Raw | ConvertFrom-Json; if ($j.PSObject.Properties.Name -contains $Ad) { return $j.$Ad } } catch { }
    }
    return $Varsayilan
}
function Set-GdpiAyar([string]$Ad, $Deger) {
    $h = [ordered]@{}
    $y = Get-GdpiAyarYolu
    if (Test-Path $y) {
        try { $j = Get-Content $y -Raw | ConvertFrom-Json; foreach ($p in $j.PSObject.Properties) { $h[$p.Name] = $p.Value } } catch { }
    }
    $h[$Ad] = $Deger
    New-Item -ItemType Directory -Force -Path $Global:GdpiVeriDizini | Out-Null
    ([pscustomobject]$h | ConvertTo-Json) | Set-Content -Path $y -Encoding UTF8
}
# ---------------------------------------------------------------------------
# GUNCELLEME KONTROLU (istege bagli; yalnizca menude, gunde en fazla bir kez; indirme yapmaz)
# ---------------------------------------------------------------------------

$Global:GdpiDepo = 'Absencee12/AdaptiveDPI'

# Surum karsilastirma: 'v0.4.0' / '0.4' / '0.4.0-beta'. Donus: -1 (A eski), 0, 1 (A yeni); bicim bozuksa $null.
# On surum eki (-beta) ayni numarali kararli surumden eski sayilir.
function Compare-GdpiSurum([string]$A, [string]$B) {
    $c = {
        param($s)
        if ($s -notmatch '^\s*v?(\d+)(?:\.(\d+))?(?:\.(\d+))?(-[0-9A-Za-z.-]+)?\s*$') { return $null }
        return @([int]$Matches[1], [int]("0$($Matches[2])"), [int]("0$($Matches[3])"), [bool]$Matches[4])
    }
    $x = & $c $A; $y = & $c $B
    if ($null -eq $x -or $null -eq $y) { return $null }
    for ($i = 0; $i -lt 3; $i++) { if ($x[$i] -ne $y[$i]) { return $(if ($x[$i] -lt $y[$i]) { -1 } else { 1 }) } }
    if ($x[3] -ne $y[3]) { return $(if ($x[3]) { -1 } else { 1 }) }
    return 0
}

# Guncelleme kontrolu acik mi (varsayilan: acik; menude 11 ile kapatilir)
function Get-GdpiGuncellemeIzni { return [bool](Get-GdpiAyar 'GuncellemeKontrolu' $true) }

$Global:GdpiGuncellemeApi = "https://api.github.com/repos/$($Global:GdpiDepo)/releases/latest"
# Indirme adresleri yalnizca bu onekle baslayabilir (baska depo ya da sunucudan dosya alinmaz)
$Global:GdpiIndirmeOneki = "https://github.com/$($Global:GdpiDepo)/releases/download/"

# GitHub surum cevabindan (releases/latest) paket ve ozet dosyalarinin adresleri (saf).
# Dosyalar tam adla aranir: AdaptiveDPI-<surum>.zip ve AdaptiveDPI-<surum>.sha256.txt; adresler
# $Onek ile baslamali. Donus: @{ Surum; Url; Tarih; Zip; Ozet; ZipAdi } (Zip/Ozet bulunamazsa $null).
function ConvertFrom-GdpiSurumCevabi($R, [string]$Onek) {
    if (-not $R -or -not $R.tag_name) { return $null }
    $surum = "$($R.tag_name)" -replace '^v', ''
    $zipAdi = "AdaptiveDPI-$surum.zip"; $ozetAdi = "AdaptiveDPI-$surum.sha256.txt"
    $zip = $null; $ozet = $null
    $varliklar = @(); if ($R.PSObject.Properties.Name -contains 'assets') { $varliklar = @($R.assets) }
    foreach ($a in $varliklar) {
        $u = "$($a.browser_download_url)"
        if (-not $u.StartsWith($Onek, [StringComparison]::OrdinalIgnoreCase) -or $u -match '\.\.') { continue }
        if ("$($a.name)" -ceq $zipAdi) { $zip = $u } elseif ("$($a.name)" -ceq $ozetAdi) { $ozet = $u }
    }
    return [pscustomobject]@{ Surum = "$($R.tag_name)"; Url = "$($R.html_url)"; Tarih = "$($R.published_at)"; Zip = $zip; Ozet = $ozet; ZipAdi = $zipAdi }
}

# sha256 ozet dosyasi ("<hash>  <yol>" satirlari) -> @{ yol = hash } (saf). Bozuk satirlar atlanir.
function ConvertFrom-GdpiOzet([string]$Metin) {
    $h = @{}
    foreach ($s in ($Metin -split "`r?`n")) {
        if ($s -match '^\s*([0-9a-fA-F]{64})\s+\*?(\S.*?)\s*$') { $h[$Matches[2]] = $Matches[1].ToLowerInvariant() }
    }
    return $h
}

# Menu acilisinda "guncellensin mi" sorulsun mu (saf): kontrol acik, daha yeni surum var ve kullanici
# bu surumu daha once reddetmemis.
function Test-GdpiGuncellemeSorulsun([bool]$Izin, $Son, [string]$Atlanan) {
    if (-not $Izin -or -not $Son -or -not $Son.Yeni) { return $false }
    return ($Son.Surum -ne $Atlanan)
}

# Surum bilgisi agdan yeniden sorulsun mu (saf). Basarili kontrolden sonra 24 saat, basarisiz denemeden
# sonra 1 saat beklenir (cevrimdisi / giris sayfali agda ya da GitHub sinirinda menu yavaslamasin).
function Test-GdpiSurumSorgusuGerekli($Kayit, [datetime]$Simdi, [bool]$Zorla) {
    if ($Zorla -or -not $Kayit) { return $true }
    $ad = @($Kayit.PSObject.Properties.Name)
    $once = {
        param($Alan, [double]$Saat)
        if ($ad -notcontains $Alan -or -not $Kayit.$Alan) { return $false }
        try { return (($Simdi - [datetime]$Kayit.$Alan).TotalHours -lt $Saat) } catch { return $false }
    }
    if (& $once 'SonHata' 1) { return $false }
    if ($ad -contains 'Zip' -and (& $once 'Kontrol' 24)) { return $false }
    return $true
}

# GitHub'daki son kararli surum. Onbellek: %ProgramData%\AdaptiveDPI\guncelleme.json.
# Donus: @{ Surum; Url; Tarih; Zip; Ozet; ZipAdi; Yeni } ya da $null (bilinmiyor / surum yok).
#   -Zorla           Onbellegi yok say (menu 11, guncelle.ps1)
#   -YalnizOnbellek  Aga hic cikma (durum ekrani)
#   -ApiUrl / -Onek  Yalnizca test icin; verilirse onbellek kullanilmaz.
function Get-GdpiSonSurum([switch]$Zorla, [switch]$YalnizOnbellek, [string]$ApiUrl, [string]$Onek) {
    $test = [bool]$ApiUrl
    if (-not $ApiUrl) { $ApiUrl = $Global:GdpiGuncellemeApi }
    if (-not $Onek) { $Onek = $Global:GdpiIndirmeOneki }
    $y = Join-Path $Global:GdpiVeriDizini 'guncelleme.json'
    $kayit = $null
    if (-not $test -and (Test-Path $y)) { try { $kayit = Get-Content $y -Raw | ConvertFrom-Json } catch { } }
    if (-not $YalnizOnbellek -and ($test -or (Test-GdpiSurumSorgusuGerekli $kayit (Get-Date) ([bool]$Zorla)))) {
        $alanlar = 'Surum', 'Url', 'Tarih', 'Zip', 'Ozet', 'ZipAdi'
        $yeniKayit = [ordered]@{ Kontrol = $null; SonHata = $null }
        foreach ($k in $alanlar) { $yeniKayit[$k] = $null }
        if ($kayit) {
            foreach ($k in @('Kontrol') + $alanlar) { if ($kayit.PSObject.Properties.Name -contains $k) { $yeniKayit[$k] = $kayit.$k } }
        }
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            # Istek yalnizca surum bilgisini alir; kullanici ya da ag bilgisi gonderilmez.
            $r = Invoke-RestMethod -Uri $ApiUrl -Headers @{ 'User-Agent' = 'AdaptiveDPI'; Accept = 'application/vnd.github+json' } -TimeoutSec 5 -ErrorAction Stop
            $c = ConvertFrom-GdpiSurumCevabi $r $Onek
            foreach ($k in $alanlar) { $yeniKayit[$k] = $(if ($c) { $c.$k } else { $null }) }
            $yeniKayit.Kontrol = (Get-Date).ToString('o')
        } catch {
            $kod = $null; try { $kod = [int]$_.Exception.Response.StatusCode } catch { }
            if ($kod -eq 404) {
                # Henuz surum yayimlanmamis: gecerli cevap
                foreach ($k in $alanlar) { $yeniKayit[$k] = $null }
                $yeniKayit.Kontrol = (Get-Date).ToString('o')
            } else {
                # Ulasilamadi / sinir: eski bilgi korunur, bir saat yeniden denenmez
                $yeniKayit.SonHata = (Get-Date).ToString('o')
            }
        }
        if (-not $test) { try { New-Item -ItemType Directory -Force -Path $Global:GdpiVeriDizini | Out-Null; ([pscustomobject]$yeniKayit | ConvertTo-Json) | Set-Content $y -Encoding UTF8 } catch { } }
        $kayit = [pscustomobject]$yeniKayit
    }
    if (-not $kayit -or $kayit.PSObject.Properties.Name -notcontains 'Surum' -or -not $kayit.Surum) { return $null }
    foreach ($k in 'Zip', 'Ozet', 'ZipAdi') { if ($kayit.PSObject.Properties.Name -notcontains $k) { $kayit | Add-Member -NotePropertyName $k -NotePropertyValue $null } }
    return [pscustomobject]@{
        Surum = $kayit.Surum; Url = $kayit.Url; Tarih = $kayit.Tarih; Zip = $kayit.Zip; Ozet = $kayit.Ozet; ZipAdi = $kayit.ZipAdi
        Yeni = ((Compare-GdpiSurum $Global:GdpiSurum $kayit.Surum) -eq -1)
    }
}

# Kurulu kopyanin kok klasoru (hizmet bizimse ve klasor AdaptiveDPI kurulumuysa), yoksa $null.
function Get-GdpiKuruluKok {
    $h = Get-GdpiHizmet
    if (-not $h.Bizim) { return $null }
    $k = ConvertTo-GdpiKurulumKoku $h.Yol
    if ($k -and (Test-Path (Join-Path $k $Global:GdpiKurulumIsaretDosyasi)) -and (Test-Path (Join-Path $k 'araclar\oto_baslat.ps1'))) { return $k }
    return $null
}

function Get-GdpiKapsamTercihi {
    $k = Get-GdpiAyar 'Kapsam' 'Otomatik'
    if ($Global:GdpiKapsamlar -contains $k) { return $k }
    return 'Otomatik'
}
function Set-GdpiKapsamTercihi([string]$Kapsam) {
    if ($Global:GdpiKapsamlar -notcontains $Kapsam) { throw "Gecersiz kapsam: $Kapsam" }
    Set-GdpiAyar 'Kapsam' $Kapsam
}

# Bir mod icin denenecek kapsamlar (Blacklist degerleri, sirayla).
# Onceki deneme (ayni mod, tum siteler) normal siteleri bozmadiysa listeyle denemek bir sey kazandirmaz:
# ayni paketler listedeki sitelere de gider. Bu yuzden liste yalnizca bozulma varsa denenir.
function Test-GdpiListeyleDene([string]$Tercih, $TumSitelerOlcumu) {
    if ($Tercih -ne 'Otomatik') { return $false }
    if ($null -eq $TumSitelerOlcumu) { return $true }   # tum siteler modu hic calisamadi
    return ($TumSitelerOlcumu.Bozulan.Count -gt 0)
}
# Hizmet kurulduktan sonraki dogrulama: hizmet, pencere modundaki olcum kadar ZORUNLU siteyi acmali ve
# daha fazla sey bozmamali. Ornek sitelerdeki dalgalanma (or. bir sunucunun cevap vermemesi) hizmeti
# kurulamamis saydirmaz.
function Test-GdpiHizmetOlcumuKabul($Pencere, $Hizmet, [string[]]$OrnekAdlari = @()) {
    if ($null -eq $Hizmet) { return $false }
    $zp = @($Pencere.Acilan | Where-Object { $OrnekAdlari -notcontains $_ }).Count
    $zh = @($Hizmet.Acilan | Where-Object { $OrnekAdlari -notcontains $_ }).Count
    $bp = @($Pencere.Bozulan | Where-Object { $OrnekAdlari -notcontains $_ }).Count
    $bh = @($Hizmet.Bozulan | Where-Object { $OrnekAdlari -notcontains $_ }).Count
    return ($zh -ge $zp -and $bh -le $bp)
}

function Get-GdpiIlkKapsam([string]$Tercih) { return ($Tercih -eq 'Liste') }   # $true = blacklist

function Select-GdpiMod($Denemeler) {
    foreach ($d in $Denemeler) { if ($d.Olcum.Tam) { return $d } }
    # Zorunlu siteleri acip hicbir seyi bozmayanlar arasinda en cok ornek site acan (esitlikte once denenen)
    $yeterli = $null
    foreach ($d in $Denemeler) {
        if ($d.Olcum.PSObject.Properties.Name -contains 'Yeterli' -and $d.Olcum.Yeterli -and ($null -eq $yeterli -or $d.Olcum.Puan -gt $yeterli.Olcum.Puan)) { $yeterli = $d }
    }
    if ($yeterli) { return $yeterli }
    $enIyi = $null
    foreach ($d in $Denemeler) {
        if ($null -eq $enIyi -or $d.Olcum.Puan -gt $enIyi.Olcum.Puan) { $enIyi = $d }
    }
    if ($enIyi -and $enIyi.Olcum.Puan -le 0 -and $enIyi.Olcum.Acilan.Count -eq 0) { return $null }
    return $enIyi
}

# ---------------------------------------------------------------------------
# AG PROFILI
# ---------------------------------------------------------------------------

# Profil anahtari: SSID (veya baglanti adi) + varsayilan ag gecidinin MAC adresi.
# eduroam gibi bircok kurumda ayni olan SSID'ler bu sayede birbirinden ayrilir.
# Ag gecidi MAC'i bulunamazsa $null doner (profil tutulmaz).
function Get-GdpiAgKimligi {
    $rota = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
        Sort-Object { $_.RouteMetric + $_.InterfaceMetric } | Select-Object -First 1
    if (-not $rota) { return $null }
    # Ag gecidinin MAC adresi. Baglantidan hemen sonra (bekci ag olayinda) komsu tablosu bos olabilir:
    # ag gecidine ping atilip birkac kez tekrar denenir.
    $mac = $null
    for ($i = 0; $i -lt 4 -and -not $mac; $i++) {
        $komsu = Get-NetNeighbor -IPAddress $rota.NextHop -InterfaceIndex $rota.ifIndex -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($komsu -and $komsu.LinkLayerAddress -and $komsu.LinkLayerAddress -ne '00-00-00-00-00-00' -and "$($komsu.State)" -ne 'Unreachable') { $mac = $komsu.LinkLayerAddress; break }
        try { [void](Test-Connection -ComputerName $rota.NextHop -Count 1 -Quiet -ErrorAction SilentlyContinue) } catch { }
        Start-Sleep -Milliseconds 500
    }
    # Ag adi: varsayilan rotanin arayuzundeki ag profili adi (Wi-Fi'da SSID). SYSTEM hesabiyla ve konum
    # izni kapaliyken de calisir; netsh wlan (konum izni isteyebilir) yalnizca yedektir.
    $ssid = $null
    try { $ssid = (Get-NetConnectionProfile -InterfaceIndex $rota.ifIndex -ErrorAction Stop | Select-Object -First 1).Name } catch { }
    if (-not $ssid) {
        $m = (netsh wlan show interfaces 2>$null | Select-String '^\s+SSID\s+:\s+(.+)$' | Select-Object -First 1)
        if ($m) { $ssid = $m.Matches[0].Groups[1].Value.Trim() }
    }
    $etiket = (Get-NetAdapter -InterfaceIndex $rota.ifIndex -ErrorAction SilentlyContinue).Name
    if ($ssid) { $etiket = $ssid }
    if (-not $mac) { return [pscustomobject]@{ Etiket = $etiket; Mac = $null; Anahtar = $null } }
    $sha = [Security.Cryptography.SHA1]::Create()
    $h = ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes("$etiket|$mac")) | Select-Object -First 8 | ForEach-Object { $_.ToString('x2') }) -join ''
    return [pscustomobject]@{ Etiket = $etiket; Mac = $mac; Anahtar = $h }
}

function Get-GdpiProfilYolu([string]$Anahtar) { return (Join-Path (Join-Path $Global:GdpiVeriDizini 'profiller') "$Anahtar.json") }

function Read-GdpiProfil([string]$Anahtar) {
    if (-not $Anahtar) { return $null }
    $y = Get-GdpiProfilYolu $Anahtar
    if (-not (Test-Path $y)) { return $null }
    try {
        $p = Get-Content $y -Raw | ConvertFrom-Json
        if ($p.Surum -ne $Global:GdpiProfilSurumu) { return $null }
        return $p
    } catch { return $null }
}

# Anahtarla bulunamazsa ag gecidi MAC'ine gore arar (ag adi farkli kaynaktan okunmus olabilir).
# Ayni MAC'i paylasan birden fazla profil varsa (or. HSRP sanal MAC'i, kurumlarda yaygin) hicbiri secilmez.
function Find-GdpiProfilByMac([string]$Mac) {
    if (-not $Mac) { return $null }
    $d = Join-Path $Global:GdpiVeriDizini 'profiller'
    if (-not (Test-Path $d)) { return $null }
    $eslesen = @(Get-ChildItem $d -Filter *.json -ErrorAction SilentlyContinue | ForEach-Object {
        try { $p = Get-Content $_.FullName -Raw | ConvertFrom-Json; if ($p.Surum -eq $Global:GdpiProfilSurumu -and $p.AgGecidiMac -eq $Mac) { $p } } catch { } })
    if ($eslesen.Count -eq 1) { return $eslesen[0] }
    return $null
}

function Save-GdpiProfil([string]$Anahtar, $Veri) {
    if (-not $Anahtar) { return }
    $y = Get-GdpiProfilYolu $Anahtar
    $d = Split-Path $y
    if (-not (Test-Path $d)) { New-Item -ItemType Directory -Force $d | Out-Null }
    $Veri | ConvertTo-Json -Depth 5 | Set-Content -Path $y -Encoding UTF8
}

# ---------------------------------------------------------------------------
# SISTEM
# ---------------------------------------------------------------------------

function Get-GdpiExe {
    $arch = 'x86'
    if ([Environment]::Is64BitOperatingSystem) { $arch = 'x86_64' }
    return (Join-Path (Get-GdpiRoot) "$arch\goodbyedpi.exe")
}

function Test-GdpiAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-GdpiHasGlobalIPv6 {
    $a = @(Get-NetIPAddress -AddressFamily IPv6 -ErrorAction SilentlyContinue |
        Where-Object { $_.PrefixOrigin -in 'RouterAdvertisement', 'Dhcp', 'Manual' -and $_.AddressState -eq 'Preferred' -and $_.IPAddress -notlike 'fe80*' -and $_.IPAddress -notlike 'fd*' })
    return ($a.Count -gt 0)
}

# Captive portal (giris sayfasi) testi. Iki bagimsiz uc nokta sirayla denenir; biri beklenen
# cevabi verirse internet var demektir. (Tek bir adresin gecici DNS hatasi, yanlislikla
# "giris sayfasi var" denmesine yol acmasin.)
function Test-GdpiInternet {
    $uclar = @(
        @{ Url = 'http://www.msftconnecttest.com/connecttest.txt'; Kod = 200; Icerik = 'Microsoft Connect Test' },
        @{ Url = 'http://connectivitycheck.gstatic.com/generate_204'; Kod = 204; Icerik = $null }
    )
    for ($i = 0; $i -lt 4; $i++) {
        $u = $uclar[$i % 2]
        try {
            $r = Invoke-WebRequest $u.Url -UseBasicParsing -TimeoutSec 6 -MaximumRedirection 0
            if ([int]$r.StatusCode -eq $u.Kod -and ($null -eq $u.Icerik -or $r.Content -eq $u.Icerik)) { return $true }
        } catch { }
        Start-Sleep -Milliseconds 300
    }
    return $false
}

# Not: cagirirken @(Get-GdpiRunning) seklinde kullanin (tek sonuc dizi olarak donmez).
function Get-GdpiRunning { return @(Get-Process goodbyedpi -ErrorAction SilentlyContinue) }

# Calisan goodbyedpi.exe kopyalarinin tam komut satirlari (yonetici yetkisi gerekir).
function Get-GdpiCommandLines {
    return @(Get-CimInstance Win32_Process -Filter "Name='goodbyedpi.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine } | ForEach-Object { $_.CommandLine })
}


# Uygulama penceresinden (arayuz.ps1) calistirilan islemler GDPI_GIZLI=1 ile baslar: o zaman
# goodbyedpi.exe'nin konsol penceresi gosterilmez (bilgisayara yabanci kullanicilari korkutmasin).
function Get-GdpiPencereStili { if ($env:GDPI_GIZLI -eq '1') { return 'Hidden' } return 'Normal' }
# Bir komut satirini yeniden baslatir: "C:\...\goodbyedpi.exe" -5 ...
function Start-GdpiCommandLine([string]$CommandLine) {
    $m = [regex]::Match($CommandLine, '^\s*"([^"]+)"\s*(.*)$')
    if (-not $m.Success) { $m = [regex]::Match($CommandLine, '^\s*(\S+)\s*(.*)$') }
    if (-not $m.Success) { return $false }
    $file = $m.Groups[1].Value; $rest = $m.Groups[2].Value
    if ($rest) { Start-Process -FilePath $file -ArgumentList $rest -WorkingDirectory (Split-Path $file) -WindowStyle (Get-GdpiPencereStili) | Out-Null }
    else { Start-Process -FilePath $file -WorkingDirectory (Split-Path $file) -WindowStyle (Get-GdpiPencereStili) | Out-Null }
    return $true
}

function Get-GdpiServiceState {
    $h = Get-GdpiHizmet
    if (-not $h.Var) { return 'yok' }
    $kim = 'upstream/elle kurulmus'
    if ($h.Bizim) { $kim = 'AdaptiveDPI' }
    return "$($h.Durum) ($kim)"
}

# ---------------------------------------------------------------------------
# HIZMET (kalici kurulum)
# ---------------------------------------------------------------------------

# Bir arguman dizisini Windows komut satirina cevirir (bosluk iceren arguman tirnaklanir).
function ConvertTo-GdpiKomutSatiri([string]$Exe, [string[]]$Argumanlar) {
    $parca = @("`"$Exe`"")
    foreach ($a in $Argumanlar) {
        if ($a -match '[\s"]') { $parca += "`"$($a -replace '"', '\"')`"" } else { $parca += $a }
    }
    return ($parca -join ' ')
}

# Hizmet bizim mi? (aciklamada isaret var mi) - saf fonksiyon, test edilir
function Test-GdpiHizmetBizim([string]$Aciklama) {
    return ([bool]$Aciklama -and $Aciklama.StartsWith($Global:GdpiHizmetIsareti))
}

function Get-GdpiHizmet {
    $s = Get-CimInstance Win32_Service -Filter "Name='$($Global:GdpiHizmetAdi)'" -ErrorAction SilentlyContinue
    if ($null -eq $s) { return [pscustomobject]@{ Var = $false; Bizim = $false; Durum = 'yok'; Yol = $null; Baslangic = $null } }
    return [pscustomobject]@{
        Var = $true; Bizim = (Test-GdpiHizmetBizim $s.Description); Durum = "$($s.State)"
        Yol = $s.PathName; Baslangic = "$($s.StartMode)"
    }
}

function Wait-GdpiHizmetDurum([string]$Ad, [string]$Durum, [int]$Saniye = 10) {
    for ($i = 0; $i -lt ($Saniye * 4); $i++) {
        $s = Get-Service $Ad -ErrorAction SilentlyContinue
        if ($Durum -eq 'yok') { if ($null -eq $s) { return $true } }
        elseif ($s -and "$($s.Status)" -eq $Durum) { return $true }
        Start-Sleep -Milliseconds 250
    }
    return $false
}

function Stop-GdpiHizmet {
    $s = Get-Service $Global:GdpiHizmetAdi -ErrorAction SilentlyContinue
    if ($s -and $s.Status -ne 'Stopped') {
        try { Stop-Service $Global:GdpiHizmetAdi -Force -ErrorAction Stop } catch { }
        [void](Wait-GdpiHizmetDurum $Global:GdpiHizmetAdi 'Stopped')
    }
}

# Hizmeti siler. Windows bir hizmeti ancak acik tutamac kalmayinca tamamen siler (or. Hizmetler penceresi acikken).
function Remove-GdpiHizmet {
    Stop-GdpiHizmet
    if (Get-Service $Global:GdpiHizmetAdi -ErrorAction SilentlyContinue) {
        & sc.exe delete $Global:GdpiHizmetAdi | Out-Null
        if (-not (Wait-GdpiHizmetDurum $Global:GdpiHizmetAdi 'yok')) {
            throw 'Hizmet silinmek uzere isaretlendi ama hala duruyor. Hizmetler (services.msc) penceresi aciksa kapatip tekrar deneyin.'
        }
    }
}

# WinDivert surucu hizmetleri. Surucu, ilk yuklendigi .sys dosyasinin yolunu hatirlar; GoodbyeDPI
# baska bir klasorden calistirilacaksa (or. kalici kurulum) eski kaydin silinmesi gerekir.
# Cagirmadan once tum goodbyedpi.exe kopyalari durdurulmus olmali.
# "\??\C:\...\WinDivert64.sys" veya "\\?\C:\..." -> "C:\...\WinDivert64.sys" (saf fonksiyon, test edilir)
function ConvertFrom-GdpiSurucuYolu([string]$Yol) {
    if (-not $Yol) { return '' }
    return ($Yol -replace '^\\(\?\?|\\\?)\\', '')
}
function Get-GdpiWinDivertYollari {
    $r = @{}
    foreach ($ad in 'WinDivert', 'WinDivert14') {
        $s = Get-CimInstance Win32_SystemDriver -Filter "Name='$ad'" -ErrorAction SilentlyContinue
        if ($s) { $r[$ad] = "$($s.PathName)" }
    }
    return $r
}
function Remove-GdpiWinDivert {
    foreach ($ad in 'WinDivert', 'WinDivert14') {
        if (Get-CimInstance Win32_SystemDriver -Filter "Name='$ad'" -ErrorAction SilentlyContinue) {
            & sc.exe stop $ad | Out-Null
            & sc.exe delete $ad | Out-Null
        }
    }
}

# Hizmeti (yeniden) olusturur ve baslatir. Komut satiri tam olarak geri okunup karsilastirilir.
# Bekci kuruluysa hizmeti o baslatir (internet/giris sayfasi kontrolunden SONRA); bu yuzden hizmet
# Windows acilisinda kendiliginden baslamaz (Manual). Bekci yoksa eski davranis: Automatic.
function Get-GdpiHizmetBaslangicTuru {
    if (Test-GdpiBekciKurulu) { return 'Manual' }
    return 'Automatic'
}

function Install-GdpiHizmet([string]$Exe, [string[]]$Argumanlar, [string]$Aciklama) {
    $komut = ConvertTo-GdpiKomutSatiri $Exe $Argumanlar
    Remove-GdpiHizmet
    New-Service -Name $Global:GdpiHizmetAdi -BinaryPathName $komut -DisplayName 'GoodbyeDPI (AdaptiveDPI)' `
        -Description "$($Global:GdpiHizmetIsareti): $Aciklama" -StartupType (Get-GdpiHizmetBaslangicTuru) -ErrorAction Stop | Out-Null
    $h = Get-GdpiHizmet
    if ($h.Yol -ne $komut) { throw "Hizmet komut satiri beklenenden farkli kaydedildi: [$($h.Yol)]" }
    # Cokerse 5 sn sonra yeniden baslat (gunluk sayac)
    & sc.exe failure $Global:GdpiHizmetAdi reset= 86400 actions= restart/5000/restart/5000/restart/30000 | Out-Null
    Start-Service $Global:GdpiHizmetAdi -ErrorAction Stop
    if (-not (Wait-GdpiHizmetDurum $Global:GdpiHizmetAdi 'Running' 10)) { throw 'Hizmet baslatildi ama calisir duruma gecmedi.' }
    return $komut
}

# Hizmetin hangi ag icin ayarlandigi (menu, farkli bir aga gecildiginde uyarmak icin kullanir)
# Hizmet komut satirindan kurulum kok klasoru: "C:\X\x86_64\goodbyedpi.exe" ... -> C:\X
function ConvertTo-GdpiKurulumKoku([string]$Komut) {
    if (-not $Komut) { return $null }
    $exe = $null
    if ($Komut -match '^\s*"([^"]+)"') { $exe = $Matches[1] } elseif ($Komut -match '^\s*(\S+)') { $exe = $Matches[1] }
    if (-not $exe -or $exe -notmatch '\\goodbyedpi\.exe$') { return $null }
    return (Split-Path (Split-Path $exe))
}

function Get-GdpiHizmetKaydiYolu { return (Join-Path $Global:GdpiVeriDizini 'hizmet.json') }
function Read-GdpiHizmetKaydi {
    $y = Get-GdpiHizmetKaydiYolu
    if (-not (Test-Path $y)) { return $null }
    try { return (Get-Content $y -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
}
function Save-GdpiHizmetKaydi($Veri) {
    New-Item -ItemType Directory -Force -Path $Global:GdpiVeriDizini | Out-Null
    ($Veri | ConvertTo-Json -Depth 4) | Set-Content -Path (Get-GdpiHizmetKaydiYolu) -Encoding UTF8
}

# ---------------------------------------------------------------------------
# BEKCI (kendi kendine bakim: ag degisimi, giris sayfasi, saglik kontrolu)
# ---------------------------------------------------------------------------

$Global:GdpiBekciGorevAdi = 'AdaptiveDPI Bekci'
$Global:GdpiKilitAdi = 'Global\AdaptiveDPI-oto-baslat'

# Ayni anda tek oto_baslat calissin (menu ve bekci birbirinin GoodbyeDPI'ini durdurmasin).
# Donus: kilit nesnesi ya da $null (baska biri calisiyor).
function Enter-GdpiKilit {
    # Kilidi SYSTEM (bekci) ya da yonetici (menu) olusturabilir; ikisinin de acabilmesi icin
    # izin acikca verilir. Acilamazsa "baska biri calisiyor" sayilir.
    $m = $null
    try {
        $guv = New-Object Security.AccessControl.MutexSecurity
        $sid = New-Object Security.Principal.SecurityIdentifier([Security.Principal.WellKnownSidType]::AuthenticatedUserSid, $null)
        $guv.AddAccessRule((New-Object Security.AccessControl.MutexAccessRule($sid, [Security.AccessControl.MutexRights]::FullControl, [Security.AccessControl.AccessControlType]::Allow)))
        $yeni = $false
        $m = New-Object Threading.Mutex($false, $Global:GdpiKilitAdi, ([ref]$yeni), $guv)
    } catch {
        try { $m = [Threading.Mutex]::OpenExisting($Global:GdpiKilitAdi) } catch { return $null }
    }
    try { if ($m.WaitOne(0)) { return $m } } catch [Threading.AbandonedMutexException] { return $m }
    $m.Dispose(); return $null
}
function Test-GdpiKilitMesgul {
    $m = Enter-GdpiKilit
    if ($null -eq $m) { return $true }
    $m.ReleaseMutex(); $m.Dispose(); return $false
}

# Kullanici menuden "Durdur" dediyse bekci GoodbyeDPI'i yeniden baslatmaz (1/2/3 secilene kadar).
function Get-GdpiDurdurmaIsaretiYolu { return (Join-Path $Global:GdpiVeriDizini 'kullanici_durdurdu') }
function Test-GdpiKullaniciDurdurdu { return (Test-Path (Get-GdpiDurdurmaIsaretiYolu)) }
function Set-GdpiKullaniciDurdurdu([bool]$Deger) {
    $y = Get-GdpiDurdurmaIsaretiYolu
    if ($Deger) { New-Item -ItemType Directory -Force -Path $Global:GdpiVeriDizini | Out-Null; Set-Content $y (Get-Date -Format 'yyyy-MM-dd HH:mm') -Encoding ASCII }
    elseif (Test-Path $y) { Remove-Item $y -Force }
}

function Get-GdpiBekciDurumYolu { return (Join-Path $Global:GdpiVeriDizini 'bekci.json') }
function Read-GdpiBekciDurum {
    $y = Get-GdpiBekciDurumYolu
    $d = [ordered]@{ SonCalisma = $null; SonAyarlama = $null; SonSaglik = $null; SaglikHata = 0; SonSaglikAyari = $null; PortalIcinDurduruldu = $false; ArdisikBasarisiz = 0; BasarisizMac = $null }
    if (Test-Path $y) {
        try { $j = Get-Content $y -Raw | ConvertFrom-Json; foreach ($k in @($d.Keys)) { if ($j.PSObject.Properties.Name -contains $k) { $d[$k] = $j.$k } } } catch { }
    }
    return $d
}
function Save-GdpiBekciDurum($Durum) {
    New-Item -ItemType Directory -Force -Path $Global:GdpiVeriDizini | Out-Null
    ([pscustomobject]$Durum | ConvertTo-Json) | Set-Content -Path (Get-GdpiBekciDurumYolu) -Encoding UTF8
}

# Bekcinin karari (saf fonksiyon, test edilir). Girdi alanlari:
#   HizmetBizim, HizmetCalisiyor, KullaniciDurdurdu, AgVar, InternetVar, AgFarkli,
#   SonAyarlamaDk (son ayarlamadan beri dakika, yoksa -1), SaglikZamani, PortalIcinDurduruldu
# Donus: Hicbir | PortalIcinDurdur | Baslat | Ayarla | SaglikKontrol  (+ Neden)
#   Baslat: ayni agda (or. yeniden baslatmadan sonra) olcmeden hizmeti baslatir.
#   Internet yoklugu yuzunden durdurulduysa Baslat yerine Ayarla secilir: sorun GoodbyeDPI'in kendi
#   ayarindaysa (or. DNS sunucusu artik ulasilmaz) ayni ayarla baslat-durdur dongusune girilmez.
function Get-GdpiBekciKarariHam($G) {
    $k = { param($Eylem, $Neden) [pscustomobject]@{ Eylem = $Eylem; Neden = $Neden } }
    if (-not $G.HizmetBizim) { return (& $k 'Hicbir' 'AdaptiveDPI hizmeti kurulu degil') }
    if ($G.KullaniciDurdurdu) { return (& $k 'Hicbir' 'kullanici menuden durdurdu') }
    if (-not $G.AgVar) { return (& $k 'Hicbir' 'ag baglantisi yok') }
    if ($G.HizmetCalisiyor) {
        if (-not $G.InternetVar) { return (& $k 'PortalIcinDurdur' 'GoodbyeDPI acikken internet yok (giris sayfasi olabilir)') }
        if ($G.AgFarkli) {
            return (& $k 'Ayarla' 'hizmet baska bir ag icin ayarli')
        }
        if ($G.SaglikZamani) { return (& $k 'SaglikKontrol' 'periyodik saglik kontrolu') }
        return (& $k 'Hicbir' 'her sey yolunda')
    }
    if (-not $G.InternetVar) { return (& $k 'Hicbir' 'internet yok; giris sayfasinda oturum acilmasi bekleniyor') }
    if (-not $G.AgFarkli -and -not $G.PortalIcinDurduruldu) { return (& $k 'Baslat' 'hizmet kapali, ayni ag') }
    if ($G.AgFarkli) { return (& $k 'Ayarla' 'hizmet kapali, farkli ag') }
    return (& $k 'Ayarla' 'internet geri geldi; ayar yeniden dogrulaniyor')
}

# Ag degisiminde hemen ayarlanir (olay patlamalarini 1 dk sinir ve kilit, basarisizlik dongusunu bu geri
# cekilme onler). Ayarlama basarisiz olmaya devam ederse ayni agda her 5 dakikada bir yeniden olcmemek icin geri cekilme:
# n. ardisik basarisizliktan sonra 15 * 2^(n-1) dakika (en fazla 4 saat). Ek girdiler:
#   ArdisikBasarisiz (int), BasarisizAyniAg (son basarisiz ayarlama bu ag gecidinde miydi)
function Get-GdpiGeriCekilmeDk([int]$Ardisik) {
    if ($Ardisik -le 0) { return 0 }
    return [int][Math]::Min(240, 15 * [Math]::Pow(2, [Math]::Min($Ardisik, 8) - 1))
}
function Get-GdpiBekciKarari($G) {
    $karar = Get-GdpiBekciKarariHam $G
    if ($karar.Eylem -eq 'Ayarla' -and $G.BasarisizAyniAg -and [int]$G.ArdisikBasarisiz -gt 0) {
        $bekle = Get-GdpiGeriCekilmeDk ([int]$G.ArdisikBasarisiz)
        if ($G.SonAyarlamaDk -ge 0 -and $G.SonAyarlamaDk -lt $bekle) {
            return [pscustomobject]@{ Eylem = 'Hicbir'; Neden = "son $($G.ArdisikBasarisiz) ayarlama basarisiz; $bekle dakika beklenecek ($($karar.Neden))" }
        }
    }
    return $karar
}

function Test-GdpiBekciKurulu {
    return [bool](Get-ScheduledTask -TaskName $Global:GdpiBekciGorevAdi -ErrorAction SilentlyContinue)
}

# Zamanlanmis gorev XML'i: SYSTEM (S-1-5-18) olarak; acilista, her ag baglantisinda
# (NetworkProfile olay 10000) ve 5 dakikada bir. Pilde de calisir; ayni anda tek kopya.
function New-GdpiBekciGorevXml([string]$BetikYolu) {
    $bas = (Get-Date).AddMinutes(1).ToString('yyyy-MM-ddTHH:mm:ss')
    $arg = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$BetikYolu`""
    $sorgu = '&lt;QueryList&gt;&lt;Query Id="0" Path="Microsoft-Windows-NetworkProfile/Operational"&gt;&lt;Select Path="Microsoft-Windows-NetworkProfile/Operational"&gt;*[System[(EventID=10000)]]&lt;/Select&gt;&lt;/Query&gt;&lt;/QueryList&gt;'
    return @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Description>AdaptiveDPI: ag degisince GoodbyeDPI ayarini gunceller, giris sayfali aglarda oturum acilana kadar durdurur.</Description></RegistrationInfo>
  <Triggers>
    <BootTrigger><Enabled>true</Enabled><Delay>PT30S</Delay></BootTrigger>
    <EventTrigger><Enabled>true</Enabled><Delay>PT15S</Delay><Subscription>$sorgu</Subscription></EventTrigger>
    <TimeTrigger><Enabled>true</Enabled><StartBoundary>$bas</StartBoundary><Repetition><Interval>PT5M</Interval><StopAtDurationEnd>false</StopAtDurationEnd></Repetition></TimeTrigger>
  </Triggers>
  <Principals><Principal id="Author"><UserId>S-1-5-18</UserId><RunLevel>HighestAvailable</RunLevel></Principal></Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <StartWhenAvailable>true</StartWhenAvailable>
    <ExecutionTimeLimit>PT20M</ExecutionTimeLimit>
    <Enabled>true</Enabled>
  </Settings>
  <Actions Context="Author"><Exec><Command>powershell.exe</Command><Arguments>$arg</Arguments></Exec></Actions>
</Task>
"@
}

function Install-GdpiBekci([string]$BetikYolu) {
    Register-ScheduledTask -TaskName $Global:GdpiBekciGorevAdi -Xml (New-GdpiBekciGorevXml $BetikYolu) -Force -ErrorAction Stop | Out-Null
    # Hizmet kuruluysa acilista kendiliginden baslamasin; artik bekci baslatir.
    if ((Get-GdpiHizmet).Bizim) { & sc.exe config $Global:GdpiHizmetAdi start= demand | Out-Null }
}
function Remove-GdpiBekci {
    if (Test-GdpiBekciKurulu) { Unregister-ScheduledTask -TaskName $Global:GdpiBekciGorevAdi -Confirm:$false -ErrorAction SilentlyContinue }
    # Bekci olmadan hizmet acilista kendisi baslamali
    if ((Get-GdpiHizmet).Bizim) { & sc.exe config $Global:GdpiHizmetAdi start= auto | Out-Null }
}

# Gunluk dosyasi buyudukce eskisini .1'e tasir (bekci 5 dakikada bir yazar).
function Limit-GdpiGunluk([string]$Yol, [int]$MaxKB = 512) {
    if ((Test-Path $Yol) -and (Get-Item $Yol).Length -gt ($MaxKB * 1KB)) { Move-Item $Yol "$Yol.1" -Force }
}

# ---------------------------------------------------------------------------
# BILINEN SORUNLAR
# ---------------------------------------------------------------------------

# GoodbyeDPI ile cakistigi bilinen durumlar. Donus: Turkce olmayan (ASCII) aciklama satirlari.
function Get-GdpiBilinenSorunlar {
    $s = New-Object System.Collections.Generic.List[string]
    $exe = Get-GdpiExe
    if (-not (Test-Path $exe)) {
        $s.Add("goodbyedpi.exe yok ($exe). Antivirus silmis olabilir: klasoru dislamalara ekleyip dosyalari yeniden kopyalayin.")
        try {
            $t = @(Get-MpThreatDetection -ErrorAction Stop | Where-Object { "$($_.Resources)" -match 'goodbyedpi|WinDivert' })
            if ($t.Count) { $s.Add('Windows Defender bu dosyalari karantinaya almis (Windows Guvenligi > Virus ve tehdit korumasi > Koruma gecmisi).') }
        } catch { }
    }
    if (@(Get-Service -Name 'AVP*', 'klif', 'kavfs*' -ErrorAction SilentlyContinue).Count -or @(Get-Process -Name 'avp', 'avpui' -ErrorAction SilentlyContinue).Count) {
        $s.Add('Kaspersky kurulu: GoodbyeDPI ile birlikte calismadigi bilinir (ag trafigini kendisi de isler).')
    }
    foreach ($ad in 'winws', 'zapret', 'SplitWire', 'byedpi', 'ciadpi') {
        if (@(Get-Process -Name $ad -ErrorAction SilentlyContinue).Count) { $s.Add("Baska bir DPI atlatma araci calisiyor ($ad.exe). Ayni anda iki arac cakisir; birini kapatin.") }
    }
    $kok = Split-Path (Split-Path $exe)
    $hizmetYolu = "$((Get-GdpiHizmet).Yol)"
    foreach ($p in @(Get-Process goodbyedpi -ErrorAction SilentlyContinue)) {
        try { if ($p.Path -and $p.Path.IndexOf($kok, [StringComparison]::OrdinalIgnoreCase) -lt 0 -and $hizmetYolu.IndexOf($p.Path, [StringComparison]::OrdinalIgnoreCase) -lt 0) { $s.Add("Baska bir klasordeki goodbyedpi.exe calisiyor: $($p.Path)") } } catch { }
    }
    $sur = Get-GdpiWinDivertYollari
    foreach ($k in $sur.Keys) {
        $y = ConvertFrom-GdpiSurucuYolu $sur[$k]
        if ($y -and $y.IndexOf($kok, [StringComparison]::OrdinalIgnoreCase) -lt 0 -and -not (Test-Path (Join-Path (Split-Path $y) 'goodbyedpi.exe'))) {
            $s.Add("WinDivert surucusu GoodbyeDPI disinda bir programa ait gorunuyor: $y")
        }
    }
    return @($s)
}

# ---------------------------------------------------------------------------
# UYGULAMA PENCERESI VE MENU ICIN ORTAK ISLEMLER
# ---------------------------------------------------------------------------

# Kisayollar: Baslat menusu ve (tum kullanicilarin) masaustu. Uygulama penceresini konsol
# gostermeden, yonetici olarak acar.
$Global:GdpiKisayollar = @(
    (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\AdaptiveDPI.lnk'),
    (Join-Path $env:PUBLIC 'Desktop\AdaptiveDPI.lnk')
)
$Global:GdpiKisayolSimgesiDll = "$env:SystemRoot\System32\imageres.dll"
$Global:GdpiKisayolSimgesiNo = 20   # ekran + dunya simgesi
$Global:GdpiKisayolSimgesi = "$($Global:GdpiKisayolSimgesiDll),$($Global:GdpiKisayolSimgesiNo)"

# powershell.exe ile pencereyi acan komut satiri argumanlari (kisayol ve yeniden baslatma icin)
function Get-GdpiArayuzArgumanlari([string]$Kok) {
    return "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$(Join-Path $Kok 'araclar\arayuz.ps1')`""
}

function New-GdpiKisayol([string]$Yol, [string]$Kok) {
    New-Item -ItemType Directory -Force -Path (Split-Path $Yol) | Out-Null
    $sc = (New-Object -ComObject WScript.Shell).CreateShortcut($Yol)
    $sc.TargetPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $sc.Arguments = Get-GdpiArayuzArgumanlari $Kok
    $sc.WorkingDirectory = $Kok
    $sc.Description = 'AdaptiveDPI'
    $sc.IconLocation = $Global:GdpiKisayolSimgesi
    $sc.WindowStyle = 7   # simge durumunda: konsol bir an bile gorunmesin
    $sc.Save()
    # "Yonetici olarak calistir" isareti (ShellLinkHeader LinkFlags, 0x15. bayt, RunAsUser 0x20):
    # UAC dogrudan sorulur, arada komut penceresi acilmaz.
    $b = [IO.File]::ReadAllBytes($Yol)
    $b[0x15] = $b[0x15] -bor 0x20
    [IO.File]::WriteAllBytes($Yol, $b)
}

# Calisan tum GoodbyeDPI'i durdurur (hizmet + pencere kopyalari). Donus: hepsi durdu mu.
function Stop-GdpiHepsi {
    $h = Get-GdpiHizmet
    if ($h.Var -and $h.Durum -ne 'Stopped') { Stop-GdpiHizmet }
    foreach ($p in @(Get-GdpiRunning)) { try { Stop-Process -Id $p.Id -Force -ErrorAction Stop } catch { } }
    for ($i = 0; $i -lt 20 -and @(Get-GdpiRunning).Count -gt 0; $i++) { Start-Sleep -Milliseconds 250 }
    ipconfig /flushdns | Out-Null
    return (@(Get-GdpiRunning).Count -eq 0)
}

# Hizmeti, bekciyi, WinDivert kaydini ve kisayollari kaldirir (kurulum klasorune dokunmaz).
# Donus: yapilanlarin kisa aciklamalari.
function Uninstall-GdpiKurulum {
    $sonuc = @()
    # Bekci once: kaldirma sirasinda hizmeti yeniden baslatmasin
    Remove-GdpiBekci
    foreach ($y in (Get-GdpiBekciDurumYolu), (Get-GdpiDurdurmaIsaretiYolu)) { if (Test-Path $y) { Remove-Item $y -Force } }
    [void](Stop-GdpiHepsi)
    try { Remove-GdpiHizmet; $sonuc += 'Hizmet kaldirildi.' } catch { $sonuc += "Hizmet kaldirilamadi: $($_.Exception.Message)" }
    Remove-GdpiWinDivert
    $sonuc += 'WinDivert surucu kaydi kaldirildi.'
    $k = Get-GdpiHizmetKaydiYolu; if (Test-Path $k) { Remove-Item $k -Force }
    foreach ($l in $Global:GdpiKisayollar) { if (Test-Path $l) { Remove-Item $l -Force } }
    $sonuc += 'Kisayollar kaldirildi.'
    return , $sonuc
}

# oto_baslat ciktisindaki bir satirin hangi asamaya ait oldugu (saf). Pencere bunu kullaniciya
# anlasilir bir cumleyle gosterir. Donus: @{ Asama; Ayrinti } ya da $null (ilgisiz satir).
#   Asama: internet | ag | profil | dns | olcum | deneme | hizmet | tamam | hata | portal
function Get-GdpiIlerlemeAsamasi([string]$Satir) {
    $s = ($Satir -replace '^\s*\[\d\d:\d\d:\d\d\]\s*', '').Trim()
    if (-not $s) { return $null }
    $r = { param($A, $D) [pscustomobject]@{ Asama = $A; Ayrinti = $D } }
    if ($s -match '^HATA: (.*)$') {
        if ($Matches[1] -match 'giris sayfasi|captive portal|Internet testi') { return (& $r 'portal' $Matches[1]) }
        return (& $r 'hata' $Matches[1])
    }
    if ($s -match '^TAMAM\.') { return (& $r 'tamam' $s) }
    if ($s -match '^Internet baglantisi kontrol') { return (& $r 'internet' $null) }
    if ($s -match '^Ag: (.+?) \(ag gecidi') { return (& $r 'ag' $Matches[1]) }
    if ($s -match '^Bu ag icin kayitli profil var') { return (& $r 'profil' $null) }
    if ($s -match '^DNS sunuculari deneniyor') { return (& $r 'dns' $null) }
    if ($s -match 'kapaliyken adresler olculuyor') { return (& $r 'olcum' $null) }
    if ($s -match '^Baslatiliyor: goodbyedpi\.exe (.+?)( --dns-addr.*)?$') { return (& $r 'deneme' $Matches[1]) }
    if ($s -match '^Hizmet kuruldu|^Hizmet calisirken') { return (& $r 'hizmet' $null) }
    return $null
}
