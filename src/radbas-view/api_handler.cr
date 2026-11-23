require "json"

module RadbasView
  module ApiHandler
    abstract def call(payload : JSON::Any) : JSON::Any
  end

  # Where and when a handler runs, `mode:` of `App#handle` / `Api#handle`.
  # Symbols work: `app.handle("slow", mode: :async) { ... }`
  enum HandlerMode
    # On the UI thread, inside the call from JS, blocking the UI while it
    # runs. Keep it short. Anything touching the view or `NativeWindow` must
    # be sync or deferred.
    Sync
    # On a worker thread, the UI stays responsive. Must not touch the view or
    # `NativeWindow`; use `Api#publish` for side effects (thread safe).
    Async
    # On the UI thread, but after the call from JS returned (via
    # `WebView#dispatch`). For handlers that open modal UI such as
    # `NativeWindow#open_dialog`: a nested event loop inside the web view's
    # message callback isn't safe (WebView2 forbids it).
    Deferred
  end

  # Expected failure in a handler, the message is passed on to JS as is.
  class ApiError < Exception
  end
end
