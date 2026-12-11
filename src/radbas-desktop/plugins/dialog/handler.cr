require "json"
require "../../app"

module Radbas::Desktop
  module Dialog
    # `dialog/open` and `dialog/save`, for `dialog` in `@radbas/desktop/dialog`.
    # Sync, the dialog runs a nested event loop on the UI thread.
    #
    # payload: `Options` or null
    # result:  the chosen paths (open) / path (save), null when cancelled
    class Handler
      include Plugin

      record Filter, name : String, extensions : Array(String) do
        include JSON::Serializable
      end

      # `{ title?, defaultPath?, filters?: [{ name, extensions }], multiple?, directory? }`,
      # `multiple` and `directory` for the open dialog only
      struct Options
        include JSON::Serializable
        include JSON::Serializable::Strict

        getter title : String?
        @[JSON::Field(key: "defaultPath")]
        getter default_path : String?
        getter filters : Array(Filter)?
        getter multiple : Bool?
        getter directory : Bool?

        def initialize(@title : String? = nil, @default_path : String? = nil, @filters : Array(Filter)? = nil,
                       @multiple : Bool? = nil, @directory : Bool? = nil)
        end

        # `filters` for `Dialog`, raises `ApiError` for invalid ones
        def file_filters : Array(FileFilter)
          (filters || [] of Filter).map do |filter|
            FileFilter.new(filter.name, filter.extensions)
          rescue ex : ArgumentError
            raise ApiError.new(ex.message)
          end
        end
      end

      def register(app : App) : Nil
        app.handle("dialog/open", Options?) { |options, call| open(options || Options.new, call.window) }
        app.handle("dialog/save", Options?) { |options, call| save(options || Options.new, call.window) }
      end

      def open(options : Options, window : Window) : Array(String)?
        filters = options.file_filters
        modal do
          Dialog.open(window, title: options.title, default_path: options.default_path, filters: filters,
            multiple: options.multiple || false, directory: options.directory || false)
        end
      end

      def save(options : Options, window : Window) : String?
        {"multiple" => options.multiple, "directory" => options.directory}.each do |key, value|
          raise ApiError.new("'#{key}' is only for the open dialog") unless value.nil?
        end
        filters = options.file_filters
        modal { Dialog.save(window, title: options.title, default_path: options.default_path, filters: filters) }
      end

      private def modal(&)
        yield
      rescue ex : AlreadyOpen
        raise ApiError.new(ex.message)
      end
    end
  end
end
