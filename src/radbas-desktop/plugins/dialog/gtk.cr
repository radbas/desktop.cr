require "../../platform/gtk_file_dialogs"

module Radbas::Desktop
  module Dialog
    private def self.show_open(_window : Void*, options : Options, multiple : Bool, directory : Bool) : Array(String)?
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

    private def self.show_save(_window : Void*, options : Options) : String?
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
    private def self.file_chooser(options : Options, action : LibGtk::FileChooserAction) : Void*
      dialog = LibGtk.gtk_file_chooser_native_new(options.title.try(&.to_unsafe) || Pointer(UInt8).null, nil, action, nil, nil)
      directory, name = options.start
      directory.try { |dir| LibGtk.gtk_file_chooser_set_current_folder(dialog, dir) }
      LibGtk.gtk_file_chooser_set_current_name(dialog, name) if name && action.save?
      options.filters.each do |filter|
        gtk_filter = LibGtk.gtk_file_filter_new
        LibGtk.gtk_file_filter_set_name(gtk_filter, filter.name)
        filter.extensions.each { |ext| LibGtk.gtk_file_filter_add_pattern(gtk_filter, glob(ext)) }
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
  end
end
