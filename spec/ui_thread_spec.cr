require "./spec_helper"

# `view.run` keeps the main fiber inside the native event loop, it must never
# be resumed on another thread (see ui_thread.cr).
describe "ui thread" do
  it "stays on the UI thread across a blocking syscall" do
    thread = Thread.current
    RadbasView.ui_thread = thread
    begin
      # spans several monitor ticks, which would detach the scheduler
      Fiber.syscall { Thread.sleep(100.milliseconds) }
      Thread.current.should be(thread)
    ensure
      RadbasView.ui_thread = nil
    end
  end
end
