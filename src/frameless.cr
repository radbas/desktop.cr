require "./win32"

module Frameless
  extend self

  @@proc : Proc(Void*, UInt32, UInt64, Int64, UInt64, UInt64, Int64)?

  private def colorref(r : UInt8, g : UInt8, b : UInt8) : UInt32
    r.to_u32 | (g.to_u32 << 8) | (b.to_u32 << 16)
  end

  def enable(hwnd : Void*)
    # margins = Dwm::MARGINS.new(
    #   cxLeftWidth: -1,
    #   cxRightWidth: -1,
    #   cyTopHeight: -1,
    #   cyBottomHeight: -1
    # )
    # Dwm.DwmExtendFrameIntoClientArea(hwnd, pointerof(margins))

    color = colorref(46, 52, 64)

    Dwm.DwmSetWindowAttribute(
      hwnd,
      Dwm::DWMWA_CAPTION_COLOR,
      pointerof(color),
      sizeof(UInt32)
    )

    # bytes = {{ read_file "./src/assets/app.ico" }}.to_slice

    @@proc = ->(hwnd : Void*, msg : UInt32, w : UInt64, l : Int64, id : UInt64, data : UInt64) : Int64 {
      # case msg
      # when User32::WM_NCCALCSIZE
      #   return 0_i64 unless w == 0
      # end
      Comctl32.DefSubclassProc(hwnd, msg, w, l)
    }

    Comctl32.SetWindowSubclass(hwnd, @@proc.not_nil!.pointer, 1, 0_u64)
  end
end
