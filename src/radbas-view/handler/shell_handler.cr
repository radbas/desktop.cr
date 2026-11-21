require "json"
require "uri"
require "../api_handler"
require "../native_window"

module RadbasView
  # Opens links in the system browser / mail client, see `interceptLinks` in
  # `@radbas/view` (js/src/window.ts). Must be registered sync, `NativeWindow` only works
  # on the UI thread.
  #
  # payload: an http(s) or mailto URL
  class ShellHandler
    include ApiHandler

    def initialize(@window : NativeWindow)
    end

    def call(payload : JSON::Any) : JSON::Any
      url = payload.as_s? || raise ApiError.new("expected a URL")
      raise ApiError.new("refusing to open '#{url}'") unless self.class.allowed?(url)

      @window.open_url(url)
      JSON::Any.new(nil)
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
