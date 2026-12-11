require "../../platform/win32"
require "../../platform/com"
require "../../platform/file_dialogs"

module Radbas::Desktop
  module Dialog
    # filters of the open file dialog, it may only point into them, see
    # `with_file_dialog`; one dialog at a time, so per module
    @@filters : {Array(Slice(UInt16)), Array(LibFileDialogs::FilterSpec)}?

    private def self.show_open(window : Void*, options : Options, multiple : Bool, directory : Bool) : Array(String)?
      flags = FileDialogs::FOS_FORCEFILESYSTEM | FileDialogs::FOS_PATHMUSTEXIST | FileDialogs::FOS_FILEMUSTEXIST
      flags |= FileDialogs::FOS_PICKFOLDERS if directory
      flags |= FileDialogs::FOS_ALLOWMULTISELECT if multiple

      with_file_dialog(window, FileDialogs::CLSID_OPEN, FileDialogs::IID_OPEN, options, flags, save: false) do |dialog|
        items = Pointer(Void).null
        Com.check(Com.call(Int32, dialog, FileDialogs::OPEN_GET_RESULTS, pointerof(items)), "read the chosen files")
        begin
          count = 0_u32
          Com.check(Com.call(Int32, items, FileDialogs::ARRAY_GET_COUNT, pointerof(count)), "read the chosen files")
          (0_u32...count).map do |i|
            item = Pointer(Void).null
            Com.check(Com.call(Int32, items, FileDialogs::ARRAY_GET_ITEM_AT, i, pointerof(item)), "read the chosen files")
            begin
              shell_item_path(item)
            ensure
              Com.release(item)
            end
          end
        ensure
          Com.release(items)
        end
      end
    end

    private def self.show_save(window : Void*, options : Options) : String?
      flags = FileDialogs::FOS_FORCEFILESYSTEM | FileDialogs::FOS_PATHMUSTEXIST | FileDialogs::FOS_OVERWRITEPROMPT

      with_file_dialog(window, FileDialogs::CLSID_SAVE, FileDialogs::IID_SAVE, options, flags, save: true) do |dialog|
        item = Pointer(Void).null
        Com.check(Com.call(Int32, dialog, FileDialogs::GET_RESULT, pointerof(item)), "read the chosen file")
        begin
          shell_item_path(item)
        ensure
          Com.release(item)
        end
      end
    end

    # Creates and shows the dialog (a nested message loop, owned by *window*,
    # an HWND), yields it if the user picked something. COM is already
    # initialized on the UI thread by `WebView`.
    private def self.with_file_dialog(window : Void*, clsid : LibCom::GUID, iid : LibCom::GUID, options : Options,
                                      flags : UInt32, save : Bool, &)
      dialog = Pointer(Void).null
      Com.check(Ole32.CoCreateInstance(pointerof(clsid), nil, Ole32::CLSCTX_INPROC_SERVER, pointerof(iid), pointerof(dialog)),
        "create the file dialog")

      begin
        current = 0_u32
        Com.call(Int32, dialog, FileDialogs::GET_OPTIONS, pointerof(current))
        Com.call(Int32, dialog, FileDialogs::SET_OPTIONS, current | flags)

        options.title.try { |title| Com.call(Int32, dialog, FileDialogs::SET_TITLE, title.to_utf16.to_unsafe) }
        directory, name = options.start
        directory.try { |dir| set_folder(dialog, dir) }
        Com.call(Int32, dialog, FileDialogs::SET_FILE_NAME, name.to_utf16.to_unsafe) if save && name

        unless options.filters.empty?
          strings = options.filters.flat_map do |filter|
            [filter.name.to_utf16, filter.extensions.join(';') { |ext| "*.#{ext}" }.to_utf16]
          end
          specs = strings.each_slice(2).map { |(label, spec)| LibFileDialogs::FilterSpec.new(name: label.to_unsafe, spec: spec.to_unsafe) }.to_a
          # kept alive until the dialog is closed
          @@filters = {strings, specs}
          Com.call(Int32, dialog, FileDialogs::SET_FILE_TYPES, specs.size.to_u32, specs.to_unsafe)
          if save
            # appended when the typed name has no extension
            extension = options.filters.first.extensions.first.to_utf16
            Com.call(Int32, dialog, FileDialogs::SET_DEFAULT_EXTENSION, extension.to_unsafe)
          end
        end

        result = Com.call(Int32, dialog, FileDialogs::SHOW, window)
        return if result.to_u32! == FileDialogs::CANCELLED
        Com.check(result, "show the file dialog")
        yield dialog
      ensure
        @@filters = nil
        Com.release(dialog)
      end
    end

    private def self.set_folder(dialog : Void*, path : String)
      item = Pointer(Void).null
      iid = FileDialogs::IID_SHELL_ITEM
      return unless Shell32.SHCreateItemFromParsingName(path.to_utf16, nil, pointerof(iid), pointerof(item)) == Com::S_OK
      Com.call(Int32, dialog, FileDialogs::SET_FOLDER, item)
      Com.release(item)
    end

    private def self.shell_item_path(item : Void*) : String
      name = Pointer(UInt16).null
      Com.check(Com.call(Int32, item, FileDialogs::ITEM_GET_DISPLAY_NAME, FileDialogs::SIGDN_FILESYSPATH, pointerof(name)),
        "read the chosen path")
      begin
        String.from_utf16(name)[0]
      ensure
        Ole32.CoTaskMemFree(name.as(Void*))
      end
    end
  end
end
