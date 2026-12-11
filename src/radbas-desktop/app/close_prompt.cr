require "log"
require "../bridge/api"
require "../web_view"

module Radbas::Desktop
  # :nodoc:
  #
  # Asks a window's page before it closes, see `confirm_close` of `App.new`
  # and `App#open_window`: a close request (close button, Alt+F4, Cmd+W, and
  # for every window on quit: Cmd+Q, Dock "Quit", `App#quit`) publishes `TOPIC`
  # to that page instead of closing, and the page closes it with
  # `win.close()` when it's fine with it (`onCloseRequest` in
  # `@radbas/desktop`). The page answers right away that it's asking (`SEEN`);
  # one that doesn't within `ANSWER` (it hangs, or has no `onCloseRequest`)
  # is closed anyway, so a broken page can't keep its window open.
  class ClosePrompt
    TOPIC = "window/close"
    # the action the page calls once it got `TOPIC`, see `WindowHandler`
    SEEN   = "window/close_seen"
    ANSWER = 2.seconds

    Log = ::Log.for("app")

    # counts the requests, a late timeout of an earlier one does nothing
    @request = 0
    @seen = false

    # *close*: closes the window without asking
    def initialize(@view : WebView, @api : Api, @close : Proc(Nil))
    end

    # `WebView#on_close_request`, UI thread
    def request : Nil
      @request += 1
      @seen = false
      number = @request
      @api.publish(TOPIC, nil)
      # the UI thread is blocked inside C, plain `spawn` wouldn't run
      Fiber::ExecutionContext::Isolated.new("close") do
        sleep ANSWER
        @view.dispatch { unanswered(number) }
      end
    end

    # The page got the request, it closes the window with `win.close()` if
    # it wants to. UI thread.
    def seen : Nil
      @seen = true
    end

    private def unanswered(number : Int32) : Nil
      return if @seen || number != @request || @view.closed?
      Log.warn { "the page didn't answer the close request within #{ANSWER.total_seconds} s, closing" }
      @close.call
    end
  end
end
