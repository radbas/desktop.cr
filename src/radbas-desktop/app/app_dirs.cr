module Radbas::Desktop
  module AppDirs
    # Logs and window placement, per user and machine:
    # `$XDG_STATE_HOME/<id>` (~/.local/state), `~/Library/Application Support/<id>`
    # or `%LOCALAPPDATA%\<id>`.
    def self.state(id : String) : Path
      {% if flag?(:windows) %}
        Path[ENV["LOCALAPPDATA"]?.presence || Path.home.join("AppData", "Local").to_s, id]
      {% elsif flag?(:darwin) %}
        Path.home / "Library" / "Application Support" / id
      {% else %}
        Path[ENV["XDG_STATE_HOME"]?.presence || Path.home.join(".local", "state").to_s, id]
      {% end %}
    end
  end
end
