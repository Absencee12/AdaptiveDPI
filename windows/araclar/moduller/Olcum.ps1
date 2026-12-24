# ---------------------------------------------------------------------------
# MOD PUANLAMA (saf fonksiyonlar; test edilebilir)
# ---------------------------------------------------------------------------

# $Once / $Sonra: hashtable Ad -> Durum.  $KontrolAdlari: bozulmamasi gereken adlar.
# $OrnekAdlari: [Ornek] grubundaki siteler. Acilmalari tercih edilir (Tam) ama sart degildir (Yeterli).
function Test-GdpiHepsiAcik($Durumlar, [string[]]$Beklenen = @()) {
    if ($null -eq $Durumlar -or $Durumlar.Count -eq 0) { return $false }
    foreach ($k in $Beklenen) { if (-not $Durumlar.ContainsKey($k)) { return $false } }
    foreach ($k in $Durumlar.Keys) { if ($Durumlar[$k] -ne 'ACIK') { return $false } }
    return $true
}

function Get-GdpiGrupOzeti([string[]]$Adlar, $Durumlar) {
    $acik = 0; $kapali = @(); $eksik = @()
    foreach ($ad in $Adlar) {
        if (-not $Durumlar.ContainsKey($ad) -or -not $Durumlar[$ad] -or $Durumlar[$ad] -eq 'DNS_YOK') {
            $eksik += $ad
        } elseif ($Durumlar[$ad] -eq 'ACIK') { $acik++ }
        else { $kapali += $ad }
    }
    return [pscustomobject]@{ Acik = $acik; Kapali = $kapali; Olculemeyen = $eksik; Toplam = $Adlar.Count }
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
    $acilan = @(); $bozulan = @(); $kalan = @(); $eksik = @(); $olculen = 0
    foreach ($ad in $Once.Keys) {
        $o = ($Once[$ad] -eq 'ACIK')
        if (-not $Once[$ad] -or $Once[$ad] -eq 'DNS_YOK' -or -not $Sonra.ContainsKey($ad) -or
            -not $Sonra[$ad] -or $Sonra[$ad] -eq 'DNS_YOK') {
            $eksik += $ad
            continue
        }
        $olculen++
        $s = ($Sonra[$ad] -eq 'ACIK')
        if (-not $o -and $s) { $acilan += $ad }
        elseif ($o -and -not $s) { $bozulan += $ad }
        elseif (-not $o -and -not $s) { $kalan += $ad }
    }
    # Kontrol sitelerinin bozulmasi cok daha agir cezalandirilir.
    $ceza = 0
    foreach ($b in $bozulan) { if ($KontrolAdlari -contains $b) { $ceza += 100 } else { $ceza += 10 } }
    $zorunluKalan = @($kalan | Where-Object { $OrnekAdlari -notcontains $_ })
    $zorunluBozulan = @($bozulan | Where-Object { $OrnekAdlari -notcontains $_ })
    $zorunluEksik = @($eksik | Where-Object { $OrnekAdlari -notcontains $_ })
    $kontrolKaybi = @($bozulan + $eksik | Where-Object { $KontrolAdlari -contains $_ })
    # Puan yalnizca kabul edilebilir adaylari siralar. Bir kazancla kontrol kaybi telafi edilmez.
    $uygun = ($olculen -gt 0 -and -not $zorunluEksik.Count -and -not $kontrolKaybi.Count -and -not $zorunluBozulan.Count)
    return [pscustomobject]@{
        Acilan  = $acilan
        Bozulan = $bozulan
        Kalan   = $kalan
        Puan    = $acilan.Count - $ceza
        Olculemeyen = $eksik
        Olculen = $olculen
        Uygun = $uygun
        Tam = ($uygun -and -not $eksik.Count -and -not $kalan.Count -and -not $bozulan.Count)
        Yeterli = ($uygun -and -not $zorunluKalan.Count)
    }
}

# Bir mod icin denenecek kapsamlar (Blacklist degerleri, sirayla).
# Onceki deneme (ayni mod, tum siteler) normal siteleri bozmadiysa listeyle denemek bir sey kazandirmaz:
# ayni paketler listedeki sitelere de gider. Bu yuzden liste yalnizca bozulma varsa denenir.
function Test-GdpiListeyleDene([string]$Tercih, $TumSitelerOlcumu) {
    if ($Tercih -ne 'Otomatik') { return $false }
    if ($null -eq $TumSitelerOlcumu) { return $true }   # tum siteler modu hic calisamadi
    return ($TumSitelerOlcumu.Bozulan.Count -gt 0)
}

function Test-GdpiHizmetOlcumuKabul($Pencere, $Hizmet, [string[]]$OrnekAdlari = @()) {
    if ($null -eq $Hizmet -or $null -eq $Pencere) { return $false }
    foreach ($o in $Pencere, $Hizmet) {
        if ($o.PSObject.Properties['Uygun'] -and -not $o.Uygun) { return $false }
    }
    foreach ($ad in $Pencere.Acilan) {
        if ($OrnekAdlari -notcontains $ad -and $Hizmet.Acilan -notcontains $ad) { return $false }
    }
    foreach ($ad in $Hizmet.Bozulan) {
        if ($OrnekAdlari -notcontains $ad) { return $false }
    }
    return $true
}

function Get-GdpiIlkKapsam([string]$Tercih, $Kayitli = $null) {
    if ($Tercih -eq 'Otomatik' -and $null -ne $Kayitli) { return [bool]$Kayitli }
    return ($Tercih -eq 'Liste')
}

function Test-GdpiKapsamUygun([string]$Tercih, [bool]$Liste) {
    return ($Tercih -eq 'Otomatik' -or (Get-GdpiIlkKapsam $Tercih) -eq $Liste)
}

function Select-GdpiMod($Denemeler, [string]$Kapsam = 'Otomatik') {
    $yeterli = $null; $enIyi = $null
    foreach ($d in $Denemeler) {
        if (-not $d -or -not $d.Olcum -or -not $d.Olcum.Uygun) { continue }
        if ($Kapsam -ne 'Otomatik' -and -not (Test-GdpiKapsamUygun $Kapsam $d.Blacklist)) { continue }
        $o = $d.Olcum
        if ($o.Tam) { return $d }
        if ($o.Yeterli -and ($null -eq $yeterli -or $o.Puan -gt $yeterli.Olcum.Puan)) { $yeterli = $d }
        if ($o.Acilan.Count -and $o.Puan -gt 0 -and ($null -eq $enIyi -or $o.Puan -gt $enIyi.Olcum.Puan)) { $enIyi = $d }
    }
    if ($yeterli) { return $yeterli }
    return $enIyi
}
