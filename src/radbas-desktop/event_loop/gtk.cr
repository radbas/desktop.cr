require "../platform/gtk"
require "../platform/webkit_gtk"

module Radbas::Desktop
  # :nodoc:
  #
  # GTK's main loop. Also registers the `radbas` scheme on WebKit's default
  # context, which every `WebView` shares: once per process.
  class EventLoop
    @loop : Void*

    def initialize
      raise Error.new("GTK can't be initialized (no display?)") if LibGtk.gtk_init_check(nil, nil) == 0
      EventLoop.avoid_dmabuf_bug
      @loop = LibGtk.g_main_loop_new(nil, 0)
      register_scheme
    end

    # WebKit >= 2.42 shows a blank page with its DMA-BUF renderer on X11
    # with the NVIDIA driver (https://bugs.webkit.org/show_bug.cgi?id=261874).
    # Has to run before the first web view starts its web process.
    protected def self.avoid_dmabuf_bug : Nil
      return if ENV.has_key?("WEBKIT_DISABLE_DMABUF_RENDERER")
      return unless LibWebKit.webkit_get_major_version == 2 && LibWebKit.webkit_get_minor_version >= 42
      return unless Dir.exists?("/sys/module/nvidia")
      display = LibGtk.gdk_display_get_default
      return if display.null? || String.new(LibGtk.g_type_name_from_instance(display)) != "GdkX11Display"
      Log.info { "X11 with the NVIDIA driver, disabling WebKit's DMA-BUF renderer" }
      ENV["WEBKIT_DISABLE_DMABUF_RENDERER"] = "1"
    end

    # Secure and CORS enabled, so the page gets a secure context and can load
    # module scripts from its own origin. Each request goes to the web view
    # it came from.
    private def register_scheme : Nil
      context = LibWebKit.webkit_web_context_get_default
      on_request = ->(request : Void*, _data : Void*) { WebView.scheme_request(request) }
      LibWebKit.webkit_web_context_register_uri_scheme(context, WebView::SCHEME, on_request.pointer, nil, nil)
      security = LibWebKit.webkit_web_context_get_security_manager(context)
      LibWebKit.webkit_security_manager_register_uri_scheme_as_secure(security, WebView::SCHEME)
      LibWebKit.webkit_security_manager_register_uri_scheme_as_cors_enabled(security, WebView::SCHEME)
    end

    # Runs the event loop until `terminate`.
    def run : Nil
      LibGtk.g_main_loop_run(@loop)
    end

    # Ends `run`, safe from any thread.
    def terminate : Nil
      dispatch { LibGtk.g_main_loop_quit(@loop) }
    end

    def destroy : Nil
      # lets GTK actually close the windows before the process goes on; runs
      # what's still dispatched too
      while LibGtk.g_main_context_pending(nil) != 0
        LibGtk.g_main_context_iteration(nil, 0)
      end
      @destroyed = true
      LibGtk.g_main_loop_unref(@loop)
    end

    # the loop lives as long as the process, and with it the idle source
    private def wake : Nil
      callback = ->(data : Void*) : LibGtk::Gboolean {
        data.as(EventLoop).drain
        LibGtk::G_SOURCE_REMOVE
      }
      LibGtk.g_idle_add_full(LibGtk::G_PRIORITY_HIGH_IDLE, callback, self.as(Void*), nil)
    end

    # Wayland matches the window to `<id>.desktop` for its icon and name.
    protected def self.app_id=(id : String)
      LibGtk.g_set_prgname(id)
    end

    def self.alert(title : String, message : String)
      return if LibGtk.gtk_init_check(nil, nil) == 0

      dialog = LibGtk.gtk_message_dialog_new(nil, LibGtk::DIALOG_MODAL, LibGtk::MESSAGE_ERROR, LibGtk::BUTTONS_OK, "%s", title)
      LibGtk.gtk_message_dialog_format_secondary_text(dialog, "%s", message)
      LibGtk.gtk_window_set_title(dialog, title)
      LibGtk.gtk_dialog_run(dialog)
      LibGtk.gtk_widget_destroy(dialog)
    end

    def install_menu(app_name : String) : Nil
    end
  end
end
