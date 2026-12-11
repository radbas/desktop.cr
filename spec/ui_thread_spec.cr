require "./spec_helper"

# The UI fiber runs inside the native event loop, it must never be resumed on
# another thread (see ui_thread.cr).
describe "ui thread" do
  it "is the thread the program started on" do
    # specs run on the main fiber of the main thread
    Radbas::Desktop.ui_thread.should be(Thread.current)
  end

  it "stays on the UI thread across a blocking syscall" do
    thread = Thread.current
    previous = Radbas::Desktop.ui_thread
    Radbas::Desktop.ui_thread = thread
    begin
      # spans several monitor ticks, which would detach the scheduler
      Fiber.syscall { Thread.sleep(100.milliseconds) }
      Thread.current.should be(thread)
    ensure
      Radbas::Desktop.ui_thread = previous
    end
  end
end
