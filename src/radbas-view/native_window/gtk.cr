module RadbasView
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

    BUTTON_PRIMARY = 1

    # GdkEventType
    TOUCHPAD_PINCH = 42

    DIALOG_MODAL  = 1
    MESSAGE_ERROR = 3
    BUTTONS_OK    = 1

    STYLE_PROVIDER_PRIORITY_APPLICATION = 600
    STYLE_PROVIDER_PRIORITY_USER        = 800

    RESPONSE_ACCEPT = -3

    enum FileChooserAction
      Open
      Save
      SelectFolder
    end

    struct GSList
      data : Void*
      next : GSList*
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

    fun gtk_widget_show(widget : Void*)
    fun gtk_widget_hide(widget : Void*)
    fun gtk_widget_get_visible(widget : Void*) : Gboolean
    fun gtk_widget_unrealize(widget : Void*)
    fun gtk_widget_get_display(widget : Void*) : Void*
    fun gtk_box_new(orientation : Int32, spacing : Int32) : Void*
    fun gtk_window_set_titlebar(window : Void*, titlebar : Void*)
    fun gtk_window_iconify(window : Void*)
    fun gtk_window_maximize(window : Void*)
    fun gtk_window_unmaximize(window : Void*)
    fun gtk_window_is_maximized(window : Void*) : Gboolean
    fun gtk_window_begin_move_drag(window : Void*, button : Int32, root_x : Int32, root_y : Int32, timestamp : UInt32)
    fun gtk_window_begin_resize_drag(window : Void*, edge : WindowEdge, button : Int32, root_x : Int32, root_y : Int32, timestamp : UInt32)
    fun gtk_get_current_event_time : UInt32
    fun gtk_show_uri_on_window(parent : Void*, uri : LibC::Char*, timestamp : UInt32, error : GError**) : Gboolean
    fun gtk_window_get_size(window : Void*, width : Int32*, height : Int32*)
    fun gtk_window_get_position(window : Void*, x : Int32*, y : Int32*)
    fun gtk_window_resize(window : Void*, width : Int32, height : Int32)
    fun gtk_window_move(window : Void*, x : Int32, y : Int32)
    fun gtk_window_set_icon(window : Void*, pixbuf : Void*)
    fun gtk_window_set_title(window : Void*, title : LibC::Char*)
    fun gtk_init_check(argc : Int32*, argv : LibC::Char***) : Gboolean
    fun gtk_message_dialog_new(parent : Void*, flags : Int32, type : Int32, buttons : Int32, format : LibC::Char*, ...) : Void*
    fun gtk_message_dialog_format_secondary_text(dialog : Void*, format : LibC::Char*, ...)
    fun gtk_dialog_run(dialog : Void*) : Int32
    fun gtk_widget_destroy(widget : Void*)
    fun gtk_widget_get_style_context(widget : Void*) : Void*
    fun gtk_style_context_add_provider(context : Void*, provider : Void*, priority : UInt32)
    fun gtk_css_provider_new : Void*
    fun gtk_css_provider_load_from_data(provider : Void*, data : LibC::Char*, length : LibC::SSizeT, error : GError**) : Gboolean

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

    fun webkit_web_view_set_background_color(web_view : Void*, rgba : GdkRGBA*)

    fun gdk_display_get_default_seat(display : Void*) : Void*
    fun gdk_seat_get_pointer(seat : Void*) : Void*
    fun gdk_device_get_position(device : Void*, screen : Void**, x : Int32*, y : Int32*)

    fun gdk_pixbuf_loader_new : Void*
    fun gdk_pixbuf_loader_write(loader : Void*, buf : UInt8*, count : LibC::SizeT, error : GError**) : Gboolean
    fun gdk_pixbuf_loader_close(loader : Void*, error : GError**) : Gboolean
    fun gdk_pixbuf_loader_get_pixbuf(loader : Void*) : Void*

    fun g_error_free(error : GError*)
    fun g_free(mem : Void*)
    fun g_slist_free(list : GSList*)
    fun g_object_unref(object : Void*)
    fun g_signal_connect_data(instance : Void*, signal : LibC::Char*, handler : Void*, data : Void*, destroy : Void*, flags : Int32) : LibC::ULong
    fun g_signal_override_class_handler(signal : LibC::Char*, instance_type : LibC::SizeT, handler : Void*)
    fun g_signal_chain_from_overridden_handler(instance : Void*, ...)
    fun g_set_prgname(name : LibC::Char*)

    fun webkit_web_view_get_type : LibC::SizeT
    fun gtk_window_get_type : LibC::SizeT
    fun gtk_widget_get_type : LibC::SizeT
    fun gtk_widget_get_toplevel(widget : Void*) : Void*
    fun gtk_widget_get_allocated_width(widget : Void*) : Int32
    fun gtk_widget_get_allocated_height(widget : Void*) : Int32
    fun gtk_style_context_new : Void*
    fun gtk_style_context_set_path(context : Void*, path : Void*)
    fun gtk_render_background(context : Void*, cr : Void*, x : Float64, y : Float64, width : Float64, height : Float64)
    fun gtk_style_context_has_class(context : Void*, name : LibC::Char*) : Gboolean
    fun gtk_widget_path_new : Void*
    fun gtk_widget_path_append_type(path : Void*, type : LibC::SizeT) : Int32
    fun gtk_widget_path_iter_set_object_name(path : Void*, pos : Int32, name : LibC::Char*)
    fun gtk_widget_path_iter_add_class(path : Void*, pos : Int32, name : LibC::Char*)
    fun gtk_widget_path_unref(path : Void*)
  end

  @[Link("cairo")]
  lib LibCairo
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

    FORMAT_ARGB32 = 0
  end

  class NativeWindow
    # size before maximizing, GTK only reports the maximized one
    @normal : {Int32, Int32, Int32, Int32}?

    # Wayland matches the window to `<id>.desktop` for its icon and name.
    def self.app_id=(id : String)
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

    # On a resize WebKit keeps showing its last frame until the web process
    # delivers one at the new size, the rest is filled with the web view's and
    # the window's background. Both default to the theme (white).
    def background=(rgb : RGB)
      r, g, b = rgb
      rgba = LibGtk::GdkRGBA.new(red: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: 1.0)
      LibGtk.webkit_web_view_set_background_color(@browser, pointerof(rgba))

      provider = LibGtk.gtk_css_provider_new
      LibGtk.gtk_css_provider_load_from_data(provider, "window { background-color: rgb(#{r}, #{g}, #{b}); }", -1, nil)
      LibGtk.gtk_style_context_add_provider(LibGtk.gtk_widget_get_style_context(@handle), provider,
        LibGtk::STYLE_PROVIDER_PRIORITY_APPLICATION)
      LibGtk.g_object_unref(provider)
    end

    # Window style classes GTK sets when the corners have to be square: the
    # window touches screen edges, or there is no compositor (no alpha).
    SQUARE_CLASSES = %w[maximized fullscreen tiled tiled-top tiled-right tiled-bottom tiled-left solid-csd]

    # read by the web view's draw handler, which gets no user data
    @@corner_radius = 0

    # Replaces the title bar with an empty widget that is never shown. GTK
    # keeps drawing its client side decorations (shadow, resize borders) but
    # no title bar.
    def frameless!
      return if @frameless
      @frameless = true

      # the titlebar can only be set while the window is unrealized, which it
      # is until `WebView#show`
      shown = LibGtk.gtk_widget_get_visible(@handle) != 0
      if shown
        LibGtk.gtk_widget_hide(@handle)
        LibGtk.gtk_widget_unrealize(@handle)
      end
      LibGtk.gtk_window_set_titlebar(@handle, LibGtk.gtk_box_new(0, 0))
      round_corners
      LibGtk.gtk_widget_show(@handle) if shown
    end

    # Themes only round the top of the decoration (a header bar carries the
    # same radius), and the web view paints a rectangle over the corners.
    # Rounds all four corners of the decoration and the window background
    # with the theme's radius, and clips the web view to the same shape.
    private def round_corners
      radius = theme_corner_radius
      Log.debug { "theme corner radius: #{radius}px" }
      return if radius <= 0
      @@corner_radius = radius

      square = SQUARE_CLASSES
        .flat_map { |name| ["window.csd.#{name}", "window.csd.#{name} decoration"] }
        .join(", ")
      css = "window.csd, window.csd decoration { border-radius: #{radius}px; }\n" \
            "#{square} { border-radius: 0; }"
      provider = LibGtk.gtk_css_provider_new
      LibGtk.gtk_css_provider_load_from_data(provider, css, -1, nil)
      LibGtk.gtk_style_context_add_provider(LibGtk.gtk_widget_get_style_context(@handle), provider,
        LibGtk::STYLE_PROVIDER_PRIORITY_APPLICATION)
      LibGtk.g_object_unref(provider)

      # class wide, there is only one web view
      draw = ->(widget : Void*, cr : Void*) : LibGtk::Gboolean {
        result = 0
        style = LibGtk.gtk_widget_get_style_context(LibGtk.gtk_widget_get_toplevel(widget))
        if SQUARE_CLASSES.any? { |name| LibGtk.gtk_style_context_has_class(style, name) != 0 }
          LibGtk.g_signal_chain_from_overridden_handler(widget, cr, pointerof(result))
          return result
        end

        w = LibGtk.gtk_widget_get_allocated_width(widget).to_f
        h = LibGtk.gtk_widget_get_allocated_height(widget).to_f
        r = @@corner_radius.to_f
        LibCairo.cairo_save(cr)
        LibCairo.cairo_new_sub_path(cr)
        LibCairo.cairo_arc(cr, w - r, r, r, -Math::PI / 2, 0)
        LibCairo.cairo_arc(cr, w - r, h - r, r, 0, Math::PI / 2)
        LibCairo.cairo_arc(cr, r, h - r, r, Math::PI / 2, Math::PI)
        LibCairo.cairo_arc(cr, r, r, r, Math::PI, 3 * Math::PI / 2)
        LibCairo.cairo_close_path(cr)
        LibCairo.cairo_clip(cr)
        LibGtk.g_signal_chain_from_overridden_handler(widget, cr, pointerof(result))
        LibCairo.cairo_restore(cr)
        result
      }
      LibGtk.g_signal_override_class_handler("draw", LibGtk.webkit_web_view_get_type, draw.pointer)
    end

    # The theme's radius for the top corners of a client side decorated
    # window (`window.csd decoration`), 0 for square corners. GTK 3 can't
    # query border radii, so this paints the decoration's background
    # (opaque, without shadow) at 8x and measures where the top left corner
    # crosses the diagonal: at r * (1 - 1/sqrt(2)).
    private def theme_corner_radius : Int32
      scale = 8
      size = 64 # logical, radii up to 32 px

      path = LibGtk.gtk_widget_path_new
      LibGtk.gtk_widget_path_append_type(path, LibGtk.gtk_window_get_type)
      LibGtk.gtk_widget_path_iter_set_object_name(path, 0, "window")
      LibGtk.gtk_widget_path_iter_add_class(path, 0, "background")
      LibGtk.gtk_widget_path_iter_add_class(path, 0, "csd")
      LibGtk.gtk_widget_path_append_type(path, LibGtk.gtk_widget_get_type)
      LibGtk.gtk_widget_path_iter_set_object_name(path, 1, "decoration")
      context = LibGtk.gtk_style_context_new
      LibGtk.gtk_style_context_set_path(context, path)
      LibGtk.gtk_widget_path_unref(path)

      # above the theme and the user's gtk.css, keeps their radius
      provider = LibGtk.gtk_css_provider_new
      LibGtk.gtk_css_provider_load_from_data(provider,
        "decoration { background-color: black; background-image: none; box-shadow: none; }", -1, nil)
      LibGtk.gtk_style_context_add_provider(context, provider, LibGtk::STYLE_PROVIDER_PRIORITY_USER + 1)
      LibGtk.g_object_unref(provider)

      pixels = size * scale // 2
      surface = LibCairo.cairo_image_surface_create(LibCairo::FORMAT_ARGB32, pixels, pixels)
      cr = LibCairo.cairo_create(surface)
      LibCairo.cairo_scale(cr, scale, scale)
      LibGtk.gtk_render_background(context, cr, 0, 0, size, size)
      LibCairo.cairo_destroy(cr)
      LibGtk.g_object_unref(context)

      LibCairo.cairo_surface_flush(surface)
      data = LibCairo.cairo_image_surface_get_data(surface)
      stride = LibCairo.cairo_image_surface_get_stride(surface)
      # native endian ARGB, alpha in the high byte
      first = (0...pixels).find { |i| (data + i * stride + i * 4).as(UInt32*).value >> 24 >= 128 } || 0
      LibCairo.cairo_surface_destroy(surface)

      ((first + 0.5) / scale / (1 - Math.sqrt(0.5))).round.to_i
    end

    # The window manager grabs the pointer, the web view never receives the
    # button release. WebKit keeps the button pressed until the next click and
    # fires no `pointerdown` in between, so start drag/resize from mouse events.
    def drag
      x, y = pointer_position
      LibGtk.gtk_window_begin_move_drag(@handle, LibGtk::BUTTON_PRIMARY, x, y, LibGtk.gtk_get_current_event_time)
    end

    def resize(edge : Edge)
      gtk_edge = case edge
                 in .n?  then LibGtk::WindowEdge::North
                 in .s?  then LibGtk::WindowEdge::South
                 in .e?  then LibGtk::WindowEdge::East
                 in .w?  then LibGtk::WindowEdge::West
                 in .ne? then LibGtk::WindowEdge::NorthEast
                 in .nw? then LibGtk::WindowEdge::NorthWest
                 in .se? then LibGtk::WindowEdge::SouthEast
                 in .sw? then LibGtk::WindowEdge::SouthWest
                 end
      x, y = pointer_position
      LibGtk.gtk_window_begin_resize_drag(@handle, gtk_edge, LibGtk::BUTTON_PRIMARY, x, y, LibGtk.gtk_get_current_event_time)
    end

    def minimize
      LibGtk.gtk_window_iconify(@handle)
    end

    def maximize
      LibGtk.gtk_window_maximize(@handle)
    end

    def restore
      LibGtk.gtk_window_unmaximize(@handle)
    end

    def maximized? : Bool
      LibGtk.gtk_window_is_maximized(@handle) != 0
    end

    def open_url(url : String)
      return if LibGtk.gtk_show_uri_on_window(@handle, url, LibGtk.gtk_get_current_event_time, out error) != 0

      message = String.new(error.value.message)
      LibGtk.g_error_free(error)
      raise "could not open '#{url}': #{message}"
    end

    private def show_open_dialog(options : DialogOptions, multiple : Bool, directory : Bool) : Array(String)?
      action = directory ? LibGtk::FileChooserAction::SelectFolder : LibGtk::FileChooserAction::Open
      dialog = file_chooser(options, action)
      begin
        LibGtk.gtk_file_chooser_set_select_multiple(dialog, multiple ? 1 : 0)
        return unless LibGtk.gtk_native_dialog_run(dialog) == LibGtk::RESPONSE_ACCEPT

        paths = [] of String
        list = node = LibGtk.gtk_file_chooser_get_filenames(dialog)
        until node.null?
          paths << String.new(node.value.data.as(UInt8*))
          LibGtk.g_free(node.value.data)
          node = node.value.next
        end
        LibGtk.g_slist_free(list)
        paths
      ensure
        LibGtk.g_object_unref(dialog)
      end
    end

    private def show_save_dialog(options : DialogOptions) : String?
      dialog = file_chooser(options, LibGtk::FileChooserAction::Save)
      begin
        LibGtk.gtk_file_chooser_set_do_overwrite_confirmation(dialog, 1)
        return unless LibGtk.gtk_native_dialog_run(dialog) == LibGtk::RESPONSE_ACCEPT

        name = LibGtk.gtk_file_chooser_get_filename(dialog)
        return if name.null?
        path = String.new(name)
        LibGtk.g_free(name)
        path
      ensure
        LibGtk.g_object_unref(dialog)
      end
    end

    # GtkFileChooserNative: the desktop portal where there is one (Flatpak,
    # KDE with GTK_USE_PORTAL=1), the GTK dialog otherwise. Unref it when done.
    # No parent: GNOME attaches modal dialogs to their parent, which breaks
    # when the chooser is larger than the window. Still modal to the app.
    private def file_chooser(options : DialogOptions, action : LibGtk::FileChooserAction) : Void*
      dialog = LibGtk.gtk_file_chooser_native_new(options.title.try(&.to_unsafe) || Pointer(UInt8).null, nil, action, nil, nil)
      directory, name = options.start
      directory.try { |dir| LibGtk.gtk_file_chooser_set_current_folder(dialog, dir) }
      LibGtk.gtk_file_chooser_set_current_name(dialog, name) if name && action.save?
      options.filters.each do |filter|
        gtk_filter = LibGtk.gtk_file_filter_new
        LibGtk.gtk_file_filter_set_name(gtk_filter, filter.name)
        filter.extensions.each { |ext| LibGtk.gtk_file_filter_add_pattern(gtk_filter, NativeWindow.glob(ext)) }
        # takes the floating reference
        LibGtk.gtk_file_chooser_add_filter(dialog, gtk_filter)
      end
      dialog
    end

    # :nodoc: GTK 3 patterns are case sensitive: "png" -> "*.[pP][nN][gG]"
    def self.glob(extension : String) : String
      String.build do |io|
        io << "*."
        extension.each_char do |char|
          if char.letter? && char.downcase != char.upcase
            io << '[' << char.downcase << char.upcase << ']'
          else
            io << char
          end
        end
      end
    end

    def icon=(png : Bytes)
      loader = LibGtk.gdk_pixbuf_loader_new
      LibGtk.gdk_pixbuf_loader_write(loader, png, png.size, nil)
      if LibGtk.gdk_pixbuf_loader_close(loader, nil) != 0
        LibGtk.gtk_window_set_icon(@handle, LibGtk.gdk_pixbuf_loader_get_pixbuf(loader))
      end
      LibGtk.g_object_unref(loader)
    end

    # "x y width height maximized", the position is ignored on Wayland
    def placement : String?
      maximized = maximized?
      x, y, width, height = (@normal if maximized) || current_geometry
      "#{x} #{y} #{width} #{height} #{maximized ? 1 : 0}"
    end

    def placement=(value : String)
      x, y, width, height, maximized = value.split.map(&.to_i)
      @normal = {x, y, width, height}
      LibGtk.gtk_window_resize(@handle, width, height) if width > 0 && height > 0
      LibGtk.gtk_window_move(@handle, x, y)
      maximize if maximized == 1
    end

    def hook_close
      handler = ->(_widget : Void*, _event : Void*, data : Void*) : LibGtk::Gboolean {
        data.as(NativeWindow).close_requested
        1 # keep the window
      }
      # self lives as long as the window
      LibGtk.g_signal_connect_data(@handle, "delete-event", handler.pointer, self.as(Void*), nil, 0)
    end

    # WebKit zooms the page on a touchpad pinch on its own, the page never
    # sees it. "event" runs before WebKit's class handler, TRUE drops the
    # pinch. A touchscreen pinch reaches the page first, `disableZoom` in
    # `@radbas/view` stops it.
    def disable_zoom
      handler = ->(_widget : Void*, event : Void*, _data : Void*) : LibGtk::Gboolean {
        # GdkEvent starts with its GdkEventType
        event.as(Int32*).value == LibGtk::TOUCHPAD_PINCH ? 1 : 0
      }
      LibGtk.g_signal_connect_data(@browser, "event", handler.pointer, nil, nil, 0)
    end

    def install_menu(app_name : String)
    end

    private def current_geometry : {Int32, Int32, Int32, Int32}
      LibGtk.gtk_window_get_position(@handle, out x, out y)
      LibGtk.gtk_window_get_size(@handle, out width, out height)
      {x, y, width, height}
    end

    # root coordinates are ignored on Wayland, which uses the implicit grab
    private def pointer_position : {Int32, Int32}
      seat = LibGtk.gdk_display_get_default_seat(LibGtk.gtk_widget_get_display(@handle))
      device = LibGtk.gdk_seat_get_pointer(seat)
      LibGtk.gdk_device_get_position(device, nil, out x, out y)
      {x, y}
    end
  end
end
