require "./spec_helper"

private def parse(json : String, kind = DialogHandler::Kind::Open)
  DialogHandler.parse(JSON.parse(json), kind)
end

describe DialogHandler do
  it "uses the defaults for null and an empty object" do
    {"null", "{}"}.each do |json|
      parse(json).should eq(DialogHandler::Request.new)
    end
  end

  it "reads every option" do
    request = parse <<-JSON
      {
        "title": "Open", "defaultPath": "/tmp/a.txt", "multiple": true, "directory": false,
        "filters": [{"name": "Images", "extensions": ["png", ".JPG"]}]
      }
      JSON
    request.title.should eq("Open")
    request.default_path.should eq("/tmp/a.txt")
    request.multiple.should be_true
    request.directory.should be_false
    request.filters.should eq([NativeWindow::FileFilter.new("Images", ["png", "JPG"])])
  end

  it "treats null fields as missing" do
    parse(%({"title": null, "filters": null, "multiple": null})).should eq(DialogHandler::Request.new)
  end

  it "rejects wrong types" do
    expect_raises(ApiError, "expected an options object") { parse(%("x")) }
    expect_raises(ApiError, "'title' must be a string") { parse(%({"title": 1})) }
    expect_raises(ApiError, "'multiple' must be a boolean") { parse(%({"multiple": "yes"})) }
    expect_raises(ApiError, "'filters' must be an array") { parse(%({"filters": {}})) }
    expect_raises(ApiError, "a filter needs a name") { parse(%({"filters": [{"extensions": ["png"]}]})) }
    expect_raises(ApiError, "filter 'A' needs extensions") { parse(%({"filters": [{"name": "A"}]})) }
    expect_raises(ApiError, "filter 'A': extensions must be strings") { parse(%({"filters": [{"name": "A", "extensions": [1]}]})) }
  end

  it "passes invalid filters on as ApiError" do
    expect_raises(ApiError, "filter 'A': invalid extension '*'") do
      parse(%({"filters": [{"name": "A", "extensions": ["*"]}]}))
    end
  end

  it "rejects open-only options for the save dialog" do
    expect_raises(ApiError, "'multiple' is only for the open dialog") do
      parse(%({"multiple": true}), DialogHandler::Kind::Save)
    end
    expect_raises(ApiError, "'directory' is only for the open dialog") do
      parse(%({"directory": false}), DialogHandler::Kind::Save)
    end
    parse(%({"title": "Save"}), DialogHandler::Kind::Save).title.should eq("Save")
  end
end

describe NativeWindow::FileFilter do
  it "drops a leading dot" do
    NativeWindow::FileFilter.new("Images", [".png", "jpg"]).extensions.should eq(["png", "jpg"])
  end

  it "needs extensions" do
    expect_raises(ArgumentError, "filter 'A' needs extensions") { NativeWindow::FileFilter.new("A", [] of String) }
  end

  it "rejects extensions that would break the native patterns" do
    {"*", "png;exe", "a/b", "", ".", "p ng", "[a]"}.each do |ext|
      expect_raises(ArgumentError, /invalid extension/) { NativeWindow::FileFilter.new("A", [ext]) }
    end
  end
end

describe NativeWindow::DialogOptions do
  it "starts in an existing directory" do
    NativeWindow::DialogOptions.new(nil, __DIR__, [] of NativeWindow::FileFilter).start.should eq({__DIR__, nil})
  end

  it "starts next to a file and suggests its name" do
    path = File.join(__DIR__, "new.txt")
    NativeWindow::DialogOptions.new(nil, path, [] of NativeWindow::FileFilter).start.should eq({__DIR__, "new.txt"})
  end

  it "only suggests the name when the directory doesn't exist" do
    options = NativeWindow::DialogOptions.new(nil, "/does/not/exist/a.txt", [] of NativeWindow::FileFilter)
    options.start.should eq({nil, "a.txt"})
  end

  it "has no start without a default path" do
    {nil, ""}.each do |path|
      NativeWindow::DialogOptions.new(nil, path, [] of NativeWindow::FileFilter).start.should eq({nil, nil})
    end
  end
end

{% if flag?(:linux) %}
  describe "NativeWindow.glob" do
    it "matches extensions case insensitively" do
      NativeWindow.glob("png").should eq("*.[pP][nN][gG]")
      NativeWindow.glob("tar_gz2").should eq("*.[tT][aA][rR]_[gG][zZ]2")
    end
  end
{% end %}
