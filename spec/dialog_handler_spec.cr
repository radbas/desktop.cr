require "./spec_helper"

private def parse(json : String) : DialogHandler::Options?
  DialogHandler::Options?.from_json(json)
end

describe DialogHandler::Options do
  it "uses the defaults for null and an empty object" do
    parse("null").should be_nil
    options = parse("{}").not_nil!
    {options.title, options.default_path, options.filters, options.multiple}.should eq({nil, nil, nil, nil})
    options.file_filters.should be_empty
  end

  it "reads every option" do
    options = parse(<<-JSON).not_nil!
      {
        "title": "Open", "defaultPath": "/tmp/a.txt", "multiple": true, "directory": false,
        "filters": [{"name": "Images", "extensions": ["png", ".JPG"]}]
      }
      JSON
    options.title.should eq("Open")
    options.default_path.should eq("/tmp/a.txt")
    options.multiple.should be_true
    options.directory.should be_false
    options.file_filters.should eq([NativeWindow::FileFilter.new("Images", ["png", "JPG"])])
  end

  it "treats null fields as missing" do
    options = parse(%({"title": null, "filters": null, "multiple": null})).not_nil!
    {options.title, options.filters, options.multiple}.should eq({nil, nil, nil})
  end

  it "rejects wrong types and unknown fields" do
    [
      %("x"), %({"title": 1}), %({"multiple": "yes"}), %({"filters": {}}), %({"filters": [{"extensions": ["png"]}]}),
      %({"filters": [{"name": "A"}]}), %({"filters": [{"name": "A", "extensions": [1]}]}), %({"titel": "x"}),
    ].each do |json|
      expect_raises(JSON::SerializableError | JSON::ParseException) { parse(json) }
    end
  end

  it "passes invalid filters on as ApiError" do
    options = parse(%({"filters": [{"name": "A", "extensions": ["*"]}]})).not_nil!
    expect_raises(ApiError, "filter 'A': invalid extension '*'") { options.file_filters }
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
