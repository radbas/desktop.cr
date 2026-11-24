require "uri"
require "../api"
require "../native_window"

module RadbasView
  # Opens links in the system browser / mail client, `openUrl` and
  # `interceptLinks` in `@radbas/view`. Sync, `NativeWindow` only works on
  # the UI thread.
  #
  # payload: an http(s) or mailto URL
  class ShellHandler
    def initialize(@window : NativeWindow)
    end

    def register(api : Api) : Nil
      api.handle("shell/open_url", String) { |url| call(url) }
    end

    def call(url : String) : Nil
      raise ApiError.new("refusing to open '#{url}'") unless self.class.allowed?(url)
      @window.open_url(url)
    end

    # Anything else (file:, custom schemes) could start programs.
    def self.allowed?(url : String) : Bool
      uri = URI.parse(url)
      case uri.scheme
      when "http", "https" then !uri.host.presence.nil?
      when "mailto"        then !uri.path.empty?
      else                      false
      end
    rescue URI::Error
      false
    end
  end
end
