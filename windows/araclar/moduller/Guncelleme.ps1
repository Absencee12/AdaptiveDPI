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
    if ($Son.PSObject.Properties['Dogrulandi'] -and -not $Son.Dogrulandi) { return $false }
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
            if (-not $c -or $null -eq (Compare-GdpiSurum $Global:GdpiSurum $c.Surum)) { throw 'Gecersiz surum bilgisi' }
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
        if (-not $test) {
            try { Write-GdpiJson $y ([pscustomobject]$yeniKayit) }
            catch { Write-Warning "Surum onbellegi yazilamadi: $($_.Exception.Message)" }
        }
        $kayit = [pscustomobject]$yeniKayit
    }
    if (-not $kayit -or $kayit.PSObject.Properties.Name -notcontains 'Surum' -or -not $kayit.Surum) { return $null }
    foreach ($k in 'Zip', 'Ozet', 'ZipAdi') { if ($kayit.PSObject.Properties.Name -notcontains $k) { $kayit | Add-Member -NotePropertyName $k -NotePropertyValue $null } }
    $sonHata = if ($kayit.PSObject.Properties['SonHata']) { $kayit.SonHata }
    $kontrol = if ($kayit.PSObject.Properties['Kontrol']) { $kayit.Kontrol }
    return [pscustomobject]@{
        Dogrulandi = (-not $sonHata -and [bool]$kontrol); SonHata = $sonHata; Kontrol = $kontrol
        Surum = $kayit.Surum; Url = $kayit.Url; Tarih = $kayit.Tarih; Zip = $kayit.Zip; Ozet = $kayit.Ozet; ZipAdi = $kayit.ZipAdi
        Yeni = (-not $sonHata -and (Compare-GdpiSurum $Global:GdpiSurum $kayit.Surum) -eq -1)
    }
}

function Get-GdpiSonKontrolMetni($Kayit) {
    if ($Kayit -and $Kayit.Kontrol) {
        try { return ([datetime]$Kayit.Kontrol).ToLocalTime().ToString('dd.MM.yyyy HH:mm') } catch { return 'bilinmiyor' }
    }
    return 'bilinmiyor'
}

function Get-GdpiKuruluKok {
    $h = Get-GdpiHizmet
    if (-not $h.Bizim) { return $null }
    $k = ConvertTo-GdpiKurulumKoku $h.Yol
    if ($k -and (Test-Path (Join-Path $k $Global:GdpiKurulumIsaretDosyasi)) -and (Test-Path (Join-Path $k 'araclar\oto_baslat.ps1'))) { return $k }
    return $null
}
