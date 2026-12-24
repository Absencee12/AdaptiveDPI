# AdaptiveDPI - bekci (kendi kendine bakim)
#
# Zamanlanmis gorev olarak SYSTEM hesabiyla calisir: Windows acilisinda, her ag baglantisinda ve
# 5 dakikada bir. Kendisi ayar SECMEZ; gerektiginde oto_baslat.ps1'i (kayitli profil -> olcum)
# cagirir. Yaptiklari:
#   - Giris sayfali aglar: GoodbyeDPI acikken internet yoksa (oturum acilmamis olabilir) hizmeti
#     durdurur; internet gelince yeniden ayarlayip baslatir.
#   - Ag degisimi: hizmet baska bir ag icin ayarliysa bu ag icin yeniden ayarlar.
#   - Saglik kontrolu: saatte bir, acilmis olmasi gereken birkac adresi dener; iki kez ust uste
#     sorun gorurse (en fazla 6 saatte bir) yeniden ayarlar.
#   - Ayarlama basarisiz olursa ayni agda giderek seyrek (15 dk ... 4 saat) yeniden dener.
# Kullanici menuden "Durdur" dediyse hicbir sey yapmaz. Gunluk: bekci.log
#
#   -DryRun  Hicbir seyi degistirmez: karari ve (varsa) saglik kontrolu sonucunu yazar. Yonetici gerekmez.

param([switch]$DryRun)

. (Join-Path $PSScriptRoot 'ortak.ps1')

$logDosya = Join-Path (Get-GdpiRoot) 'bekci.log'
if (-not $DryRun) { Limit-GdpiGunluk $logDosya }
function Write-Bekci([string]$s) {
    $line = "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $s"
    Write-Host $line
    if (-not $DryRun) { Add-Content -LiteralPath $logDosya -Value $line -Encoding UTF8 -ErrorAction Stop }
}
# Gizli SYSTEM gorevinde hatalar gorunmez: gunluge yaz.
trap { Write-Bekci "BEKLENMEYEN HATA: $($_.Exception.Message) (satir $($_.InvocationInfo.ScriptLineNumber))"; exit 1 }

$durum = Read-GdpiBekciDurum
$simdi = Get-Date
function Get-Dakika($t) { if (-not $t) { return -1 }; try { return [int][Math]::Floor(($simdi - [datetime]$t).TotalMinutes) } catch { return -1 } }

# Ag olaylari ardarda birkac kez tetiklenir; 1 dakikadan sik calisma.
if (-not $DryRun -and (Get-Dakika $durum.SonCalisma) -ge 0 -and (Get-Dakika $durum.SonCalisma) -lt 1) { exit 0 }
# Menu ya da baska bir bekci oto_baslat calistiriyorsa karisma.
if (Test-GdpiKilitMesgul) { Write-Bekci 'Bir ayarlama zaten calisiyor; bu tur atlandi.'; exit 0 }

$h = Get-GdpiHizmet
if (-not $DryRun -and (-not $h.Bizim -or (Test-GdpiKullaniciDurdurdu))) { exit 0 }
$ag = Get-GdpiAgKimligi
$kayit = Read-GdpiHizmetKaydi

$girdi = [ordered]@{
    HizmetBizim          = $h.Bizim
    HizmetCalisiyor      = ($h.Durum -eq 'Running')
    KullaniciDurdurdu    = (Test-GdpiKullaniciDurdurdu)
    AgVar                = [bool]$ag
    InternetVar          = $false
    AgFarkli             = $false
    SonAyarlamaDk        = (Get-Dakika $durum.SonAyarlama)
    SaglikZamani         = ((Get-Dakika $durum.SonSaglik) -lt 0 -or (Get-Dakika $durum.SonSaglik) -ge 60)
    PortalIcinDurduruldu = [bool]$durum.PortalIcinDurduruldu
    ArdisikBasarisiz     = [int]$durum.ArdisikBasarisiz
    BasarisizAyniAg      = ([bool]$ag -and [bool]$ag.Mac -and "$($durum.BasarisizMac)" -eq "$($ag.Mac)")
}
$girdi.AgFarkli = (-not $kayit -or ($ag -and $ag.Mac -and "$($kayit.AgGecidiMac)" -ne "$($ag.Mac)"))
$tercih = Get-GdpiKapsamTercihi
if (-not (Test-GdpiKapsamUygun $tercih ($h.Yol -match '--blacklist'))) { $girdi.AgFarkli = $true }

