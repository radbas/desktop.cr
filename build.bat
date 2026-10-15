@echo off
rem Release build for Windows -> build\<id>.exe
setlocal
cd /d "%~dp0"

rem keep in sync with APP_ID in src\app_info.cr
set APP_ID=radbas-view

rem the page is embedded at compile time
pushd view
call pnpm install --frozen-lockfile || goto :error
call pnpm build || goto :error
popd

call shards install --production || goto :error
if not exist build mkdir build

rem exe icon for Explorer; rc.exe comes with the Windows SDK (Developer Command Prompt)
set RES=
where rc >nul 2>nul
if errorlevel 1 (
  echo rc.exe not found, building without the exe icon
) else (
  rc /nologo /fo build\app.res src\assets\app.rc || goto :error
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
