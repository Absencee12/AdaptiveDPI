@ECHO OFF
REM AdaptiveDPI: uygulama penceresini acar (yonetici iznini pencere kendisi ister).
REM Eski yazi tabanli menu: AdaptiveDPI.cmd /konsol
IF /I "%~1"=="/konsol" GOTO konsol
start "" powershell -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%~dp0araclar\arayuz.ps1"
EXIT /B

:konsol
NET SESSION >NUL 2>&1
IF ERRORLEVEL 1 (
    echo Yonetici izni isteniyor...
    set "GDPI_SELF=%~f0"
    powershell -NoProfile -Command "Start-Process -FilePath $env:GDPI_SELF -ArgumentList '/konsol' -Verb RunAs"
    EXIT /B
)
REM "& EXIT /B" ayni satirda: guncelleme bu dosyayi degistirse de cmd dosyayi bir daha okumaz.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0araclar\menu.ps1" & EXIT /B