# Internet testi yalnizca karar icin gerekiyorsa yapilir; bilinen seyrek DNS gecikmesi yuzunden
# "yok" demeden once 10 sn arayla ikinci kez denenir.
$karar = Get-GdpiBekciKarari ([pscustomobject]$girdi)
$internetTestEdildi = $false
if ($h.Bizim -and -not $girdi.KullaniciDurdurdu -and $girdi.AgVar) {
    $internetTestEdildi = $true
    $girdi.InternetVar = Test-GdpiInternet
    if (-not $girdi.InternetVar) { Start-Sleep -Seconds 10; $girdi.InternetVar = Test-GdpiInternet }
    $girdi.KullaniciDurdurdu = Test-GdpiKullaniciDurdurdu
    $karar = Get-GdpiBekciKarari ([pscustomobject]$girdi)
}

$agMetni = 'yok'
if ($ag) { $agMetni = "profil $($ag.Anahtar)" }
$ozet = "hizmet=$($h.Durum) ag=[$agMetni] internet=$($girdi.InternetVar) agFarkli=$($girdi.AgFarkli) -> $($karar.Eylem) ($($karar.Neden))"
# Her 5 dakikada bir "her sey yolunda" yazmak gunlugu sisirir; yalnizca bir sey yapilacaksa ya da DryRun'da yaz.
if ($DryRun -or $karar.Eylem -ne 'Hicbir' -or $durum.PortalIcinDurduruldu -or ($internetTestEdildi -and ($girdi.AgFarkli -or -not $girdi.InternetVar))) { Write-Bekci $ozet }

# Saglik kontrolu: acik olmasi gereken birkac adresi, GoodbyeDPI acikken Windows uzerinden cozerek
# (uygulamalarin gercekte kullandigi yol) dener. Donus: kapali adlar (bos dizi = sorun yok), $null = olculemedi.
function Test-Saglik {
    $profil = $null
    if ($ag) { $profil = Read-GdpiProfil $ag.Anahtar; if (-not $profil) { $profil = Find-GdpiProfilByMac $ag.Mac } }
    $adlar = @()
    if ($profil -and $profil.Acilan) { $adlar = @($profil.Acilan | Select-Object -First 4) }
    if ($adlar.Count -eq 0) { return $null }
    $adIpler = @{}
    foreach ($n in $adlar) {
        try { $adIpler[$n] = @(Resolve-DnsName $n -Type A -DnsOnly -ErrorAction Stop | Where-Object { $_.Type -eq 'A' } | Select-Object -First 1 | ForEach-Object { $_.IPAddress }) } catch { $adIpler[$n] = @() }
    }
    $sonuc = Invoke-GdpiAdresTesti $adIpler 1
    return ,@($adlar | Where-Object { -not $sonuc.ContainsKey($_) -or $sonuc[$_] -ne 'ACIK' })
}

if ($DryRun) {
    if ($karar.Eylem -eq 'SaglikKontrol' -or ($h.Durum -eq 'Running')) {
        $k = Test-Saglik
        if ($null -eq $k) { Write-Bekci 'Saglik kontrolu (deneme): bu ag icin profil/adres yok.' }
        elseif ($k.Count) { Write-Bekci "Saglik kontrolu (deneme): KAPALI: $($k -join ', ')" }
        else { Write-Bekci 'Saglik kontrolu (deneme): tum adresler acik.' }
    }
    exit 0
}

# Ag yokken (or. acilista ag gelmeden) calisma zamani yazilmaz: hemen ardindan gelen ag olayi atlanmasin.
if ($ag) { $durum.SonCalisma = $simdi.ToString('o') }

