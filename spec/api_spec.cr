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

  describe ".message_script" do
    it "passes topic and payload as JS literals" do
      Api.message_script("tick", {n: 1}).should eq(%(typeof __message === 'function' && __message("tick", {"n":1})))
    end
  end

  describe ".batch_script" do
    it "runs each script on its own, in order" do
      Api.batch_script(["a()", "b()"]).should eq(<<-JS)
        try { a(); } catch (e) { setTimeout(() => { throw e; }); }
        try { b(); } catch (e) { setTimeout(() => { throw e; }); }

        JS
    end
  end
end

describe Api::Outbox do
  it "asks for a flush only for the first script since the last take" do
    outbox = Api::Outbox.new
    wakes = 0
    outbox.push("a") { wakes += 1 }
    outbox.push("b") { wakes += 1 }
    wakes.should eq(1)
    outbox.take.should eq(["a", "b"])
    outbox.take.should be_empty
    outbox.push("c") { wakes += 1 }
    wakes.should eq(2)
  end

  it "drops everything once closed" do
    outbox = Api::Outbox.new
    outbox.push("a") { }
    outbox.close
    outbox.closed?.should be_true
    outbox.take.should be_empty
    woken = false
    outbox.push("b") { woken = true }
    woken.should be_false
    outbox.take.should be_empty
  end

  it "loses nothing pushed from several threads" do
    outbox = Api::Outbox.new
    wakes = Atomic(Int32).new(0)
    context = Fiber::ExecutionContext::Parallel.new("outbox-spec", 4)
    done = Channel(Nil).new
    4.times do |thread|
      context.spawn do
        250.times { |i| outbox.push("#{thread}:#{i}") { wakes.add(1) } }
        done.send(nil)
      end
    end
    4.times { done.receive }
    taken = outbox.take
    taken.size.should eq(1000)
    4.times do |thread|
      mine = taken.select(&.starts_with?("#{thread}:"))
      mine.should eq((0...250).map { |i| "#{thread}:#{i}" })
    end
    wakes.get.should eq(1)
  end
end
