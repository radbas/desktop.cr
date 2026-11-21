require "json"
require "mime"
require "../api_handler"

module RadbasView
  MIME.register(".html", "text/html")
  MIME.register(".js", "application/javascript")
  MIME.register(".css", "text/css")

  class FileHandler
    include ApiHandler

    def initialize(@files : Hash(String, String))
    end

    def call(payload : JSON::Any) : JSON::Any
      file_path = payload.as_s?
      data = file_path && @files[file_path]?
      raise ApiError.new("file '#{file_path}' not found") unless file_path && data

      JSON::Any.new({
        "data" => JSON::Any.new(data),
        "type" => JSON::Any.new(MIME.from_filename(file_path, "application/octet-stream")),
      })
    end
  end
end
