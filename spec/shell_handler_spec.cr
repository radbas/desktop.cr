require "./spec_helper"

describe ShellHandler do
  it "allows web and mail links" do
    ShellHandler.allowed?("https://example.com/a?b=1&c=2").should be_true
    ShellHandler.allowed?("http://example.com").should be_true
    ShellHandler.allowed?("mailto:someone@example.com").should be_true
  end

  it "refuses anything that could start a program" do
    ShellHandler.allowed?("file:///etc/passwd").should be_false
    ShellHandler.allowed?("javascript:alert(1)").should be_false
    ShellHandler.allowed?("ms-settings:").should be_false
    ShellHandler.allowed?("C:\\Windows\\System32\\calc.exe").should be_false
    ShellHandler.allowed?("https://").should be_false
    ShellHandler.allowed?("mailto:").should be_false
    ShellHandler.allowed?("").should be_false
  end
end
