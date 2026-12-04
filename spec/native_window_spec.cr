require "./spec_helper"

describe NativeWindow::Edge do
  it "parses the edges used by `resize:<edge>`" do
    %w[n s e w ne nw se sw].each do |name|
      NativeWindow::Edge.parse?(name).should_not be_nil
    end
    NativeWindow::Edge.parse?("top").should be_nil
  end
end

describe "NativeWindow.restored_frame" do
  rect = ->(x : Int32, y : Int32, width : Int32, height : Int32) { NativeWindow::Rect.new(x.to_f, y.to_f, width.to_f, height.to_f) }
  # a main display and one to its right, each with a 40 px bar at the top of its work area
  main = {rect.call(0, 0, 1920, 1080), rect.call(0, 40, 1920, 1040)}
  right = {rect.call(1920, 0, 2560, 1440), rect.call(1920, 40, 2560, 1400)}

  it "keeps the frame on the display it was saved on" do
    frame = rect.call(2100, 200, 800, 600)
    NativeWindow.restored_frame(frame, right[1], [main, right]).should eq(frame)
  end

  it "keeps a frame partly off its display" do
    frame = rect.call(4200, 200, 800, 600)
    NativeWindow.restored_frame(frame, right[1], [main, right]).should eq(frame)
  end

  it "lets the OS place a window whose display is gone" do
    NativeWindow.restored_frame(rect.call(2100, 200, 800, 600), right[1], [main]).should be_nil
  end

  it "lets the OS place a window that's off its display now" do
    # the right display moved to the left of the main one
    left = {rect.call(-2560, 0, 2560, 1440), rect.call(-2560, 40, 2560, 1400)}
    NativeWindow.restored_frame(rect.call(2100, 200, 800, 600), rect.call(-2560, 40, 2560, 1400), [main, left]).should be_nil
  end

  it "makes the frame no larger than the work area" do
    NativeWindow.restored_frame(rect.call(100, 50, 2400, 1300), main[1], [main, right])
      .should eq(rect.call(100, 50, 1920, 1040))
  end

  it "without a saved display, keeps a frame on any display" do
    frame = rect.call(2100, 200, 800, 600)
    NativeWindow.restored_frame(frame, nil, [main, right]).should eq(frame)
    NativeWindow.restored_frame(frame, nil, [main]).should be_nil
  end
end
