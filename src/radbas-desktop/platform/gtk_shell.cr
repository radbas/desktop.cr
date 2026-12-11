require "./gtk"

module Radbas::Desktop
  # opening URIs, for the shell plugin only
  lib LibGtk
    fun gtk_show_uri_on_window(parent : Void*, uri : LibC::Char*, timestamp : UInt32, error : GError**) : Gboolean
  end
end
