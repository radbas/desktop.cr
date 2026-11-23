# Desktop apps with a web page as UI, in the platform's web view
# (WebKitGTK, WKWebView, WebView2). Start with `RadbasView::App`.
module RadbasView
  VERSION = {{ `shards version "#{__DIR__}/.."`.chomp.stringify }}
end

require "./radbas-view/app"
