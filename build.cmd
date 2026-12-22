@echo off
setlocal
cd /d "%~dp0"
set "IDE=%LOCALAPPDATA%\Programs\DevEcoStudio"
set "JAVA_HOME=%IDE%\jbr"
set "DEVECO_SDK_HOME=%IDE%\sdk"
set "PATH=%JAVA_HOME%\bin;%IDE%\tools\node;%IDE%\tools\ohpm\bin;%IDE%\tools\hvigor\bin;%DEVECO_SDK_HOME%\default\openharmony\toolchains;%PATH%"
call hvigorw.bat assembleHap --no-daemon
exit /b %errorlevel%
