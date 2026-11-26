require "log"
require "./api"
require "./web_view"

module RadbasView
  # Asks the page before quitting, see `confirm_close` of `App.new`: a close
  # request from the OS (close button, Alt+F4, Cmd+Q, Dock "Quit") publishes
  # `TOPIC` instead of quitting, and the page quits with `win.close()` when
  # it's fine with it (`onCloseRequest` in `@radbas/view`). The page answers
  # right away that it's asking (`SEEN`); one that doesn't within `ANSWER`
  # (it hangs, or has no `onCloseRequest`) is closed anyway, so a broken
  # page can't keep the window open.
  class ClosePrompt
    TOPIC = "window/close"
    # the action the page calls once it got `TOPIC`
    SEEN   = "window/close_seen"
    ANSWER = 2.seconds

    Log = ::Log.for("app")

    # counts the requests, a late timeout of an earlier one does nothing
    @request = 0
    @seen = false

    def initialize(@view : WebView, @api : Api, @quit : Proc(Nil))
      @api.handle(SEEN, Nil) { seen }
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

    # the page got the request, it quits with `win.close()` if it wants to
    private def seen : Nil
      @seen = true
    end

    private def unanswered(number : Int32) : Nil
      return if @seen || number != @request
      Log.warn { "the page didn't answer the close request within #{ANSWER.total_seconds} s, quitting" }
      @quit.call
    end
  end
end
