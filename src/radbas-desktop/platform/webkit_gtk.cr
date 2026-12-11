require "./gtk"

module Radbas::Desktop
  # WebKitGTK (webkit2gtk-4.1, 2.40 or later) and its JavaScriptCore
  @[Link(pkg_config: "webkit2gtk-4.1")]
  lib LibWebKit
    alias Gboolean = LibC::Int

    # WebKitWebProcessTerminationReason
    WEB_PROCESS_CRASHED               = 0
    WEB_PROCESS_EXCEEDED_MEMORY_LIMIT = 1

    USER_CONTENT_INJECT_TOP_FRAME = 1
    USER_SCRIPT_INJECT_AT_START   = 0

    fun webkit_get_major_version : UInt32
    fun webkit_get_minor_version : UInt32

    fun webkit_user_content_manager_new : Void*
    fun webkit_user_content_manager_register_script_message_handler(manager : Void*, name : LibC::Char*) : Gboolean
    fun webkit_user_content_manager_add_script(manager : Void*, script : Void*)
    fun webkit_user_script_new(source : LibC::Char*, frames : Int32, time : Int32, allow : LibC::Char**, block : LibC::Char**) : Void*
    fun webkit_user_script_unref(script : Void*)

    fun webkit_web_view_get_type : LibC::SizeT
    fun webkit_web_view_new_with_user_content_manager(manager : Void*) : Void*
    fun webkit_web_view_get_settings(view : Void*) : Void*
    fun webkit_web_view_get_context(view : Void*) : Void*
    fun webkit_web_view_get_uri(view : Void*) : LibC::Char*
    fun webkit_web_view_load_uri(view : Void*, uri : LibC::Char*)
    fun webkit_web_view_reload(view : Void*)
    fun webkit_web_view_set_background_color(view : Void*, rgba : LibGtk::GdkRGBA*)
    fun webkit_web_view_evaluate_javascript(view : Void*, script : LibC::Char*, length : LibC::SSizeT, world : LibC::Char*,
                                            source_uri : LibC::Char*, cancellable : Void*, callback : Void*, data : Void*)

    fun webkit_settings_set_javascript_can_access_clipboard(settings : Void*, enabled : Gboolean)
    fun webkit_settings_set_enable_developer_extras(settings : Void*, enabled : Gboolean)
    fun webkit_settings_set_enable_write_console_messages_to_stdout(settings : Void*, enabled : Gboolean)

    fun webkit_javascript_result_get_js_value(result : Void*) : Void*
    fun jsc_value_to_string(value : Void*) : LibC::Char*

    fun webkit_web_context_get_default : Void*
    fun webkit_web_context_register_uri_scheme(context : Void*, scheme : LibC::Char*, callback : Void*, data : Void*, destroy : Void*)
    fun webkit_web_context_get_security_manager(context : Void*) : Void*
    fun webkit_security_manager_register_uri_scheme_as_secure(manager : Void*, scheme : LibC::Char*)
    fun webkit_security_manager_register_uri_scheme_as_cors_enabled(manager : Void*, scheme : LibC::Char*)
    # the WebKitWebView the request is from, transfer none
    fun webkit_uri_scheme_request_get_web_view(request : Void*) : Void*
    fun webkit_uri_scheme_request_get_path(request : Void*) : LibC::Char*
    fun webkit_uri_scheme_request_get_http_method(request : Void*) : LibC::Char*
    fun webkit_uri_scheme_request_get_http_headers(request : Void*) : Void*
    # GInputStream*, transfer full
    fun webkit_uri_scheme_request_get_http_body(request : Void*) : Void*
    fun webkit_uri_scheme_request_finish_with_response(request : Void*, response : Void*)
    fun webkit_uri_scheme_response_new(stream : Void*, length : Int64) : Void*
    fun webkit_uri_scheme_response_set_status(response : Void*, status : UInt32, reason : LibC::Char*)
    fun webkit_uri_scheme_response_set_content_type(response : Void*, type : LibC::Char*)
    # takes *headers*
    fun webkit_uri_scheme_response_set_http_headers(response : Void*, headers : Void*)
  end

  # libsoup 3, webkit2gtk-4.1 builds on it: the headers of scheme requests and responses
  @[Link(pkg_config: "libsoup-3.0")]
  lib LibSoup
    MESSAGE_HEADERS_RESPONSE = 1

    fun soup_message_headers_new(type : Int32) : Void*
    fun soup_message_headers_get_one(headers : Void*, name : LibC::Char*) : LibC::Char*
    fun soup_message_headers_append(headers : Void*, name : LibC::Char*, value : LibC::Char*)
  end
end
