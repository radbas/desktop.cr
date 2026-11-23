module RadbasView
  @[Link(pkg_config: "webkit2gtk-4.1")]
  lib LibWebKit
    alias Gboolean = LibC::Int

    GTK_WINDOW_TOPLEVEL           =   0
    G_PRIORITY_HIGH_IDLE          = 100
    G_SOURCE_REMOVE               =   0
    USER_CONTENT_INJECT_TOP_FRAME =   1
    USER_SCRIPT_INJECT_AT_START   =   0

    fun gtk_init_check(argc : Int32*, argv : LibC::Char***) : Gboolean
    fun gtk_window_new(type : Int32) : Void*
    fun gtk_window_set_title(window : Void*, title : LibC::Char*)
    fun gtk_window_set_default_size(window : Void*, width : Int32, height : Int32)
    fun gtk_window_resize(window : Void*, width : Int32, height : Int32)
    fun gtk_container_add(container : Void*, widget : Void*)
    fun gtk_widget_show(widget : Void*)
    fun gtk_widget_get_visible(widget : Void*) : Gboolean
    fun gtk_widget_grab_focus(widget : Void*)
    fun gtk_widget_set_size_request(widget : Void*, width : Int32, height : Int32)
    fun gtk_widget_destroy(widget : Void*)
    fun gdk_display_get_default : Void*

    fun g_type_name_from_instance(instance : Void*) : LibC::Char*
    fun g_signal_connect_data(instance : Void*, signal : LibC::Char*, handler : Void*, data : Void*, destroy : Void*, flags : Int32) : LibC::ULong
    fun g_signal_handler_disconnect(instance : Void*, id : LibC::ULong)
    fun g_object_unref(object : Void*)
    fun g_free(mem : Void*)
    fun g_idle_add_full(priority : Int32, function : Void* -> Gboolean, data : Void*, notify : Void*) : UInt32
    fun g_main_loop_new(context : Void*, is_running : Gboolean) : Void*
    fun g_main_loop_run(loop : Void*)
    fun g_main_loop_quit(loop : Void*)
    fun g_main_loop_unref(loop : Void*)
    fun g_main_context_pending(context : Void*) : Gboolean
    fun g_main_context_iteration(context : Void*, may_block : Gboolean) : Gboolean

    fun webkit_get_major_version : UInt32
    fun webkit_get_minor_version : UInt32
    fun webkit_user_content_manager_new : Void*
    fun webkit_user_content_manager_register_script_message_handler(manager : Void*, name : LibC::Char*) : Gboolean
    fun webkit_user_content_manager_add_script(manager : Void*, script : Void*)
    fun webkit_user_script_new(source : LibC::Char*, frames : Int32, time : Int32, allow : LibC::Char**, block : LibC::Char**) : Void*
    fun webkit_user_script_unref(script : Void*)
    fun webkit_web_view_new_with_user_content_manager(manager : Void*) : Void*
    fun webkit_web_view_get_settings(view : Void*) : Void*
    fun webkit_web_view_get_uri(view : Void*) : LibC::Char*
    fun webkit_web_view_evaluate_javascript(view : Void*, script : LibC::Char*, length : LibC::SSizeT, world : LibC::Char*,
                                            source_uri : LibC::Char*, cancellable : Void*, callback : Void*, data : Void*)
    fun webkit_settings_set_javascript_can_access_clipboard(settings : Void*, enabled : Gboolean)
    fun webkit_settings_set_enable_developer_extras(settings : Void*, enabled : Gboolean)
    fun webkit_settings_set_enable_write_console_messages_to_stdout(settings : Void*, enabled : Gboolean)
    fun webkit_javascript_result_get_js_value(result : Void*) : Void*
    fun jsc_value_to_string(value : Void*) : LibC::Char*

    fun webkit_web_view_get_context(view : Void*) : Void*
    fun webkit_web_view_load_uri(view : Void*, uri : LibC::Char*)
    fun webkit_web_context_register_uri_scheme(context : Void*, scheme : LibC::Char*, callback : Void*, data : Void*, destroy : Void*)
    fun webkit_web_context_get_security_manager(context : Void*) : Void*
    fun webkit_security_manager_register_uri_scheme_as_secure(manager : Void*, scheme : LibC::Char*)
    fun webkit_security_manager_register_uri_scheme_as_cors_enabled(manager : Void*, scheme : LibC::Char*)
    fun webkit_uri_scheme_request_get_path(request : Void*) : LibC::Char*
    fun webkit_uri_scheme_request_finish_with_response(request : Void*, response : Void*)
    fun webkit_uri_scheme_response_new(stream : Void*, length : Int64) : Void*
    fun webkit_uri_scheme_response_set_status(response : Void*, status : UInt32, reason : LibC::Char*)
    fun webkit_uri_scheme_response_set_content_type(response : Void*, type : LibC::Char*)
    fun g_bytes_new(data : Void*, size : LibC::SizeT) : Void*
    fun g_bytes_unref(bytes : Void*)
    fun g_memory_input_stream_new_from_bytes(bytes : Void*) : Void*
  end

  # GTK 3 window with a WebKitGTK web view (webkit2gtk-4.1).
  class WebView
    private HANDLER = "radbas"
    private POST    = "(message) => window.webkit.messageHandlers.#{HANDLER}.postMessage(message)"
    # the page and its files are served from here, see `load`
    private SCHEME = "radbas"
    private ORIGIN = "#{SCHEME}://app/"

    # GtkWindow*
    getter window : Void*
    # WebKitWebView*
    getter browser : Void*

    @manager : Void*
    @loop : Void*
    @destroy_handler : LibC::ULong = 0
    @files = {} of String => Bytes

    def initialize(title : String, debug : Bool, data_dir : Path)
      raise Error.new("GTK can't be initialized (no display?)") if LibWebKit.gtk_init_check(nil, nil) == 0
      WebView.avoid_dmabuf_bug

      @window = LibWebKit.gtk_window_new(LibWebKit::GTK_WINDOW_TOPLEVEL)
      LibWebKit.gtk_window_set_title(@window, title)
      @manager = LibWebKit.webkit_user_content_manager_new
      if LibWebKit.webkit_user_content_manager_register_script_message_handler(@manager, HANDLER) == 0
        raise Error.new("can't register the WebKit script message handler")
      end
      @browser = LibWebKit.webkit_web_view_new_with_user_content_manager(@manager)
      @loop = LibWebKit.g_main_loop_new(nil, 0)

      settings = LibWebKit.webkit_web_view_get_settings(@browser)
      LibWebKit.webkit_settings_set_javascript_can_access_clipboard(settings, 1)
      if debug
        LibWebKit.webkit_settings_set_enable_developer_extras(settings, 1)
        LibWebKit.webkit_settings_set_enable_write_console_messages_to_stdout(settings, 1)
      end
      LibWebKit.gtk_container_add(@window, @browser)
      LibWebKit.gtk_widget_show(@browser)
      LibWebKit.gtk_widget_grab_focus(@browser)

      # self lives as long as the window
      on_destroy = ->(_widget : Void*, data : Void*) { data.as(WebView).terminate }
      @destroy_handler = LibWebKit.g_signal_connect_data(@window, "destroy", on_destroy.pointer, self.as(Void*), nil, 0)
      on_message = ->(_manager : Void*, result : Void*, data : Void*) {
        value = LibWebKit.jsc_value_to_string(LibWebKit.webkit_javascript_result_get_js_value(result))
        message = String.new(value)
        LibWebKit.g_free(value)
        data.as(WebView).receive(message)
      }
      LibWebKit.g_signal_connect_data(@manager, "script-message-received::#{HANDLER}", on_message.pointer, self.as(Void*), nil, 0)

      # one window per process, so the default context's scheme is ours; secure
      # and CORS enabled, so the page gets a secure context and can load
      # module scripts from its own origin
      context = LibWebKit.webkit_web_view_get_context(@browser)
      on_request = ->(request : Void*, data : Void*) { data.as(WebView).respond(request) }
      LibWebKit.webkit_web_context_register_uri_scheme(context, SCHEME, on_request.pointer, self.as(Void*), nil)
      security = LibWebKit.webkit_web_context_get_security_manager(context)
      LibWebKit.webkit_security_manager_register_uri_scheme_as_secure(security, SCHEME)
      LibWebKit.webkit_security_manager_register_uri_scheme_as_cors_enabled(security, SCHEME)

      add_init_script(WebView.bridge(POST))
    end

    # WebKit >= 2.42 shows a blank page with its DMA-BUF renderer on X11
    # with the NVIDIA driver (https://bugs.webkit.org/show_bug.cgi?id=261874).
    # Has to run before the first web view starts its web process.
    protected def self.avoid_dmabuf_bug : Nil
      return if ENV.has_key?("WEBKIT_DISABLE_DMABUF_RENDERER")
      return unless LibWebKit.webkit_get_major_version == 2 && LibWebKit.webkit_get_minor_version >= 42
      return unless Dir.exists?("/sys/module/nvidia")
      display = LibWebKit.gdk_display_get_default
      return if display.null? || String.new(LibWebKit.g_type_name_from_instance(display)) != "GdkX11Display"
      Log.info { "X11 with the NVIDIA driver, disabling WebKit's DMA-BUF renderer" }
      ENV["WEBKIT_DISABLE_DMABUF_RENDERER"] = "1"
    end

    def min_size=(size : {Int32, Int32})
      LibWebKit.gtk_widget_set_size_request(@window, size[0], size[1])
    end

    def size=(size : {Int32, Int32})
      if LibWebKit.gtk_widget_get_visible(@window) != 0
        LibWebKit.gtk_window_resize(@window, size[0], size[1])
      else
        LibWebKit.gtk_window_set_default_size(@window, size[0], size[1])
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

    # Shows `index.html` from *files* (see `Page`), served with the other
    # files from `radbas://app/`.
    def load(files : Hash(String, Bytes)) : Nil
      @files = files
      LibWebKit.webkit_web_view_load_uri(@browser, "#{ORIGIN}index.html")
    end

    # answers a `radbas:` request from `@files`, nothing may raise into C
    protected def respond(request : Void*) : Nil
      path = LibWebKit.webkit_uri_scheme_request_get_path(request)
      resource = begin
        WebView.resource(@files, path.null? ? "" : String.new(path))
      rescue ex
        Log.error(exception: ex) { "can't serve a request" } rescue nil
        Resource.new(500, "text/plain", "internal error".to_slice)
      end
      Log.warn { String.new(resource.body) } if resource.status == 404

      body = resource.body
      bytes = LibWebKit.g_bytes_new(body.to_unsafe, body.size)
      stream = LibWebKit.g_memory_input_stream_new_from_bytes(bytes)
      LibWebKit.g_bytes_unref(bytes)
      response = LibWebKit.webkit_uri_scheme_response_new(stream, body.size)
      LibWebKit.webkit_uri_scheme_response_set_status(response, resource.status, nil)
      LibWebKit.webkit_uri_scheme_response_set_content_type(response, resource.type)
      LibWebKit.webkit_uri_scheme_request_finish_with_response(request, response)
      LibWebKit.g_object_unref(response)
      LibWebKit.g_object_unref(stream)
    end

    # Runs *js* in the page, the result is ignored. UI thread only.
    def eval(js : String) : Nil
      # nothing loaded yet
      return if LibWebKit.webkit_web_view_get_uri(@browser).null?
      LibWebKit.webkit_web_view_evaluate_javascript(@browser, js, js.bytesize, nil, nil, nil, nil, nil)
    end

    def show : Nil
      LibWebKit.gtk_widget_show(@window)
    end

    # Runs the event loop until `terminate`.
    def run : Nil
      LibWebKit.g_main_loop_run(@loop)
    end

    # Ends `run`, safe from any thread.
    def terminate : Nil
      dispatch { LibWebKit.g_main_loop_quit(@loop) }
    end

    def destroy : Nil
      LibWebKit.g_signal_handler_disconnect(@window, @destroy_handler)
      LibWebKit.gtk_widget_destroy(@window)
      LibWebKit.g_object_unref(@manager)
      LibWebKit.g_main_loop_unref(@loop)
      # lets GTK actually close the window before the process goes on
      while LibWebKit.g_main_context_pending(nil) != 0
        LibWebKit.g_main_context_iteration(nil, 0)
      end
    end

    # self lives as long as the window, and with it the idle source
    private def wake : Nil
      callback = ->(data : Void*) : LibWebKit::Gboolean {
        data.as(WebView).drain
        LibWebKit::G_SOURCE_REMOVE
      }
      LibWebKit.g_idle_add_full(LibWebKit::G_PRIORITY_HIGH_IDLE, callback, self.as(Void*), nil)
    end
  end
end
