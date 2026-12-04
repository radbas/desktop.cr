require "./spec_helper"

describe Window do
  it "accepts labels that make file names" do
    {"main", "settings", "notes-2", "a_b", "X"}.each { |label| Window.valid_label?(label).should be_true }
  end

  it "refuses other labels" do
    {"", "a b", "a/b", "../x", "a:b", "ä", "a.b"}.each { |label| Window.valid_label?(label).should be_false }
  end
end

describe "App.page_location" do
  it "opens index.html of the embedded page by default" do
    App.page_location(nil, nil).should eq({nil, "index.html"})
    App.page_location("", nil).should eq({nil, "index.html"})
  end

  it "keeps query and hash" do
    App.page_location("index.html#/settings", nil).should eq({nil, "index.html#/settings"})
    App.page_location("/settings.html?tab=2", nil).should eq({nil, "settings.html?tab=2"})
  end

  it "resolves paths on the dev server, which keeps its own start page" do
    App.page_location(nil, "http://localhost:5173").should eq({"http://localhost:5173", "index.html"})
    App.page_location("settings.html", "http://localhost:5173/").should eq({"http://localhost:5173/settings.html", "settings.html"})
    App.page_location("index.html#/a", "http://127.0.0.1:9/index.html").should eq({"http://127.0.0.1:9/index.html#/a", "index.html#/a"})
  end

  it "refuses anything that isn't a path of the page" do
    {"https://example.com/", "//example.com/x", "file:///etc/passwd", "javascript:alert(1)"}.each do |path|
      expect_raises(ArgumentError) { App.page_location(path, nil) }
    end
  end
end

describe WindowHandler::OpenOptions do
  it "reads the page's options" do
    options = WindowHandler::OpenOptions.from_json(<<-JSON)
      {"label": "settings", "path": "index.html#/settings", "title": "Settings", "size": [400, 300],
       "minSize": [200, 100], "frameless": false, "fixedSize": true, "onTop": true, "firstMouse": false,
       "color": [1, 2, 3], "owner": true, "confirmClose": true}
      JSON
    options.label.should eq("settings")
    options.size.should eq({400, 300})
    options.min_size.should eq({200, 100})
    options.fixed_size.should be_true
    options.on_top.should be_true
    options.first_mouse.should be_false
    options.color.should eq({1_u8, 2_u8, 3_u8})
    options.owner.should be_true
    options.confirm_close.should be_true
  end

  it "takes an owner label" do
    WindowHandler::OpenOptions.from_json(%({"label": "a", "owner": "main"})).owner.should eq("main")
  end

  it "refuses unknown keys and bad values" do
    expect_raises(JSON::SerializableError) { WindowHandler::OpenOptions.from_json(%({"label": "a", "parent": "main"})) }
    expect_raises(JSON::SerializableError) { WindowHandler::OpenOptions.from_json(%({"title": "no label"})) }
    expect_raises(JSON::ParseException) { WindowHandler::OpenOptions.from_json(%({"label": "a", "color": [1, 2, 300]})) }
  end
end

describe WindowHandler::Publish do
  it "reads a message to one window or every one" do
    message = WindowHandler::Publish.from_json(%({"to": "main", "topic": "saved", "data": {"id": 1}}))
    message.to.should eq("main")
    message.data.should eq(JSON.parse(%({"id": 1})))
    WindowHandler::Publish.from_json(%({"topic": "saved"})).to.should be_nil
  end
end

describe Call do
  it "has no window outside of a page's call" do
    expect_raises(Exception, "the call has no window") { Call.new(1).window }
  end
end

describe Api::Workers do
  it "runs blocks on its threads" do
    workers = Api::Workers.new(2)
    done = Channel(Thread).new
    workers.spawn { done.send(Thread.current) }
    done.receive.should_not be(Thread.current)
  end
end
