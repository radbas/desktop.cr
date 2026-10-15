require "json"
require "mime"
require "../api_handler"

MIME.register(".html", "text/html")
MIME.register(".js", "application/javascript")
MIME.register(".css", "text/css")

class FileHandler
  include ApiHandler

  def initialize(@files : Hash(String, String))
  end

  def call(payload : JSON::Any) : JSON::Any
    file_path = payload.as_s?

    if file_path && (data = @files[file_path]?)
      type = MIME.from_filename(file_path, "application/octet-stream")
      return JSON::Any.new({
        "data" => JSON::Any.new(data),
        "type" => JSON::Any.new(type),
      })
    end

    JSON::Any.new({
      "error"   => JSON::Any.new(true),
      "message" => JSON::Any.new("file '#{file_path}' not found"),
    })
  end
end
