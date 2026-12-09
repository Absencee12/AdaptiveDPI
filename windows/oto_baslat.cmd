@ECHO OFF
REM AdaptiveDPI otomatik baslatici: bu ag icin saglam DNS'i ve modu olcerek secip GoodbyeDPI'i baslatir.
REM Yonetici yetkisi yoksa kendisi ister. Parametreler (ornek: -Yeniden -TumTrafik) aynen aktarilir.
NET SESSION >NUL 2>&1
IF ERRORLEVEL 1 (
    echo Yonetici izni isteniyor...
    set "GDPI_SELF=%~f0"
    set "GDPI_ARGS=%*"
    powershell -NoProfile -Command "if ($env:GDPI_ARGS) { Start-Process -FilePath $env:GDPI_SELF -ArgumentList $env:GDPI_ARGS -Verb RunAs } else { Start-Process -FilePath $env:GDPI_SELF -Verb RunAs }"
    EXIT /B
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0araclar\oto_baslat.ps1" %*
echo.
pause
