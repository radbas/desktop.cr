require "./spec_helper"

describe EventLoop::DispatchQueue do
  it "wakes only for the first block after a drain" do
    queue = EventLoop::DispatchQueue.new
    queue.push(-> { }).should be_true
    queue.push(-> { }).should be_false
    queue.drain
    queue.push(-> { }).should be_true
  end

  it "runs blocks in order" do
    queue = EventLoop::DispatchQueue.new
    ran = [] of Int32
    3.times { |i| queue.push(-> { ran << i; nil }) }
    queue.drain
    ran.should eq([0, 1, 2])
    queue.drain
    ran.should eq([0, 1, 2])
  end

  it "runs blocks pushed while draining in the next drain" do
    queue = EventLoop::DispatchQueue.new
    ran = [] of Symbol
    queue.push(-> do
      ran << :first
      queue.push(-> { ran << :nested; nil }).should be_true
      nil
    end)
    queue.drain
    ran.should eq([:first])
    queue.drain
    ran.should eq([:first, :nested])
  end

  it "logs a block that raises and runs the rest" do
    queue = EventLoop::DispatchQueue.new
    ran = false
    queue.push(-> { raise "boom" })
    queue.push(-> { ran = true; nil })
    Log.capture("webview") do |logs|
      queue.drain
      logs.check(:error, /dispatched block failed/)
    end
    ran.should be_true
  end

  it "accepts blocks from other threads" do
    queue = EventLoop::DispatchQueue.new
    count = Atomic(Int32).new(0)
    wakes = Atomic(Int32).new(0)
    context = Fiber::ExecutionContext::Parallel.new("pushers", 4)
    done = Channel(Nil).new
    4.times do
      context.spawn do
        250.times { wakes.add(1) if queue.push(-> { count.add(1); nil }) }
        done.send(nil)
      end
    end
    4.times { done.receive }
    wakes.get.should eq(1)
    queue.drain
    count.get.should eq(1000)
  end
end

describe "WebView.bridge" do
  it "calls the page's side with the post function and the config" do
    script = WebView.bridge("(message) => send(message)", "radbas://app/")
    script.should start_with("(#{WebView::BRIDGE})((message) => send(message), {")
    script.should end_with("});")
    script.should contain("window.__call = ")
    config = JSON.parse(script[script.rindex!(", {") + 2..-3])
    config.should eq(JSON.parse(<<-JSON))
      {
        "origin": "radbas://app/", "shared": false, "ipcPath": "#{WebView::IPC_PATH}",
        "largeCall": #{WebView::LARGE_CALL}, "resultAction": "#{WebView::RESULT_ACTION}", "ready": "#{WebView::READY}",
        "page": "#{WebView::PAGE}",
        "sharedSend": "#{WebView::SHARED_SEND}", "sharedFilled": "#{WebView::SHARED_FILLED}"
      }
      JSON
  end

  it "embeds the function without the file's final semicolon, it's called in parentheses" do
    WebView::BRIDGE.should end_with("}")
  end

  it "has no origin when calls can't use fetch, shared buffers only when asked to" do
    WebView.bridge("post", nil).should contain(%("origin":null,"shared":false))
    WebView.bridge("post", "https://radbas.localhost/", shared: true).should contain(%("shared":true))
  end
end

describe "WebView.parse_shared" do
  it "is a call to send, with its body size and the rest as the action" do
    WebView.parse_shared("__send 12 1 4096 files/save as").should eq(
      WebView::SharedSend.new(12, true, 4096, "files/save as"))
    WebView.parse_shared("__send 3 0 0 greet").should eq(WebView::SharedSend.new(3, false, 0, "greet"))
  end

  it "is a filled body" do
    WebView.parse_shared("__filled 12").should eq(WebView::SharedFilled.new(12))
  end

  it "is nil for anything else" do
    WebView.parse_shared(%({"id":1,"action":"greet","payload":null})).should be_nil
    WebView.parse_shared(WebView::READY).should be_nil
    WebView.parse_shared("__send 12 1 4096").should be_nil
    WebView.parse_shared("__send x 1 4096 greet").should be_nil
    WebView.parse_shared("__send 12 1 -1 greet").should be_nil
    WebView.parse_shared("__filled").should be_nil
    WebView.parse_shared("__filled 1 2").should be_nil
  end
