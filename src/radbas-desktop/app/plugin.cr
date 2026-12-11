module Radbas::Desktop
  # A feature an app opts into with `App#use`: it registers its handlers with
  # `App#handle`, like any other. The shard's own (`Dialog::Handler`,
  # `Shell::Handler`) are built the same way and use nothing an app's plugin
  # can't, see `Window#native_handle`.
  #
  # ```
  # class Greeter
  #   include Radbas::Desktop::Plugin
  #
  #   def register(app : Radbas::Desktop::App) : Nil
  #     app.handle("greeter/greet", String) { |name| "hi #{name}" }
  #   end
  # end
  #
  # app.use(Greeter.new)
  # ```
  module Plugin
    # Registers the plugin's handlers on *app*, called once by `App#use`.
    abstract def register(app : App) : Nil
  end
end
