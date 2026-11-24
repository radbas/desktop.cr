require "json"
require "../api_handler"
require "../native_window"

module RadbasView
  # Native file dialogs, see `dialog` in `@radbas/view` (js/src/api.ts) and
  # `NativeWindow#open_dialog`. Must be registered sync, the dialog runs a
  # nested event loop on the UI thread.
  #
  # payload: `{ title?, defaultPath?, filters?: [{ name, extensions }], multiple?, directory? }` or null,
  #          `multiple` and `directory` for `Kind::Open` only
  # result:  the chosen paths (open) / path (save), null when cancelled
  class DialogHandler
    include ApiHandler

    enum Kind
      Open
      Save
    end

    # :nodoc: the parsed payload
    record Request,
      title : String? = nil,
      default_path : String? = nil,
      filters : Array(NativeWindow::FileFilter) = [] of NativeWindow::FileFilter,
      multiple : Bool = false,
      directory : Bool = false

    def initialize(@window : NativeWindow, @kind : Kind)
    end

    def call(payload : JSON::Any) : JSON::Any
      request = self.class.parse(payload, @kind)
      case @kind
      in .open?
        paths = @window.open_dialog(title: request.title, default_path: request.default_path,
          filters: request.filters, multiple: request.multiple, directory: request.directory)
        JSON::Any.new(paths.try &.map { |path| JSON::Any.new(path) })
      in .save?
        JSON::Any.new(@window.save_dialog(title: request.title, default_path: request.default_path,
          filters: request.filters))
      end
    rescue ex : NativeWindow::DialogOpen
      raise ApiError.new(ex.message)
    end

    def self.parse(payload : JSON::Any, kind : Kind) : Request
      return Request.new if payload.raw.nil?

      hash = payload.as_h? || raise ApiError.new("expected an options object")
      if kind.save?
        {"multiple", "directory"}.each do |key|
          raise ApiError.new("'#{key}' is only for the open dialog") if hash.has_key?(key)
        end
      end

      Request.new(
        title: string?(hash, "title"),
        default_path: string?(hash, "defaultPath"),
        filters: filters(hash["filters"]?),
        multiple: bool?(hash, "multiple"),
        directory: bool?(hash, "directory"),
      )
    end

    private def self.filters(value : JSON::Any?) : Array(NativeWindow::FileFilter)
      return [] of NativeWindow::FileFilter if value.nil? || value.raw.nil?

      list = value.as_a? || raise ApiError.new("'filters' must be an array")
      list.map do |item|
        hash = item.as_h? || raise ApiError.new("a filter must be { name, extensions }")
        name = hash["name"]?.try(&.as_s?) || raise ApiError.new("a filter needs a name")
        extensions = hash["extensions"]?.try(&.as_a?) || raise ApiError.new("filter '#{name}' needs extensions")
        extensions = extensions.map { |ext| ext.as_s? || raise ApiError.new("filter '#{name}': extensions must be strings") }
        begin
          NativeWindow::FileFilter.new(name, extensions)
        rescue ex : ArgumentError
          raise ApiError.new(ex.message)
        end
      end
    end

    private def self.string?(hash : Hash(String, JSON::Any), key : String) : String?
      value = hash[key]?
      return if value.nil? || value.raw.nil?
      value.as_s? || raise ApiError.new("'#{key}' must be a string")
    end

    private def self.bool?(hash : Hash(String, JSON::Any), key : String) : Bool
      value = hash[key]?
      return false if value.nil? || value.raw.nil?
      flag = value.as_bool?
      raise ApiError.new("'#{key}' must be a boolean") if flag.nil?
      flag
    end
  end
end
