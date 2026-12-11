require "../../platform/cocoa"

module Radbas::Desktop
  module Shell
    # NSWorkspace brings the browser to the front on its own
    private def self.open_native(url : String, _window : Void*) : Nil
      ns_url = ObjC.send(Pointer(Void), ObjC.class("NSURL"), "URLWithString:", ObjC.string(url))
      raise "invalid url '#{url}'" if ns_url.null?

      workspace = ObjC.send(Pointer(Void), ObjC.class("NSWorkspace"), "sharedWorkspace")
      raise "could not open '#{url}'" if ObjC.send(UInt8, workspace, "openURL:", ns_url) == 0
    end
  end
end