end

describe "WebView.ipc_call" do
  it "is the id and the decoded action of a call" do
    WebView.ipc_call("/__ipc/12/greet").should eq({12_i64, "greet"})
    WebView.ipc_call("/__ipc/3/dialog%2Fopen").should eq({3_i64, "dialog/open"})
  end

  it "is nil without an id or an action" do
    WebView.ipc_call("/__ipc/greet").should be_nil
    WebView.ipc_call("/__ipc/x/greet").should be_nil
    WebView.ipc_call("/__ipc/1/").should be_nil
  end

  it "tells calls from files" do
    WebView.ipc?("/__ipc/1/greet").should be_true
    WebView.ipc?("/index.html").should be_false
    WebView.ipc?("/assets/__ipc/x").should be_false
  end
end

describe "WebView.resource" do
  files = {
    "index.html"         => "<html></html>".to_slice,
    "assets/app-1a2b.js" => "go()".to_slice,
    "style.css"          => "body{}".to_slice,
    "my file.txt"        => "hi".to_slice,
    "img/dot.png"        => Bytes[0x89, 0x50, 0x4E, 0x47, 0xFF],
  }

  it "serves files with their type" do
    WebView.resource(files, "/assets/app-1a2b.js").should eq(WebView::Resource.new(200, "application/javascript", "go()".to_slice))
    WebView.resource(files, "/style.css").type.should eq("text/css")
    WebView.resource(files, "/index.html").type.should eq("text/html")
  end

  it "serves binary files as they are" do
    WebView.resource(files, "/img/dot.png").should eq(WebView::Resource.new(200, "image/png", Bytes[0x89, 0x50, 0x4E, 0x47, 0xFF]))
  end

  it "serves index.html for the root" do
    WebView.resource(files, "/").body.should eq("<html></html>".to_slice)
    WebView.resource(files, "").body.should eq("<html></html>".to_slice)
  end

  it "decodes the path" do
    WebView.resource(files, "/my%20file.txt").body.should eq("hi".to_slice)
  end

  it "answers 404 for unknown files" do
    WebView.resource(files, "/nope.js").should eq(WebView::Resource.new(404, "text/plain", "nope.js not found".to_slice))
  end
end

describe "WebView.origin" do
  it "keeps scheme, host and port" do
    WebView.origin("radbas://app/index.html").should eq("radbas://app/")
    WebView.origin("https://radbas.localhost/assets/app.js").should eq("https://radbas.localhost/")
    WebView.origin("http://localhost:5173/x?y=1#z").should eq("http://localhost:5173/")
  end

  it "ends with a slash, so another port isn't a prefix match" do
    "http://localhost:51730/".starts_with?(WebView.origin("http://localhost:5173")).should be_false
  end
end

describe WebView::Resource do
  it "carries its type and no caching, then its own headers" do
    resource = WebView::Resource.new(200, "application/json", Bytes.empty, {"X-Radbas-Batch" => "2"})
    resource.header_fields.should eq({"Content-Type" => "application/json", "Cache-Control" => "no-store", "X-Radbas-Batch" => "2"})
  end

  it "has the reason phrase of its status" do
    WebView::Resource.text(405, "").reason.should eq("Method Not Allowed")
    WebView::Resource.text(599, "").reason.should eq("Error")
  end
end

describe "WebView.read_body" do
  it "joins the chunks until the block gives 0" do
    counts = [] of Int32
    body = WebView.read_body do |buffer|
      count = {buffer.size, buffer.size, 2, 0}[counts.size]
      buffer[0, count].fill(counts.size.to_u8)
      counts << count
      count
    end
    body.size.should eq(counts[0] * 2 + 2)
    {body[0], body[counts[0]], body[-1]}.should eq({0_u8, 1_u8, 2_u8})
  end
end
