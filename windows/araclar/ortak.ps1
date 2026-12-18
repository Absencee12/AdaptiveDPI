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

$Global:GdpiSurum = '0.2.0'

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
            $testler.Add([pscustomobject]@{ Ad = $ad; Grup = $grup; Kontrol = $kontrol })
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
function Measure-GdpiMod($Once, $Sonra, [string[]]$KontrolAdlari = @()) {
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
    return [pscustomobject]@{
        Acilan  = $acilan
        Bozulan = $bozulan
        Kalan   = $kalan
        Puan    = $acilan.Count - $ceza
        Tam     = ($kalan.Count -eq 0 -and $bozulan.Count -eq 0)
    }
}

# $Denemeler: sira korunmus liste, her eleman @{ Mod; Olcum (Measure-GdpiMod sonucu) }
# Ilk "Tam" olan secilir; yoksa en yuksek puanli (esitlikte once denenen).
# Hicbir mod bir sey acmiyorsa ve bozuyorsa Secilen = $null.
function Select-GdpiMod($Denemeler) {
    foreach ($d in $Denemeler) { if ($d.Olcum.Tam) { return $d } }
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
    $komsu = Get-NetNeighbor -IPAddress $rota.NextHop -InterfaceIndex $rota.ifIndex -ErrorAction SilentlyContinue | Select-Object -First 1
    $mac = $null
    if ($komsu -and $komsu.LinkLayerAddress -and $komsu.LinkLayerAddress -ne '00-00-00-00-00-00') { $mac = $komsu.LinkLayerAddress }
    $ad = (Get-NetAdapter -InterfaceIndex $rota.ifIndex -ErrorAction SilentlyContinue).Name
    $ssid = $null
    $m = (netsh wlan show interfaces 2>$null | Select-String '^\s+SSID\s+:\s+(.+)$' | Select-Object -First 1)
    if ($m) { $ssid = $m.Matches[0].Groups[1].Value.Trim() }
    $etiket = $ad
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

# Bir komut satirini yeniden baslatir: "C:\...\goodbyedpi.exe" -5 ...
function Start-GdpiCommandLine([string]$CommandLine) {
    $m = [regex]::Match($CommandLine, '^\s*"([^"]+)"\s*(.*)$')
    if (-not $m.Success) { $m = [regex]::Match($CommandLine, '^\s*(\S+)\s*(.*)$') }
    if (-not $m.Success) { return $false }
    $file = $m.Groups[1].Value; $rest = $m.Groups[2].Value
    if ($rest) { Start-Process -FilePath $file -ArgumentList $rest -WorkingDirectory (Split-Path $file) | Out-Null }
    else { Start-Process -FilePath $file -WorkingDirectory (Split-Path $file) | Out-Null }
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
function Install-GdpiHizmet([string]$Exe, [string[]]$Argumanlar, [string]$Aciklama) {
    $komut = ConvertTo-GdpiKomutSatiri $Exe $Argumanlar
    Remove-GdpiHizmet
    New-Service -Name $Global:GdpiHizmetAdi -BinaryPathName $komut -DisplayName 'GoodbyeDPI (AdaptiveDPI)' `
        -Description "$($Global:GdpiHizmetIsareti): $Aciklama" -StartupType Automatic -ErrorAction Stop | Out-Null
    $h = Get-GdpiHizmet
    if ($h.Yol -ne $komut) { throw "Hizmet komut satiri beklenenden farkli kaydedildi: [$($h.Yol)]" }
    # Cokerse 5 sn sonra yeniden baslat (gunluk sayac)
    & sc.exe failure $Global:GdpiHizmetAdi reset= 86400 actions= restart/5000/restart/5000/restart/30000 | Out-Null
    Start-Service $Global:GdpiHizmetAdi -ErrorAction Stop
    if (-not (Wait-GdpiHizmetDurum $Global:GdpiHizmetAdi 'Running' 10)) { throw 'Hizmet baslatildi ama calisir duruma gecmedi.' }
    return $komut
}

# Hizmetin hangi ag icin ayarlandigi (menu, farkli bir aga gecildiginde uyarmak icin kullanir)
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
