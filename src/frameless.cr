require "./win32"

module Frameless
  extend self

  @@proc : Proc(Void*, UInt32, UInt64, Int64, UInt64, UInt64, Int64)?

  def enable(hwnd : Void*)
    style = User32.GetWindowLongPtrW(hwnd, User32::GWL_STYLE)
    puts "WS_THICKFRAME: #{(style & User32::WS_THICKFRAME) != 0}"
    puts "WS_CAPTION:    #{(style & User32::WS_CAPTION) != 0}"
    puts "WS_POPUP:      #{(style & User32::WS_POPUP) != 0}"
    puts "WS_BORDER:    #{(style & User32::WS_BORDER) != 0}"
    puts "WS_DLGFRAME:    #{(style & User32::WS_DLGFRAME) != 0}"

    puts User32.GetWindowLongPtrW(hwnd, User32::GWL_EXSTYLE)

    # User32.SetWindowLongPtrW(hwnd, User32::GWL_STYLE, style)

    margins = Dwm::MARGINS.new(
      cxLeftWidth: -1,
      cxRightWidth: -1,
      cyTopHeight: -1,
      cyBottomHeight: -1
    )
    Dwm.DwmExtendFrameIntoClientArea(hwnd, pointerof(margins))

    @@proc = ->(hwnd : Void*, msg : UInt32, w : UInt64, l : Int64, id : UInt64, data : UInt64) : Int64 {
      case msg
      when User32::WM_NCCALCSIZE
        return 0_i64 unless w == 0
      when User32::WM_NCHITTEST
        pp "WM_NCHITTEST"
      end
      Comctl32.DefSubclassProc(hwnd, msg, w, l)
    }

    Comctl32.SetWindowSubclass(hwnd, @@proc.not_nil!.pointer, 1, 0_u64)
  end
end
