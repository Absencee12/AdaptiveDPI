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
# Kullanici menuden "Durdur" dediyse hicbir sey yapmaz. Gunluk: bekci.log
#
#   -DryRun  Yalnizca karari gunluge/ekrana yazar, hicbir seyi degistirmez (yonetici gerekmez).

param([switch]$DryRun)

. (Join-Path $PSScriptRoot 'ortak.ps1')

$logDosya = Join-Path (Get-GdpiRoot) 'bekci.log'
Limit-GdpiGunluk $logDosya
function Write-Bekci([string]$s) {
    $line = "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $s"
    Write-Host $line
    try { Add-Content -Path $logDosya -Value $line -Encoding UTF8 } catch { }
}

$durum = Read-GdpiBekciDurum
$simdi = Get-Date
function Get-Dakika($t) { if (-not $t) { return -1 }; try { return [int](($simdi - [datetime]$t).TotalMinutes) } catch { return -1 } }

# Ag olaylari ardarda birkac kez tetiklenir; 1 dakikadan sik calisma.
if (-not $DryRun -and (Get-Dakika $durum.SonCalisma) -ge 0 -and (Get-Dakika $durum.SonCalisma) -lt 1) { exit 0 }
# Menu ya da baska bir bekci oto_baslat calistiriyorsa karisma.
if (Test-GdpiKilitMesgul) { Write-Bekci 'Bir ayarlama zaten calisiyor; bu tur atlandi.'; exit 0 }

$h = Get-GdpiHizmet
$ag = Get-GdpiAgKimligi
$kayit = Read-GdpiHizmetKaydi

$girdi = [ordered]@{
    HizmetBizim       = $h.Bizim
    HizmetCalisiyor   = ($h.Durum -eq 'Running')
    KullaniciDurdurdu = (Test-GdpiKullaniciDurdurdu)
    AgVar             = [bool]$ag
    InternetVar       = $false
    AgFarkli          = $false
    SonAyarlamaDk     = (Get-Dakika $durum.SonAyarlama)
    SaglikZamani      = ((Get-Dakika $durum.SonSaglik) -lt 0 -or (Get-Dakika $durum.SonSaglik) -ge 60)
    PortalIcinDurduruldu = [bool]$durum.PortalIcinDurduruldu
}
if ($ag -and $kayit) { $girdi.AgFarkli = ([bool]$ag.Mac -and "$($kayit.AgGecidiMac)" -ne "$($ag.Mac)") }

# Internet testi pahali (ve bilinen seyrek DNS gecikmesi yuzunden yanilabilir): yalnizca karar icin
# gerekiyorsa yapilir; "yok" demeden once 10 sn arayla ikinci kez denenir.
$karar = Get-GdpiBekciKarari ([pscustomobject]$girdi)
if ($h.Bizim -and -not $girdi.KullaniciDurdurdu -and $girdi.AgVar) {
    $girdi.InternetVar = Test-GdpiInternet
    if (-not $girdi.InternetVar) { Start-Sleep -Seconds 10; $girdi.InternetVar = Test-GdpiInternet }
    $karar = Get-GdpiBekciKarari ([pscustomobject]$girdi)
}

$agMetni = 'yok'
if ($ag) { $agMetni = "$($ag.Etiket) / $($ag.Mac) / anahtar $($ag.Anahtar)" }
$ozet = "hizmet=$($h.Durum) ag=[$agMetni] internet=$($girdi.InternetVar) agFarkli=$($girdi.AgFarkli) -> $($karar.Eylem) ($($karar.Neden))"
# Her 5 dakikada bir "her sey yolunda" yazmak gunlugu sisirir; yalnizca bir sey yapildiginda ya da DryRun'da yaz.
if ($DryRun -or $karar.Eylem -ne 'Hicbir' -or $durum.PortalIcinDurduruldu) { Write-Bekci $ozet }
if ($DryRun) { exit 0 }

$durum.SonCalisma = $simdi.ToString('o')

function Invoke-Ayarla([string]$Neden) {
    Write-Bekci "Ayarlama basliyor ($Neden). Ayrinti: oto_baslat.log"
    $durum.SonAyarlama = (Get-Date).ToString('o')
    Save-GdpiBekciDurum $durum
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'oto_baslat.ps1') -Bekci | Out-Null
    $kod = $LASTEXITCODE
    $son = Get-GdpiHizmet
    Write-Bekci "Ayarlama bitti: cikis kodu $kod, hizmet $($son.Durum)."
    if ($son.Durum -eq 'Running') { $durum.PortalIcinDurduruldu = $false; $durum.SaglikHata = 0 }
}

switch ($karar.Eylem) {
    'PortalIcinDurdur' {
        Write-Bekci 'GoodbyeDPI durduruluyor: giris sayfasinda oturum acilabilsin diye. Internet gelince yeniden baslatilacak.'
        Stop-GdpiHizmet
        ipconfig /flushdns | Out-Null
        $durum.PortalIcinDurduruldu = $true
    }
    'Baslat' {
        try {
            Start-Service $Global:GdpiHizmetAdi -ErrorAction Stop
            ipconfig /flushdns | Out-Null
            Write-Bekci 'Hizmet baslatildi (ayni ag, kayitli ayar). Saglik kontrolu birazdan dogrulayacak.'
            $durum.SonSaglik = $null
        } catch { Write-Bekci "Hizmet baslatilamadi: $($_.Exception.Message)"; Invoke-Ayarla 'hizmet baslatilamadi' }
    }
    'Ayarla' { Invoke-Ayarla $karar.Neden }
    'SaglikKontrol' {
        $durum.SonSaglik = $simdi.ToString('o')
        $profil = $null
        if ($ag) { $profil = Read-GdpiProfil $ag.Anahtar; if (-not $profil) { $profil = Find-GdpiProfilByMac $ag.Mac } }
        $adlar = @()
        if ($profil -and $profil.Acilan) { $adlar = @($profil.Acilan | Select-Object -First 4) }
        if ($adlar.Count) {
            # GoodbyeDPI acikken Windows uzerinden cozulen IP'ler (uygulamalarin gercekte kullandigi yol)
            $adIpler = @{}
            foreach ($n in $adlar) {
                try { $adIpler[$n] = @(Resolve-DnsName $n -Type A -DnsOnly -ErrorAction Stop | Where-Object { $_.Type -eq 'A' } | Select-Object -First 1 | ForEach-Object { $_.IPAddress }) } catch { }
            }
            $sonuc = Invoke-GdpiAdresTesti $adIpler 1
            $kapali = @($adlar | Where-Object { -not $sonuc.ContainsKey($_) -or $sonuc[$_] -ne 'ACIK' })
            if ($kapali.Count) {
                $durum.SaglikHata = [int]$durum.SaglikHata + 1
                Write-Bekci "Saglik kontrolu: acik olmasi gereken $($kapali.Count)/$($adlar.Count) adres kapali ($($kapali -join ', ')); ust uste $($durum.SaglikHata). kez."
                if ($durum.SaglikHata -ge 2 -and ((Get-Dakika $durum.SonSaglikAyari) -lt 0 -or (Get-Dakika $durum.SonSaglikAyari) -ge 360)) {
                    $durum.SonSaglikAyari = $simdi.ToString('o')
                    Invoke-Ayarla 'saglik kontrolu iki kez basarisiz'
                }
            } else { $durum.SaglikHata = 0 }
        }
    }
}
Save-GdpiBekciDurum $durum
exit 0
