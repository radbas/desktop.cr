require "../platform/gtk"
require "../platform/webkit_gtk"

module Radbas::Desktop
  # :nodoc:
  #
  # GTK 3 window with a WebKitGTK web view (webkit2gtk-4.1).
  class WebView
    # GtkWindow*
    getter window : Void*
    # WebKitWebView*
    protected getter browser : Void*

    @manager : Void*

    def initialize(title : String, debug : Bool, state_dir : Path, owner : WebView? = nil)
      @window = LibGtk.gtk_window_new(LibGtk::WINDOW_TOPLEVEL)
      LibGtk.gtk_window_set_title(@window, title)
      # above its owner
      owner.try { |parent| LibGtk.gtk_window_set_transient_for(@window, parent.window) }
      @manager = LibWebKit.webkit_user_content_manager_new
      if LibWebKit.webkit_user_content_manager_register_script_message_handler(@manager, HANDLER) == 0
        raise Error.new("can't register the WebKit script message handler")
      end
      @browser = LibWebKit.webkit_web_view_new_with_user_content_manager(@manager)

      settings = LibWebKit.webkit_web_view_get_settings(@browser)
      LibWebKit.webkit_settings_set_javascript_can_access_clipboard(settings, 1)
      if debug
        LibWebKit.webkit_settings_set_enable_developer_extras(settings, 1)
        LibWebKit.webkit_settings_set_enable_write_console_messages_to_stdout(settings, 1)
      end
      LibGtk.gtk_container_add(@window, @browser)
      LibGtk.gtk_widget_show(@browser)
      LibGtk.gtk_widget_grab_focus(@browser)
      # `scheme_request` finds the view by its browser; this also keeps self
      # alive as long as the window, the signals below get it as their data
      track(@browser)

      on_destroy = ->(_widget : Void*, data : Void*) { data.as(WebView).closed }
      LibGtk.g_signal_connect_data(@window, "destroy", on_destroy.pointer, self.as(Void*), nil, 0)
      # TRUE keeps the window, `on_close_request` decides instead
      on_delete = ->(_widget : Void*, _event : Void*, data : Void*) : LibGtk::Gboolean {
        data.as(WebView).close_requested ? 0 : 1
      }
      LibGtk.g_signal_connect_data(@window, "delete-event", on_delete.pointer, self.as(Void*), nil, 0)
      on_focus = ->(_widget : Void*, _event : Void*, data : Void*) : LibGtk::Gboolean {
        data.as(WebView).focused
        0
      }
      LibGtk.g_signal_connect_data(@window, "focus-in-event", on_focus.pointer, self.as(Void*), nil, 0)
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

      add_init_script(WebView.bridge(POST, ORIGIN))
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
    # `@radbas/desktop` stops it.
    def disable_zoom : Nil
      handler = ->(_widget : Void*, event : Void*, _data : Void*) : LibGtk::Gboolean {
        # GdkEvent starts with its GdkEventType
        event.as(Int32*).value == LibGtk::TOUCHPAD_PINCH ? 1 : 0
      }
      LibGtk.g_signal_connect_data(@browser, "event", handler.pointer, nil, nil, 0)
    end

    # Sends the web view a release of the primary button. A native move or
    # resize drag hands the pointer to the window manager, which then gets the
    # release instead. WebKit would keep the button pressed until the next
    # click, and fire `pointermove` instead of `pointerdown` on the next press.
    def release_button : Nil
      gdk_window = LibGtk.gtk_widget_get_window(@browser)
      return if gdk_window.null?
      seat = LibGtk.gdk_display_get_default_seat(LibGtk.gtk_widget_get_display(@browser))
      device = LibGtk.gdk_seat_get_pointer(seat)
      LibGtk.gdk_window_get_device_position_double(gdk_window, device, out x, out y, nil)
      LibGtk.gdk_device_get_position_double(device, nil, out x_root, out y_root)

      event = LibGtk.gdk_event_new(LibGtk::BUTTON_RELEASE)
      event.value = LibGtk::GdkEventButton.new(
        type: LibGtk::BUTTON_RELEASE,
        # gdk_event_free unrefs it
        window: LibGtk.g_object_ref(gdk_window),
        send_event: 1,
        time: LibGtk.gtk_get_current_event_time,
        x: x, y: y, x_root: x_root, y_root: y_root,
        # the buttons held before the release
        state: LibGtk::BUTTON1_MASK,
        button: LibGtk::BUTTON_PRIMARY,
      )
      # also sets `device`
      LibGtk.gdk_event_set_device(event, device)
      LibGtk.gtk_widget_event(@browser, event)
      LibGtk.gdk_event_free(event)
    end

    def min_size=(size : {Int32, Int32})
      LibGtk.gtk_widget_set_size_request(@browser, size[0], size[1])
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

    # A `radbas:` request, from any web view (the scheme is registered once,
    # see `EventLoop`): goes to the view it came from. Nothing may raise into C.
    protected def self.scheme_request(request : Void*) : Nil
      if view = find(LibWebKit.webkit_uri_scheme_request_get_web_view(request))
        view.respond(request)
      else
        LibGtk.g_object_ref(request)
        finish_request(request, Resource.text(410, "the window is closed"))
      end
    rescue ex
      Log.error(exception: ex) { "can't answer a #{SCHEME}: request" } rescue nil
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
      WebView.finish_request(request, resource)
    end

    # answers *request* with *resource* (with nil only lets go of it) and
    # drops the reference `respond` took
    protected def self.finish_request(request : Void*, resource : Resource?) : Nil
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

    def focus : Nil
      LibGtk.gtk_window_present(@window)
    end

    # the "destroy" signal calls `closed`
    private def destroy_window : Nil
      LibGtk.gtk_widget_destroy(@window)
    end

    # the window is destroyed, the browser with it
    private def release : Nil
      LibGtk.g_object_unref(@manager)
    end
  end
end
