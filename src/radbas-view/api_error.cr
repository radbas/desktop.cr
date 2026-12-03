module RadbasView
  # Where and when a handler runs, `mode:` of `App#handle`.
  # Symbols work: `app.handle("slow", Nil, mode: :async) { ... }`
  enum HandlerMode
    # On the UI thread, in the order the calls arrived, blocking the UI while
    # it runs: keep it short. Anything touching a window must be sync,
    # `App#open_window` too. Runs from the UI queue (`EventLoop#dispatch`),
    # never inside the web view's message callback, so it may open modal UI
    # such as `Window#open_dialog`.
    Sync
    # On a worker thread, the UI stays responsive. Must not touch a window;
    # use `publish` (`App`, `Window`) for side effects, and `Window#focus`,
    # `#close` and `#request_close` (all thread safe).
    Async
  end

  # Expected failure in a handler, the message is passed on to JS as is.
  class ApiError < Exception
  end
end
