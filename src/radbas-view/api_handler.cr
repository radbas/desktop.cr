require "json"

module RadbasView
  module ApiHandler
    abstract def call(payload : JSON::Any) : JSON::Any
  end

  # Expected failure in a handler, the message is passed on to JS as is.
  class ApiError < Exception
  end
end
