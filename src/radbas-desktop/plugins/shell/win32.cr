require "../../platform/win32"

module Radbas::Desktop
  module Shell
    # *window*: HWND, may be null
    private def self.open_native(url : String, window : Void*) : Nil
      result = Shell32.ShellExecuteW(window, "open".to_utf16, url.to_utf16, nil, nil, User32::SW_SHOWNORMAL)
      # values up to 32 are error codes
      raise "could not open '#{url}' (#{result.address})" if result.address <= Shell32::SE_ERR_MAX
    end
  end
end
