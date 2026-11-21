@echo off
rem Release build of a radbas View app for Windows. `shards install` copies it
rem into the app's bin\:
rem
rem   bin\radbas-view.bat build    -> build\<id>.exe
rem
rem Name and id come from radbas-view.yml, the version from shard.yml.
rem Expects the page in view\ (built into view\dist), src\main.cr and
rem src\assets\app.ico.
setlocal
cd /d "%~dp0.."

if /i not "%~1"=="build" (
  echo usage: bin\radbas-view.bat build
  exit /b 2
)

set CONFIG=radbas-view.yml
if not exist %CONFIG% (
  echo %CONFIG% not found in %CD%
  exit /b 1
)

call :value name APP_NAME || goto :error
call :value id APP_ID || goto :error
for /f %%v in ('shards version') do set VERSION=%%v
if not defined VERSION goto :error

if not exist lib\webview (
  echo run 'shards install' first
  exit /b 1
)

rem the page is embedded at compile time; inside a pnpm workspace the
rem lockfile is at the workspace root
pushd view
set FROZEN=
if exist pnpm-lock.yaml set FROZEN=--frozen-lockfile
call pnpm install %FROZEN% || goto :error
call pnpm build || goto :error
popd

if not exist build mkdir build

rem exe icon and version info for Explorer; rc.exe comes with the Windows SDK (Developer Command Prompt)
set RES=
where rc >nul 2>nul
if errorlevel 1 (
  echo rc.exe not found, building without the exe icon and version info
) else (
  call :resources || goto :error
  set "RES= build\app.res"
)

call crystal build --release --link-flags "/SUBSYSTEM:WINDOWS%RES%" src\main.cr -o build\%APP_ID%.exe || goto :error

rem a dynamically linked webview needs webview.dll next to the exe
if defined WEBVIEW_DLL copy /y "%WEBVIEW_DLL%" build\ >nul || goto :error

echo built build\%APP_ID%.exe
exit /b 0

:error
echo build failed
exit /b 1

rem set %2 to the value of `%1: ...` in radbas-view.yml, without quotes
:value
set %2=
for /f "tokens=1,* delims=: " %%a in ('findstr /b /c:"%1:" %CONFIG%') do set "%2=%%~b"
if not defined %2 (
  echo '%1' is missing in %CONFIG%
  exit /b 1
)
exit /b 0

rem build\app.res from the shard's app.rc, the app's icon and build\app_info.h
:resources
copy /y lib\radbas-view\assets\app.rc build\app.rc >nul || exit /b 1
copy /y src\assets\app.ico build\app.ico >nul || exit /b 1
call :app_info_h || exit /b 1
rc /nologo /i build /fo build\app.res build\app.rc || exit /b 1
exit /b 0

rem build\app_info.h for app.rc, FILEVERSION wants 1,2,3,0
:app_info_h
for /f "tokens=1 delims=-+" %%v in ("%VERSION%") do set VERSION_NUM=%%v
set VERSION_NUM=%VERSION_NUM:.=,%,0
> build\app_info.h (
  echo #define APP_ID "%APP_ID%"
  echo #define APP_EXE "%APP_ID%.exe"
  echo #define APP_NAME "%APP_NAME%"
  echo #define VERSION_STR "%VERSION%"
  echo #define VERSION_NUM %VERSION_NUM%
)
exit /b 0
