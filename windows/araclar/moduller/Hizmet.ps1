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
    $exe = Get-GdpiExe
    foreach ($p in Get-CimInstance Win32_Process -Filter "Name='goodbyedpi.exe'" -ErrorAction Stop) {
        if ($p.ExecutablePath -ine $exe -or -not $p.CommandLine) { throw 'Diger GoodbyeDPI kopyasi korunuyor.' }
        $p.CommandLine
    }
}

# Pencereleri kapatmadan once hepsinin bu kopyaya ait oldugunu dogrula.
function Stop-GdpiPencereIslemleri {
    $exe = Get-GdpiExe
    $islemler = @(Get-GdpiRunning)
    foreach ($p in $islemler) {
        if (-not $p.Path -or $p.Path -ine $exe) { throw 'Baska klasordeki GoodbyeDPI korunuyor.' }
    }
    foreach ($p in $islemler) {
        try { Stop-Process -InputObject $p -Force -ErrorAction Stop }
        catch { if (Get-Process -Id $p.Id -ErrorAction SilentlyContinue) { throw } }
    }
    for ($i = 0; $i -lt 20 -and @(Get-GdpiRunning).Count -gt 0; $i++) { Start-Sleep -Milliseconds 250 }
    if (@(Get-GdpiRunning).Count) { throw 'AdaptiveDPI durdurulamadi.' }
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
    if ($file -ine (Get-GdpiExe)) { throw 'Onceki komut bu kopyaya ait degil.' }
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
    $s = Get-CimInstance Win32_Service -Filter "Name='$($Global:GdpiHizmetAdi)'" -ErrorAction Stop
    if ($null -eq $s) { return [pscustomobject]@{ Var = $false; Bizim = $false; Durum = 'yok'; Yol = $null; Baslangic = $null; Aciklama = $null } }
    return [pscustomobject]@{
        Var = $true; Bizim = (Test-GdpiHizmetBizim $s.Description); Durum = "$($s.State)"
        Yol = $s.PathName; Baslangic = "$($s.StartMode)"; Aciklama = $s.Description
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
        Stop-Service $Global:GdpiHizmetAdi -Force -ErrorAction Stop
        if (-not (Wait-GdpiHizmetDurum $Global:GdpiHizmetAdi 'Stopped')) { throw 'Hizmet durdurulamadi.' }
    }
}

