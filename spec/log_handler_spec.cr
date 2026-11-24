require "./spec_helper"

describe LogHandler do
  handler = LogHandler.new

  it "logs page messages with their level" do
    Log.capture("view") do |logs|
      handler.call(LogHandler::Entry.from_json(%({"level": "warn", "message": "careful"})))
      handler.call(LogHandler::Entry.from_json(%({"level": "nonsense", "message": "boom"})))
      handler.call(LogHandler::Entry.from_json(%({"message": "no level"})))
      logs.next(:warn, "careful")
      logs.next(:error, "boom")
      logs.next(:error, "no level")
    end
  end

  it "truncates long messages" do
    Log.capture("view") do |logs|
      handler.call(LogHandler::Entry.new("x" * (LogHandler::MAX_MESSAGE + 1)))
      logs.next(:error, "#{"x" * LogHandler::MAX_MESSAGE}… (truncated)")
    end
  end

  it "needs a message" do
    expect_raises(JSON::SerializableError) { LogHandler::Entry.from_json(%({"level": "info"})) }
  end
end
