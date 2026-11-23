require "./spec_helper"

describe Api do
  describe ".parse" do
    it "reads a call" do
      call = Api.parse(%({"id": 7, "action": "greet", "payload": {"name": "you"}})).as(Api::Call)
      call.id.should eq(7)
      call.action.should eq("greet")
      call.payload["name"].as_s.should eq("you")
    end

    it "takes a missing payload as null" do
      call = Api.parse(%({"id": 1, "action": "state"})).as(Api::Call)
      call.payload.raw.should be_nil
    end

    it "rejects what isn't a call" do
      Api.parse("nope").should eq({nil, "not JSON"})
      Api.parse("[1]").should eq({nil, "not an object"})
      Api.parse(%({"action": "x"})).should eq({nil, "no call id"})
      Api.parse(%({"id": "1", "action": "x"})).should eq({nil, "no call id"})
    end

    it "keeps the id of a call without an action, to answer it" do
      Api.parse(%({"id": 3, "action": 5})).should eq({3_i64, "expected __call(action: string, payload)"})
    end
  end

  describe ".reply_script" do
    it "passes the result as a JS literal" do
      result = JSON::Any.new({"text" => JSON::Any.new(%(a "b" </script>))})
      Api.reply_script(4, result).should eq(%(typeof __reply === 'function' && __reply(4, {"text":"a \\"b\\" </script>"})))
    end
  end
end
