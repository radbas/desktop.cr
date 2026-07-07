require "../api_handler"
require "../win32"
require "webview"

class WindowHandler
  include ApiHandler

  # native window handle
  def initialize(@view : Webview::Webview)
  end

  def call(payload : JSON::Any) : JSON::Any
    action = payload.as_s

    if action == "drag"
      User32.ReleaseCapture
      User32.SendMessageW(
        @view.window,
        User32::WM_NCLBUTTONDOWN,
        User32::HTCAPTION,
        0
      )
    end

    if action == "minmax"
      # User32.SendMessageW(
      #   @view.window,
      #   User32::WM_NCLBUTTONDBLCLK,
      #   User32::HTCAPTION,
      #   0
      # )
      if User32.IsZoomed(@view.window) != 0
        User32.ShowWindow(@view.window, User32::SW_RESTORE)
      else
        User32.ShowWindow(@view.window, User32::SW_MAXIMIZE)
      end
    end

    if action == "minimize"
      User32.ShowWindow(@view.window, User32::SW_MINIMIZE)
    end

    if action == "maximize"
      User32.ShowWindow(@view.window, User32::SW_MAXIMIZE)
    end

    if action == "close"
      User32.SendMessageW(
        @view.window,
        User32::WM_CLOSE,
        0,
        0
      )
    end

    JSON::Any.new(nil)
  end
end
