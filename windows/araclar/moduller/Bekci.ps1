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

# Kullanici menuden "Durdur" dediyse bekci GoodbyeDPI'i yeniden baslatmaz (Baslat secilene kadar).
function Get-GdpiDurdurmaIsaretiYolu { return (Join-Path $Global:GdpiVeriDizini 'kullanici_durdurdu') }
function Test-GdpiKullaniciDurdurdu { return (Test-Path (Get-GdpiDurdurmaIsaretiYolu)) }
function Set-GdpiKullaniciDurdurdu([bool]$Deger) {
    $y = Get-GdpiDurdurmaIsaretiYolu
    if ($Deger) {
        New-Item -ItemType Directory -Force -Path $Global:GdpiVeriDizini -ErrorAction Stop | Out-Null
        Set-Content -LiteralPath $y -Value (Get-Date -Format 'yyyy-MM-dd HH:mm') -Encoding ASCII -ErrorAction Stop
    } elseif (Test-Path -LiteralPath $y) { Remove-Item -LiteralPath $y -Force -ErrorAction Stop }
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
    Write-GdpiJson (Get-GdpiBekciDurumYolu) ([pscustomobject]$Durum)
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
function Test-GdpiBekleme($G) {
    if (-not $G.BasarisizAyniAg -or [int]$G.ArdisikBasarisiz -le 0) { return $false }
    return ($G.SonAyarlamaDk -ge 0 -and $G.SonAyarlamaDk -lt (Get-GdpiGeriCekilmeDk $G.ArdisikBasarisiz))
}

function Get-GdpiBekciKarari($G) {
    $karar = Get-GdpiBekciKarariHam $G
    if ($karar.Eylem -in 'Ayarla','Baslat' -and (Test-GdpiBekleme $G)) {
        $bekle = Get-GdpiGeriCekilmeDk ([int]$G.ArdisikBasarisiz)
        return [pscustomobject]@{ Eylem = 'Hicbir'; Neden = "son $($G.ArdisikBasarisiz) ayarlama basarisiz; $bekle dakika beklenecek ($($karar.Neden))" }
    }
    return $karar
}

function Get-GdpiBekciGorevDurumu {
    try {
        $g = Get-ScheduledTask -TaskName $Global:GdpiBekciGorevAdi -TaskPath '\' -ErrorAction Stop
        if (-not $g) { if (Test-GdpiAdmin) { return 'Yok' }; return 'Bilinmiyor' }
        if ("$($g.State)" -eq 'Disabled') { return 'DevreDisi' }
        if ("$($g.State)" -in 'Ready','Running','Queued') { return 'Etkin' }
        return 'Bilinmiyor'
    } catch {
        if ($_.CategoryInfo.Category -eq 'ObjectNotFound' -and (Test-GdpiAdmin)) { return 'Yok' }
        return 'Bilinmiyor'
    }
}

function Test-GdpiBekciKurulu { return ((Get-GdpiBekciGorevDurumu) -eq 'Etkin') }

function Test-GdpiPortalBekliyor($Durum) {
    if ($null -eq $Durum) { return $false }
    return [bool]$Durum.PortalIcinDurduruldu
}

# Zamanlanmis gorev XML'i: SYSTEM (S-1-5-18) olarak; acilista, her ag baglantisinda
# (NetworkProfile olay 10000) ve 5 dakikada bir. Pilde de calisir; ayni anda tek kopya.
function New-GdpiBekciGorevXml([string]$BetikYolu) {
    $bas = (Get-Date).AddMinutes(1).ToString('yyyy-MM-ddTHH:mm:ss')
    $arg = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$BetikYolu`""
    $arg = [Security.SecurityElement]::Escape($arg)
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
    $durum = Get-GdpiBekciGorevDurumu
    if ($durum -eq 'DevreDisi') { Write-Warning 'Bekci kullanici tarafindan devre disi birakilmis, degistirilmedi.'; return }
    if ($durum -eq 'Bilinmiyor') { throw 'Bekci gorevi okunamadi.' }
    if ($durum -eq 'Etkin') {
        $g = Get-ScheduledTask -TaskName $Global:GdpiBekciGorevAdi -TaskPath '\' -ErrorAction Stop
        if (@($g.Actions | Where-Object { $_.Arguments -like "*$BetikYolu*" }).Count -eq 0) { throw 'Var olan bekci farkli bir konuma ait.' }
        return
    }
    Register-ScheduledTask -TaskName $Global:GdpiBekciGorevAdi -Xml (New-GdpiBekciGorevXml $BetikYolu) -ErrorAction Stop | Out-Null
    if (-not (Test-GdpiBekciKurulu)) { throw 'Bekci kaydi dogrulanamadi.' }
}

function Remove-GdpiBekci {
    $durum = Get-GdpiBekciGorevDurumu
    if ($durum -eq 'Yok') { return }
    if ($durum -eq 'Bilinmiyor') { throw 'Bekci durumu dogrulanamadi.' }
    Unregister-ScheduledTask -TaskName $Global:GdpiBekciGorevAdi -TaskPath '\' -Confirm:$false -ErrorAction Stop
    if ((Get-GdpiBekciGorevDurumu) -ne 'Yok') { throw 'Bekci kaldirilamadi.' }
}
