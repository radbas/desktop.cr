module RadbasView
  # :nodoc: set by `App#run`
  class_property ui_thread : Thread?
end

# `view.run` keeps the main fiber inside the native event loop. If the monitor
# thread detached its scheduler during a blocking syscall (e.g. `File.open` in
# a sync handler), the fiber, native frames included, would resume on another
# thread and AppKit / GTK / WebView2 crash. On the UI thread a syscall simply
# blocks, which costs nothing: the UI thread doesn't run other fibers while
# inside `view.run` anyway.
{% if Fiber.class.has_method?(:syscall) %}
  def Fiber.syscall(&)
    if Thread.current.same?(RadbasView.ui_thread)
      yield
    else
      previous_def { yield }
    end
  end
{% end %}
