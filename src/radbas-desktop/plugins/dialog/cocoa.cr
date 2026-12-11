require "../../platform/cocoa"

module Radbas::Desktop
  module Dialog
    private NS_MODAL_RESPONSE_OK = 1_i64

    private def self.show_open(window : Void*, options : Options, multiple : Bool, directory : Bool) : Array(String)?
      panel = ObjC.send(Pointer(Void), ObjC.class("NSOpenPanel"), "openPanel")
      ObjC.send(Nil, panel, "setCanChooseFiles:", directory ? ObjC::NO : ObjC::YES)
      ObjC.send(Nil, panel, "setCanChooseDirectories:", directory ? ObjC::YES : ObjC::NO)
      ObjC.send(Nil, panel, "setAllowsMultipleSelection:", multiple ? ObjC::YES : ObjC::NO)
      setup_panel(panel, options, save: false)
      return unless run_panel(panel, window)

      urls = ObjC.send(Pointer(Void), panel, "URLs")
      (0_u64...ObjC.send(UInt64, urls, "count")).compact_map do |i|
        url_path(ObjC.send(Pointer(Void), urls, "objectAtIndex:", i))
      end
    end

    # NSSavePanel asks before overwriting on its own
    private def self.show_save(window : Void*, options : Options) : String?
      panel = ObjC.send(Pointer(Void), ObjC.class("NSSavePanel"), "savePanel")
      setup_panel(panel, options, save: true)
      return unless run_panel(panel, window)

      url_path(ObjC.send(Pointer(Void), panel, "URL"))
    end

    private def self.setup_panel(panel : Void*, options : Options, save : Bool)
      ObjC.send(Nil, panel, "setCanCreateDirectories:", ObjC::YES)
      # the title bar of panels is hidden since macOS 11, the message shows above the files
      options.title.try { |title| ObjC.send(Nil, panel, "setMessage:", ObjC.string(title)) }

      directory, name = options.start
      if directory
        url = ObjC.send(Pointer(Void), ObjC.class("NSURL"), "fileURLWithPath:", ObjC.string(directory))
        ObjC.send(Nil, panel, "setDirectoryURL:", url)
      end
      ObjC.send(Nil, panel, "setNameFieldStringValue:", ObjC.string(name)) if save && name

      # no filter menu, allow the extensions of every filter
      extensions = options.filters.flat_map(&.extensions).uniq!
      return if extensions.empty?
      ut_type = ObjC.class("UTType")
      types = extensions.map { |ext| ObjC.send(Pointer(Void), ut_type, "typeWithFilenameExtension:", ObjC.string(ext)) }
      ObjC.send(Nil, panel, "setAllowedContentTypes:", ObjC.array(types))
    end

    # app modal, `runModal` returns once the panel is closed; *window* (NSWindow*) is the key window again then
    private def self.run_panel(panel : Void*, window : Void*) : Bool
      ok = ObjC.send(Int64, panel, "runModal") == NS_MODAL_RESPONSE_OK
      ObjC.send(Nil, window, "makeKeyAndOrderFront:", Pointer(Void).null)
      ok
    end

    private def self.url_path(url : Void*) : String?
      ObjC.to_s(ObjC.send(Pointer(Void), url, "path")) unless url.null?
    end
  end
end
