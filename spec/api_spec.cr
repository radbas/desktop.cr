require "./spec_helper"

describe Api do
  describe ".parse" do
    it "reads a call, the payload as JSON text" do
      call = Api.parse(%({"id": 7, "action": "greet", "payload": {"name": "you"}})).as(Api::Posted)
      call.id.should eq(7)
      call.action.should eq("greet")
      call.body.should eq(%({"name":"you"}))
      call.raw.should be_false
    end

    it "takes a missing payload as null" do
      call = Api.parse(%({"id": 1, "action": "state"})).as(Api::Posted)
      call.body.should eq("null")
    end

    it "decodes bytes sent as base64" do
      call = Api.parse(%({"id": 1, "action": "save", "bytes": "AQID"})).as(Api::Posted)
      call.body.should eq(Bytes[1, 2, 3])
      Api.parse(%({"id": 2, "action": "save", "bytes": "%%"})).should eq({2_i64, "bytes aren't base64"})
    end

    it "reads whether the page fetches binary results" do
      Api.parse(%({"id": 1, "action": "a", "payload": 1, "raw": true})).as(Api::Posted).raw.should be_true
    end

    it "reads a cancel" do
      Api.parse(%({"cancel": 9})).should eq(Api::Cancel.new(9))
    end

    it "rejects what isn't a call" do
      Api.parse("nope").should eq({nil, "not JSON"})
      Api.parse(%({"id": 1,)).should eq({nil, "not JSON"})
      Api.parse("[1]").should eq({nil, "not an object"})
      Api.parse(%({"action": "x"})).should eq({nil, "no call id"})
      Api.parse(%({"id": "1", "action": "x"})).should eq({nil, "no call id"})
    end

    it "keeps the id of a call without an action, to answer it" do
      Api.parse(%({"id": 3, "action": 5})).should eq({3_i64, "expected __call(action: string, payload)"})
    end
  end

  describe ".reply_script" do
    it "passes a JSON result as a JS value" do
      reply = ApiRouter::Reply.new(%({"text":"a \\"b\\" </script>"}))
      Api.reply_script(4, reply).should eq(%(typeof __reply === 'function' && __reply(4, {"text":"a \\"b\\" </script>"})))
    end

    it "rejects with an error, never stashed" do
      reply = ApiRouter.new.error("nope")
      expected = %(typeof __reply === 'function' && __reply(4, {"error":true,"message":"nope"}, 3))
      Api.reply_script(4, reply, Api::Stash.new).should eq(expected)
    end

    it "resolves with a result that looks like an error" do
      reply = ApiRouter::Reply.new(%({"error":true,"message":"mine"}))
      Api.reply_script(4, reply).should eq(%(typeof __reply === 'function' && __reply(4, {"error":true,"message":"mine"})))
    end

    it "passes a binary result as base64, or the number to fetch it with" do
      reply = ApiRouter::Reply.new(Bytes[1, 2, 3])
      Api.reply_script(4, reply).should eq(%(typeof __reply === 'function' && __reply(4, "AQID", 1)))
      stash = Api::Stash.new
      Api.reply_script(5, reply, stash).should eq(%(typeof __reply === 'function' && __reply(5, 1, 2)))
      stash.take(1).should eq(Bytes[1, 2, 3])
    end

    it "stashes a large JSON result, if the page can get it from there" do
      json = %("#{"x" * WebView::LARGE_CALL}")
      reply = ApiRouter::Reply.new(json)
      Api.reply_script(4, reply).should contain("__reply(4, JSON.parse(")
      stash = Api::Stash.new
      Api.reply_script(5, reply, stash).should eq(%(typeof __reply === 'function' && __reply(5, 1, 2)))
      stash.take(1).should eq(json)
      small = ApiRouter::Reply.new(%({"a":1}))
      Api.reply_script(6, small, stash).should eq(%(typeof __reply === 'function' && __reply(6, {"a":1})))
    end
  end

  describe ".channel_script" do
    it "hands a message to the call's onMessage" do
      Api.channel_script(7, %({"n":1})).should eq(%(typeof __channel === 'function' && __channel(7, {"n":1})))
    end
  end

  describe ".message_script" do
    it "passes topic and payload as JS values" do
      Api.message_script("tick", {n: 1}).should eq(%(typeof __message === 'function' && __message("tick", {"n":1})))
    end
  end

  describe ".response" do
    it "answers JSON, errors with 500" do
      ok = Api.response(ApiRouter::Reply.new("1"), 0)
      {ok.status, ok.type, String.new(ok.body), ok.headers}.should eq({200, "application/json", "1", nil})
      Api.response(ApiRouter.new.error("nope"), 0).status.should eq(500)
    end

    it "answers bytes as they are" do
      response = Api.response(ApiRouter::Reply.new(Bytes[1, 2]), 0)
      {response.status, response.type, response.body}.should eq({200, "application/octet-stream", Bytes[1, 2]})
    end

    it "names the batch the page waits for" do
      Api.response(ApiRouter::Reply.new("1"), 3).headers.should eq({"X-Radbas-Batch" => "3"})
    end
  end

  describe ".js_json" do
    it "writes small values as JS literals" do
      Api.js_json(%({"text":"it's"})).should eq(%({"text":"it's"}))
    end

    it "parses large values with JSON.parse, escaped for the string literal" do
      text = "it's a\\b ä\u2028" + "x" * Api::JSON_PARSE_MIN
      Api.js_json(text.to_json).should eq("JSON.parse('\"it\\'s a\\\\\\\\b ä\u2028" + "x" * Api::JSON_PARSE_MIN + "\"')")
    end
  end

  describe ".batch_script" do
    it "runs each script on its own, in order, then reports the batch" do
      Api.batch_script(2, ["a()", "b()"]).should eq(<<-JS)
        try { a(); } catch (e) { setTimeout(() => { throw e; }); }
        try { b(); } catch (e) { setTimeout(() => { throw e; }); }
        typeof __batch === 'function' && __batch(2);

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
    outbox.take.should eq({1, ["a", "b"]})
    outbox.take.should eq({1, [] of String})
    outbox.push("c") { wakes += 1 }
    wakes.should eq(2)
    outbox.take.should eq({2, ["c"]})
  end

  it "tells a reply which batch to wait for" do
    outbox = Api::Outbox.new
    # nothing open: the next batch is the first one sure to reach the page
    mark = outbox.mark
    mark.should eq(1)
    outbox.since(mark).should eq(0)
    outbox.push("a") { }
    outbox.since(mark).should eq(1)
    outbox.take
    outbox.since(mark).should eq(1)
    # open when the call came in: that batch still goes out
    outbox.push("b") { }
    outbox.mark.should eq(2)
    outbox.since(outbox.mark).should eq(2)
  end

  it "drops everything once closed" do
    outbox = Api::Outbox.new
    outbox.push("a") { }
    outbox.close
    outbox.closed?.should be_true
    outbox.take[1].should be_empty
    woken = false
    outbox.push("b") { woken = true }
    woken.should be_false
    outbox.take[1].should be_empty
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
    taken = outbox.take[1]
    taken.size.should eq(1000)
    4.times do |thread|
      mine = taken.select(&.starts_with?("#{thread}:"))
      mine.should eq((0...250).map { |i| "#{thread}:#{i}" })
    end
    wakes.get.should eq(1)
  end
end

describe Api::Stash do
  it "gives each result back once" do
    stash = Api::Stash.new
    first = stash.put(Bytes[1])
    second = stash.put(Bytes[2])
    first.should_not eq(second)
    stash.take(second).should eq(Bytes[2])
    stash.take(second).should be_nil
    stash.take(first).should eq(Bytes[1])
    stash.size.should eq(0)
  end

  it "drops a result the page never took after KEEP" do
    stash = Api::Stash.new
    first = stash.put(Bytes[1])
    stash.put(Bytes[2], now: Time.instant + Api::Stash::KEEP + 1.second)
    stash.take(first).should be_nil
    stash.size.should eq(1)
  end
end
