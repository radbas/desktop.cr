module ApiHandler
  abstract def call(payload : JSON::Any) : JSON::Any
end
