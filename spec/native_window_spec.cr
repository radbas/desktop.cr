require "./spec_helper"

describe NativeWindow::Edge do
  it "parses the edges used by `resize:<edge>`" do
    %w(n s e w ne nw se sw).each do |name|
      NativeWindow::Edge.parse?(name).should_not be_nil
    end
    NativeWindow::Edge.parse?("top").should be_nil
  end
end
