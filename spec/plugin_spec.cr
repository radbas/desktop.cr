require "./spec_helper"
require "../src/radbas-view/plugins/dialog"
require "../src/radbas-view/plugins/shell"

# written like an app's own, outside RadbasView
private class GreeterPlugin
  include RadbasView::Plugin

  def register(app : RadbasView::App) : Nil
    app.handle("greeter/greet", String) { |name| "hi #{name}" }
  end
end

private def new_app : RadbasView::App
  RadbasView::App.new(RadbasView.app_info("fixtures/app/radbas-view.env"), RadbasView.embed_page("fixtures/page"))
end

describe "App#use" do
  it "registers the plugin's handlers" do
    app = new_app
    app.use(GreeterPlugin.new).should be(app)
    expect_raises(ArgumentError, "a handler for 'greeter/greet' is registered already") do
      app.handle("greeter/greet", String) { |name| name }
    end
  end

  it "refuses a plugin used twice" do
    app = new_app.use(GreeterPlugin.new)
    expect_raises(ArgumentError, "a handler for 'greeter/greet' is registered already") { app.use(GreeterPlugin.new) }
  end

  it "leaves dialog and shell to the app" do
    app = new_app
    app.handle("dialog/open", Nil) { }
    app.handle("shell/open_url", Nil) { }
  end

  it "adds the dialog and shell plugins" do
    app = new_app.use(RadbasView::Dialog::Handler.new).use(RadbasView::Shell::Handler.new)
    {"dialog/open", "dialog/save", "shell/open_url"}.each do |name|
      expect_raises(ArgumentError, "a handler for '#{name}' is registered already") { app.handle(name, Nil) { } }
    end
  end
end
