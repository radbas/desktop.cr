require "./com"

module Radbas::Desktop
  lib LibFileDialogs
    # COMDLG_FILTERSPEC
    struct FilterSpec
      name : UInt16*
      spec : UInt16*
    end
  end

  # :nodoc:
  #
  # The parts of ShObjIdl_core.h that are used: IFileOpenDialog / IFileSaveDialog
  module FileDialogs
    CLSID_OPEN     = Com.guid("DC1C5A9C-E88A-4DDE-A5A1-60F82A20AEF7")
    CLSID_SAVE     = Com.guid("C0B4E2F3-BA21-4773-8DBA-335EC946EB8B")
    IID_OPEN       = Com.guid("D57C7288-D4AD-4768-BE02-9D969532D960")
    IID_SAVE       = Com.guid("84BCCD23-5FDE-4CDB-AEA4-AF64B83D78AB")
    IID_SHELL_ITEM = Com.guid("43826D1E-E718-42EE-BC55-A1E261C37BFE")

    # FILEOPENDIALOGOPTIONS
    FOS_OVERWRITEPROMPT  = 0x00000002_u32
    FOS_PICKFOLDERS      = 0x00000020_u32
    FOS_FORCEFILESYSTEM  = 0x00000040_u32
    FOS_ALLOWMULTISELECT = 0x00000200_u32
    FOS_PATHMUSTEXIST    = 0x00000800_u32
    FOS_FILEMUSTEXIST    = 0x00001000_u32

    SIGDN_FILESYSPATH = 0x80058000_u32

    # HRESULT_FROM_WIN32(ERROR_CANCELLED), the user closed the dialog
    CANCELLED = 0x800704C7_u32

    # IModalWindow (3) < IFileDialog (4-26) < IFileOpenDialog (27-28) / IFileSaveDialog
    SHOW                  =  3
    SET_FILE_TYPES        =  4
    SET_OPTIONS           =  9
    GET_OPTIONS           = 10
    SET_FOLDER            = 12
    SET_FILE_NAME         = 15
    SET_TITLE             = 17
    GET_RESULT            = 20
    SET_DEFAULT_EXTENSION = 22
    OPEN_GET_RESULTS      = 27

    # IShellItem
    ITEM_GET_DISPLAY_NAME = 5

    # IShellItemArray
    ARRAY_GET_COUNT   = 7
    ARRAY_GET_ITEM_AT = 8
  end
end
