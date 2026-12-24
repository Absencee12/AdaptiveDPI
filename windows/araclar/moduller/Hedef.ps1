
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
            return @{ Kod = 0; Renk = 'Yellow'; Ad = 'Sunucu acik, ama Windows DNS''i adresi bulamiyor (DNS engeli)'; Aciklama = 'Tarayici siteyi bulamayabilir. AdaptiveDPI aciksa menuden 2 ile yeniden ayarlayin; kapaliysa 1 ile baslatin.' }
        }
        return @{ Kod = 0; Renk = 'Green'; Ad = 'ACILIYOR'; Aciklama = 'Site su an erisilebilir. Tarayicida acilmiyorsa onbellegi temizleyip (Ctrl+F5) tekrar deneyin.' }
    }
    switch ($T.Tur) {
        'SNI engeli' {
            $ek = 'Site adini goren bir filtre baglantiyi kesiyor. AdaptiveDPI bu tur engeli asabilir.'
            if (-not $GdpiAcik) { $ek += ' AdaptiveDPI su an KAPALI.' } else { $ek += ' Su anki ayar bu siteyi acamiyor.' }
            return @{ Kod = 10; Renk = 'Yellow'; Ad = 'SNI ENGELI (atlatilabilir)'; Aciklama = $ek }
        }
        'araya girme (sahte sertifika)' {
            return @{ Kod = 11; Renk = 'Red'; Ad = 'ARAYA GIRME'; Aciklama = 'Ag bu siteye sahte sertifika veriyor (kurum/okul filtresi ya da antivirus). AdaptiveDPI bunu acamaz.' }
        }
        'IP/baglanti engeli' {
            return @{ Kod = 11; Renk = 'Red'; Ad = 'IP ENGELI YA DA SITE KAPALI'; Aciklama = 'Sunucuya hicbir sekilde ulasilamiyor. Site kapali olabilir ya da IP adresi engelli; AdaptiveDPI bunu acamaz (VPN gerekir).' }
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
