require "../../app"

module Radbas::Desktop
  module Shell
    # `shell/open_url`, for `openUrl` in `@radbas/desktop/shell`. Sync, it opens
    # the URL in front of the window that called.
    #
    # payload: an http(s) or mailto URL
    class Handler
      include Plugin

      def register(app : App) : Nil
        app.handle("shell/open_url", String) { |url, call| open(url, call.window) }
      end

      def open(url : String, window : Window) : Nil
        raise ApiError.new("refusing to open '#{url}'") unless Shell.allowed?(url)
        Shell.open_url(url, window)
      end
    end
  end
end