# Hizmeti siler. Windows bir hizmeti ancak acik tutamac kalmayinca tamamen siler (or. Hizmetler penceresi acikken).
function Remove-GdpiHizmet {
    Stop-GdpiHizmet
    if (Get-Service $Global:GdpiHizmetAdi -ErrorAction SilentlyContinue) {
        & sc.exe delete $Global:GdpiHizmetAdi | Out-Null
        if ($LASTEXITCODE -notin 0,1060,1072) { throw "Hizmet silinemedi (kod $LASTEXITCODE)." }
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
function Test-GdpiSurucuBizim([string]$Yol, [string]$Kok) {
    if (-not $Kok -or -not $Yol) { return $false }
    $surucu = (ConvertFrom-GdpiSurucuYolu ($Yol.Trim().Trim('"')))
    foreach ($d in 'x86\WinDivert32.sys','x86\WinDivert64.sys','x86_64\WinDivert64.sys') {
        if ($surucu -ieq (Join-Path $Kok $d)) { return $true }
    }
    return $false
}

function Remove-GdpiWinDivert([string]$Kok) {
    foreach ($ad in 'WinDivert', 'WinDivert14') {
        $s = Get-CimInstance Win32_SystemDriver -Filter "Name='$ad'" -ErrorAction Stop
        if (-not $s) { continue }
        if (-not (Test-GdpiSurucuBizim $s.PathName $Kok)) {
            "Baska klasore ait surucu korundu: $ad"
            continue
        }
        if ($s.State -ne 'Stopped') {
            & sc.exe stop $ad | Out-Null
            if ($LASTEXITCODE -notin 0,1062) { throw "$ad durdurulamadi (kod $LASTEXITCODE)." }
        }
        & sc.exe delete $ad | Out-Null
        if ($LASTEXITCODE -notin 0,1060,1072) { throw "$ad silinemedi (kod $LASTEXITCODE)." }
        for ($i = 0; $i -lt 20; $i++) {
            if (-not (Get-CimInstance Win32_SystemDriver -Filter "Name='$ad'" -ErrorAction Stop)) { break }
            Start-Sleep -Milliseconds 250
        }
        if ($i -eq 20) { throw "$ad surucu kaydi hala mevcut." }
        "$ad surucu kaydi kaldirildi."
    }
}

function Get-GdpiHizmetBaslangicTuru {
    # Devre disi bir gorevi Automatic ile dolasma.
    if ((Get-GdpiBekciGorevDurumu) -eq 'Yok' -and -not (Test-GdpiKullaniciDurdurdu)) { return 'Automatic' }
    return 'Manual'
}

# Var olan kaydi silmeden guncelle. Hizmetin hesabi, izinleri ve kurtarma ilkesi korunur.
function Set-GdpiHizmetYapisi([string]$Komut, [string]$Aciklama, [string]$Baslangic) {
    if ($Baslangic -eq 'Auto') { $Baslangic = 'Automatic' }
    $ad = $Global:GdpiHizmetAdi
    $s = Get-CimInstance Win32_Service -Filter "Name='$ad'" -ErrorAction Stop
    if ($s) {
        if (-not (Test-GdpiHizmetBizim $s.Description)) { throw 'Baska bir hizmetin ayari degistirilmedi.' }
        if ($s.State -ne 'Stopped') { throw 'Hizmet durmadan yapilandirma degistirilemez.' }
        if ($s.PathName -ne $Komut) {
            $r = Invoke-CimMethod -InputObject $s -MethodName Change -Arguments @{ PathName = $Komut } -ErrorAction Stop
            if ($r.ReturnValue -ne 0) { throw "Hizmet yolu yazilamadi (kod $($r.ReturnValue))." }
        }
        Set-Service -Name $ad -DisplayName 'AdaptiveDPI' -Description $Aciklama -StartupType $Baslangic -ErrorAction Stop
    } else {
        New-Service -Name $ad -BinaryPathName $Komut -DisplayName 'AdaptiveDPI' -Description $Aciklama -StartupType $Baslangic -ErrorAction Stop | Out-Null
        & sc.exe failure $ad reset= 86400 actions= restart/5000/restart/5000/restart/30000 | Out-Null
        if ($LASTEXITCODE) { throw "Hizmet kurtarma ayari yazilamadi (kod $LASTEXITCODE)." }
    }
    $h = Get-GdpiHizmet
    if ($Baslangic -eq 'Automatic') { $Baslangic = 'Auto' }
    if (-not $h.Bizim -or $h.Yol -ne $Komut -or $h.Baslangic -ne $Baslangic -or $h.Aciklama -ne $Aciklama) {
        throw 'Hizmet yapilandirmasi dogrulanamadi.'
    }
}

function Start-GdpiHizmet {
    if (Test-GdpiKullaniciDurdurdu) { throw 'Kullanici hizmeti durdurdu.' }
    Start-Service $Global:GdpiHizmetAdi -ErrorAction Stop
    if (-not (Wait-GdpiHizmetDurum $Global:GdpiHizmetAdi 'Running')) { throw 'Hizmet calisir duruma gecmedi.' }
}

function Restore-GdpiHizmet($Once, [switch]$Baslatma) {
    $h = Get-GdpiHizmet
    if ($h.Var -and -not $h.Bizim) { throw 'Baska hizmet korunuyor.' }
    if (-not $Once.Var) {
        if ($h.Bizim) { Remove-GdpiHizmet }
        return
    }
    if (-not $Once.Bizim) { throw 'Hizmet AdaptiveDPI kaydi degil.' }
    if ($h.Yol -ne $Once.Yol -or $h.Baslangic -ne $Once.Baslangic -or $h.Aciklama -ne $Once.Aciklama) {
        Stop-GdpiHizmet
        Set-GdpiHizmetYapisi $Once.Yol $Once.Aciklama $Once.Baslangic
    }
    if (-not $Baslatma -and $Once.Durum -eq 'Running' -and -not (Test-GdpiKullaniciDurdurdu)) {
        if ((Get-GdpiHizmet).Durum -ne 'Running') { Start-GdpiHizmet }
    } else { Stop-GdpiHizmet }
}

function Install-GdpiHizmet([string]$Exe, [string[]]$Argumanlar, [string]$Aciklama) {
    $komut = ConvertTo-GdpiKomutSatiri $Exe $Argumanlar
    Set-GdpiHizmetYapisi $komut "$($Global:GdpiHizmetIsareti): $Aciklama" (Get-GdpiHizmetBaslangicTuru)
    Start-GdpiHizmet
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
        $s.Add('Kaspersky kurulu: AdaptiveDPI ile birlikte calismadigi bilinir (ag trafigini kendisi de isler).')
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
    if ($h.Var -and -not $h.Bizim) { throw 'Baska bir hizmet durdurulmadi.' }
    if ($h.Bizim -and $h.Durum -ne 'Stopped') { Stop-GdpiHizmet }
    Stop-GdpiPencereIslemleri
    ipconfig /flushdns | Out-Null
    return (@(Get-GdpiRunning).Count -eq 0)
}

function Stop-GdpiKullanici {
    $kilit = Enter-GdpiKilit
    if (-not $kilit) { throw 'Bir ayarlama suruyor.' }
    try {
        Set-GdpiKullaniciDurdurdu $true
        if (-not (Stop-GdpiHepsi)) { throw 'AdaptiveDPI durdurulamadi.' }
        $h = Get-GdpiHizmet
        if ($h.Bizim -and $h.Baslangic -eq 'Auto') {
            Set-Service -Name $Global:GdpiHizmetAdi -StartupType Manual -ErrorAction Stop
        }
        return $true
    } finally { $kilit.ReleaseMutex(); $kilit.Dispose() }
}

function Uninstall-GdpiKurulum([switch]$DigerHizmet) {
    $kilit = Enter-GdpiKilit
    if (-not $kilit) { throw 'Bir ayarlama suruyor.' }
    try {
        $h = Get-GdpiHizmet
        if ($h.Var -and -not $h.Bizim) {
            if (-not $DigerHizmet) { throw 'Baska hizmet var, kaldirma iptal edildi.' }
            Remove-GdpiHizmet
            return ,@('Onaylanan eski hizmet kaldirildi.')
        }
        $kok = Get-GdpiKuruluKok
        Remove-GdpiBekci
        if (-not (Stop-GdpiHepsi)) { throw 'AdaptiveDPI kapanmadi. Kaldirma durduruldu.' }
        $sonuc = @(Remove-GdpiWinDivert $kok)
        Remove-GdpiHizmet
        if ((Get-GdpiHizmet).Var) { throw 'Hizmet kaydi hala mevcut.' }
        $yollar = @((Get-GdpiBekciDurumYolu), (Get-GdpiDurdurmaIsaretiYolu), (Get-GdpiHizmetKaydiYolu)) + $Global:GdpiKisayollar
        foreach ($y in $yollar) { if (Test-Path -LiteralPath $y) { Remove-Item -LiteralPath $y -Force -ErrorAction Stop } }
        $sonuc += 'Hizmet, bekci ve kisayollar kaldirildi.'
        return ,$sonuc
    } finally { $kilit.ReleaseMutex(); $kilit.Dispose() }
}
