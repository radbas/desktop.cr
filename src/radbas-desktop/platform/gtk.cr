module Radbas::Desktop
  # GTK 3, GDK, GLib / GObject / GIO, Cairo
  @[Link(pkg_config: "gtk+-3.0")]
  lib LibGtk
    alias Gboolean = LibC::Int

    struct GError
      domain : UInt32
      code : Int32
      message : LibC::Char*
    end

    struct GdkRGBA
      red : Float64
      green : Float64
      blue : Float64
      alpha : Float64
    end

    struct GdkRectangle
      x : Int32
      y : Int32
      width : Int32
      height : Int32
    end

    struct GSList
      data : Void*
      next : GSList*
    end

    WINDOW_TOPLEVEL = 0
    BUTTON_PRIMARY  = 1

    # GdkEventType
    BUTTON_RELEASE =  7
    TOUCHPAD_PINCH = 42

    # GdkModifierType
    BUTTON1_MASK = 1 << 8

    # the button members of the GdkEvent union
    struct GdkEventButton
      type : Int32
      window : Void*
      send_event : Int8
      time : UInt32
      x : Float64
      y : Float64
      axes : Float64*
      state : UInt32
      button : UInt32
      device : Void*
      x_root : Float64
      y_root : Float64
    end

    # GdkWindowState
    WINDOW_STATE_MAXIMIZED    = 1 << 2
    WINDOW_STATE_FULLSCREEN   = 1 << 4
    WINDOW_STATE_TILED        = 1 << 8
    WINDOW_STATE_TOP_TILED    = 1 << 9
    WINDOW_STATE_RIGHT_TILED  = 1 << 11
    WINDOW_STATE_BOTTOM_TILED = 1 << 13
    WINDOW_STATE_LEFT_TILED   = 1 << 15

    DIALOG_MODAL  = 1
    MESSAGE_ERROR = 3
    BUTTONS_OK    = 1

    STYLE_PROVIDER_PRIORITY_APPLICATION = 600
    STYLE_PROVIDER_PRIORITY_USER        = 800

    RESPONSE_ACCEPT = -3

    G_PRIORITY_HIGH_IDLE = 100
    G_SOURCE_REMOVE      =   0

    enum FileChooserAction
      Open
      Save
      SelectFolder
    end

    # GdkWindowEdge
    enum WindowEdge
      NorthWest
      North
      NorthEast
      West
      East
      SouthWest
      South
      SouthEast
    end

    fun gtk_init_check(argc : Int32*, argv : LibC::Char***) : Gboolean
    fun gtk_get_current_event_time : UInt32
    fun gtk_show_uri_on_window(parent : Void*, uri : LibC::Char*, timestamp : UInt32, error : GError**) : Gboolean

    fun gtk_widget_show(widget : Void*)
    fun gtk_widget_hide(widget : Void*)
    fun gtk_widget_destroy(widget : Void*)
    fun gtk_widget_get_visible(widget : Void*) : Gboolean
    fun gtk_widget_unrealize(widget : Void*)
    fun gtk_widget_grab_focus(widget : Void*)
    fun gtk_widget_set_size_request(widget : Void*, width : Int32, height : Int32)
    fun gtk_widget_get_display(widget : Void*) : Void*
    fun gtk_widget_get_window(widget : Void*) : Void*
    fun gdk_window_get_state(window : Void*) : UInt32
    fun gtk_widget_get_style_context(widget : Void*) : Void*
    fun gtk_widget_get_toplevel(widget : Void*) : Void*
    fun gtk_widget_get_allocated_width(widget : Void*) : Int32
    fun gtk_widget_get_allocated_height(widget : Void*) : Int32
    fun gtk_widget_get_type : LibC::SizeT
    fun gtk_widget_event(widget : Void*, event : GdkEventButton*) : Gboolean
    fun gtk_container_add(container : Void*, widget : Void*)
    fun gtk_box_new(orientation : Int32, spacing : Int32) : Void*

    fun gtk_window_new(type : Int32) : Void*
    fun gtk_window_get_type : LibC::SizeT
    fun gtk_window_set_title(window : Void*, title : LibC::Char*)
    fun gtk_window_set_titlebar(window : Void*, titlebar : Void*)
    fun gtk_window_set_icon(window : Void*, pixbuf : Void*)
    fun gtk_window_set_default_size(window : Void*, width : Int32, height : Int32)
    fun gtk_window_get_size(window : Void*, width : Int32*, height : Int32*)
    fun gtk_window_get_position(window : Void*, x : Int32*, y : Int32*)
    fun gtk_window_resize(window : Void*, width : Int32, height : Int32)
    fun gtk_window_move(window : Void*, x : Int32, y : Int32)
    fun gtk_window_iconify(window : Void*)
    fun gtk_window_maximize(window : Void*)
    fun gtk_window_unmaximize(window : Void*)
    fun gtk_window_is_maximized(window : Void*) : Gboolean
    fun gtk_window_set_transient_for(window : Void*, parent : Void*)
    fun gtk_window_set_resizable(window : Void*, resizable : Gboolean)
    fun gtk_window_set_keep_above(window : Void*, setting : Gboolean)
    fun gtk_window_present(window : Void*)
    fun gtk_window_begin_move_drag(window : Void*, button : Int32, root_x : Int32, root_y : Int32, timestamp : UInt32)
    fun gtk_window_begin_resize_drag(window : Void*, edge : WindowEdge, button : Int32, root_x : Int32, root_y : Int32, timestamp : UInt32)

    fun gtk_message_dialog_new(parent : Void*, flags : Int32, type : Int32, buttons : Int32, format : LibC::Char*, ...) : Void*
    fun gtk_message_dialog_format_secondary_text(dialog : Void*, format : LibC::Char*, ...)
    fun gtk_dialog_run(dialog : Void*) : Int32

    fun gtk_style_context_new : Void*
    fun gtk_style_context_set_path(context : Void*, path : Void*)
    fun gtk_style_context_add_provider(context : Void*, provider : Void*, priority : UInt32)
    fun gtk_style_context_remove_provider(context : Void*, provider : Void*)
    fun gtk_style_context_has_class(context : Void*, name : LibC::Char*) : Gboolean
    fun gtk_css_provider_new : Void*
    fun gtk_css_provider_load_from_data(provider : Void*, data : LibC::Char*, length : LibC::SSizeT, error : GError**) : Gboolean
    fun gtk_render_background(context : Void*, cr : Void*, x : Float64, y : Float64, width : Float64, height : Float64)
    fun gtk_widget_path_new : Void*
    fun gtk_widget_path_append_type(path : Void*, type : LibC::SizeT) : Int32
    fun gtk_widget_path_iter_set_object_name(path : Void*, pos : Int32, name : LibC::Char*)
    fun gtk_widget_path_iter_add_class(path : Void*, pos : Int32, name : LibC::Char*)
    fun gtk_widget_path_unref(path : Void*)

    fun gtk_file_chooser_native_new(title : LibC::Char*, parent : Void*, action : FileChooserAction,
                                    accept_label : LibC::Char*, cancel_label : LibC::Char*) : Void*
    fun gtk_native_dialog_run(dialog : Void*) : Int32
    fun gtk_file_chooser_set_select_multiple(chooser : Void*, value : Gboolean)
    fun gtk_file_chooser_set_do_overwrite_confirmation(chooser : Void*, value : Gboolean)
    fun gtk_file_chooser_set_current_folder(chooser : Void*, folder : LibC::Char*) : Gboolean
    fun gtk_file_chooser_set_current_name(chooser : Void*, name : LibC::Char*)
    fun gtk_file_chooser_add_filter(chooser : Void*, filter : Void*)
    fun gtk_file_chooser_get_filename(chooser : Void*) : LibC::Char*
    fun gtk_file_chooser_get_filenames(chooser : Void*) : GSList*
    fun gtk_file_filter_new : Void*
    fun gtk_file_filter_set_name(filter : Void*, name : LibC::Char*)
    fun gtk_file_filter_add_pattern(filter : Void*, pattern : LibC::Char*)

    fun gdk_display_get_default : Void*
    fun gdk_display_get_default_seat(display : Void*) : Void*
    fun gdk_display_get_n_monitors(display : Void*) : Int32
    fun gdk_display_get_monitor(display : Void*, monitor_num : Int32) : Void*
    fun gdk_display_get_monitor_at_window(display : Void*, window : Void*) : Void*
    fun gdk_monitor_get_geometry(monitor : Void*, geometry : GdkRectangle*)
    fun gdk_monitor_get_workarea(monitor : Void*, workarea : GdkRectangle*)
    fun gdk_seat_get_pointer(seat : Void*) : Void*
    fun gdk_device_get_position(device : Void*, screen : Void**, x : Int32*, y : Int32*)
    fun gdk_device_get_position_double(device : Void*, screen : Void**, x : Float64*, y : Float64*)
    fun gdk_window_get_device_position_double(window : Void*, device : Void*, x : Float64*, y : Float64*, mask : UInt32*) : Void*
    # gdk_event_new allocates the whole union, only button events are built
    fun gdk_event_new(type : Int32) : GdkEventButton*
    fun gdk_event_set_device(event : GdkEventButton*, device : Void*)
    fun gdk_event_free(event : GdkEventButton*)
    fun gdk_pixbuf_loader_new : Void*
    fun gdk_pixbuf_loader_write(loader : Void*, buf : UInt8*, count : LibC::SizeT, error : GError**) : Gboolean
    fun gdk_pixbuf_loader_close(loader : Void*, error : GError**) : Gboolean
    fun gdk_pixbuf_loader_get_pixbuf(loader : Void*) : Void*

    fun g_free(mem : Void*)
    fun g_error_free(error : GError*)
    fun g_slist_free(list : GSList*)
    fun g_set_prgname(name : LibC::Char*)
    fun g_object_unref(object : Void*)
    fun g_object_ref(object : Void*) : Void*
    fun g_object_set_data(object : Void*, key : LibC::Char*, data : Void*)
    fun g_object_get_data(object : Void*, key : LibC::Char*) : Void*
    fun g_input_stream_read_all(stream : Void*, buffer : Void*, count : LibC::SizeT, read : LibC::SizeT*,
                                cancellable : Void*, error : GError**) : Gboolean
    fun g_type_name_from_instance(instance : Void*) : LibC::Char*
    fun g_signal_connect_data(instance : Void*, signal : LibC::Char*, handler : Void*, data : Void*, destroy : Void*, flags : Int32) : LibC::ULong
    fun g_signal_handler_disconnect(instance : Void*, id : LibC::ULong)
    fun g_signal_override_class_handler(signal : LibC::Char*, instance_type : LibC::SizeT, handler : Void*)
    fun g_signal_chain_from_overridden_handler(instance : Void*, ...)
    fun g_idle_add_full(priority : Int32, function : Void* -> Gboolean, data : Void*, notify : Void*) : UInt32
    fun g_main_loop_new(context : Void*, is_running : Gboolean) : Void*
    fun g_main_loop_run(loop : Void*)
    fun g_main_loop_quit(loop : Void*)
    fun g_main_loop_unref(loop : Void*)
    fun g_main_context_pending(context : Void*) : Gboolean
    fun g_main_context_iteration(context : Void*, may_block : Gboolean) : Gboolean
    fun g_bytes_new(data : Void*, size : LibC::SizeT) : Void*
    fun g_bytes_unref(bytes : Void*)
    fun g_memory_input_stream_new_from_bytes(bytes : Void*) : Void*
  end

  @[Link("cairo")]
  lib LibCairo
    FORMAT_ARGB32 = 0

    fun cairo_save(cr : Void*)
    fun cairo_restore(cr : Void*)
    fun cairo_new_sub_path(cr : Void*)
    fun cairo_arc(cr : Void*, xc : Float64, yc : Float64, radius : Float64, angle1 : Float64, angle2 : Float64)
    fun cairo_close_path(cr : Void*)
    fun cairo_clip(cr : Void*)
    fun cairo_scale(cr : Void*, sx : Float64, sy : Float64)
    fun cairo_create(surface : Void*) : Void*
    fun cairo_destroy(cr : Void*)
    fun cairo_image_surface_create(format : Int32, width : Int32, height : Int32) : Void*
    fun cairo_image_surface_get_data(surface : Void*) : UInt8*
    fun cairo_image_surface_get_stride(surface : Void*) : Int32
    fun cairo_surface_flush(surface : Void*)
    fun cairo_surface_destroy(surface : Void*)
  end
end
