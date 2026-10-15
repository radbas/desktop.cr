require "./spec_helper"

describe FileHandler do
  handler = FileHandler.new({
    "app.js"    => "console.log(1)",
    "style.css" => "body{}",
    "data.bin"  => "raw",
  })

  it "returns data and mime type" do
    result = handler.call(JSON::Any.new("app.js"))
    result["data"].as_s.should eq("console.log(1)")
    result["type"].as_s.should start_with("application/javascript")
  end

  it "falls back to octet-stream for unknown extensions" do
    handler.call(JSON::Any.new("data.bin"))["type"].as_s.should eq("application/octet-stream")
  end

  it "raises for unknown files" do
    expect_raises(ApiError, "file 'missing.js' not found") do
      handler.call(JSON::Any.new("missing.js"))
    end
  end

  it "raises for non-string payloads" do
    expect_raises(ApiError) { handler.call(JSON::Any.new(nil)) }
  end
end
