module Radbas::Desktop
  # :nodoc: the thread the program started on, see below. Specs swap it.
  class_property! ui_thread : Thread

  # :nodoc: whether the caller runs on the UI thread
  def self.on_ui_thread? : Bool
    Thread.current.same?(ui_thread)
  end
end

# Set while this file loads, before any of the app's code runs: on the main
# thread, which `App#run` requires (AppKit only works there).
Radbas::Desktop.ui_thread = Thread.current

# The UI thread runs the event loop and the sync handlers on the main fiber,
# with native frames (`EventLoop#run` → C → callback) on its stack. If the
# monitor thread detached its scheduler during a blocking syscall (e.g.
# `File.open` in a sync handler), the fiber, native frames included, would
# resume on another thread and AppKit / GTK / WebView2 crash. On the UI thread
# a syscall simply blocks, which costs nothing: it doesn't run other fibers
# while inside the event loop anyway.
{% if Fiber.class.has_method?(:syscall) %}
  def Fiber.syscall(&)
    if Thread.current.same?(Radbas::Desktop.ui_thread?)
      yield
    else
      previous_def { yield }
    end
  end
{% end %}
