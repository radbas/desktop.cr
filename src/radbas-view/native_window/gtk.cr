require "../platform/gtk"
require "../platform/webkit_gtk"

module RadbasView
  class NativeWindow
    # The window manager sized the window, not the user: maximized,
    # fullscreen, tiled / snapped to any edge.
    private MANAGED_STATES = LibGtk::WINDOW_STATE_MAXIMIZED | LibGtk::WINDOW_STATE_FULLSCREEN |
                             LibGtk::WINDOW_STATE_TILED | LibGtk::WINDOW_STATE_TOP_TILED |
                             LibGtk::WINDOW_STATE_RIGHT_TILED | LibGtk::WINDOW_STATE_BOTTOM_TILED |
                             LibGtk::WINDOW_STATE_LEFT_TILED

    # position and size the window last had on its own (not maximized,
    # tiled or fullscreen), see `track_normal`
    @normal : {Int32, Int32, Int32, Int32}?
    # GtkCssProvider* of `background=`
    @background_provider = Pointer(Void).null

    def initialize(@view : WebView)
      previous_def
      track_normal
    end

    # GTK only reports the current geometry, so `placement` remembers the
    # last one the window had on its own: a resize (`size-allocate`) or a
    # move (`configure-event`, X11) while the window manager doesn't size it.
    # Otherwise quitting while maximized would save the maximized size, and
    # unmaximizing after the next start would keep it.
    private def track_normal : Nil
      # self lives as long as the window
      on_allocate = ->(_widget : Void*, _allocation : Void*, data : Void*) { data.as(NativeWindow).remember_normal }
      LibGtk.g_signal_connect_data(@handle, "size-allocate", on_allocate.pointer, self.as(Void*), nil, 0)
      on_configure = ->(_widget : Void*, _event : Void*, data : Void*) : LibGtk::Gboolean {
        data.as(NativeWindow).remember_normal
        0
      }
      LibGtk.g_signal_connect_data(@handle, "configure-event", on_configure.pointer, self.as(Void*), nil, 0)
    end

    protected def remember_normal : Nil
      gdk_window = LibGtk.gtk_widget_get_window(@handle)
      return if gdk_window.null? || managed?
      @normal = current_geometry
    end

    # whether the window manager sizes the window, see `MANAGED_STATES`
    private def managed? : Bool
      gdk_window = LibGtk.gtk_widget_get_window(@handle)
      !gdk_window.null? && LibGtk.gdk_window_get_state(gdk_window) & MANAGED_STATES != 0
    end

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

    # Around the web view's last frame while a resize renders, together with
    # `WebView#background=`. Defaults to the theme (white).
    def background=(rgb : RGB)
      @view.background = rgb
      r, g, b = rgb
      style = LibGtk.gtk_widget_get_style_context(@handle)
      # the style context holds a reference to the provider it has
      LibGtk.gtk_style_context_remove_provider(style, @background_provider) unless @background_provider.null?
      provider = LibGtk.gtk_css_provider_new
      LibGtk.gtk_css_provider_load_from_data(provider, "window { background-color: rgb(#{r}, #{g}, #{b}); }", -1, nil)
      LibGtk.gtk_style_context_add_provider(style, provider, LibGtk::STYLE_PROVIDER_PRIORITY_APPLICATION)
      LibGtk.g_object_unref(provider)
      @background_provider = provider
    end

    # Window style classes GTK sets when the corners have to be square: the
    # window touches screen edges, or there is no compositor (no alpha).
    SQUARE_CLASSES = %w[maximized fullscreen tiled tiled-top tiled-right tiled-bottom tiled-left solid-csd]

    # read by the web views' draw handler, which gets no user data; the
    # theme's, the same for every window
    @@corner_radius = 0
    @@draw_overridden = false

    # set on the GtkWindow of a frameless window, the draw handler only
    # clips the web view in those
    private FRAMELESS_KEY = "radbas-frameless"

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
      LibGtk.g_object_set_data(@handle, FRAMELESS_KEY, Pointer(Void).new(1_u64))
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

      NativeWindow.override_draw
    end

    # Clips the web view of a frameless window to the rounded corners. A
    # class handler, it replaces `draw` for every WebKitWebView in the
    # process: installed once, other windows are drawn as they are.
    protected def self.override_draw : Nil
      return if @@draw_overridden
      @@draw_overridden = true

      draw = ->(widget : Void*, cr : Void*) : LibGtk::Gboolean {
        result = 0
        toplevel = LibGtk.gtk_widget_get_toplevel(widget)
        style = LibGtk.gtk_widget_get_style_context(toplevel)
        if LibGtk.g_object_get_data(toplevel, FRAMELESS_KEY).null? ||
           SQUARE_CLASSES.any? { |name| LibGtk.gtk_style_context_has_class(style, name) != 0 }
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
      LibGtk.g_signal_override_class_handler("draw", LibWebKit.webkit_web_view_get_type, draw.pointer)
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

      message = error.null? ? "unknown error" : String.new(error.value.message)
      LibGtk.g_error_free(error) unless error.null?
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

    # "x y width height maximized", then the work area of the monitor the
    # window is on "x y width height". Wayland reports no position.
    def placement : String?
      maximized = maximized?
      # fullscreen or tiled: the size the window had on its own, too
      x, y, width, height = (@normal if managed?) || current_geometry
      value = "#{x} #{y} #{width} #{height} #{maximized ? 1 : 0}"
      area = work_area || return value
      "#{value} #{area.x} #{area.y} #{area.width} #{area.height}"
    end

    # Back where it was while its monitor is there (`NativeWindow.restored_frame`),
    # otherwise the window manager places it: root coordinates span all
    # monitors on X11, but nothing keeps a window on one that's gone. Wayland
    # ignores the position. Older placements have no work area.
    def placement=(value : String)
      numbers = value.split.map(&.to_i)
      raise ArgumentError.new("invalid placement '#{value}'") unless numbers.size.in?(5, 9)
      x, y, width, height, maximized = numbers[0], numbers[1], numbers[2], numbers[3], numbers[4]
      display = Rect.new(numbers[5].to_f, numbers[6].to_f, numbers[7].to_f, numbers[8].to_f) if numbers.size == 9
      if frame = NativeWindow.restored_frame(Rect.new(x.to_f, y.to_f, width.to_f, height.to_f), display, displays)
        x, y, width, height = frame.x.to_i, frame.y.to_i, frame.width.to_i, frame.height.to_i
        LibGtk.gtk_window_move(@handle, x, y)
      end
      @normal = {x, y, width, height}
      LibGtk.gtk_window_resize(@handle, width, height) if width > 0 && height > 0
      maximize if maximized == 1
    end

    # `{bounds, work area}` of every monitor
    private def displays : Array({Rect, Rect})
      display = LibGtk.gtk_widget_get_display(@handle)
      (0...LibGtk.gdk_display_get_n_monitors(display)).compact_map do |i|
        monitor = LibGtk.gdk_display_get_monitor(display, i)
        next if monitor.null?
        LibGtk.gdk_monitor_get_geometry(monitor, out bounds)
        LibGtk.gdk_monitor_get_workarea(monitor, out area)
        {NativeWindow.rect(bounds), NativeWindow.rect(area)}
      end
    end

    # of the monitor the window is on, nil before it's shown
    private def work_area : LibGtk::GdkRectangle?
      gdk_window = LibGtk.gtk_widget_get_window(@handle)
      return if gdk_window.null?
      monitor = LibGtk.gdk_display_get_monitor_at_window(LibGtk.gtk_widget_get_display(@handle), gdk_window)
      return if monitor.null?
      LibGtk.gdk_monitor_get_workarea(monitor, out area)
      area
    end

    protected def self.rect(rect : LibGtk::GdkRectangle) : Rect
      Rect.new(rect.x.to_f, rect.y.to_f, rect.width.to_f, rect.height.to_f)
    end

    def self.install_menu(app_name : String)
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
