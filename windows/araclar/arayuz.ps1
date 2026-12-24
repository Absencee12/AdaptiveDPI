# AdaptiveDPI - uygulama penceresi (konsol yerine)
#
# Kısayoldan ya da AdaptiveDPI.cmd'den açılır; yönetici iznini kendisi ister. Bütün işler mevcut
# betiklere (oto_baslat, kur, guncelle, site_kontrol, tani) bırakılır: pencere onları gizli çalıştırır,
# çıktılarını okuyup anlaşılır cümlelere çevirir. Eski yazı tabanlı menü: Gelişmiş > Eski menü.
#
# Not: Türkçe karakter içerdiği için UTF-8 (BOM'lu) kaydedilmelidir (menu.ps1 gibi).
#
#   -YalnizFonksiyonlar  Pencereyi açmaz; yalnızca saf fonksiyonları yükler (testler için)

param([switch]$YalnizFonksiyonlar)

. (Join-Path $PSScriptRoot 'ortak.ps1')

# --- Saf fonksiyonlar (testli) ------------------------------------------------

# oto_baslat aşamasının kullanıcıya gösterilen cümlesi
function Get-ArayuzAsamaMetni($A, [int]$DenemeNo = 0) {
    if (-not $A) { return $null }
    switch ($A.Asama) {
        'internet' { return 'İnternet bağlantısı kontrol ediliyor…' }
        'ag' { return "Ağ tanındı: $($A.Ayrinti)" }
        'profil' { return 'Bu ağ için kayıtlı ayar deneniyor…' }
        'dns' { return 'Çalışan bir DNS sunucusu aranıyor…' }
        'olcum' { return 'Hangi sitelerin engelli olduğu ölçülüyor…' }
        'deneme' { if ($DenemeNo -gt 0) { return "Bir ayar deneniyor ($DenemeNo. deneme)…" } return 'Bir ayar deneniyor…' }
        'hizmet' { return 'Ayar kaydediliyor ve son kontrol yapılıyor…' }
        'tamam' { return 'Tamamlandı.' }
        'portal' { return 'İnternet bağlantısı yok.' }
        'hata' { return "Ayarlanamadı: $($A.Ayrinti)" }
    }
    return $null
}

# Pencerenin üst kısmında ne gösterileceği (saf). $B: Kurulu, HizmetVar, HizmetBizim, HizmetCalisiyor,
# PencereSayisi, KilitMesgul, KullaniciDurdurdu, PortalBekliyor.
# Dönüş: Kod, Baslik, Aciklama, Renk, Dugme (boşsa düğme gizlenir), Eylem.
function Get-ArayuzDurumu($B) {
    $d = { param($Kod, $Baslik, $Aciklama, $Renk, $Dugme, $Eylem) [pscustomobject]@{ Kod = $Kod; Baslik = $Baslik; Aciklama = $Aciklama; Renk = $Renk; Dugme = $Dugme; Eylem = $Eylem } }
    if ($B.HizmetVar -and -not $B.HizmetBizim) {
        return (& $d 'Cakisma' 'Başka bir GoodbyeDPI kurulu' 'Bilgisayarda başka bir GoodbyeDPI hizmeti var; ikisi birlikte çalışamaz. Eskisi kaldırılıp AdaptiveDPI kurulabilir.' '#FFD97706' 'Eskisini kaldır ve kur' 'degistir')
    }
    if ($B.KilitMesgul) {
        return (& $d 'Ayarlaniyor' 'Ayarlanıyor' 'Arka planda bu ağ için en iyi ayar aranıyor. Birkaç dakika sürebilir.' '#FFD97706' $null $null)
    }
    if ($B.HizmetCalisiyor -or $B.PencereSayisi -gt 0) {
        return (& $d 'Acik' 'Açık' 'GoodbyeDPI çalışıyor. Site erişimini aşağıdan kontrol edebilirsiniz.' '#FF16A34A' 'Durdur' 'durdur')
    }
    if ($B.Kurulu -and $B.PortalBekliyor -and -not $B.KullaniciDurdurdu) {
        return (& $d 'Portal' 'İnternet bekleniyor' 'İnternet bağlantısı yok. Ağın giriş sayfası varsa (yurt, kafe, otel) tarayıcıda oturum açın; AdaptiveDPI sonra kendiliğinden başlar.' '#FFD97706' 'Şimdi başlat' 'baslat')
    }
    if ($B.Kurulu) {
        $a = 'Engelli siteler şu an açılmıyor.'
        if ($B.KullaniciDurdurdu) { $a = 'Siz durdurdunuz. Siz başlatana kadar kapalı kalır (bilgisayar yeniden açılsa da).' }
        return (& $d 'Kapali' 'Kapalı' $a '#FF9CA3AF' 'Başlat' 'baslat')
    }
    return (& $d 'Kurulmamis' 'Kurulu değil' 'AdaptiveDPI bu bilgisayara kurulur ve bulunduğunuz ağı ölçüp en iyi ayarı kendisi seçer (1-2 dakika). Sonra bilgisayar her açıldığında kendiliğinden başlar.' '#FF2563EB' 'Kur ve başlat' 'kur')
}

