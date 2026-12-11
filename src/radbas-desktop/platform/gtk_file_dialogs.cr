require "./gtk"

module Radbas::Desktop
  # GtkFileChooserNative, for the dialog plugin only
  lib LibGtk
    struct GSList
      data : Void*
      next : GSList*
    end

    RESPONSE_ACCEPT = -3

    enum FileChooserAction
      Open
      Save
      SelectFolder
    end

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
    fun g_slist_free(list : GSList*)
  end
end
