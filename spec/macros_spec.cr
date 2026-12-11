require "./spec_helper"

describe "Radbas::Desktop.app_info" do
  it "reads the identity and the version of the shard next to it" do
    info = Radbas::Desktop.app_info("fixtures/app/radbas-desktop.env")
    info.name.should eq("My: App = One")
    info.id.should eq("my-app")
    info.bundle_id.should eq("com.example.my-app")
    info.version.should eq("1.2.3")
  end
end

describe "Radbas::Desktop.embed_page" do
  it "embeds every file of the folder, binary ones too" do
    page = Radbas::Desktop.embed_page("fixtures/page")
    page.files.keys.should eq(["app.js", "assets/dot.bin", "index.html", "style.css"])
    page.files["index.html"].should eq("<html></html>".to_slice)
    page.files["assets/dot.bin"].should eq(File.read("#{__DIR__}/fixtures/page/assets/dot.bin").to_slice)
    page.files["assets/dot.bin"].should eq(Bytes[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0xFF, 0x23, 0x7B, 0x78, 0x7D])
  end
end
