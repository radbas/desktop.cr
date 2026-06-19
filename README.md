# radbas View

## Webview

This uses:

https://github.com/webview/webview

### Build

```bat
set PATH=C:\Program Files\Microsoft Visual Studio\2022\Community\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin;%PATH%

# config
cmake -B build -A x64 -DWEBVIEW_BUILD_SHARED_LIBRARY=ON

# build
cmake --build build --config Release
```

## Lib

copy webview\build\core\Release\webview.lib to <your crystal installation>\lib
copy webview\build\core\Release\webview.dll to directory with your program

## Static

You can also use webview_static.lib
copy webview\build\core\Release\webview_static.lib to <your crystal installation>\lib

change in shard naqvis/webview `@[Link("webview_static")]` in webview/src/lib.cr

