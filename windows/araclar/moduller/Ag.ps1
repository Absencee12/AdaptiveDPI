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

# Once zorunlu adlardan (ornek olmayanlar) en az eksigi olan, esitlikte toplam eksigi en az olan ilk
# sunucu. Yalnizca toplam sayiya bakmak, iki ornek siteyi cozemeyen sunucu yerine zorunlu bir adi
# cozemeyen sunucuyu sectirir. Eksikler secilen sunucuya aittir.
# Sifir basarili yanitla secim yapilmaz. Tam sonuc icin tum adlar cozulmelidir.
function Select-GdpiDns($Tablo, [string[]]$Adlar, [string[]]$OrnekAdlari = @()) {
    $secilen = $null
    $eksik = @($Adlar)
    $zorunluEksik = [int]::MaxValue
    foreach ($s in $Tablo) {
        $kalan = @($Adlar | Where-Object { -not $s.Sonuc.ContainsKey($_) -or -not $s.Sonuc[$_] })
        if ($kalan.Count -eq @($Adlar).Count) { continue }
        $zorunlu = @($kalan | Where-Object { $OrnekAdlari -notcontains $_ }).Count
        if ($zorunlu -gt $zorunluEksik -or ($zorunlu -eq $zorunluEksik -and $kalan.Count -ge $eksik.Count)) { continue }
        $secilen = $s.Aday
        $eksik = $kalan
        $zorunluEksik = $zorunlu
        if ($eksik.Count -eq 0) { break }
    }
    return [pscustomobject]@{ Secilen = $secilen; Tam = ($Adlar.Count -gt 0 -and $eksik.Count -eq 0); Cozulemeyen = $eksik }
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

# Her ad sonuc tablosunda kalir. Secilen DNS cozemiyorsa diger DNS'ler eksigi gizlemez.
function Get-GdpiOlcumAdresleri([string[]]$Adlar, $Secilen, $Digerleri = @()) {
    $tablo = @{}
    foreach ($n in $Adlar) {
        $tablo[$n] = @()
        if (-not $Secilen.Sonuc.ContainsKey($n) -or -not $Secilen.Sonuc[$n].Ok) { continue }
        $ilk = @($Secilen.Sonuc[$n].Ipler | Where-Object { $_ })
        if (-not $ilk.Count) { continue }
        $ipler = @($ilk | Select-Object -First 2)
        foreach ($r in $Digerleri) {
            if (-not $r.Sonuc.ContainsKey($n) -or -not $r.Sonuc[$n].Ok) { continue }
            foreach ($ip in $r.Sonuc[$n].Ipler) {
                if ($ip -and $ipler.Count -lt 4 -and $ipler -notcontains $ip) { $ipler += $ip }
            }
        }
        $tablo[$n] = @(($ipler + $ilk) | Select-Object -Unique | Select-Object -First 4)
    }
    return $tablo
}
