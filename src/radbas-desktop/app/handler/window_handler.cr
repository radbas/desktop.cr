require "json"
require "../../bridge/api_router"
require "../close_prompt"
require "../../native_window"
require "../window"

module Radbas::Desktop
  # :nodoc:
  #
  # The windows: controls for a custom (web) title bar (`win` in
  # `@radbas/desktop`), opening, listing and closing windows (`windows`),
  # messages between pages (`publish`, `publishTo`) and quitting (`quit`). Sync,
  # windows only work on the UI thread. Each acts on the window that called
  # (`Call#window`) unless the payload names another.
  #
  # `window`
  #   payload: "drag" | "minmax" | "minimize" | "maximize" | "restore" | "close"
  #          | "state" | "resize:<n|s|e|w|ne|nw|se|sw>"
  #   result:  a `State` for "state", otherwise null
  # `window/open`: `OpenOptions`, result `{ label }`
  # `window/close`, `window/focus`: a label, null for the caller
  # `window/list`: `[Info]`
  # `window/publish`: `Publish`, `__message(topic, data)` in one page or every one
  # `window/close_seen`: the page got `ClosePrompt::TOPIC`
  # `app/quit`
  class WindowHandler
    record State, frameless : Bool, maximized : Bool, platform : String do
      include JSON::Serializable
    end

    # what `window/list` gives for each window
    record Info, label : String, title : String, focused : Bool, owner : String? do
      include JSON::Serializable
    end

    # `{ label }`, what `window/open` gives
    record Opened, label : String do
      include JSON::Serializable
    end

    # `window/open`'s payload, see `App#open_window`: `{ label, path?, title?,
    # size?: [w, h], minSize?: [w, h], frameless?, fixedSize?, onTop?,
    # firstMouse?, color?: [r, g, b], owner?: label | true (the caller), confirmClose? }`
    struct OpenOptions
      include JSON::Serializable
      include JSON::Serializable::Strict

      getter label : String
      getter path : String?
      getter title : String?
      getter size : {Int32, Int32}?
      @[JSON::Field(key: "minSize")]
      getter min_size : {Int32, Int32}?
      getter frameless : Bool?
      @[JSON::Field(key: "fixedSize")]
      getter fixed_size : Bool?
      @[JSON::Field(key: "onTop")]
      getter on_top : Bool?
      @[JSON::Field(key: "firstMouse")]
      getter first_mouse : Bool?
      getter color : {UInt8, UInt8, UInt8}?
      getter owner : (String | Bool)?
      @[JSON::Field(key: "confirmClose")]
      getter confirm_close : Bool?

      def initialize(@label : String, @path : String? = nil, @title : String? = nil, @owner : (String | Bool)? = nil)
      end
    end

    # `window/publish`'s payload: to the window labelled *to*, every window
    # (the caller too) without it
    struct Publish
      include JSON::Serializable
      include JSON::Serializable::Strict

      getter to : String?
      getter topic : String
      getter data : JSON::Any?

      def initialize(@topic : String, @data : JSON::Any? = nil, @to : String? = nil)
      end
    end

    def initialize(@app : App)
    end

    def register(router : ApiRouter) : Nil
      router.register("window", String) { |action, call| control(call.window, action) }
      router.register("window/open", OpenOptions) { |options, call| open(options, call.window) }
      router.register("window/close", String?) { |label, call| close(label, call.window) }
      router.register("window/focus", String?) { |label, call| target(label, call.window).focus }
      router.register("window/list", Nil) { list }
      router.register("window/publish", Publish) { |message| publish(message) }
      router.register(ClosePrompt::SEEN, Nil) { |_, call| call.window.close_prompt.try &.seen }
      router.register("app/quit", Nil) { @app.quit }
    end

    def control(window : Window, action : String) : State?
      native = window.native
      case action
      when "drag"     then native.drag
      when "minmax"   then native.toggle_maximize
      when "minimize" then native.minimize
      when "maximize" then native.maximize
      when "restore"  then native.restore
      when "close"    then window.close
      when "state"    then return State.new(native.frameless?, native.maximized?, NativeWindow::PLATFORM)
      when .starts_with?("resize:")
        edge = NativeWindow::Edge.parse?(action.lchop("resize:")) || raise ApiError.new("unknown edge in '#{action}'")
        native.resize(edge)
      else
        raise ApiError.new("unknown window action '#{action}'")
      end
      nil
    end

    def open(options : OpenOptions, caller : Window) : Opened
      owner = case value = options.owner
              in String then target(value, caller)
              in Bool   then caller if value
              in Nil    then nil
              end
      window = @app.open_window(options.label, path: options.path, title: options.title, size: options.size,
        min_size: options.min_size, frameless: options.frameless, fixed_size: options.fixed_size,
        on_top: options.on_top, first_mouse: options.first_mouse, color: options.color, owner: owner,
        confirm_close: options.confirm_close)
      Opened.new(window.label)
    rescue ex : ArgumentError
      raise ApiError.new(ex.message)
    end

    # The caller closes itself right away (the page decided); another window
    # is asked like with its close button.
    def close(label : String?, caller : Window) : Nil
      window = target(label, caller)
      window.same?(caller) ? window.close : window.request_close
    end

    def list : Array(Info)
      focused = @app.focused_window
      @app.windows.map do |window|
        Info.new(window.label, window.title, window.same?(focused), window.owner.try(&.label))
      end
    end

    def publish(message : Publish) : Nil
      data = message.data
      if label = message.to
        (@app.window(label) || raise ApiError.new("no window '#{label}'")).publish(message.topic, data)
      else
        @app.publish(message.topic, data)
      end
    end

    # the window labelled *label*, the caller for nil
    private def target(label : String?, caller : Window) : Window
      return caller unless label
      @app.window(label) || raise ApiError.new("no window '#{label}'")
    end
  end
end
