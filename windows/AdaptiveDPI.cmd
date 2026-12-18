@ECHO OFF
REM AdaptiveDPI ana menusu: baslat, kalici kur, durdur, kaldir, tani.
REM Yonetici yetkisi yoksa kendisi ister.
NET SESSION >NUL 2>&1
IF ERRORLEVEL 1 (
    echo Yonetici izni isteniyor...
    set "GDPI_SELF=%~f0"
    powershell -NoProfile -Command "Start-Process -FilePath $env:GDPI_SELF -Verb RunAs"
    EXIT /B
)
REM "& EXIT /B" ayni satirda: guncelleme bu dosyayi degistirse de cmd dosyayi bir daha okumaz.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0araclar\menu.ps1" & EXIT /B
