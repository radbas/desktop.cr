@echo off
rem Release build for Windows -> build\<id>.exe
setlocal
cd /d "%~dp0"

rem from src\app_info.cr, like build.sh
call :value APP_ID || goto :error
call :value APP_NAME || goto :error
for /f %%v in ('shards version') do set VERSION=%%v
if not defined VERSION goto :error

rem the page is embedded at compile time
pushd view
call pnpm install --frozen-lockfile || goto :error
call pnpm build || goto :error
popd

call shards install --production || goto :error
if not exist build mkdir build

rem exe icon and version info for Explorer; rc.exe comes with the Windows SDK (Developer Command Prompt)
set RES=
where rc >nul 2>nul
if errorlevel 1 (
  echo rc.exe not found, building without the exe icon and version info
) else (
  call :app_info_h || goto :error
  rc /nologo /i build /fo build\app.res src\assets\app.rc || goto :error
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

rem set %1 to the quoted value of `%1 = "..."` in src\app_info.cr
:value
set %1=
for /f "tokens=1,* delims==" %%a in ('findstr /r /c:"^%1 *=" src\app_info.cr') do (
  for %%c in (%%b) do set "%1=%%~c"
)
if not defined %1 (
  echo %1 not found in src\app_info.cr
  exit /b 1
)
exit /b 0

rem build\app_info.h for src\assets\app.rc, FILEVERSION wants 1,2,3,0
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
