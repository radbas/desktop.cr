# Desktop apps with a web page as UI, in the platform's web view
# (WebKitGTK, WKWebView, WebView2). Start with `Radbas::Desktop::App`.
module Radbas::Desktop
  VERSION = {{ `shards version "#{__DIR__}/.."`.chomp.stringify }}
end

require "./radbas-desktop/app"
