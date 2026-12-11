require "log"
require "./event_loop/ui_thread"

module Radbas::Desktop
  # :nodoc:
  #
  # The UI thread's event loop, one per process: it initializes the toolkit,
  # runs until `terminate`, and runs `dispatch`ed blocks on the UI thread.
  # Every `WebView` (one per window) lives in it. Start it with `start` before
  # the first `WebView`.
  #
  # Platform files implement:
  #   initialize          init the toolkit, raises `Error`
  #   run                 runs until `terminate`
  #   terminate           ends `run`, safe from any thread
  #   destroy             after `run`: runs what's still queued, lets go of the toolkit
  #   wake                private, make the UI thread call `drain` soon, from any thread
  #   self.app_id=(id)    protected, before `initialize` (Linux only, a no-op elsewhere)
  #   install_menu(app_name)  application menu, once (macOS only, a no-op elsewhere)
  #   self.alert(title, message)  modal error dialog, works without a window or a running loop
  # and call `drain` from the wake callback, `quit_requested` when the OS asks
  # the app to quit (macOS) and `reopen` when the user asks for a window
  # (macOS, Dock icon with no window open).
  class EventLoop
    class Error < Exception
    end

    Log = ::Log.for("webview")

    # Procs to run on the UI thread. Only the first push after a `drain`
    # needs to wake the UI thread, later ones run in the same `drain`.
    class DispatchQueue
      @queue = Deque(Proc(Nil)).new
      @lock = Mutex.new

      # Adds *block*, true if the UI thread has to be woken.
      def push(block : Proc(Nil)) : Bool
        @lock.synchronize do
          @queue << block
          @queue.size == 1
        end
      end

      # Runs everything pushed so far, in order. Blocks pushed meanwhile run
      # in the next `drain`. Nothing raises out of it.
      def drain : Nil
        blocks = @lock.synchronize do
          taken = @queue
          @queue = Deque(Proc(Nil)).new
          taken
        end
        blocks.each do |block|
          block.call
        rescue ex
          Log.error(exception: ex) { "dispatched block failed" } rescue nil
        end
      end
    end

    @@instance : EventLoop?

    # Called instead of quitting when the OS asks the app to quit (Cmd+Q,
    # Dock "Quit", logout on macOS). Without it, `terminate`.
    property on_quit_request : Proc(Nil)?

    # Called when the user asks for a window while none is open (a click on
    # the Dock icon on macOS).
    property on_reopen : Proc(Nil)?

    @queue = DispatchQueue.new
    @destroyed = false

    # The process's event loop, created on the first call. UI thread only.
    # *app_id*: the app's id, set before the toolkit starts.
    def self.start(app_id : String) : EventLoop
      unless Thread.current.same?(Radbas::Desktop.ui_thread)
        raise Error.new("the event loop has to start on the main thread")
      end
      @@instance ||= begin
        self.app_id = app_id
        new
      end
    end

    # The event loop, nil before `start`.
    def self.instance? : EventLoop?
      @@instance
    end

    def self.instance : EventLoop
      @@instance || raise Error.new("no event loop, call EventLoop.start first")
    end

    # Runs *block* on the UI thread, soon. Safe to call from any thread,
    # nothing may raise out of *block* (it's logged). Does nothing once the
    # loop is destroyed.
    def dispatch(&block : ->) : Nil
      return if @destroyed
      wake if @queue.push(block)
    end

    # :nodoc: platform code calls it on the UI thread after `wake`
    def drain : Nil
      @queue.drain
    end

    # Platform code calls it when the OS asks the app to quit.
    protected def quit_requested : Nil
      handler = @on_quit_request || return terminate
      handler.call
    rescue ex
      Log.error(exception: ex) { "quit request failed, quitting" } rescue nil
      terminate rescue nil
    end

    # Platform code calls it when the user asks for a window while none is open.
    protected def reopen : Nil
      @on_reopen.try &.call
    rescue ex
      Log.error(exception: ex) { "reopen failed" } rescue nil
    end
  end
end

{% if flag?(:windows) %}
  require "./event_loop/win32"
{% elsif flag?(:darwin) %}
  require "./event_loop/cocoa"
{% elsif flag?(:linux) %}
  require "./event_loop/gtk"
{% else %}
  {% raise "radbas-desktop: no event loop for this platform" %}
{% end %}