# site_kontrol.ps1 çıktısından sonuç başlığı ve açıklaması (saf)
function Get-ArayuzSiteSonucu([string[]]$Satirlar, [int]$Kod) {
    $baslik = $null; $aciklama = $null
    for ($i = 0; $i -lt $Satirlar.Count; $i++) {
        if ($Satirlar[$i] -match '^SONUC: (.*)$') {
            $baslik = $Matches[1].Trim()
            if ($i + 1 -lt $Satirlar.Count -and $Satirlar[$i + 1] -match '^\s+(\S.*)$') { $aciklama = $Matches[1].Trim() } else { $aciklama = $null }
        }
    }
    $renk = switch ($Kod) { 0 { '#FF16A34A' } 10 { '#FFD97706' } default { '#FFDC2626' } }
    if ($Kod -notin 0,10,11) { $baslik = $null }
    if ($baslik -match '^Sunucu acik') { $renk = '#FFD97706' }
    if (-not $baslik) { $baslik = 'Kontrol tamamlanamadı'; $aciklama = 'Ayrıntılar için "İşlem ayrıntıları"na bakın.' }
    # site_kontrol'ün ASCII çıktısı yerine pencerede Türkçe karakterli, menüye atıf yapmayan metin
    $ceviri = @(
        @('^ACILIYOR', 'Site açılıyor', 'Site şu an erişilebilir. Tarayıcıda açılmıyorsa sayfayı Ctrl+F5 ile yenileyin.'),
        @('^Sunucu acik', 'Site açık, ama adresi bulunamıyor (DNS engeli)', 'Tarayıcı siteyi bulamayabilir. AdaptiveDPI açıksa Gelişmiş > "Bu ağ için baştan ayarla"yı deneyin; kapalıysa Başlat''a basın.'),
        @('^SNI ENGELI', 'Engelli, ama açılabilir', 'Site adını gören bir filtre bağlantıyı kesiyor; AdaptiveDPI bu tür engeli aşabilir. Aşağıdaki düğmeyle siteyi listeye ekleyip yeniden ayarlayın.'),
        @('^Belirsiz', 'Engel türü anlaşılamadı', 'Siteyi listeye ekleyip yeniden ayarlamak denenebilir.'),
        @('^ARAYA GIRME', 'Ağ bu siteye araya giriyor', 'Ağ sahte bir sertifika veriyor (kurum/okul filtresi ya da antivirüs). AdaptiveDPI bunu açamaz.'),
        @('^IP ENGELI', 'Siteye hiç ulaşılamıyor', 'Site kapalı olabilir ya da adresi tamamen engelli. AdaptiveDPI bunu açamaz (VPN gerekir).'),
        @('^Alan adi bulunamadi', 'Böyle bir site bulunamadı', 'Adresi doğru yazdığınızdan emin olun; site artık olmayabilir.')
    )
    foreach ($c in $ceviri) { if ($baslik -match $c[0]) { $baslik = $c[1]; $aciklama = $c[2]; break } }
    return [pscustomobject]@{ Baslik = $baslik; Aciklama = $aciklama; Renk = $renk; Eklenebilir = ($Kod -eq 10) }
}

if ($YalnizFonksiyonlar) { return }

# --- Başlangıç: yönetici, tek pencere, konsolu gizle ---------------------------

