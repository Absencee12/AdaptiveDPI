@ECHO OFF
REM GoodbyeDPI otomatik baslatici: bu ag icin saglam DNS'i ve modu secip GoodbyeDPI'i baslatir.
REM Yonetici yetkisi yoksa kendisi ister.
NET SESSION >NUL 2>&1
IF ERRORLEVEL 1 (
    echo Yonetici izni isteniyor...
    set "GDPI_SELF=%~f0"
    powershell -NoProfile -Command "Start-Process -FilePath $env:GDPI_SELF -Verb RunAs"
    EXIT /B
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0araclar\oto_baslat.ps1" %*
echo.
pause
