# Degisecek kucuk dosyalari bellekte hazirla. Kalici kurulumda ayrica disk yedegi tutulur.
function Get-GdpiDosyaDurumu([string[]]$Yollar) {
    foreach ($yol in $Yollar) {
        $var = Test-Path -LiteralPath $yol -PathType Leaf -ErrorAction Stop
        $veri = $null
        if ($var) { $veri = [IO.File]::ReadAllBytes($yol) }
        [pscustomobject]@{ Yol = $yol; Vardi = $var; Veri = $veri }
    }
}

function Set-GdpiDosya([string]$Yol, [byte[]]$Veri) {
    $dizin = Split-Path $Yol -Parent
    [void][IO.Directory]::CreateDirectory($dizin)
    $tmp = Join-Path $dizin ([IO.Path]::GetRandomFileName())
    try {
        [IO.File]::WriteAllBytes($tmp, $Veri)
        if ([IO.File]::Exists($Yol)) { [IO.File]::Replace($tmp, $Yol, "$tmp.bak") }
        else { [IO.File]::Move($tmp, $Yol) }
        if (-not (Test-GdpiDosyaAyni $Yol $Veri)) { throw "Yazilan dosya farkli: $Yol" }
    } finally {
        if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) }
        if ([IO.File]::Exists("$tmp.bak")) { [IO.File]::Delete("$tmp.bak") }
    }
}

function Test-GdpiDosyaAyni([string]$Yol, [byte[]]$Veri) {
    if (-not [IO.File]::Exists($Yol)) { return $false }
    return ([Convert]::ToBase64String([IO.File]::ReadAllBytes($Yol)) -ceq [Convert]::ToBase64String($Veri))
}

function Restore-GdpiDosyaDurumu($Kayitlar) {
    $hatalar = @()
    foreach ($k in $Kayitlar) {
        try {
            if ($k.Vardi) {
                if (-not (Test-GdpiDosyaAyni $k.Yol $k.Veri)) { Set-GdpiDosya $k.Yol $k.Veri }
            } elseif ([IO.File]::Exists($k.Yol)) {
                [IO.File]::Delete($k.Yol)
            }
        } catch { $hatalar += "$($k.Yol) - $($_.Exception.Message)" }
    }
    if ($hatalar.Count) { throw ($hatalar -join ' / ') }
}

function New-GdpiPaketPlani([string]$Kaynak, [string]$Hedef, [string]$Surum) {
    $dosyalar = [ordered]@{}
    foreach ($ad in 'AdaptiveDPI.cmd','oto_baslat.cmd','tani.cmd','BENIOKU.txt','LICENSE.txt','araclar','x86','x86_64','licenses') {
        $yol = Join-Path $Kaynak $ad
        if (-not (Test-Path -LiteralPath $yol)) { continue }
        foreach ($f in Get-ChildItem -LiteralPath $yol -Recurse -File -ErrorAction Stop) {
            $goreli = $f.FullName.Substring($Kaynak.Length + 1)
            if ($goreli -match '(^|\\)(gdpi_blacklist\.txt|.*\.log)$') { continue }
            $dosyalar[(Join-Path $Hedef $goreli)] = [IO.File]::ReadAllBytes($f.FullName)
        }
    }
    $liste = Join-Path $Hedef 'hedefler.txt'
    $varsayilan = Join-Path $Hedef '.hedefler-varsayilan.sha256'
    $yeniListe = Join-Path $Kaynak 'hedefler.txt'
    $ozet = (Get-FileHash -LiteralPath $yeniListe -ErrorAction Stop).Hash
    $koru = $false
    if (Test-Path -LiteralPath $liste) {
        $once = (Get-FileHash -LiteralPath $liste -ErrorAction Stop).Hash
        $kayit = if (Test-Path -LiteralPath $varsayilan) { [IO.File]::ReadAllText($varsayilan).Trim() }
        # Ayni klasorde yeniden kurulum, kullanicinin listesini varsayilan yapmamali.
        $ayniKlasor = ([IO.Path]::GetFullPath($liste) -eq [IO.Path]::GetFullPath($yeniListe))
        $koru = ($once -ne $kayit -and ($once -ne $ozet -or $ayniKlasor))
    }
    if (-not $koru) {
        $dosyalar[$liste] = [IO.File]::ReadAllBytes($yeniListe)
        $dosyalar[$varsayilan] = [Text.Encoding]::ASCII.GetBytes($ozet + [Environment]::NewLine)
    } else { Write-Host 'Kullanici tarafindan duzenlenen hedefler.txt korunuyor.' }
    $isaret = "AdaptiveDPI $Surum $(Get-Date -Format 'yyyy-MM-dd HH:mm')"
    $dosyalar[(Join-Path $Hedef $Global:GdpiKurulumIsaretDosyasi)] = [Text.Encoding]::ASCII.GetBytes($isaret + [Environment]::NewLine)
    foreach ($yol in $dosyalar.Keys) {
        if (-not (Test-GdpiDosyaAyni $yol $dosyalar[$yol])) {
            [pscustomobject]@{ Yol = $yol; Veri = $dosyalar[$yol] }
        }
    }
}

