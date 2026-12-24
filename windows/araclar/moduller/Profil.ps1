# Tum JSON kayitlari icin ayni atomik yazma ve dogrulama yolu.
function Write-GdpiJson([string]$Yol, $Veri) {
    $json = ConvertTo-Json -InputObject $Veri -Depth 8 -ErrorAction Stop
    $utf8 = [Text.Encoding]::UTF8
    Set-GdpiDosya $Yol ($utf8.GetPreamble() + $utf8.GetBytes($json))
}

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
    Write-GdpiJson $y ([pscustomobject]$h)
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
    if (-not (Test-GdpiKapsamUygun $Veri.KapsamTercihi $Veri.Blacklist)) { throw 'Profil kapsami tercihle uyusmuyor.' }
    Write-GdpiJson $y $Veri
}

function Get-GdpiHizmetKaydiYolu { return (Join-Path $Global:GdpiVeriDizini 'hizmet.json') }
function Read-GdpiHizmetKaydi {
    $y = Get-GdpiHizmetKaydiYolu
    if (-not (Test-Path $y)) { return $null }
    try { return (Get-Content $y -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
}
function Save-GdpiHizmetKaydi($Veri) {
    Write-GdpiJson (Get-GdpiHizmetKaydiYolu) $Veri
}
