require "./spec_helper"

# The shard and @radbas/view talk over `__call` / `__settle` / `__message`,
# they are released together under one version.
describe "version" do
  root = Path[__DIR__].parent

  it "is the same for the shard and the npm package" do
    package = JSON.parse(File.read(root / "js" / "package.json"))
    package["version"].as_s.should eq(RadbasView::VERSION)
  end

  it "is the same in js/src/version.ts" do
    File.read(root / "js" / "src" / "version.ts").should contain("VERSION = '#{RadbasView::VERSION}'")
  end
end
