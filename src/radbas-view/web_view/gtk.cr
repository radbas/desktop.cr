require "../platform/gtk"
require "../platform/webkit_gtk"

module RadbasView
  # GTK 3 window with a WebKitGTK web view (webkit2gtk-4.1).
  class WebView
    # GtkWindow*
    getter window : Void*
    # WebKitWebView*
    protected getter browser : Void*

    @manager : Void*
    @loop : Void*
    @destroy_handler : LibC::ULong = 0
    @delete_handler : LibC::ULong = 0

    def initialize(title : String, debug : Bool, state_dir : Path)
      raise Error.new("GTK can't be initialized (no display?)") if LibGtk.gtk_init_check(nil, nil) == 0
      WebView.avoid_dmabuf_bug

      @window = LibGtk.gtk_window_new(LibGtk::WINDOW_TOPLEVEL)
      LibGtk.gtk_window_set_title(@window, title)
      @manager = LibWebKit.webkit_user_content_manager_new
      if LibWebKit.webkit_user_content_manager_register_script_message_handler(@manager, HANDLER) == 0
        raise Error.new("can't register the WebKit script message handler")
      end
      @browser = LibWebKit.webkit_web_view_new_with_user_content_manager(@manager)
      @loop = LibGtk.g_main_loop_new(nil, 0)

      settings = LibWebKit.webkit_web_view_get_settings(@browser)
      LibWebKit.webkit_settings_set_javascript_can_access_clipboard(settings, 1)
      if debug
        LibWebKit.webkit_settings_set_enable_developer_extras(settings, 1)
        LibWebKit.webkit_settings_set_enable_write_console_messages_to_stdout(settings, 1)
      end
      LibGtk.gtk_container_add(@window, @browser)
      LibGtk.gtk_widget_show(@browser)
      LibGtk.gtk_widget_grab_focus(@browser)

      # self lives as long as the window
      on_destroy = ->(_widget : Void*, data : Void*) { data.as(WebView).terminate }
      @destroy_handler = LibGtk.g_signal_connect_data(@window, "destroy", on_destroy.pointer, self.as(Void*), nil, 0)
      # TRUE keeps the window, `on_close_request` quits instead
      on_delete = ->(_widget : Void*, _event : Void*, data : Void*) : LibGtk::Gboolean {
        data.as(WebView).close_requested ? 0 : 1
      }
      @delete_handler = LibGtk.g_signal_connect_data(@window, "delete-event", on_delete.pointer, self.as(Void*), nil, 0)
      on_message = ->(_manager : Void*, result : Void*, data : Void*) {
        value = LibWebKit.jsc_value_to_string(LibWebKit.webkit_javascript_result_get_js_value(result))
        message = String.new(value)
        LibGtk.g_free(value)
        view = data.as(WebView)
        # the main frame's, frames are blocked by the CSP
        uri = LibWebKit.webkit_web_view_get_uri(view.browser)
        view.receive(message, uri.null? ? "" : String.new(uri))
      }
      LibGtk.g_signal_connect_data(@manager, "script-message-received::#{HANDLER}", on_message.pointer, self.as(Void*), nil, 0)
      on_terminated = ->(_browser : Void*, reason : Int32, data : Void*) { data.as(WebView).web_process_terminated(reason) }
      LibGtk.g_signal_connect_data(@browser, "web-process-terminated", on_terminated.pointer, self.as(Void*), nil, 0)

      # one window per process, so the default context's scheme is ours; secure
      # and CORS enabled, so the page gets a secure context and can load
      # module scripts from its own origin
      context = LibWebKit.webkit_web_view_get_context(@browser)
      on_request = ->(request : Void*, data : Void*) { data.as(WebView).respond(request) }
      LibWebKit.webkit_web_context_register_uri_scheme(context, SCHEME, on_request.pointer, self.as(Void*), nil)
      security = LibWebKit.webkit_web_context_get_security_manager(context)
      LibWebKit.webkit_security_manager_register_uri_scheme_as_secure(security, SCHEME)
      LibWebKit.webkit_security_manager_register_uri_scheme_as_cors_enabled(security, SCHEME)

      add_init_script(WebView.bridge(POST, ORIGIN))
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

    # On a resize WebKit keeps showing its last frame until the web process
    # delivers one at the new size, the rest is filled with this (and the
    # window's background, see `NativeWindow#background=`).
    def background=(rgb : RGB)
      r, g, b = rgb
      rgba = LibGtk::GdkRGBA.new(red: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: 1.0)
      LibWebKit.webkit_web_view_set_background_color(@browser, pointerof(rgba))
    end

    # WebKit zooms the page on a touchpad pinch on its own, the page never
    # sees it. "event" runs before WebKit's class handler, TRUE drops the
    # pinch. A touchscreen pinch reaches the page first, `disableZoom` in
    # `@radbas/view` stops it.
    def disable_zoom : Nil
      handler = ->(_widget : Void*, event : Void*, _data : Void*) : LibGtk::Gboolean {
        # GdkEvent starts with its GdkEventType
        event.as(Int32*).value == LibGtk::TOUCHPAD_PINCH ? 1 : 0
      }
      LibGtk.g_signal_connect_data(@browser, "event", handler.pointer, nil, nil, 0)
    end

    def min_size=(size : {Int32, Int32})
      LibGtk.gtk_widget_set_size_request(@window, size[0], size[1])
    end

    def size=(size : {Int32, Int32})
      if LibGtk.gtk_widget_get_visible(@window) != 0
        LibGtk.gtk_window_resize(@window, size[0], size[1])
      else
        LibGtk.gtk_window_set_default_size(@window, size[0], size[1])
      end
    end

    # Runs *js* in every page at document start, before its own scripts.
    # Call before `load`.
    def add_init_script(js : String) : Nil
      script = LibWebKit.webkit_user_script_new(js, LibWebKit::USER_CONTENT_INJECT_TOP_FRAME,
        LibWebKit::USER_SCRIPT_INJECT_AT_START, nil, nil)
      LibWebKit.webkit_user_content_manager_add_script(@manager, script)
      LibWebKit.webkit_user_script_unref(script)
    end

    # The page's process is gone, see `process_gone`. Nothing may raise into C.
    protected def web_process_terminated(reason : Int32) : Nil
      case reason
      when LibWebKit::WEB_PROCESS_CRASHED               then process_gone(true, "the web process crashed")
      when LibWebKit::WEB_PROCESS_EXCEEDED_MEMORY_LIMIT then process_gone(true, "the web process exceeded its memory limit")
      end
    end

    private def reload : Nil
      LibWebKit.webkit_web_view_reload(@browser)
    end

    private def navigate(url : String) : Nil
      LibWebKit.webkit_web_view_load_uri(@browser, url)
    end

    # a `radbas:` request: answered right away, or kept (referenced) until
    # `complete` if it's a call. Nothing may raise into C.
    protected def respond(request : Void*) : Nil
      LibGtk.g_object_ref(request)
      path = LibWebKit.webkit_uri_scheme_request_get_path(request)
      method = LibWebKit.webkit_uri_scheme_request_get_http_method(request)
      resource = answer(path.null? ? "" : String.new(path), method.null? ? "GET" : String.new(method), request) do
        headers = LibWebKit.webkit_uri_scheme_request_get_http_headers(request)
        type = headers.null? ? Pointer(UInt8).null : LibSoup.soup_message_headers_get_one(headers, "Content-Type")
        # the main frame's, frames are blocked by the CSP (like `receive`)
        source = LibWebKit.webkit_web_view_get_uri(@browser)
        {source.null? ? nil : String.new(source), type.null? ? nil : String.new(type), request_body(request)}
      end
      complete(request, resource) if resource
    rescue ex
      Log.error(exception: ex) { "can't answer a #{SCHEME}: request" } rescue nil
    end

    private def request_body(request : Void*) : Bytes
      stream = LibWebKit.webkit_uri_scheme_request_get_http_body(request)
      return Bytes.empty if stream.null?
      begin
        WebView.read_body do |buffer|
          count = LibC::SizeT.new(0)
          error = Pointer(LibGtk::GError).null
          ok = LibGtk.g_input_stream_read_all(stream, buffer.to_unsafe, LibC::SizeT.new(buffer.size), pointerof(count), nil, pointerof(error))
          if ok == 0
            message = error.null? ? "unknown error" : String.new(error.value.message)
            LibGtk.g_error_free(error) unless error.null?
            raise Error.new("can't read a request body: #{message}")
          end
          count
        end
      ensure
        LibGtk.g_object_unref(stream)
      end
    end

    private def complete(request : Void*, resource : Resource?) : Nil
      return unless resource
      body = resource.body
      bytes = LibGtk.g_bytes_new(body.to_unsafe, body.size)
      stream = LibGtk.g_memory_input_stream_new_from_bytes(bytes)
      LibGtk.g_bytes_unref(bytes)
      response = LibWebKit.webkit_uri_scheme_response_new(stream, body.size)
      LibWebKit.webkit_uri_scheme_response_set_status(response, resource.status, nil)
      LibWebKit.webkit_uri_scheme_response_set_content_type(response, resource.type)
      # the content type above is only the response's MIME type: `fetch`
      # sees the header fields alone, and the bridge reads `Content-Type`
      headers = LibSoup.soup_message_headers_new(LibSoup::MESSAGE_HEADERS_RESPONSE)
      resource.header_fields.each { |name, value| LibSoup.soup_message_headers_append(headers, name, value) }
      LibWebKit.webkit_uri_scheme_response_set_http_headers(response, headers)
      LibWebKit.webkit_uri_scheme_request_finish_with_response(request, response)
      LibGtk.g_object_unref(response)
      LibGtk.g_object_unref(stream)
    ensure
      LibGtk.g_object_unref(request)
    end

    # Runs *js* in the page, the result is ignored. UI thread only.
    def eval(js : String) : Nil
      return unless loaded?
      LibWebKit.webkit_web_view_evaluate_javascript(@browser, js, js.bytesize, nil, nil, nil, nil, nil)
    end

    def show : Nil
      LibGtk.gtk_widget_show(@window)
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
      drop_requests
      LibGtk.g_signal_handler_disconnect(@window, @destroy_handler)
      LibGtk.g_signal_handler_disconnect(@window, @delete_handler)
      LibGtk.gtk_widget_destroy(@window)
      LibGtk.g_object_unref(@manager)
      # lets GTK actually close the window before the process goes on; runs
      # what's still dispatched too (a `terminate` uses the loop)
      while LibGtk.g_main_context_pending(nil) != 0
        LibGtk.g_main_context_iteration(nil, 0)
      end
      LibGtk.g_main_loop_unref(@loop)
    end

    # self lives as long as the window, and with it the idle source
    private def wake : Nil
      callback = ->(data : Void*) : LibGtk::Gboolean {
        data.as(WebView).drain
        LibGtk::G_SOURCE_REMOVE
      }
      LibGtk.g_idle_add_full(LibGtk::G_PRIORITY_HIGH_IDLE, callback, self.as(Void*), nil)
    end
  end
end