function Invoke-Ayarla([string]$Neden) {
    if ((Test-GdpiKullaniciDurdurdu) -or (Test-GdpiBekleme $girdi)) { return }
    Write-Bekci "Ayarlama basliyor ($Neden). Ayrinti: oto_baslat.log"
    $durum.SonAyarlama = (Get-Date).ToString('o')
    Save-GdpiBekciDurum $durum
    # Ayni PowerShell is parcaciginda ayni mutex yeniden alinabilir. Alt islem kilit beklemez.
    & (Join-Path $PSScriptRoot 'oto_baslat.ps1') -Bekci -Hizmet | Out-Null
    $kod = $LASTEXITCODE
    $son = Get-GdpiHizmet
    $k2 = Read-GdpiHizmetKaydi
    $basarili = ($son.Durum -eq 'Running' -and $kod -eq 0 -and (-not $ag -or -not $ag.Mac -or ($k2 -and "$($k2.AgGecidiMac)" -eq "$($ag.Mac)")))
    if ($basarili) {
        $durum.PortalIcinDurduruldu = $false; $durum.SaglikHata = 0; $durum.ArdisikBasarisiz = 0; $durum.BasarisizMac = $null
        Write-Bekci "Ayarlama bitti: hizmet $($son.Durum)."
    } else {
        $durum.ArdisikBasarisiz = [int]$durum.ArdisikBasarisiz + 1
        if ($ag) { $durum.BasarisizMac = $ag.Mac }
        Write-Bekci "Ayarlama BASARISIZ (cikis kodu $kod, hizmet $($son.Durum)); $(Get-GdpiGeriCekilmeDk $durum.ArdisikBasarisiz) dakika sonra yeniden denenecek."
    }
}

# Saglik olcumu sirasinda kullanici durdurabilsin. Yazma ve hizmet islemleri ayni kilit altinda.
$kapali = $null
if ($karar.Eylem -eq 'SaglikKontrol') { $kapali = Test-Saglik }
$kilit = Enter-GdpiKilit
if (-not $kilit) { exit 0 }
try {
    $sonHizmet = Get-GdpiHizmet
    if ((Test-GdpiKullaniciDurdurdu) -or -not $sonHizmet.Bizim -or $sonHizmet.Durum -ne $h.Durum -or
        $h.Yol -ne $sonHizmet.Yol -or (Get-GdpiKapsamTercihi) -ne $tercih) { exit 0 }
    $sonDurum = Read-GdpiBekciDurum
    if ($sonDurum.SonCalisma -ne $durum.SonCalisma -and $sonDurum.SonCalisma -and [datetime]$sonDurum.SonCalisma -ge $simdi) { exit 0 }
    switch ($karar.Eylem) {
        'PortalIcinDurdur' {
            Write-Bekci 'AdaptiveDPI durduruluyor: giris sayfasinda oturum acilabilsin diye. Internet gelince yeniden baslatilacak.'
            Stop-GdpiHizmet
            ipconfig /flushdns | Out-Null
            $durum.PortalIcinDurduruldu = $true
        }
        'Baslat' {
            try {
                Start-GdpiHizmet
                $durum.ArdisikBasarisiz = 0; $durum.BasarisizMac = $null
                ipconfig /flushdns | Out-Null
                Write-Bekci 'Hizmet baslatildi (ayni ag, kayitli ayar). Saglik kontrolu birazdan dogrulayacak.'
                $durum.SonSaglik = $null
            } catch { Write-Bekci "Hizmet baslatilamadi: $($_.Exception.Message)"; Invoke-Ayarla 'hizmet baslatilamadi' }
        }
        'Ayarla' { Invoke-Ayarla $karar.Neden }
        'SaglikKontrol' {
            $durum.SonSaglik = $simdi.ToString('o')
            if ($null -ne $kapali -and $kapali.Count) {
                $durum.SaglikHata = [int]$durum.SaglikHata + 1
                Write-Bekci "Saglik kontrolu: acik olmasi gereken adreslerden $($kapali.Count) tanesi kapali ($($kapali -join ', ')); ust uste $($durum.SaglikHata). kez."
                if ($durum.SaglikHata -ge 2 -and ((Get-Dakika $durum.SonSaglikAyari) -lt 0 -or (Get-Dakika $durum.SonSaglikAyari) -ge 360)) {
                    $durum.SonSaglikAyari = $simdi.ToString('o')
                    Invoke-Ayarla 'saglik kontrolu iki kez basarisiz'
                }
            } elseif ($null -ne $kapali) { $durum.SaglikHata = 0 }
        }
    }
    Save-GdpiBekciDurum $durum
} finally { $kilit.ReleaseMutex(); $kilit.Dispose() }
exit 0
