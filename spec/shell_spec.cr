require "./spec_helper"
require "../src/radbas-desktop/plugins/shell"

describe Shell do
  it "allows web and mail links" do
    Shell.allowed?("https://example.com/a?b=1&c=2").should be_true
    Shell.allowed?("http://example.com").should be_true
    Shell.allowed?("mailto:someone@example.com").should be_true
  end

  it "refuses anything that could start a program" do
    Shell.allowed?("file:///etc/passwd").should be_false
    Shell.allowed?("javascript:alert(1)").should be_false
    Shell.allowed?("ms-settings:").should be_false
    Shell.allowed?("C:\\Windows\\System32\\calc.exe").should be_false
    Shell.allowed?("https://").should be_false
    Shell.allowed?("mailto:").should be_false
    Shell.allowed?("").should be_false
  end

  it "refuses to open anything else" do
    expect_raises(ArgumentError, "refusing to open 'file:///etc/passwd'") { Shell.open_url("file:///etc/passwd") }
  end
end
