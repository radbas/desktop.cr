require "./spec_helper"
require "../src/radbas-desktop/plugins/dialog"
require "../src/radbas-desktop/plugins/shell"

# written like an app's own, outside Radbas::Desktop
private class GreeterPlugin
  include Radbas::Desktop::Plugin

  def register(app : Radbas::Desktop::App) : Nil
    app.handle("greeter/greet", String) { |name| "hi #{name}" }
  end
end

private def new_app : Radbas::Desktop::App
  info = Radbas::Desktop.app_info("fixtures/app/radbas-desktop.env")
  Radbas::Desktop::App.new(info, Radbas::Desktop.embed_page("fixtures/page"))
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
    app = new_app.use(Radbas::Desktop::Dialog::Handler.new).use(Radbas::Desktop::Shell::Handler.new)
    {"dialog/open", "dialog/save", "shell/open_url"}.each do |name|
      expect_raises(ArgumentError, "a handler for '#{name}' is registered already") { app.handle(name, Nil) { } }
    end
  end
end
