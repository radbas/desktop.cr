module RadbasView
  # webview already links gtk/webkit via pkg-config, these are only declarations
  @[Link("gtk-3")]
  @[Link("gdk-3")]
  @[Link("gdk_pixbuf-2.0")]
  @[Link("gobject-2.0")]
  @[Link("glib-2.0")]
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

    DIALOG_MODAL  = 1
    MESSAGE_ERROR = 3
    BUTTONS_OK    = 1

    STYLE_PROVIDER_PRIORITY_APPLICATION = 600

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
    fun g_set_prgname(name : LibC::Char*)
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

    # Replaces the title bar with an empty widget that is never shown. GTK
    # keeps drawing its client side decorations (shadow, rounded corners,
    # resize borders) but no title bar.
    def frameless!
      return if @frameless
      @frameless = true

      # webview already showed the window, the titlebar can only be set
      # while it is unrealized
      LibGtk.gtk_widget_hide(@handle)
      LibGtk.gtk_widget_unrealize(@handle)
      LibGtk.gtk_window_set_titlebar(@handle, LibGtk.gtk_box_new(0, 0))
      LibGtk.gtk_widget_show(@handle)
    end

    # The window manager grabs the pointer, the webview never receives the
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
