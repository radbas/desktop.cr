require "./spec_helper"

private record Point, x : Int32, y : Int32 do
  include JSON::Serializable
end

describe ApiRouter do
  router = ApiRouter.new
  router.register("echo", JSON::Any) { |payload| payload }
  router.register("inc", JSON::Any, mode: :async) { |payload| payload.as_i + 1 }
  router.register("fail", Nil) { raise ApiError.new("nope") }
  router.register("crash", Nil) { raise "boom" }
  router.register("greet", String) { |name| "hi #{name}" }
  router.register("move", Point, mode: :async) { |point| Point.new(point.x + 1, point.y) }
  router.register("size", Bytes, &.size)
  router.register("bytes", Int32) { |size| Bytes.new(size, 7_u8) }

  it "refuses a second handler for a name" do
    expect_raises(ArgumentError, "a handler for 'echo' is registered already") do
      router.register("echo", String) { |text| text }
    end
    router.call("echo", %("a")).body.should eq(%("a"))
  end

  it "hands any JSON to a JSON::Any handler" do
    router.call("echo", %({"a":[1,"b"]})).body.should eq(%({"a":[1,"b"]}))
    router.call("inc", "1").body.should eq("2")
  end

  it "parses the payload of a typed handler into its type and returns JSON" do
    router.call("greet", %("you")).body.should eq(%("hi you"))
    router.call("move", %({"x": 1, "y": 2})).body.should eq(%({"x":2,"y":2}))
  end

  it "hands the call to a block that takes it" do
    sent = [] of String
    router.register("progress", Int32) do |count, call|
      count.times { |i| call.emit(i) }
      call.id
    end
    call = Call.new(5, ->(json : String) { sent << json; nil })
    router.call("progress", "2", call).body.should eq("5")
    sent.should eq(["0", "1"])
  end

  it "passes bytes through as they are" do
    router.call("size", Bytes[1, 2, 3]).body.should eq("3")
    router.call("bytes", "2").body.should eq(Bytes[7, 7])
  end

  it "refuses a payload of the wrong kind before the handler runs" do
    router.call("greet", "5").should eq(router.error(%(invalid payload for 'greet': Expected String but was Int at line 1, column 1)))
    router.call("move", %({"x": 1})).error.should be_true
    router.call("size", "1").should eq(router.error("'size' expects bytes, not JSON"))
    router.call("greet", Bytes[1]).should eq(router.error("'greet' expects JSON, not bytes"))
    router.call("echo", Bytes[1]).should eq(router.error("'echo' expects JSON, not bytes"))
  end

  it "knows the mode of each route" do
    router.mode("inc").should eq(HandlerMode::Async)
    router.mode("move").should eq(HandlerMode::Async)
    router.mode("echo").should eq(HandlerMode::Sync)
    router.mode("missing").should eq(HandlerMode::Sync)
  end

  it "returns an error for unknown actions" do
    reply = router.call("missing", "null")
    reply.error.should be_true
    reply.body.should eq(%({"error":true,"message":"handler for 'missing' not found"}))
  end

  it "passes ApiError messages through" do
    router.call("fail", "null").body.should eq(%({"error":true,"message":"nope"}))
  end

  it "turns unexpected exceptions into errors" do
    Log.capture("api") do |logs|
      reply = router.call("crash", "null")
      reply.should eq(router.error("boom"))
      logs.check(:error, "error in 'crash'")
      logs.entry.exception.try(&.message).should eq("boom")
    end
  end
end

describe Call do
  it "takes no messages once done" do
    sent = [] of String
    call = Call.new(1, ->(json : String) { sent << json; nil })
    call.emit("a")
    call.done
    call.emit("b")
    sent.should eq([%("a")])
  end
end

describe Call do
  it "is cancelled once the request it came with is gone" do
    gone = false
    call = Call.new(1, nil, -> { gone })
    call.cancelled?.should be_false
    gone = true
    call.cancelled?.should be_true
  end
end
