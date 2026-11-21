require "./spec_helper"

describe LogHandler do
  handler = LogHandler.new

  it "logs page messages with their level" do
    Log.capture("view") do |logs|
      handler.call(JSON.parse(%({"level": "warn", "message": "careful"})))
      handler.call(JSON.parse(%({"level": "nonsense", "message": "boom"})))
      logs.next(:warn, "careful")
      logs.next(:error, "boom")
    end
  end

  it "truncates long messages" do
    Log.capture("view") do |logs|
      handler.call(JSON::Any.new({"message" => JSON::Any.new("x" * (LogHandler::MAX_MESSAGE + 1))}))
      logs.next(:error, "#{"x" * LogHandler::MAX_MESSAGE}… (truncated)")
    end
  end

  it "raises for malformed payloads" do
    expect_raises(ApiError) { handler.call(JSON.parse(%({"level": "info"}))) }
    expect_raises(ApiError) { handler.call(JSON::Any.new("just a string")) }
  end
end