# Yalnizca kurulum hedefinin icinde ve islemden once var olmayan klasorleri izle.
function Get-GdpiEksikPaketDizinleri([string]$Hedef, $Plan) {
    $kok = [IO.Path]::GetFullPath($Hedef).TrimEnd('\')
    $yeni = @{}
    foreach ($girdi in $Plan) {
        $dizin = [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($girdi.Yol))
        while ($dizin -and ($dizin -eq $kok -or $dizin.StartsWith("$kok\", [StringComparison]::OrdinalIgnoreCase))) {
            if ($yeni.ContainsKey($dizin) -or [IO.Directory]::Exists($dizin)) { break }
            $yeni[$dizin] = $true
            $dizin = [IO.Path]::GetDirectoryName($dizin)
        }
    }
    $yeni.Keys | Sort-Object Length -Descending
}

function Remove-GdpiBosPaketDizinleri([string[]]$Dizinler) {
    foreach ($dizin in $Dizinler) {
        if (-not [IO.Directory]::Exists($dizin)) { continue }
        if ([IO.File]::GetAttributes($dizin) -band [IO.FileAttributes]::ReparsePoint) { throw "Klasor baglantisi korundu: $dizin" }
        # Diger dosyalar eklendiyse silme. Alt klasorler once, her silme tek bir bos klasorle sinirli.
        if ([IO.Directory]::GetFileSystemEntries($dizin).Length -eq 0) { [IO.Directory]::Delete($dizin, $false) }
    }
}

function Set-GdpiPaketDosyasi($Girdi) { Set-GdpiDosya $Girdi.Yol $Girdi.Veri }

function Save-GdpiKurulumYedegi($Kayitlar, $Hizmet, [string]$Dizin) {
    $liste = @()
    foreach ($girdi in $Kayitlar) {
        $ad = "$($liste.Count).bak"
        if ($girdi.Vardi) { Set-GdpiDosya (Join-Path $Dizin $ad) $girdi.Veri }
        $liste += [pscustomobject]@{ Ad = $ad; Yol = $girdi.Yol; Vardi = $girdi.Vardi }
    }
    Write-GdpiJson (Join-Path $Dizin 'yedek.json') ([ordered]@{ Dosyalar = $liste; Hizmet = $Hizmet })
}

function Remove-GdpiIslemDizini([string]$Dizin, [string]$Onek) {
    if (-not (Test-Path -LiteralPath $Dizin)) { return }
    $gercek = (Resolve-Path -LiteralPath $Dizin -ErrorAction Stop).Path
    $ust = (Resolve-Path -LiteralPath $env:TEMP -ErrorAction Stop).Path
    if ((Split-Path $gercek -Parent) -ne $ust -or (Split-Path $gercek -Leaf) -notmatch ('^'+[regex]::Escape($Onek)+'[a-f0-9]{32}$')) {
        throw 'Gecici dizin yolu dogrulanamadi.'
    }
    Remove-Item -LiteralPath $gercek -Recurse -Force -ErrorAction Stop
}

function Invoke-GdpiPaketIslemi($Plan, $Once, [string[]]$EkYollar, [scriptblock]$Oncesi, [scriptblock]$Sonrasi, [scriptblock]$GeriHazirla, [scriptblock]$GeriBitir) {
    $yedek = Join-Path $env:TEMP ('AdaptiveDPI-yedek-' + [guid]::NewGuid().ToString('N'))
    $yollar = @($Plan | ForEach-Object { $_.Yol }) + @($EkYollar | Where-Object { $_ })
    $eski = @(Get-GdpiDosyaDurumu @($yollar | Select-Object -Unique))
    $degisiyor = $false
    $sakla = $false
    try {
        New-Item -ItemType Directory -Path $yedek -ErrorAction Stop | Out-Null
        Save-GdpiKurulumYedegi $eski $Once $yedek
        $degisiyor = $true
        & $Oncesi | Out-Null
        foreach ($girdi in $Plan) { Set-GdpiPaketDosyasi $girdi }
        & $Sonrasi | Out-Null
        return 0
    } catch {
        Write-Host "Kurulum hatasi: $($_.Exception.Message)" -ForegroundColor Red
        if (-not $degisiyor) { return 1 }
        $hatalar = @()
        try { & $GeriHazirla | Out-Null } catch { $hatalar += $_.Exception.Message }
        try { Restore-GdpiDosyaDurumu $eski } catch { $hatalar += $_.Exception.Message }
        if (-not $hatalar.Count) {
            try { & $GeriBitir | Out-Null } catch { $hatalar += $_.Exception.Message }
        }
        if ($hatalar.Count) {
            $sakla = $true
            Write-Host "Geri alma hatasi: $($hatalar -join ' / '). Yedek: $yedek" -ForegroundColor Red
            return 6
        }
        Write-Host 'Onceki durum geri yuklendi.' -ForegroundColor Yellow
        return 5
    } finally {
        if (-not $sakla) {
            try { Remove-GdpiIslemDizini $yedek 'AdaptiveDPI-yedek-' }
            catch { Write-Warning "Yedek temizlenemedi: $yedek" }
        }
    }
}

# Yalnizca acik kullanici onayindan sonra, isaretli varsayilan klasoru kaldir.
function Remove-GdpiKurulumKlasoru([string]$Hedef) {
    $kok = (Resolve-Path -LiteralPath $Hedef -ErrorAction Stop).Path
    $beklenen = Join-Path $env:SystemDrive 'AdaptiveDPI'
    $isaret = Join-Path $kok $Global:GdpiKurulumIsaretDosyasi
    if ($kok -ine $beklenen -or -not (Test-Path -LiteralPath $isaret -PathType Leaf) -or
        [IO.File]::ReadAllText($isaret) -notmatch '^AdaptiveDPI ' -or
        (Get-GdpiHizmet).Var -or (Get-GdpiBekciGorevDurumu) -ne 'Yok') { throw 'Kurulum klasoru kaldirma icin dogrulanamadi.' }
    $dizin = Get-Item -LiteralPath $kok -Force
    if (($dizin.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        @(Get-ChildItem -LiteralPath $kok -Recurse -Force -Attributes ReparsePoint -ErrorAction Stop).Count) {
        throw 'Baglanti iceren klasor elle incelenmeli.'
    }
    Set-Location -LiteralPath (Split-Path $kok -Parent)
    Remove-Item -LiteralPath $kok -Recurse -Force -ErrorAction Stop
}
