@echo off
setlocal
title Claude Desktop - 0x80073CFF policy fix

echo ==========================================================
echo  Claude Desktop - Windows sideloading policy fix
echo  Error 0x80073CFF / "policy blocks apps from outside
echo  the Microsoft Store"
echo ==========================================================
echo.

net session >nul 2>&1
if errorlevel 1 (
    echo Requesting administrator rights...
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

echo [1/4] Current value:
reg query "HKLM\SOFTWARE\Policies\Microsoft\Windows\Appx" /v AllowAllTrustedApps 2>nul
echo.

echo [2/4] Enabling trusted app installs (sideloading)...
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\Appx" /v AllowAllTrustedApps /t REG_DWORD /d 1 /f >nul
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\Appx" /v AllowDevelopmentWithoutDevLicense /t REG_DWORD /d 1 /f >nul
reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock" /v AllowAllTrustedApps /t REG_DWORD /d 1 /f >nul
reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock" /v AllowDevelopmentWithoutDevLicense /t REG_DWORD /d 1 /f >nul
echo     done.
echo.

echo [3/4] Refreshing policy and restarting AppX services...
gpupdate /target:computer /force >nul 2>&1
net stop AppXSvc /y >nul 2>&1
net start AppXSvc >nul 2>&1
net stop ClipSVC /y >nul 2>&1
net start ClipSVC >nul 2>&1
echo     done.
echo.

echo [4/4] Result:
reg query "HKLM\SOFTWARE\Policies\Microsoft\Windows\Appx" /v AllowAllTrustedApps
reg query "HKLM\SOFTWARE\Policies\Microsoft\Windows\Appx" /v AllowDevelopmentWithoutDevLicense
echo.
echo Neither value may be 0x0 (0x1 = enabled, 0xffff = not configured; both allow sideloading).
echo Then run Claude Setup.exe again:
echo   https://claude.ai/download
echo.
echo On a work/school (MDM) PC the value can be re-applied at the next
echo sync. In that case ask IT to enable:
echo   ApplicationManagement/AllowAllTrustedApps = 1
echo.
pause