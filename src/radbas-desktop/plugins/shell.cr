require "uri"
require "../app"

module Radbas::Desktop
  # Opens web and mail links in the system browser / mail client. A plugin:
  # require it and register its handler for `openUrl` in `@radbas/desktop/shell`
  # (and links the page follows, see `installDefaults`).
  #
  # ```
  # require "radbas-desktop/plugins/shell"
  #
  # app.use(Radbas::Desktop::Shell::Handler.new)
  # Radbas::Desktop::Shell.open_url("https://example.com") # works without the handler too
  # ```
  module Shell
    # Whether `open_url` opens *url*: http(s) with a host, or mailto with an
    # address. Anything else (file:, custom schemes) could start programs.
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

    # Opens *url* with the default app, in front of *window* if given. Raises
    # `ArgumentError` for a URL that isn't `allowed?`, and an `Exception` when
    # the system can't open it. UI thread (a sync handler).
    def self.open_url(url : String, window : Window? = nil) : Nil
      raise ArgumentError.new("refusing to open '#{url}'") unless allowed?(url)
      open_native(url, window.try(&.native_handle) || Pointer(Void).null)
    end
  end
end

require "./shell/handler"

{% if flag?(:windows) %}
  require "./shell/win32"
{% elsif flag?(:darwin) %}
  require "./shell/cocoa"
{% elsif flag?(:linux) %}
  require "./shell/gtk"
{% else %}
  {% raise "Shell: unsupported platform" %}
{% end %}
