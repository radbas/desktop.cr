require "uri"
require "../api_router"
require "../window"

module RadbasView
  # :nodoc:
  #
  # Opens links in the system browser / mail client, `openUrl` and
  # `interceptLinks` in `@radbas/view`. Sync, windows only work on the UI
  # thread.
  #
  # payload: an http(s) or mailto URL
  class ShellHandler
    def register(router : ApiRouter) : Nil
      router.register("shell/open_url", String) { |url, call| open(url, call.window) }
    end

    def open(url : String, window : Window) : Nil
      raise ApiError.new("refusing to open '#{url}'") unless self.class.allowed?(url)
      window.native.open_url(url)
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
