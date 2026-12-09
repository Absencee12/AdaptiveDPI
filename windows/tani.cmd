@ECHO OFF
REM GoodbyeDPI ag tani araci. Yonetici yetkisi gerekmez, hicbir ayari degistirmez.
REM Sonuc ekrana yazilir ve tani_rapor.txt dosyasina kaydedilir.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0araclar\tani.ps1"
echo.
pause
