require "./spec_helper"

describe "RadbasView.app_info" do
  it "reads the identity and the version of the shard next to it" do
    info = RadbasView.app_info("fixtures/app/radbas-view.env")
    info.name.should eq("My: App = One")
    info.id.should eq("my-app")
    info.bundle_id.should eq("com.example.my-app")
    info.version.should eq("1.2.3")
  end
end

describe "RadbasView.embed_page" do
  it "embeds index.html, app.js, style.css and bootstrap.js" do
    page = RadbasView.embed_page("fixtures/page")
    page.files.should eq({
      "index.html"   => "<html></html>",
      "app.js"       => "console.log(1)",
      "style.css"    => "body{}",
      "bootstrap.js" => "(() => {})();",
    })
  end
end