$kok = Get-GdpiRoot
if (-not (Test-GdpiAdmin)) {
    try { Start-Process powershell.exe -ArgumentList (Get-GdpiArayuzArgumanlari $kok) -Verb RunAs -WindowStyle Hidden } catch { }
    exit 0
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Drawing
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class GdpiYerel {
    [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern uint ExtractIconEx(string f, int i, IntPtr[] buyuk, IntPtr[] kucuk, uint n);
    [DllImport("user32.dll")] public static extern bool DestroyIcon(IntPtr h);
}
'@
$konsol = [GdpiYerel]::GetConsoleWindow()
if ($konsol -ne [IntPtr]::Zero) { [void][GdpiYerel]::ShowWindow($konsol, 0) }

$tekKopya = New-Object Threading.Mutex($false, 'Global\AdaptiveDPI-arayuz')
if (-not $tekKopya.WaitOne(0)) {
    [void][Windows.MessageBox]::Show('AdaptiveDPI zaten açık (görev çubuğuna bakın).', 'AdaptiveDPI', 'OK', 'Information')
    exit 0
}

$env:GDPI_GIZLI = '1'   # alt işlemler goodbyedpi.exe'yi konsol penceresi olmadan başlatır
$Script:GunlukYolu = Join-Path $Global:GdpiVeriDizini 'arayuz.log'
function Write-ArayuzGunluk([string]$s) {
    try { New-Item -ItemType Directory -Force -Path $Global:GdpiVeriDizini | Out-Null; Add-Content $Script:GunlukYolu "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $s" -Encoding UTF8 } catch { }
}

# Kurulu kopya varsa işler onda yapılır; yoksa bu klasörde (kurulum bu klasörden yapılır).
function Get-CalismaKoku { $k = Get-GdpiKuruluKok; if ($k) { return $k } return $kok }
function Get-KuruluSurum([string]$Kok) {
    try { $t = [IO.File]::ReadAllText((Join-Path $Kok 'araclar\ortak.ps1')); if ($t -match "\`$Global:GdpiSurum\s*=\s*'([^']+)'") { return $Matches[1] } } catch { }
    return $null
}

# --- Pencere -------------------------------------------------------------------

$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="AdaptiveDPI" Width="470" SizeToContent="Height" ResizeMode="CanMinimize"
        WindowStartupLocation="CenterScreen" Background="#FFF5F6F8" FontFamily="Segoe UI" FontSize="14">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Background" Value="#FFE8EAEE"/>
      <Setter Property="Foreground" Value="#FF1F2937"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Padding" Value="12,7"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Kenar" Background="{TemplateBinding Background}" CornerRadius="6" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Kenar" Property="Opacity" Value="0.85"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="Kenar" Property="Opacity" Value="0.45"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Ana" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Background" Value="#FF2563EB"/>
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="FontSize" Value="18"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Padding" Value="44,12"/>
    </Style>
    <Style x:Key="Satir" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="HorizontalContentAlignment" Value="Left"/>
      <Setter Property="Background" Value="White"/>
      <Setter Property="Margin" Value="0,0,0,6"/>
    </Style>
  </Window.Resources>

  <StackPanel Margin="22">
    <Border x:Name="Bant" Visibility="Collapsed" Background="#FFDBEAFE" CornerRadius="8" Padding="14,10" Margin="0,0,0,14">
      <StackPanel>
        <TextBlock x:Name="BantMetin" TextWrapping="Wrap" Foreground="#FF1E3A8A"/>
        <StackPanel Orientation="Horizontal" Margin="0,8,0,0">
          <Button x:Name="BantDugme" Content="Güncelle" Background="#FF2563EB" Foreground="White" Margin="0,0,8,0"/>
          <Button x:Name="BantAtla" Content="Bu sürümü atla" Background="White"/>
        </StackPanel>
      </StackPanel>
    </Border>

    <Border Background="White" CornerRadius="12" Padding="24,22" BorderBrush="#FFE5E7EB" BorderThickness="1">
      <StackPanel>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Center">
          <Ellipse x:Name="Isik" Width="20" Height="20" Fill="#FF9CA3AF" Margin="0,0,12,0" VerticalAlignment="Center"/>
          <TextBlock x:Name="Baslik" FontSize="28" FontWeight="SemiBold" Foreground="#FF111827" Text="…"/>
        </StackPanel>
        <TextBlock x:Name="Aciklama" TextAlignment="Center" TextWrapping="Wrap" Foreground="#FF4B5563" Margin="0,10,0,0"/>
        <TextBlock x:Name="AgMetni" TextAlignment="Center" TextWrapping="Wrap" Foreground="#FF9CA3AF" FontSize="12" Margin="0,6,0,0"/>
        <ProgressBar x:Name="Ilerleme" IsIndeterminate="True" Height="5" Margin="0,16,0,0" Visibility="Collapsed" Foreground="#FF2563EB" BorderThickness="0" Background="#FFE5E7EB"/>
        <Button x:Name="AnaDugme" Style="{StaticResource Ana}" Content="…" Margin="0,20,0,0" HorizontalAlignment="Center"/>
        <TextBlock x:Name="AltNot" TextAlignment="Center" TextWrapping="Wrap" FontSize="12" Foreground="#FF9CA3AF" Margin="0,12,0,0"/>
        <TextBlock x:Name="Sorunlar" TextWrapping="Wrap" FontSize="12" Foreground="#FFDC2626" Margin="0,10,0,0" Visibility="Collapsed"/>
      </StackPanel>
    </Border>

    <Expander x:Name="SiteBolumu" Header="Bir site açılmıyor" Margin="0,14,0,0">
      <StackPanel Margin="4,8,0,0">
        <TextBlock Text="Açılmayan sitenin adresini yazın (örnek: www.site.com):" TextWrapping="Wrap" Foreground="#FF4B5563"/>
        <DockPanel Margin="0,8,0,0">
          <Button x:Name="SiteDugme" Content="Kontrol et" DockPanel.Dock="Right" Margin="8,0,0,0"/>
          <TextBox x:Name="SiteKutu" Padding="6,5" VerticalContentAlignment="Center"/>
        </DockPanel>
        <TextBlock x:Name="SiteBaslik" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,10,0,0"/>
        <TextBlock x:Name="SiteAciklama" TextWrapping="Wrap" Foreground="#FF4B5563" Margin="0,4,0,0"/>
        <Button x:Name="SiteEkle" Content="Listeye ekle ve bu siteyi de açmayı dene" Visibility="Collapsed" Margin="0,10,0,0" HorizontalAlignment="Left"/>
      </StackPanel>
    </Expander>

    <Expander x:Name="Gelismis" Header="Gelişmiş" Margin="0,8,0,0">
      <StackPanel Margin="4,8,0,0">
        <Button x:Name="GYeniden" Style="{StaticResource Satir}" Content="Bu ağ için baştan ayarla (tüm ayarları yeniden dene)"/>
        <DockPanel Margin="0,0,0,6">
          <TextBlock Text="Hangi siteler:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="#FF4B5563"/>
          <ComboBox x:Name="GKapsam" Padding="6,4">
            <ComboBoxItem Tag="Otomatik" Content="Tüm siteler, sorun olursa yalnızca liste (önerilen)"/>
            <ComboBoxItem Tag="Tum" Content="Tüm siteler (her zaman)"/>
            <ComboBoxItem Tag="Liste" Content="Yalnızca listedeki siteler"/>
          </ComboBox>
        </DockPanel>
        <Button x:Name="GListe" Style="{StaticResource Satir}" Content="Site listesini düzenle (hedefler.txt)"/>
        <Button x:Name="GTani" Style="{StaticResource Satir}" Content="Ağ raporu oluştur (hiçbir ayarı değiştirmez)"/>
        <Button x:Name="GGunluk" Style="{StaticResource Satir}" Content="Günlüğü aç"/>
        <Button x:Name="GGuncelle" Style="{StaticResource Satir}" Content="Güncellemeleri şimdi kontrol et"/>
        <CheckBox x:Name="GOtoGuncelle" Content="Açılışta yeni sürüm kontrol edilsin" Margin="2,2,0,10"/>
        <Button x:Name="GKonsol" Style="{StaticResource Satir}" Content="Eski (yazı tabanlı) menüyü aç"/>
        <Button x:Name="GKaldir" Style="{StaticResource Satir}" Content="AdaptiveDPI'ı kaldır" Foreground="#FFDC2626"/>
        <TextBlock x:Name="SurumMetni" FontSize="11" Foreground="#FF9CA3AF" Margin="2,6,0,0" TextWrapping="Wrap"/>
      </StackPanel>
    </Expander>

    <Expander x:Name="Ayrinti" Header="İşlem ayrıntıları" Margin="0,8,0,0" Visibility="Collapsed">
      <TextBox x:Name="AyrintiKutu" IsReadOnly="True" Height="200" Margin="0,8,0,0" FontFamily="Consolas" FontSize="11"
               VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" TextWrapping="NoWrap"/>
    </Expander>
  </StackPanel>
</Window>
'@

$w = [Windows.Markup.XamlReader]::Parse($xaml)
$Script:U = @{}
foreach ($ad in 'Bant', 'BantMetin', 'BantDugme', 'BantAtla', 'Isik', 'Baslik', 'Aciklama', 'AgMetni', 'Ilerleme', 'AnaDugme', 'AltNot', 'Sorunlar',
    'SiteBolumu', 'SiteDugme', 'SiteKutu', 'SiteBaslik', 'SiteAciklama', 'SiteEkle', 'Gelismis', 'GYeniden', 'GKapsam', 'GListe', 'GTani', 'GGunluk',
    'GGuncelle', 'GOtoGuncelle', 'GKonsol', 'GKaldir', 'SurumMetni', 'Ayrinti', 'AyrintiKutu') { $Script:U[$ad] = $w.FindName($ad) }

# Pencere simgesi: kısayoldakiyle aynı (ekran + dünya)
try {
    $b = New-Object IntPtr[] 1
    [void][GdpiYerel]::ExtractIconEx($Global:GdpiKisayolSimgesiDll, $Global:GdpiKisayolSimgesiNo, $b, $null, 1)
    if ($b[0] -ne [IntPtr]::Zero) {
        $w.Icon = [Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon($b[0], [Windows.Int32Rect]::Empty, [Windows.Media.Imaging.BitmapSizeOptions]::FromEmptyOptions())
        [void][GdpiYerel]::DestroyIcon($b[0])
    }
} catch { }

function New-Firca([string]$Renk) { return (New-Object Windows.Media.BrushConverter).ConvertFromString($Renk) }
function Show-Mesaj([string]$Metin, [string]$Tur = 'Information') { [void][Windows.MessageBox]::Show($w, $Metin, 'AdaptiveDPI', 'OK', $Tur) }
function Read-Onay([string]$Metin) { return ([Windows.MessageBox]::Show($w, $Metin, 'AdaptiveDPI', 'YesNo', 'Question') -eq 'Yes') }

# Olay işleyicilerinde beklenmeyen hata pencereyi çökertmesin
function Invoke-Guvenli([scriptblock]$Islem) {
    try { & $Islem } catch {
        Write-ArayuzGunluk "HATA: $($_.Exception.Message) @ $($_.InvocationInfo.PositionMessage)"
        Show-Mesaj "Beklenmeyen bir hata oldu: $($_.Exception.Message)" 'Error'
        Set-Mesgul $false
    }
}

# --- Arka plan işleri ------------------------------------------------------------
# 1) Görev: bir betiği gizli powershell'de çalıştırır, çıktısını dosyadan okur (tek seferde bir tane).
# 2) ArkaPlan: ortak.ps1 fonksiyonlarını ayrı bir runspace'te çalıştırır (ağ kimliği, sürüm kontrolü...).

$Script:Gorev = $null
$Script:YenidenAcilacak = $null
$Script:Guncelleme = $null
$Script:ArkaPlan = New-Object Collections.ArrayList
$Script:OemKodlama = [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)

function Set-Mesgul([bool]$Mesgul) {
    foreach ($ad in 'AnaDugme', 'SiteDugme', 'SiteEkle', 'GYeniden', 'GKapsam', 'GTani', 'GGuncelle', 'GKaldir', 'BantDugme', 'BantAtla') { $Script:U[$ad].IsEnabled = -not $Mesgul }
    $Script:U.Ilerleme.Visibility = $(if ($Mesgul) { 'Visible' } else { 'Collapsed' })
}

function Start-Gorev([string]$Kok, [string]$Betik, [string[]]$Arg = @(), [string]$Baslik, [scriptblock]$Bitince) {
    if ($Script:Gorev) { Show-Mesaj 'Önce süren işlemin bitmesini bekleyin.'; return }
    $cikti = Join-Path $env:TEMP "AdaptiveDPI-gorev-$([guid]::NewGuid().ToString('N').Substring(0, 8)).txt"
    $hata = "$cikti.hata"
    $argStr = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $Kok "araclar\$Betik")`"") + @($Arg | ForEach-Object { if ($_ -match '\s') { "`"$($_ -replace '"', '')`"" } else { $_ } })
    $p = Start-Process powershell.exe -ArgumentList $argStr -WindowStyle Hidden -PassThru -RedirectStandardOutput $cikti -RedirectStandardError $hata
    [void]$p.Handle   # PS 5.1: ExitCode'un sonradan okunabilmesi için tutamaç şimdi alınmalı
    $Script:Gorev = @{ Proc = $p; Cikti = $cikti; Hata = $hata; Konum = 0L; Artik = ''; Satirlar = New-Object Collections.ArrayList; Deneme = 0; Bitince = $Bitince; Son = $null; Sonuc = $null; Islem = [IO.Path]::GetFileNameWithoutExtension($Betik) }
    Write-ArayuzGunluk "Gorev: $Betik"
    $Script:U.AyrintiKutu.Text = ''
    $Script:U.Ayrinti.Visibility = 'Visible'
    Set-Mesgul $true
    Set-Gorunum ([pscustomobject]@{ Baslik = $Baslik; Aciklama = 'Başlıyor…'; Renk = '#FFD97706'; Dugme = $null })
}

function Read-GorevCiktisi {
    $g = $Script:Gorev
    if (-not (Test-Path $g.Cikti)) { return }
    $fs = New-Object IO.FileStream($g.Cikti, 'Open', 'Read', 'ReadWrite')
    try {
        if ($fs.Length -le $g.Konum) { return }
        [void]$fs.Seek($g.Konum, 'Begin')
        $tampon = New-Object byte[] ($fs.Length - $g.Konum)
        $n = $fs.Read($tampon, 0, $tampon.Length)
        $g.Konum += $n
        $metin = $g.Artik + $Script:OemKodlama.GetString($tampon, 0, $n)
    } finally { $fs.Dispose() }
    $parca = $metin -split "`r?`n"
    $g.Artik = $parca[-1]
    for ($i = 0; $i -lt $parca.Count - 1; $i++) { Add-GorevSatiri $parca[$i] }
}

function Add-GorevSatiri([string]$s) {
    $g = $Script:Gorev
    $sonuc = Read-GdpiIslemSonucu $s
    if ($sonuc) {
        if ($sonuc.Islem -eq $g.Islem) { $g.Sonuc = $sonuc }
        return
    }
    [void]$g.Satirlar.Add($s)
    $Script:U.AyrintiKutu.AppendText("$s`r`n")
    $Script:U.AyrintiKutu.ScrollToEnd()
    $a = Get-GdpiIlerlemeAsamasi $s
    if ($a) {
        if ($a.Asama -eq 'deneme') { $g.Deneme++ }
        $g.Son = $a
        $m = Get-ArayuzAsamaMetni $a $g.Deneme
        if ($m -and $a.Asama -notin 'hata', 'portal', 'tamam') { $Script:U.Aciklama.Text = $m }
    }
}

function Complete-Gorev {
    $g = $Script:Gorev
    Read-GorevCiktisi
    if ($g.Artik) { Add-GorevSatiri $g.Artik; $g.Artik = '' }
    $kod = $g.Proc.ExitCode
    if ($null -eq $kod -or ($g.Sonuc -and $g.Sonuc.Kod -ne $kod)) { $kod = 1 }
    if ($kod -eq 0 -and ($g.Islem -in 'kur','guncelle' -or ($g.Islem -eq 'oto_baslat' -and $g.Sonuc -and $g.Sonuc.Durum -eq 'hizmet'))) {
        try {
            $h = Get-GdpiHizmet
            $beklenen = if ($g.Islem -eq 'oto_baslat') { 'Running' } elseif ($g.Sonuc) { $g.Sonuc.Durum }
            if (-not $h.Bizim -or -not (Get-GdpiKuruluKok) -or $h.Durum -notin 'Running','Stopped' -or
                ($beklenen -and $beklenen -ne $h.Durum)) { $kod = 4 }
        } catch {
            $kod = 4
            Write-ArayuzGunluk "Hizmet doğrulanamadı: $($_.Exception.Message)"
        }
    }
    $g.Proc.Dispose()
    try { $h = (Get-Content $g.Hata -Raw -ErrorAction SilentlyContinue); if ($h -and $h.Trim()) { $Script:U.AyrintiKutu.AppendText("`r`n$h") } } catch { }
    Remove-Item $g.Cikti, $g.Hata -Force -ErrorAction SilentlyContinue
    $Script:Gorev = $null
    Write-ArayuzGunluk "Gorev bitti: kod $kod"
    Set-Mesgul $false
    if ($g.Bitince) { Invoke-Guvenli { & $g.Bitince $kod $g } }
    Update-Durum
}

function Start-ArkaPlan([string]$Kod, [scriptblock]$Bitince) {
    $ps = [powershell]::Create()
    [void]$ps.AddScript('param($Yol) . $Yol' + [Environment]::NewLine + $Kod).AddArgument((Join-Path $PSScriptRoot 'ortak.ps1'))
    [void]$Script:ArkaPlan.Add(@{ Ps = $ps; Sonuc = $ps.BeginInvoke(); Bitince = $Bitince })
}

# --- Görünüm ------------------------------------------------------------------------

function Set-Gorunum($D) {
    $Script:U.Baslik.Text = $D.Baslik
    $Script:U.Aciklama.Text = $D.Aciklama
    $Script:U.Isik.Fill = New-Firca $D.Renk
    if ($D.Dugme) { $Script:U.AnaDugme.Content = $D.Dugme; $Script:U.AnaDugme.Visibility = 'Visible' } else { $Script:U.AnaDugme.Visibility = 'Collapsed' }
}

$Script:Durum = $null
function Update-Durum {
    if ($Script:Gorev) { return }
    try {
        $h = Get-GdpiHizmet
        $kurulu = [bool](Get-GdpiKuruluKok)
    } catch {
        $Script:Durum = $null
        $Script:U.AltNot.Visibility = 'Collapsed'
        Set-Gorunum ([pscustomobject]@{ Baslik = 'Durum alınamadı'; Aciklama = 'Windows hizmeti sorgulanamadı. Birkaç saniye sonra yeniden denenecek.'; Renk = '#FFDC2626'; Dugme = $null })
        return
    }
    $portal = Test-GdpiPortalBekliyor (Read-GdpiBekciDurum)
    $b = [pscustomobject]@{
        Kurulu = $kurulu; HizmetVar = $h.Var; HizmetBizim = $h.Bizim; HizmetCalisiyor = ($h.Bizim -and $h.Durum -eq 'Running')
        PencereSayisi = @(Get-GdpiRunning).Count; KilitMesgul = (Test-GdpiKilitMesgul); KullaniciDurdurdu = (Test-GdpiKullaniciDurdurdu); PortalBekliyor = $portal
    }
    $d = Get-ArayuzDurumu $b
    $Script:Durum = $d
    Set-Gorunum $d
    $not = ''
    if ($d.Kod -in 'Acik', 'Kapali') {
        $gorevDurumu = if ($kurulu) { Get-GdpiBekciGorevDurumu } else { 'Yok' }
        if ($gorevDurumu -eq 'Etkin') { $not = 'Açık bıraktığınızda bilgisayar her açılışta kendiliğinden başlar ve ağ değişince kendini yeniden ayarlar.' }
        elseif ($gorevDurumu -eq 'DevreDisi') { $not = 'Bekçi devre dışı. Otomatik ağ takibi kapalı.' }
        elseif ($gorevDurumu -eq 'Bilinmiyor') { $not = 'Bekçinin durumu doğrulanamadı.' }
        elseif ($d.Kod -eq 'Acik' -and -not $kurulu) { $not = 'Kurulmadan çalışıyor; bilgisayar yeniden açılınca başlamaz.' }
    }
    $Script:U.AltNot.Text = $not
    $Script:U.AltNot.Visibility = $(if ($not) { 'Visible' } else { 'Collapsed' })
    $Script:U.GKaldir.Visibility = $(if ($kurulu -or $h.Bizim) { 'Visible' } else { 'Collapsed' })
}

# Ağ adı, kayıtlı ayar ve bilinen sorunlar (yavaş olabilir: arka planda)
function Update-AgBilgisi {
    Start-ArkaPlan @'
$ag = Get-GdpiAgKimligi
$pr = $null; if ($ag -and $ag.Anahtar) { $pr = Read-GdpiProfil $ag.Anahtar }
[pscustomobject]@{ Ag = $(if ($ag) { $ag.Etiket } else { $null }); Profil = [bool]$pr; Sorunlar = @(Get-GdpiBilinenSorunlar) }
'@ {
        param($r)
        if (-not $r) { return }
        if ($r.Ag) {
            $ek = 'bu ağda ilk kez: başlatınca ölçülecek'; if ($r.Profil) { $ek = 'bu ağ için ayar kayıtlı' }
            $Script:U.AgMetni.Text = "Ağ: $($r.Ag) · $ek"
        } else { $Script:U.AgMetni.Text = 'Ağ bağlantısı yok' }
        $s = @($r.Sorunlar | Where-Object { $_ })
        $Script:U.Sorunlar.Text = ($s | ForEach-Object { "• $_" }) -join "`n"
        $Script:U.Sorunlar.Visibility = $(if ($s.Count) { 'Visible' } else { 'Collapsed' })
    }
}

# --- Eylemler -----------------------------------------------------------------------

function Get-OtoBaslatArgumanlari([switch]$Yeniden) {
    $a = @(); if ($Yeniden) { $a += '-Yeniden' }
    if (Get-GdpiKuruluKok) { $a += '-Hizmet' }
    return , $a
}

function Show-AyarSonucu($Kod, $G) {
    if ($Kod -eq 0) { return }
    if ($Kod -in 4,5,6) {
        $mesaj = switch ($Kod) {
            4 { 'Kalıcı hizmet doğrulanamadı.' }
            5 { 'Kurulum tamamlanamadı. Önceki durum geri yüklendi.' }
            6 { 'Geri alma tamamlanamadı. Yedeğin konumunu ve hata nedenini işlem ayrıntılarından kontrol edin.' }
        }
        Show-Mesaj $mesaj 'Warning'; return
    }
    if ($Kod -eq 3) {
        if (Test-GdpiKullaniciDurdurdu) { Show-Mesaj 'Siz durdurdunuz. Devam etmek için önce Başlat seçeneğini kullanın.' }
        else { Show-Mesaj 'Şu an arka planda bir ayarlama sürüyor. Biraz bekleyip tekrar deneyin.' }
        return
    }
    if ($G.Son -and $G.Son.Asama -eq 'portal') {
        Show-Mesaj "İnternet bağlantısı yok.`n`nAğın bir giriş sayfası varsa (yurt, kafe, otel) önce tarayıcıda oturum açın, sonra tekrar deneyin." 'Warning'; return
    }
    $neden = ''; if ($G.Son -and $G.Son.Asama -eq 'hata') { $neden = "`n`n$($G.Son.Ayrinti)" }
    Show-Mesaj "Ayarlanamadı.$neden`n`nAyrıntılar pencerenin altındaki ""İşlem ayrıntıları"" bölümünde." 'Warning'
}

function Restart-Arayuz([string]$Kok) {
    $Script:YenidenAcilacak = $Kok
    $w.Close()
}

function Invoke-Baslat([switch]$Yeniden) {
    Start-Gorev (Get-CalismaKoku) 'oto_baslat.ps1' (Get-OtoBaslatArgumanlari -Yeniden:$Yeniden) 'Ayarlanıyor' { param($kod, $g) Show-AyarSonucu $kod $g }
}

function Invoke-Durdur {
    Set-Mesgul $true
    Set-Gorunum ([pscustomobject]@{ Baslik = 'Durduruluyor'; Aciklama = 'Birkaç saniye…'; Renk = '#FFD97706'; Dugme = $null })
    Start-ArkaPlan 'Stop-GdpiKullanici' { param($r) Set-Mesgul $false; Update-Durum; if (-not $r) { Show-Mesaj 'Durdurma doğrulanamadı. Süren bir işlem varsa bitince tekrar deneyin.' 'Warning' } }
}

function Invoke-Kur {
    $hedef = $Global:GdpiKurulumDizini
    if ($kok -ine $hedef -and (Test-Path $hedef) -and -not (Test-Path (Join-Path $hedef $Global:GdpiKurulumIsaretDosyasi)) -and @(Get-ChildItem $hedef -Force).Count) {
        Show-Mesaj "$hedef klasörü zaten var ve AdaptiveDPI'a ait değil. Klasörü boşaltın ya da başka bir adla değiştirin, sonra tekrar deneyin." 'Warning'; return
    }
    Start-Gorev $kok 'kur.ps1' @('-Hedef', $hedef) 'Kuruluyor' {
        param($kod, $g)
        if ($kod -ne 0) { Show-AyarSonucu $kod $g; return }
        if ((Get-GdpiHizmet).Durum -ne 'Running') { Show-Mesaj 'Kurulum tamamlandı. Hizmet kapalı.'; return }
        Show-Mesaj 'AdaptiveDPI kuruldu ve çalışıyor. Masaüstünden ya da Başlat menüsünden açabilirsiniz.'
        if ($kok -ine $Global:GdpiKurulumDizini) { Restart-Arayuz $Global:GdpiKurulumDizini }
    }
}

function Invoke-Degistir {
    if (-not (Read-Onay "Bilgisayardaki eski GoodbyeDPI hizmeti kaldırılıp AdaptiveDPI kurulsun mu?")) { return }
    Set-Mesgul $true
    Start-ArkaPlan 'Uninstall-GdpiKurulum -DigerHizmet' {
        param($r)
        Set-Mesgul $false; Update-Durum
        if (-not $r -or (Get-GdpiHizmet).Var) { Show-Mesaj 'Eski hizmet kaldırılamadı.' 'Warning'; return }
        Invoke-Kur
    }
}

function Invoke-AnaDugme {
    if (-not $Script:Durum) { return }
    switch ($Script:Durum.Eylem) {
        'baslat' { Invoke-Baslat }
        'durdur' { Invoke-Durdur }
        'kur' { Invoke-Kur }
        'degistir' { Invoke-Degistir }
    }
}

function Invoke-SiteKontrol([switch]$Ekle) {
    $site = $Script:U.SiteKutu.Text.Trim()
    if (-not $site) { return }
    $site = ConvertTo-GdpiAlanAdi $site
    if (-not $site) { $Script:U.SiteBaslik.Text = 'Bu bir site adresine benzemiyor.'; $Script:U.SiteBaslik.Foreground = New-Firca '#FFDC2626'; $Script:U.SiteAciklama.Text = 'Örnek: www.site.com'; return }
    $Script:U.SiteEkle.Visibility = 'Collapsed'
    $Script:U.SiteBaslik.Text = $(if ($Ekle) { 'Listeye ekleniyor ve bu ağ için yeniden ayarlanıyor…' } else { 'Kontrol ediliyor…' })
    $Script:U.SiteBaslik.Foreground = New-Firca '#FF4B5563'
    $Script:U.SiteAciklama.Text = ''
    $a = @('-Site', $site); if ($Ekle) { $a += '-Ekle' }
    $baslik = $(if ($Ekle) { 'Ayarlanıyor' } else { 'Site kontrol ediliyor' })
    Start-Gorev (Get-CalismaKoku) 'site_kontrol.ps1' $a $baslik {
        param($kod, $g)
        $s = Get-ArayuzSiteSonucu @($g.Satirlar) $kod
        $Script:U.SiteBaslik.Text = $s.Baslik
        $Script:U.SiteBaslik.Foreground = New-Firca $s.Renk
        $Script:U.SiteAciklama.Text = "$($s.Aciklama)"
        $Script:U.SiteEkle.Visibility = $(if ($s.Eklenebilir -and -not ($g.Satirlar -match '^Tekrar deneniyor')) { 'Visible' } else { 'Collapsed' })
    }
}

function Show-GuncellemeBandi($G) {
    $Script:Guncelleme = $G
    $Script:U.BantMetin.Text = "Yeni sürüm çıktı: AdaptiveDPI $($G.Surum) (sizdeki $($Global:GdpiSurum)). Güncelleme indirilir, doğrulanır ve kurulur; site listeniz ve ağ ayarlarınız korunur."
    $Script:U.BantDugme.Content = 'Güncelle'
    $Script:U.BantAtla.Visibility = 'Visible'
    $Script:U.Bant.Visibility = 'Visible'
}

function Invoke-Guncelle {
    $g = $Script:Guncelleme
    if ($g -and $g.PSObject.Properties.Name -contains 'YerelKur') {
        # Bu klasördeki daha yeni sürümü kurulu kopyanın üzerine kur
        Start-Gorev $kok 'kur.ps1' @('-Hedef', $g.YerelKur) 'Güncelleniyor' {
            param($kod, $gg)
            if ($kod -ne 0) { Show-AyarSonucu $kod $gg; return }
            Show-Mesaj "AdaptiveDPI $($Global:GdpiSurum) kuruldu."; Restart-Arayuz $Script:Guncelleme.YerelKur
        }
        return
    }
    $kurulu = Get-GdpiKuruluKok
    if (-not $kurulu) { if ($g.Url) { Start-Process $g.Url }; return }
    Start-Gorev $kurulu 'guncelle.ps1' @('-Hedef', $kurulu) 'Güncelleniyor' {
        param($kod, $gg)
        switch ($kod) {
            0 { $Script:U.Bant.Visibility = 'Collapsed'; Show-Mesaj 'Güncelleme kuruldu. Pencere yeni sürümle yeniden açılacak.'; Restart-Arayuz (Get-GdpiKuruluKok) }
            2 { $Script:U.Bant.Visibility = 'Collapsed'; Show-Mesaj 'Zaten en son sürümü kullanıyorsunuz.' }
            20 { if ($Script:Guncelleme.Url -and (Read-Onay 'Sürüm dosyaları bulunamadı. Sürüm sayfası tarayıcıda açılsın mı?')) { Start-Process $Script:Guncelleme.Url } }
            default { Show-AyarSonucu $kod $gg }
        }
    }
}

function Test-Guncelleme([switch]$Zorla) {
    $kod = if ($Zorla) { '[pscustomobject]@{ Elle=$true; Veri=(Get-GdpiSonSurum -Zorla) }' }
           else { '[pscustomobject]@{ Elle=$false; Veri=(Get-GdpiSonSurum) }' }
    Start-ArkaPlan $kod {
        param($r)
        if (-not $r) { return }
        $g = $r.Veri
        if ($r.Elle) {
            if (-not $g) { Show-Mesaj 'GitHub''a ulaşılamadı ya da yayımlanmış sürüm yok.'; return }
            if (-not $g.Dogrulandi) { Show-Mesaj "Sürüm doğrulanamadı. Son başarılı kontrol: $(Get-GdpiSonKontrolMetni $g)." 'Warning'; return }
            if ($g.Yeni) { Show-GuncellemeBandi $g } else { Show-Mesaj "En son sürümü kullanıyorsunuz ($($Global:GdpiSurum))." }
            return
        }
        if (Test-GdpiGuncellemeSorulsun (Get-GdpiGuncellemeIzni) $g (Get-GdpiAyar 'AtlananSurum' '')) { Show-GuncellemeBandi $g }
    }
}

function Invoke-Kaldir {
    if (-not (Read-Onay "AdaptiveDPI kaldırılsın mı?`n`nGoodbyeDPI durdurulur; hizmet, bekçi, sürücü kaydı ve kısayollar kaldırılır.")) { return }
    Set-Mesgul $true
    Set-Gorunum ([pscustomobject]@{ Baslik = 'Kaldırılıyor'; Aciklama = 'Birkaç saniye…'; Renk = '#FFD97706'; Dugme = $null })
    Start-ArkaPlan 'Uninstall-GdpiKurulum' {
        param($r)
        Set-Mesgul $false
        if (-not $r -or (Get-GdpiHizmet).Var) { Show-Mesaj 'Kaldırma tamamlanamadı. Ayrıntılar arayüz günlüğünde.' 'Warning'; Update-Durum; return }
        $hedef = $Global:GdpiKurulumDizini
        $klasor = Test-Path (Join-Path $hedef $Global:GdpiKurulumIsaretDosyasi)
        if ($klasor -and (Read-Onay "AdaptiveDPI kaldırıldı.`n`nKurulum klasörü ($hedef) de silinsin mi? (Pencere kapanır.)")) {
            Remove-GdpiKurulumKlasoru $hedef
            $w.Close(); return
        }
        Show-Mesaj 'AdaptiveDPI kaldırıldı.'
        Update-Durum
    }
}

# --- Olaylar ------------------------------------------------------------------------

$Script:U.AnaDugme.Add_Click({ Invoke-Guvenli { Invoke-AnaDugme } })
$Script:U.SiteDugme.Add_Click({ Invoke-Guvenli { Invoke-SiteKontrol } })
$Script:U.SiteKutu.Add_KeyDown({ param($s, $e) if ($e.Key -eq 'Return' -and $Script:U.SiteDugme.IsEnabled) { Invoke-Guvenli { Invoke-SiteKontrol } } })
$Script:U.SiteEkle.Add_Click({ Invoke-Guvenli { Invoke-SiteKontrol -Ekle } })
$Script:U.BantDugme.Add_Click({ Invoke-Guvenli { Invoke-Guncelle } })
$Script:U.BantAtla.Add_Click({ Invoke-Guvenli { if ($Script:Guncelleme -and $Script:Guncelleme.PSObject.Properties.Name -notcontains 'YerelKur') { Set-GdpiAyar 'AtlananSurum' $Script:Guncelleme.Surum }; $Script:U.Bant.Visibility = 'Collapsed' } })
$Script:U.GYeniden.Add_Click({ Invoke-Guvenli { Invoke-Baslat -Yeniden } })
$Script:U.GListe.Add_Click({ Invoke-Guvenli { Start-Process notepad.exe -ArgumentList "`"$(Join-Path (Get-CalismaKoku) 'hedefler.txt')`"" } })
$Script:U.GGunluk.Add_Click({ Invoke-Guvenli {
            $l = Join-Path (Get-CalismaKoku) 'oto_baslat.log'
            if (Test-Path $l) { Start-Process notepad.exe -ArgumentList "`"$l`"" } else { Show-Mesaj 'Henüz günlük yok.' }
        } })
$Script:U.GTani.Add_Click({ Invoke-Guvenli {
            Start-Gorev (Get-CalismaKoku) 'tani.ps1' @() 'Ağ raporu hazırlanıyor' {
                param($kod, $g)
                $r = Join-Path (Get-CalismaKoku) 'tani_rapor.txt'
                if (Test-Path $r) { Start-Process notepad.exe -ArgumentList "`"$r`"" } else { Show-Mesaj 'Rapor oluşturulamadı.' 'Warning' }
            }
        } })
$Script:U.GGuncelle.Add_Click({ Invoke-Guvenli { Test-Guncelleme -Zorla } })
$Script:U.GKonsol.Add_Click({ Invoke-Guvenli { Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path (Get-CalismaKoku) 'araclar\menu.ps1')`"" } })
$Script:U.GKaldir.Add_Click({ Invoke-Guvenli { Invoke-Kaldir } })

$Script:KapsamYukleniyor = $true
$kapsam = Get-GdpiKapsamTercihi
foreach ($i in $Script:U.GKapsam.Items) { if ($i.Tag -eq $kapsam) { $Script:U.GKapsam.SelectedItem = $i } }
$Script:KapsamYukleniyor = $false
$Script:U.GKapsam.Add_SelectionChanged({ Invoke-Guvenli {
            if ($Script:KapsamYukleniyor) { return }
            $yeni = $Script:U.GKapsam.SelectedItem.Tag
            if ($yeni -eq (Get-GdpiKapsamTercihi)) { return }
            Set-GdpiKapsamTercihi $yeni
            if (Test-GdpiKullaniciDurdurdu) { Show-Mesaj 'Tercih kaydedildi. Başlat seçeneğini kullandığınızda uygulanacak.'; return }
            if (Read-Onay 'Değişiklik bu ağ için yeniden ayarlanınca geçerli olur. Şimdi yeniden ayarlansın mı?') { Invoke-Baslat -Yeniden }
        } })

$Script:U.GOtoGuncelle.IsChecked = (Get-GdpiGuncellemeIzni)
$Script:U.GOtoGuncelle.Add_Click({ Invoke-Guvenli { Set-GdpiAyar 'GuncellemeKontrolu' ([bool]$Script:U.GOtoGuncelle.IsChecked) } })

$Script:U.SurumMetni.Text = "AdaptiveDPI $($Global:GdpiSurum) · $(Get-CalismaKoku)"

# Zamanlayıcı: görev çıktısı, arka plan işleri, durum yenileme
$Script:Sayac = 0
$zaman = New-Object Windows.Threading.DispatcherTimer
$zaman.Interval = [TimeSpan]::FromMilliseconds(400)
$zaman.Add_Tick({
        try {
            if ($Script:Gorev) {
                Read-GorevCiktisi
                if ($Script:Gorev.Proc.HasExited) { Complete-Gorev }
            }
            for ($i = $Script:ArkaPlan.Count - 1; $i -ge 0; $i--) {
                $isKaydi = $Script:ArkaPlan[$i]
                if ($isKaydi.Sonuc.IsCompleted) {
                    $Script:ArkaPlan.RemoveAt($i)
                    $r = $null
                    try {
                        $r = $isKaydi.Ps.EndInvoke($isKaydi.Sonuc)
                        if ($isKaydi.Ps.HadErrors) { Write-ArayuzGunluk "Arka plan uyarısı: $($isKaydi.Ps.Streams.Error[0])" }
                    } catch { Write-ArayuzGunluk "Arka plan hatasi: $($_.Exception.Message)" }
                    $isKaydi.Ps.Dispose()
                    $son = $null; if ($r -and $r.Count) { $son = $r[$r.Count - 1] }
                    $bitince = $isKaydi.Bitince; Invoke-Guvenli { & $bitince $son }
                }
            }
            $Script:Sayac++
            if (-not $Script:Gorev -and $Script:U.Ilerleme.Visibility -ne 'Visible') {
                if ($Script:Sayac % 10 -eq 0) { Update-Durum }          # ~4 sn
                if ($Script:Sayac % 75 -eq 0) { Update-AgBilgisi }      # ~30 sn
            }
        } catch { Write-ArayuzGunluk "Zamanlayici: $($_.Exception.Message)" }
    })

$w.Add_ContentRendered({
        Invoke-Guvenli {
            Update-AgBilgisi
            # Bu klasördeki sürüm kurulu olandan yeniyse onu kurmayı öner; değilse GitHub'a bak
            $kurulu = Get-GdpiKuruluKok
            $yerelYeni = $false
            if ($kurulu -and $kurulu.TrimEnd('\') -ine $kok.TrimEnd('\')) {
                $ks = Get-KuruluSurum $kurulu
                if ($ks -and (Compare-GdpiSurum $Global:GdpiSurum $ks) -eq 1) {
                    $yerelYeni = $true
                    $Script:Guncelleme = [pscustomobject]@{ Surum = $Global:GdpiSurum; YerelKur = $kurulu }
                    $Script:U.BantMetin.Text = "Bu klasördeki sürüm ($($Global:GdpiSurum)) kurulu olandan ($ks) yeni. Kurulu kopya güncellensin mi? Site listeniz ve ağ ayarlarınız korunur."
                    $Script:U.BantDugme.Content = 'Güncelle'
                    $Script:U.Bant.Visibility = 'Visible'
                }
            }
            if (-not $yerelYeni -and (Get-GdpiGuncellemeIzni)) { Test-Guncelleme }
        }
    })

$w.Add_Closing({
        param($s, $e)
        if (($Script:Gorev -or ($Script:U.Ilerleme.Visibility -eq 'Visible' -and $Script:ArkaPlan.Count)) -and -not $Script:YenidenAcilacak) {
            if (-not (Read-Onay 'Bir işlem sürüyor. Pencere kapansa da işlem arka planda tamamlanır. Kapatılsın mı?')) { $e.Cancel = $true }
        }
    })

Update-Durum
$zaman.Start()
Write-ArayuzGunluk "Pencere acildi ($($Global:GdpiSurum), $kok)"
[void]$w.ShowDialog()
$zaman.Stop()
$tekKopya.ReleaseMutex(); $tekKopya.Dispose()

if ($Script:YenidenAcilacak) {
    Start-Process powershell.exe -ArgumentList (Get-GdpiArayuzArgumanlari $Script:YenidenAcilacak) -WindowStyle Hidden
}
