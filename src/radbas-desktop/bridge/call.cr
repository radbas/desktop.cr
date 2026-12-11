require "json"

module Radbas::Desktop
  # The call a handler runs for, the optional second block parameter of a
  # typed handler (`App#handle`): the window it came from, messages to the
  # page's `onMessage` for this call, and whether the page gave up on it.
  #
  # ```
  # app.handle("export", String, mode: :async) do |path, call|
  #   rows.each_with_index do |row, i|
  #     return nil if call.cancelled?
  #     call.emit(i) # call('export', path, { onMessage }) in the page
  #     write(path, row)
  #   end
  #   rows.size
  # end
  # ```
  class Call
    # the page's id for the call
    getter id : Int64

    @cancelled = Atomic(Bool).new(false)
    @done = Atomic(Bool).new(false)

    # *send* gets each message as JSON text. *gone*: whether the page gave
    # up on it some other way (the request it came with was stopped), asked
    # by `cancelled?` from any thread. *window*: where the page is.
    def initialize(@id : Int64, @send : Proc(String, Nil)? = nil, @gone : Proc(Bool)? = nil, *,
                   @window : Window? = nil)
    end

    # The window whose page made the call: `publish` to it, open a dialog
    # over it, close it. Sync handlers only, apart from `Window#publish`,
    # `#focus`, `#close` and `#request_close`, which are thread safe.
    def window : Window
      @window || raise "the call has no window"
    end

    # Sends *data* (`to_json`) to the call's `onMessage` in the page. Messages
    # arrive in order and before the result. Safe from any thread. Does
    # nothing once the handler has returned.
    def emit(data) : Nil
      return if @done.get
      @send.try &.call(data.to_json)
    end

    # True once the page aborted the call (`signal` of `call()`) or went
    # away. The page doesn't wait for the result any more, the handler may
    # stop early. Safe from any thread.
    def cancelled? : Bool
      @cancelled.get || @gone.try(&.call) || false
    end

    protected def cancel : Nil
      @cancelled.set(true)
    end

    protected def done : Nil
      @done.set(true)
    end
  end
end
