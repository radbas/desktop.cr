module Radbas::Desktop
  # App identity. `name` is shown in the title bar, the macOS menu and dialogs,
  # `id` names the executable, the data folder and the Linux .desktop file,
  # `bundle_id` is the macOS CFBundleIdentifier.
  record AppInfo, name : String, id : String, bundle_id : String, version : String

  # Reads the app identity from *path* at compile time, the same file
  # `bin/radbas-desktop` reads, and the version from the shard.yml next to it.
  # *path* is relative to the calling file.
  #
  # One `KEY=value` per line: no quotes, no spaces around `=`, everything
  # after the first `=` is the value, `#` starts a comment line.
  #
  # ```
  # # radbas-desktop.env
  # NAME=My App
  # ID=my-app
  # BUNDLE_ID=com.example.my-app
  # ```
  macro app_info(path = "../radbas-desktop.env", dir = __DIR__)
    {% file = (path.starts_with?("/") || path =~ /^[A-Za-z]:[\\\/]/) ? path : "#{dir.id}/#{path.id}" %}
    {% fields = {} of Nil => Nil %}
    {% for line in read_file(file).lines %}
      {% line = line.gsub(/\r$/, "") %}
      {% unless line.strip.empty? || line.starts_with?("#") %}
        {% key = line.gsub(/=.*$/, "") %}
        {% unless line.includes?("=") && %w[NAME ID BUNDLE_ID].includes?(key) %}
          {% raise "#{file.id}: expected NAME=, ID= or BUNDLE_ID=, got '#{line.id}'" %}
        {% end %}
        {% fields[key] = line.gsub(/^[^=]*=/, "") %}
      {% end %}
    {% end %}
    {% for key in %w[NAME ID BUNDLE_ID] %}
      {% raise "#{file.id}: '#{key.id}' is missing" if fields[key] == nil || fields[key].empty? %}
    {% end %}
    {% raise "#{file.id}: ID '#{fields["ID"].id}' may only use a-z, 0-9, '.', '_' and '-'" unless fields["ID"] =~ /^[a-z0-9][a-z0-9._-]*$/ %}
    {% root = file.gsub(/[\\\/][^\\\/]*$/, "") %}
    ::Radbas::Desktop::AppInfo.new(
      name: {{ fields["NAME"] }},
      id: {{ fields["ID"] }},
      bundle_id: {{ fields["BUNDLE_ID"] }},
      version: {{ system("shards version \"#{root.id}\"").chomp.stringify }},
    )
  end
end
