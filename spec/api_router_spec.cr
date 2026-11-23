require "./spec_helper"

private class EchoHandler
  include ApiHandler

  def call(payload : JSON::Any) : JSON::Any
    payload
  end
end

describe ApiRouter do
  router = ApiRouter.new
  router.register("echo", EchoHandler.new)
  router.register("proc", ->(payload : JSON::Any) { JSON::Any.new(payload.as_i + 1) }, mode: :async)
  router.register("fail", ->(_payload : JSON::Any) : JSON::Any { raise ApiError.new("nope") })
  router.register("crash", ->(_payload : JSON::Any) : JSON::Any { raise "boom" })

  it "calls handlers and procs" do
    router.call("echo", JSON::Any.new("hi")).as_s.should eq("hi")
    router.call("proc", JSON::Any.new(1_i64)).as_i.should eq(2)
  end

  it "knows the mode of each route" do
    deferred = ApiRouter.new
    deferred.register("dialog", EchoHandler.new, :deferred)
    deferred.mode("dialog").should eq(HandlerMode::Deferred)
    router.mode("proc").should eq(HandlerMode::Async)
    router.mode("echo").should eq(HandlerMode::Sync)
    router.mode("missing").should eq(HandlerMode::Sync)
  end

  it "returns an error for unknown actions" do
    result = router.call("missing", JSON::Any.new(nil))
    result["error"].as_bool.should be_true
    result["message"].as_s.should eq("handler for 'missing' not found")
  end

  it "passes ApiError messages through" do
    router.call("fail", JSON::Any.new(nil))["message"].as_s.should eq("nope")
  end

  it "turns unexpected exceptions into errors" do
    Log.capture("api") do |logs|
      result = router.call("crash", JSON::Any.new(nil))
      result["error"].as_bool.should be_true
      result["message"].as_s.should eq("boom")
      logs.check(:error, "error in 'crash'")
      logs.entry.exception.try(&.message).should eq("boom")
    end
  end
end
