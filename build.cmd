@echo off
setlocal
cd /d "%~dp0"
set "IDE=%LOCALAPPDATA%\Programs\DevEcoStudio"
set "JAVA_HOME=%IDE%\jbr"
set "DEVECO_SDK_HOME=%IDE%\sdk"
set "PATH=%JAVA_HOME%\bin;%IDE%\tools\node;%IDE%\tools\ohpm\bin;%IDE%\tools\hvigor\bin;%DEVECO_SDK_HOME%\default\openharmony\toolchains;%PATH%"
for /f %%i in ('git rev-parse HEAD 2^>nul') do set "BUILD_SHA=%%i"
call hvigorw.bat assembleHap --no-daemon
if errorlevel 1 exit /b %errorlevel%
if /i "%~1"=="--local" exit /b 0
set "PUBLISH_ENABLED="
for /f %%i in ('git config --local --get rideprobe.autoPublish 2^>nul') do set "PUBLISH_ENABLED=%%i"
if /i not "%PUBLISH_ENABLED%"=="true" exit /b 0
echo Checking GitHub release...
powershell.exe -NoProfile -NonInteractive -File "%~dp0publish.ps1" -ExpectedCommit "%BUILD_SHA%"
exit /b %errorlevel%
