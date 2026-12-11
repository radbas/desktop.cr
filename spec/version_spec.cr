require "./spec_helper"

# The shard and @radbas/desktop talk over `__call` / `__message`,
# they are released together under one version.
describe "version" do
  root = Path[__DIR__].parent

  it "is the same for the shard and the npm package" do
    package = JSON.parse(File.read(root / "js" / "package.json"))
    package["version"].as_s.should eq(Radbas::Desktop::VERSION)
  end
end
