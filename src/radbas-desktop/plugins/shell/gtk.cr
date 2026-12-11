require "../../platform/gtk_shell"

module Radbas::Desktop
  module Shell
    # *window*: GtkWindow*, may be null
    private def self.open_native(url : String, window : Void*) : Nil
      return if LibGtk.gtk_show_uri_on_window(window, url, LibGtk.gtk_get_current_event_time, out error) != 0

      message = error.null? ? "unknown error" : String.new(error.value.message)
      LibGtk.g_error_free(error) unless error.null?
      raise "could not open '#{url}': #{message}"
    end
  end
end
