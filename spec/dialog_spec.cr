require "./spec_helper"
require "../src/radbas-desktop/plugins/dialog"

private def parse(json : String) : Dialog::Handler::Options
  Dialog::Handler::Options.from_json(json)
end

describe Dialog::Handler::Options do
  it "uses the defaults for null and an empty object" do
    Dialog::Handler::Options?.from_json("null").should be_nil
    options = parse("{}")
    {options.title, options.default_path, options.filters, options.multiple}.should eq({nil, nil, nil, nil})
    options.file_filters.should be_empty
  end

  it "reads every option" do
    options = parse(<<-JSON)
      {
        "title": "Open", "defaultPath": "/tmp/a.txt", "multiple": true, "directory": false,
        "filters": [{"name": "Images", "extensions": ["png", ".JPG"]}]
      }
      JSON
    options.title.should eq("Open")
    options.default_path.should eq("/tmp/a.txt")
    options.multiple.should be_true
    options.directory.should be_false
    options.file_filters.should eq([Dialog::FileFilter.new("Images", ["png", "JPG"])])
  end

  it "treats null fields as missing" do
    options = parse(%({"title": null, "filters": null, "multiple": null}))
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
    options = parse(%({"filters": [{"name": "A", "extensions": ["*"]}]}))
    expect_raises(ApiError, "filter 'A': invalid extension '*'") { options.file_filters }
  end
end

describe Dialog::FileFilter do
  it "drops a leading dot" do
    Dialog::FileFilter.new("Images", [".png", "jpg"]).extensions.should eq(["png", "jpg"])
  end

  it "needs extensions" do
    expect_raises(ArgumentError, "filter 'A' needs extensions") { Dialog::FileFilter.new("A", [] of String) }
  end

  it "rejects extensions that would break the native patterns" do
    {"*", "png;exe", "a/b", "", ".", "p ng", "[a]"}.each do |ext|
      expect_raises(ArgumentError, /invalid extension/) { Dialog::FileFilter.new("A", [ext]) }
    end
  end
end

describe Dialog::Options do
  it "starts in an existing directory" do
    Dialog::Options.new(nil, __DIR__, [] of Dialog::FileFilter).start.should eq({__DIR__, nil})
  end

  it "starts next to a file and suggests its name" do
    path = File.join(__DIR__, "new.txt")
    Dialog::Options.new(nil, path, [] of Dialog::FileFilter).start.should eq({__DIR__, "new.txt"})
  end

  it "only suggests the name when the directory doesn't exist" do
    options = Dialog::Options.new(nil, "/does/not/exist/a.txt", [] of Dialog::FileFilter)
    options.start.should eq({nil, "a.txt"})
  end

  it "has no start without a default path" do
    {nil, ""}.each do |path|
      Dialog::Options.new(nil, path, [] of Dialog::FileFilter).start.should eq({nil, nil})
    end
  end
end

{% if flag?(:linux) %}
  describe "Dialog.glob" do
    it "matches extensions case insensitively" do
      Dialog.glob("png").should eq("*.[pP][nN][gG]")
      Dialog.glob("tar_gz2").should eq("*.[tT][aA][rR]_[gG][zZ]2")
    end
  end
{% end %}
