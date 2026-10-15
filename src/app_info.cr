# App identity. build.sh reads these lines, build.bat has its own copy of APP_ID.

# shown in the title bar, the macOS menu and dialogs
APP_NAME = "Controller"
# executable, data folder and Linux .desktop name
APP_ID = "radbas-view"
# macOS CFBundleIdentifier
BUNDLE_ID = "de.radbas.view"

APP_VERSION = {{ `shards version "#{__DIR__}/.."`.chomp.stringify }}

module AppDirs
  # Logs and window placement, per user and machine:
  # `$XDG_STATE_HOME/<id>` (~/.local/state), `~/Library/Application Support/<id>`
  # or `%LOCALAPPDATA%\<id>`.
  def self.state : Path
    {% if flag?(:windows) %}
      Path[ENV["LOCALAPPDATA"]?.presence || Path.home.join("AppData", "Local").to_s, APP_ID]
    {% elsif flag?(:darwin) %}
      Path.home / "Library" / "Application Support" / APP_ID
    {% else %}
      Path[ENV["XDG_STATE_HOME"]?.presence || Path.home.join(".local", "state").to_s, APP_ID]
    {% end %}
  end
end
